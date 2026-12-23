import Foundation
import Security

/// 문서가 어디에 있는가.
enum FileLocation: Codable, Equatable {
    case local(path: String)
    case remote(server: UUID, path: String)

    var path: String { switch self { case .local(let p): return p; case .remote(_, let p): return p } }
    var name: String { (path as NSString).lastPathComponent }
    var folder: String { (path as NSString).deletingLastPathComponent }
    func sibling(_ name: String) -> FileLocation {
        let p = (folder as NSString).appendingPathComponent(name)
        switch self { case .local: return .local(path: p); case .remote(let s, _): return .remote(server: s, path: p) }
    }
}

struct DocumentRef: Codable, Equatable {
    var location: FileLocation?   // nil = 아직 저장한 적 없는 새 문서
    var name: String
}

struct RecentItem: Codable { var ref: DocumentRef; var date: Date }

/// 이 기기의 문서 폴더, 저장해 둔 연결, 최근 문서.
final class FileStore {
    static let shared = FileStore()
    private let d = UserDefaults.standard

    /// 문서 폴더. 샌드박스 밖(세 앱이 같이 씀)에 만들 수 있으면 그곳, 안 되면 앱 안 Caches.
    /// Caches 는 시스템이 비울 수 있으므로 화면에 그 사실을 알린다.
    let folder: String
    let folderIsShared: Bool

    private init() {
        let fm = FileManager.default
        let wide = "/private/var/mobile/Documents/Office"
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let inside = caches.appendingPathComponent("Files").path
        func usable(_ p: String) -> Bool {
            try? fm.createDirectory(atPath: p, withIntermediateDirectories: true)
            let probe = p + "/.probe"
            guard fm.createFile(atPath: probe, contents: Data([1])) else { return false }
            try? fm.removeItem(atPath: probe)
            return true
        }
        #if targetEnvironment(simulator)
        folder = inside; folderIsShared = false; _ = usable(inside)
        #else
        if usable(wide) { folder = wide; folderIsShared = true } else { folder = inside; folderIsShared = false; _ = usable(inside) }
        #endif
        DiagLog.info(.storage, "file store", detail: "shared=\(folderIsShared ? 1 : 0) folder=\(DiagLog.safePath(folder))")
    }

    // MARK: 연결

    private let kServers = "files.servers"
    var servers: [WebDAVServer] {
        guard let data = d.data(forKey: kServers), var l = try? JSONDecoder().decode([WebDAVServer].self, from: data) else { return [] }
        for i in l.indices where l[i].password.isEmpty { l[i].password = Secret.read(l[i].id.uuidString) ?? "" }
        return l
    }
    func server(_ id: UUID) -> WebDAVServer? { servers.first { $0.id == id } }
    func save(_ s: WebDAVServer) {
        var l = servers
        if let i = l.firstIndex(where: { $0.id == s.id }) { l[i] = s } else { l.append(s) }
        write(l)
    }
    func remove(_ id: UUID) { Secret.write(id.uuidString, nil); write(servers.filter { $0.id != id }) }
    private func write(_ l: [WebDAVServer]) {
        // 비밀번호는 키체인에. 키체인이 거절하면(서명 권한 없음) 환경설정에 남긴다.
        let out = l.map { s -> WebDAVServer in var t = s; if s.password.isEmpty || Secret.write(s.id.uuidString, s.password) { t.password = "" }; return t }
        if let data = try? JSONEncoder().encode(out) { d.set(data, forKey: kServers) }
        DiagLog.info(.storage, "servers saved", detail: "count=\(out.count) inPrefs=\(out.filter { !$0.password.isEmpty }.count)")
    }

    // MARK: 최근

    private let kRecent = "files.recent"
    var recents: [RecentItem] {
        (d.data(forKey: kRecent)).flatMap { try? JSONDecoder().decode([RecentItem].self, from: $0) } ?? []
    }
    func touch(_ ref: DocumentRef) {
        guard ref.location != nil else { return }
        var l = recents.filter { $0.ref.location != ref.location }
        l.insert(RecentItem(ref: ref, date: Date()), at: 0)
        if let data = try? JSONEncoder().encode(Array(l.prefix(12))) { d.set(data, forKey: kRecent) }
    }
    func forget(_ ref: DocumentRef) {
        if let data = try? JSONEncoder().encode(recents.filter { $0.ref != ref }) { d.set(data, forKey: kRecent) }
    }
    func place(_ l: FileLocation?) -> String {
        switch l {
        case nil: return "새 문서"
        case .local(let p)?: return p.hasPrefix(folder) ? "이 기기" : (p as NSString).deletingLastPathComponent
        case .remote(let s, let p)?: return (server(s)?.displayName ?? "지운 연결") + ((p as NSString).deletingLastPathComponent.removingPercentEncoding ?? "")
        }
    }

    // MARK: 읽고 쓰기

    func client(_ id: UUID) -> RemoteFileClient? { server(id).map(RemoteClients.make) }

    /// 살아 있는 동안 연결 객체를 붙들어 둔다(끝나면 놓는다).
    private var busy: [ObjectIdentifier: AnyObject] = [:]

    func read(_ l: FileLocation, progress: @escaping (Double) -> Void, _ done: @escaping (Result<Data, Error>) -> Void) {
        switch l {
        case .local(let p):
            DispatchQueue.global(qos: .userInitiated).async {
                let r = Result { try Data(contentsOf: URL(fileURLWithPath: p)) }
                DispatchQueue.main.async { done(r) }
            }
        case .remote(let id, let path):
            guard let c = client(id) else { return done(.failure(RemoteError.message("저장해 둔 연결이 없습니다. 연결을 다시 추가해 주십시오."))) }
            let key = ObjectIdentifier(c); busy[key] = c
            let tmp = Self.temp(l.name)
            let item = WebDAVItem(path: path, name: l.name, isDirectory: false, size: 0, modified: nil, contentType: "")
            c.fetch(item: item, to: tmp, progress: progress) { r in
                self.busy[key] = nil
                defer { try? FileManager.default.removeItem(atPath: tmp) }
                done(r.flatMap { p in Result { try Data(contentsOf: URL(fileURLWithPath: p)) } })
            }
        }
    }

    static func temp(_ name: String) -> String {
        let dir = NSTemporaryDirectory() + "office-" + String(UInt32.random(in: 0...UInt32.max), radix: 16)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir + "/" + name.replacingOccurrences(of: "/", with: "_")
    }

    /// 쓴다. 이미 있는 파일을 바꿀 때는 새 내용을 옆에 먼저 다 쓴 뒤, 원래 것을 .bak 으로 옮기고 자리를 바꾼다.
    /// 도중에 끊겨도 원본이나 .bak 중 하나는 반드시 남는다.
    func write(_ data: Data, to l: FileLocation, replacing: Bool, _ done: @escaping (Result<Void, Error>) -> Void) {
        let trace = DiagLog.newTrace()
        let finish: (Result<Void, Error>) -> Void = { r in
            switch r {
            case .success: DiagLog.info(.save, "write done", traceId: trace, detail: "bytes=\(data.count) replacing=\(replacing ? 1 : 0) remote=\(l.isRemote ? 1 : 0)")
            case .failure(let e): DiagLog.error(.save, "write failed", traceId: trace, error: e, detail: "bytes=\(data.count) replacing=\(replacing ? 1 : 0)")
            }
            DispatchQueue.main.async { done(r) }
        }
        let part = l.sibling("." + l.name + ".tmp"), bak = l.sibling(l.name + ".bak")
        switch l {
        case .local(let path):
            DispatchQueue.global(qos: .userInitiated).async {
                finish(Result {
                    let fm = FileManager.default
                    try fm.createDirectory(atPath: l.folder, withIntermediateDirectories: true)
                    try data.write(to: URL(fileURLWithPath: part.path))
                    if fm.fileExists(atPath: path) {
                        guard replacing else { try? fm.removeItem(atPath: part.path); throw RemoteError.message("같은 이름의 파일이 이미 있습니다") }
                        if fm.fileExists(atPath: bak.path) { try fm.removeItem(atPath: bak.path) }
                        try fm.moveItem(atPath: path, toPath: bak.path)
                        do { try fm.moveItem(atPath: part.path, toPath: path) } catch {
                            try? fm.moveItem(atPath: bak.path, toPath: path); throw error
                        }
                    } else { try fm.moveItem(atPath: part.path, toPath: path) }
                })
            }
        case .remote(let id, let path):
            guard let c = client(id) else { return finish(.failure(RemoteError.message("저장해 둔 연결이 없습니다"))) }
            let key = ObjectIdentifier(c); busy[key] = c
            let tmp = Self.temp(l.name)
            let end: (Result<Void, Error>) -> Void = { r in self.busy[key] = nil; try? FileManager.default.removeItem(atPath: tmp); finish(r) }
            do { try data.write(to: URL(fileURLWithPath: tmp)) } catch { return end(.failure(error)) }
            c.list(path: l.folder) { r in
                guard case .success(let items) = r else { if case .failure(let e) = r { end(.failure(e)) }; return }
                let exists = items.contains { $0.name == l.name || WebDAVClient.normalize($0.path) == WebDAVClient.normalize(path) }
                if exists, !replacing { return end(.failure(RemoteError.message("같은 이름의 파일이 이미 있습니다"))) }
                c.store(localPath: tmp, to: part.path) { r in
                    if case .failure = r { return end(r) }
                    // 다 올라갔는지 크기로 확인한 뒤에만 자리를 바꾼다.
                    c.list(path: l.folder) { r in
                        guard case .success(let after) = r, let up = after.first(where: { $0.name == part.name }), up.size == Int64(data.count) else {
                            c.erase(part.path) { _ in end(.failure(RemoteError.message("올린 파일의 크기가 맞지 않아 원본을 바꾸지 않았습니다"))) }; return
                        }
                        let swap = { c.rename(part.path, to: path) { r in
                            if case .failure = r, exists { c.rename(bak.path, to: path) { _ in end(r) } } else { end(r) }
                        } }
                        guard exists else { return swap() }
                        let toBak = { c.rename(path, to: bak.path) { r in if case .failure = r { c.erase(part.path) { _ in end(r) } } else { swap() } } }
                        if after.contains(where: { $0.name == bak.name }) { c.erase(bak.path) { _ in toBak() } } else { toBak() }
                    }
                }
            }
        }
    }
}

extension FileLocation { var isRemote: Bool { if case .remote = self { return true }; return false } }

/// 키체인에 비밀번호 하나씩.
enum Secret {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "office4tvos") + ".files", kSecAttrAccount as String: account]
    }
    static func read(_ a: String) -> String? {
        var q = query(a)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    @discardableResult static func write(_ a: String, _ v: String?) -> Bool {
        SecItemDelete(query(a) as CFDictionary)
        guard let v else { return true }
        var q = query(a)
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

import UIKit

/// 파일 고르기 — 이 기기의 폴더와 WebDAV·FTP 를 같은 화면으로.
final class FileBrowserViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, KeyCommandTarget {
    private struct Row { let name: String; let path: String; let folder: Bool; let size: Int64; let date: Date? }
    private let server: WebDAVServer?
    private var path: String
    private var rows: [Row] = []
    private let table = UITableView(frame: .zero, style: .plain), head = UILabel(), sub = UILabel(), spin = UIActivityIndicatorView(style: .large)
    private var client: RemoteFileClient?
    private var token = 0
    private var focusName: String?

    /// 문서 대신 다른 파일(그림 등)을 고를 때: 볼 확장자와 받을 곳.
    var pick: (exts: [String], done: (Data, String) -> Void)?

    init(local: String) { server = nil; path = local; super.init(nibName: nil, bundle: nil) }
    init(server s: WebDAVServer, path p: String) { server = s; path = p; client = RemoteClients.make(s); super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shell
        head.font = Theme.font(44, .heavy); head.textColor = Theme.text; head.lineBreakMode = .byTruncatingHead
        sub.font = Theme.font(22, .medium); sub.textColor = Theme.dim
        table.dataSource = self; table.delegate = self; table.backgroundColor = .clear; table.rowHeight = 72
        table.register(FileCell.self, forCellReuseIdentifier: "f")
        table.remembersLastFocusedIndexPath = true
        spin.color = Theme.accent
        let line = UIView(); line.backgroundColor = Theme.accent
        for v in [line, head, sub, table, spin] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 90), line.topAnchor.constraint(equalTo: view.topAnchor, constant: 74),
            line.widthAnchor.constraint(equalToConstant: 8), line.heightAnchor.constraint(equalToConstant: 84),
            head.leadingAnchor.constraint(equalTo: line.trailingAnchor, constant: 22), head.topAnchor.constraint(equalTo: line.topAnchor, constant: -2), head.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -90),
            sub.leadingAnchor.constraint(equalTo: head.leadingAnchor), sub.bottomAnchor.constraint(equalTo: line.bottomAnchor), sub.trailingAnchor.constraint(equalTo: head.trailingAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 80), table.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -80),
            table.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 26), table.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -30),
            spin.centerXAnchor.constraint(equalTo: view.centerXAnchor), spin.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        load()
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); navigationController?.setNavigationBarHidden(true, animated: false); if server == nil, !rows.isEmpty { load() } }

    private var root: String { server.map { WebDAVClient.normalize($0.rootPath) } ?? "/" }
    private var atRoot: Bool { server == nil ? path == FileStore.shared.folder : WebDAVClient.normalize(path) == root }

    private func load() {
        token += 1
        let mine = token, p = AppProfile.current, exts = pick?.exts ?? [p.ext] + p.keeps + p.opens, ext = pick == nil ? p.ext : "그림"
        head.text = atRoot ? (server?.displayName ?? "이 기기") : (path as NSString).lastPathComponent
        sub.text = "읽는 중…"
        spin.startAnimating()
        let show: ([Row], String?) -> Void = { [weak self] all, note in
            guard let self, mine == self.token else { return }
            self.spin.stopAnimating()
            let pick = all.filter { !$0.name.hasPrefix(".") && !$0.name.hasPrefix("~$") && ($0.folder || ($0.name as NSString).pathExtension.lowercased().isIn(exts)) }
                .sorted { $0.folder != $1.folder ? $0.folder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            var out: [Row] = []
            if !self.atRoot || self.server == nil { out.append(Row(name: "상위 폴더", path: "..", folder: true, size: 0, date: nil)) }
            self.rows = out + pick
            self.table.reloadData()
            let docs = pick.filter { !$0.folder }.count
            self.sub.text = note ?? "\(self.path)   ·   폴더 \(pick.count - docs) · .\(ext) \(docs)개"
            if let s = self.server { UserDefaults.standard.set(self.path, forKey: "files.last." + s.id.uuidString) }
            // 들어갔다 나온 폴더에 다시 선다.
            let i = self.focusName.flatMap { n in self.rows.firstIndex { $0.name == n } } ?? min(out.count, max(0, self.rows.count - 1))
            self.focusName = nil
            guard self.rows.indices.contains(i) else { return }
            self.table.layoutIfNeeded()
            self.table.scrollToRow(at: IndexPath(row: i, section: 0), at: .middle, animated: false)
            self.want = IndexPath(row: i, section: 0)
            self.setNeedsFocusUpdate(); self.updateFocusIfNeeded()
        }
        if let c = client {
            c.list(path: path) { r in
                switch r {
                case .success(let l): show(l.map { Row(name: $0.name, path: $0.path, folder: $0.isDirectory, size: $0.size, date: $0.modified) }, nil)
                case .failure(let e):
                    DiagLog.error(.storage, "list failed", error: e, detail: "kind=\(self.server?.kind.rawValue ?? "-")")
                    show([], "읽지 못했습니다 — \(e.localizedDescription)")
                }
            }
        } else {
            let p = path
            DispatchQueue.global(qos: .userInitiated).async {
                let fm = FileManager.default
                do {
                    let l = try fm.contentsOfDirectory(at: URL(fileURLWithPath: p), includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]).map { u -> Row in
                        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                        return Row(name: u.lastPathComponent, path: u.path, folder: v?.isDirectory ?? false, size: Int64(v?.fileSize ?? 0), date: v?.contentModificationDate)
                    }
                    DispatchQueue.main.async { show(l, nil) }
                } catch { DispatchQueue.main.async { show([], "읽지 못했습니다 — \(error.localizedDescription)") } }
            }
        }
    }
    private var want: IndexPath?
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [table] }
    func indexPathForPreferredFocusedView(in tableView: UITableView) -> IndexPath? { want }

    private func up() {
        guard !atRoot || server == nil, path != "/" else { navigationController?.popViewController(animated: true); return }
        focusName = (WebDAVClient.normalize(path) as NSString).lastPathComponent
        path = WebDAVClient.parent(of: path)
        load()
    }

    func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { rows.count }
    func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "f", for: i) as! FileCell, r = rows[i.row]
        var d = ""
        if !r.folder {
            d = ByteCountFormatter.string(fromByteCount: r.size, countStyle: .file)
            if let x = r.date { d = Self.stamp.string(from: x) + "    " + d }
        }
        c.set(icon: r.path == ".." ? "ic.pa.levelup" : r.folder ? "ic.fl.open" : "ic.fl.template", title: r.name, detail: d, folder: r.folder)
        return c
    }
    private static let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy.MM.dd HH:mm"; return f }()
    func tableView(_ t: UITableView, didSelectRowAt i: IndexPath) {
        guard rows.indices.contains(i.row) else { return }
        let r = rows[i.row]
        if r.path == ".." { up() } else if r.folder { path = r.path; load() }
        else if let pick {
            let l: FileLocation = server.map { .remote(server: $0.id, path: r.path) } ?? .local(path: r.path), wait = LoadingViewController(r.name)
            present(wait, animated: false)
            FileStore.shared.read(l, progress: { wait.progress($0) }) { [weak self] got in
                guard let self, !wait.cancelled else { return }
                wait.dismiss(animated: false) {
                    switch got {
                    case .failure(let e): self.message("읽지 못했습니다", e.localizedDescription)
                    case .success(let d):
                        if let e = self.navigationController?.viewControllers.last(where: { $0 is EditorViewController }) { self.navigationController?.popToViewController(e, animated: false) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pick.done(d, r.name) }
                    }
                }
            }
        }
        else { DocumentOpener.open(DocumentRef(location: server.map { .remote(server: $0.id, path: r.path) } ?? .local(path: r.path), name: r.name), from: self) }
    }
    func handleKey(code: Int, modifiers: UIKeyModifierFlags) -> Bool {
        switch code {
        case HIDKey.backspace: up(); return true
        case HIDKey.pageDown, HIDKey.pageUp:
            guard !rows.isEmpty else { return true }
            let cur = (FocusDriver.shared.focusedView as? UITableViewCell).flatMap { table.indexPath(for: $0)?.row } ?? 0
            let n = min(max(0, cur + (code == HIDKey.pageDown ? 10 : -10)), rows.count - 1)
            want = IndexPath(row: n, section: 0)
            table.scrollToRow(at: want!, at: .middle, animated: false); table.layoutIfNeeded()
            if let c = table.cellForRow(at: want!) { FocusDriver.shared.requestFocus(on: c, in: self) }
            return true
        default: return false
        }
    }
}

final class FileCell: UITableViewCell {
    private let icon = UIImageView(), name = UILabel(), info = UILabel()
    private var folder = false
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        focusStyle = .custom
        contentView.layer.cornerRadius = Theme.radius
        name.font = Theme.font(30, .bold); name.lineBreakMode = .byTruncatingMiddle
        info.font = Theme.font(22, .medium); info.textAlignment = .right
        icon.contentMode = .scaleAspectFit
        for v in [icon, name, info] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        info.setContentCompressionResistancePriority(.required, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20), icon.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 36), icon.heightAnchor.constraint(equalToConstant: 36),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 20), name.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            info.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 24), info.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24), info.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    func set(icon i: String, title: String, detail: String, folder f: Bool) {
        icon.image = SvgIconLoader.shared.image(for: i, pointSize: 40); name.text = title; info.text = detail; folder = f
        accessibilityLabel = title
        restyle()
    }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator); coordinator.addCoordinatedAnimations { self.restyle() }
    }
    private func restyle() {
        contentView.backgroundColor = isFocused ? .white : .clear
        name.textColor = isFocused ? Theme.ink : Theme.text
        info.textColor = isFocused ? UIColor(white: 0.3, alpha: 1) : Theme.dim
        icon.tintColor = isFocused ? Theme.ink : folder ? Theme.dim : Theme.accent
    }
}

/// WebDAV·FTP 연결 적기.
final class ServerFormViewController: UIViewController {
    private var s: WebDAVServer
    private let isNew: Bool
    private let list = UIStackView()

    init(server: WebDAVServer?) {
        isNew = server == nil
        s = server ?? WebDAVServer()
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shell
        list.axis = .vertical; list.spacing = 12; list.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(list)
        NSLayoutConstraint.activate([list.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 300), list.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -300), list.topAnchor.constraint(equalTo: view.topAnchor, constant: 80)])
        build()
    }
    private var portText: String { URLComponents(string: s.urlString)?.port.map(String.init) ?? "" }
    private func build(focus: Int? = nil) {
        for v in list.arrangedSubviews { v.removeFromSuperview() }
        let h = UILabel(); h.text = isNew ? "연결 추가" : "연결 고치기"; h.font = Theme.font(48, .heavy); h.textColor = Theme.text
        list.addArrangedSubview(h); list.setCustomSpacing(30, after: h)
        func row(_ i: String, _ t: String, _ d: String, _ f: @escaping () -> Void) { list.addArrangedSubview(RowButton(icon: i, title: t, detail: d, action: f)) }
        row("ic.fl.cloud", "종류", s.kind == .webdav ? "WebDAV" : "FTP") {
            self.s.kind = self.s.kind == .webdav ? .ftp : .webdav
            if var c = URLComponents(string: self.s.urlString) { c.scheme = self.s.kind == .ftp ? "ftp" : "http"; if self.s.kind == .ftp { c.port = nil }; self.s.urlString = c.string ?? self.s.urlString }
            self.build(focus: 1)
        }
        row("ic.ob.link", "주소", s.urlString.isEmpty ? (s.kind == .ftp ? "ftp://192.168.0.10/문서" : "http://192.168.0.10:5005/home") : s.urlString.removingPercentEncoding ?? s.urlString) {
            self.ask("주소", self.s.kind == .ftp ? "예: ftp://192.168.0.10:21/문서" : "예: http://192.168.0.10:5005/home", fields: [("주소", self.s.urlString.removingPercentEncoding ?? self.s.urlString, false)]) { v in
                self.s.urlString = Self.address(v[0], self.s.kind); self.build(focus: 2)
            }
        }
        row("ic.in.memo", "아이디", s.username.isEmpty ? "없음" : s.username) { self.ask("아이디", fields: [("아이디", self.s.username, false)]) { self.s.username = $0[0]; self.build(focus: 3) } }
        row("ic.fl.lock", "비밀번호", s.password.isEmpty ? "없음" : "••••••") { self.ask("비밀번호", fields: [("비밀번호", self.s.password, true)]) { self.s.password = $0[0]; self.build(focus: 4) } }
        row("ic.ed.symbol", "화면에 보일 이름", s.name.isEmpty ? s.displayName : s.name) { self.ask("이름", fields: [("예: 집 NAS", self.s.name, false)]) { self.s.name = $0[0]; self.build(focus: 5) } }
        if s.kind == .webdav {
            row("ic.ap.verify", "인증서 검사", s.allowInsecureTLS ? "안 함(자체 서명 허용)" : "함") { self.s.allowInsecureTLS.toggle(); self.build(focus: 6) }
        }
        if let l = list.arrangedSubviews.last { list.setCustomSpacing(34, after: l) }
        row("ic.rv.accept", "시험하고 저장", "") { self.test() }
        if !isNew { row("ic.st.delete", "이 연결 지우기", "") { self.choose("연결을 지웁니까?", self.s.displayName, [("지우기", { FileStore.shared.remove(self.s.id); self.navigationController?.popToRootViewController(animated: true) })]) } }
        if let focus, list.arrangedSubviews.indices.contains(focus) { want = list.arrangedSubviews[focus]; setNeedsFocusUpdate(); updateFocusIfNeeded() }
    }
    private weak var want: UIView?
    override var preferredFocusEnvironments: [UIFocusEnvironment] { want.map { [$0] } ?? [list] }

    /// 사람이 적은 주소를 다듬는다: 앞머리를 붙이고, 한글 폴더 이름을 부호로 바꾼다.
    static func address(_ raw: String, _ kind: RemoteKind) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        if !t.contains("://") { t = (kind == .ftp ? "ftp://" : "http://") + t }
        if URLComponents(string: t) != nil, t.removingPercentEncoding != t { return t }
        guard let r = t.range(of: "://"), let slash = t[r.upperBound...].firstIndex(of: "/") else { return t }
        let path = String(t[slash...])
        return String(t[..<slash]) + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)
    }
    private func test() {
        guard s.isValid else { return message("주소를 확인해 주십시오", s.kind == .ftp ? "ftp://서버/폴더 모양이어야 합니다." : "http:// 또는 https:// 로 시작해야 합니다.") }
        let c = RemoteClients.make(s)
        let wait = LoadingViewController(s.displayName)
        present(wait, animated: false)
        c.testConnection { r in
            withExtendedLifetime(c) {}
            guard !wait.cancelled else { return }
            wait.dismiss(animated: false) {
                switch r {
                case .success: FileStore.shared.save(self.s); self.navigationController?.popViewController(animated: true)
                case .failure(let e):
                    DiagLog.error(.storage, "connect test failed", error: e, detail: "kind=\(self.s.kind.rawValue)")
                    self.choose("연결하지 못했습니다", e.localizedDescription, [("그래도 저장", { FileStore.shared.save(self.s); self.navigationController?.popViewController(animated: true) })], cancel: "고치기")
                }
            }
        }
    }
}

/// 단축키 설명서. 앱마다의 표는 AppProfile.shortcuts 하나에서 나온다.
final class HelpViewController: UIViewController, KeyCommandTarget {
    private static let common: [(String, String)] = [
        ("⌘/Ctrl + S", "저장 (처음엔 어디에 저장할지 물어봄)"), ("⌘/Ctrl + Shift + S", "다른 곳·다른 이름으로 저장"), ("F8", "모든 기능"), ("⌘/Ctrl + P", "인쇄 (AirPrint)"), ("⌘/Ctrl + Z · Y", "되돌리기 · 다시 하기"),
        ("⌘/Ctrl + C · X · V", "복사 · 오려 두기 · 붙이기"), ("⌘/Ctrl + B · I · U", "굵게 · 기울임 · 밑줄"), ("⌘/Ctrl + F", "찾기"), ("⌘/Ctrl + + · − · 0", "크게 · 작게 · 맞춤"),
        ("F10 · Esc", "도구 막대로 / 문서로"), ("⌘/Ctrl + W", "닫기"), ("한/영 · Shift+Space", "한글 ↔ 영문"),
        ("Shift + F2", "메모 달기 (⌘/Ctrl + Alt + M)"), ("F4", "메모 목록 보기·감추기"),
        ("리모컨 쓸기", "포인터 · 누르기, 길게 = 메뉴, 누른 채 쓸기 = 끌기"), ("리모컨 재생/멈춤", "도구 막대"), ("리모컨 메뉴", "닫기"), ("마우스 오른쪽 단추", "그 자리의 메뉴")]
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shell
        let t = UILabel(); t.text = "단축키"; t.font = Theme.font(48, .heavy); t.textColor = Theme.text
        func column(_ h: String, _ l: [(String, String)]) -> UIStackView {
            let s = UIStackView(); s.axis = .vertical; s.spacing = 13
            let a = UILabel(); a.text = h; a.font = Theme.font(26, .bold); a.textColor = Theme.accent; s.addArrangedSubview(a)
            for (k, d) in l {
                let kl = UILabel(), dl = UILabel()
                kl.text = k; kl.font = Theme.font(24, .bold); kl.textColor = Theme.text; kl.widthAnchor.constraint(equalToConstant: 330).isActive = true
                dl.text = d; dl.font = Theme.font(24, .medium); dl.textColor = Theme.dim; dl.numberOfLines = 0
                let r = UIStackView(arrangedSubviews: [kl, dl]); r.spacing = 16; r.alignment = .top
                s.addArrangedSubview(r)
            }
            s.addArrangedSubview(UIView())
            return s
        }
        let cols = UIStackView(arrangedSubviews: [column(AppProfile.current.title, AppProfile.current.shortcuts), column("세 앱 공통", Self.common)])
        cols.spacing = 60; cols.distribution = .fillEqually; cols.alignment = .top
        let close = RowButton(icon: "ic.fl.close", title: "닫기", height: 64) { [weak self] in self?.dismiss(animated: true) }
        for v in [t, cols, close] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        NSLayoutConstraint.activate([
            t.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 90), t.topAnchor.constraint(equalTo: view.topAnchor, constant: 60),
            cols.leadingAnchor.constraint(equalTo: t.leadingAnchor), cols.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -90), cols.topAnchor.constraint(equalTo: t.bottomAnchor, constant: 34),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -90), close.topAnchor.constraint(equalTo: view.topAnchor, constant: 56), close.widthAnchor.constraint(equalToConstant: 260),
        ])
    }
    func handleKey(code: Int, modifiers: UIKeyModifierFlags) -> Bool {
        if code == HIDKey.escape || code == HIDKey.f1 { dismiss(animated: true); return true }
        return false
    }
}

extension String { func isIn(_ l: [String]) -> Bool { l.contains(self) } }

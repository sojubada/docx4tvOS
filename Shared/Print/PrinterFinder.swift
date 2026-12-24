import Foundation

struct Printer: Codable, Equatable {
    var name: String
    var host: String
    var ip: String?
    var port = 631
    var path = "ipp/print"
    var secure = false
    var manual = false

    var uri: String { "\(secure ? "ipps" : "ipp")://\(host):\(port)/\(path)" }
    func url(_ h: String) -> URL? {
        let p = path.removingPercentEncoding == path ? path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path : path
        return URL(string: "\(secure ? "https" : "http")://\(h):\(port)/\(p)")
    }
    /// 이름으로 먼저, 안 되면 숫자 주소로.
    var hosts: [String] { [host] + (ip.map { $0 == host ? [] : [$0] } ?? []) }
    var place: String { manual ? "\(host):\(port)" : ip ?? host }
}

enum PrinterStore {
    private static let key = "print.printers", lastKey = "print.last"
    /// 주소를 적어 넣은 프린터.
    static var manual: [Printer] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Printer].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
    static var last: Printer? {
        get { UserDefaults.standard.data(forKey: lastKey).flatMap { try? JSONDecoder().decode(Printer.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: lastKey) }
    }
}

/// 집 안의 AirPrint 프린터를 봉주르로 찾는다. 메인 스레드에서만 쓴다.
final class PrinterFinder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private var browsers: [NetServiceBrowser] = []
    private var services: [NetService] = []
    private(set) var found: [Printer] = [] { didSet { if found != oldValue { onChange?() } } }
    private(set) var problem: String?
    private var skipped = 0
    var onChange: (() -> Void)?

    func start() {
        guard browsers.isEmpty else { return }
        for t in ["_ipp._tcp.", "_ipps._tcp."] {
            let b = NetServiceBrowser()
            b.delegate = self; b.includesPeerToPeer = false
            b.searchForServices(ofType: t, inDomain: "local.")
            browsers.append(b)
        }
        DiagLog.info(.print, "browse start", detail: "types=\(browsers.count)")
    }
    func stop() {
        for b in browsers { b.delegate = nil; b.stop() }
        for s in services { s.delegate = nil; s.stop() }
        browsers = []; services = []
    }
    deinit { stop() }

    func netServiceBrowser(_ b: NetServiceBrowser, didNotSearch e: [String: NSNumber]) {
        problem = "프린터 찾기를 시작하지 못했습니다 (\(e[NetService.errorCode]?.intValue ?? 0))"
        DiagLog.error(.print, "browse failed", detail: "code=\(e[NetService.errorCode]?.intValue ?? 0)")
        onChange?()
    }
    func netServiceBrowser(_ b: NetServiceBrowser, didFind s: NetService, moreComing: Bool) {
        services.append(s); s.delegate = self
        s.resolve(withTimeout: 8)
    }
    func netServiceBrowser(_ b: NetServiceBrowser, didRemove s: NetService, moreComing: Bool) {
        services.removeAll { $0 == s }
        if !services.contains(where: { $0.name == s.name }) { found.removeAll { $0.name == s.name } }
    }
    func netService(_ s: NetService, didNotResolve e: [String: NSNumber]) {
        DiagLog.warn(.print, "resolve failed", detail: "name=\(s.name) code=\(e[NetService.errorCode]?.intValue ?? 0)")
    }
    func netServiceDidResolveAddress(_ s: NetService) {
        let t = TxtRecord.parse(s.txtRecordData())
        let pdl = t["pdl"]?.lowercased() ?? "", urf = t["urf"] ?? ""
        // AirPrint 가 아니고 PDF 도 못 받는 프린터는 보여 주지 않는다. 설명 글이 없으면 일단 보여 준다.
        guard t.isEmpty || !(urf.isEmpty || urf.lowercased() == "none") || pdl.contains("image/urf") || pdl.contains("application/pdf") else {
            skipped += 1; DiagLog.info(.print, "printer skipped", detail: "name=\(s.name) pdl=\(pdl.prefix(80)) n=\(skipped)"); return
        }
        guard s.port > 0, let raw = s.hostName, !raw.isEmpty else { return }
        let host = raw.hasSuffix(".") ? String(raw.dropLast()) : raw
        var path = t["rp"] ?? "ipp/print"
        while path.hasPrefix("/") { path.removeFirst() }
        let p = Printer(name: s.name, host: host, ip: Self.ipv4(s.addresses ?? []), port: s.port, path: path, secure: s.type.hasPrefix("_ipps"))
        // 같은 프린터가 두 가지(ipp·ipps)로 보이면 평문을 쓴다(집 안이고, 인증서가 대개 자체 서명이다).
        if let i = found.firstIndex(where: { $0.name == p.name }) { if found[i].secure || !p.secure { found[i] = p } }
        else { found.append(p) }
        DiagLog.info(.print, "printer found", detail: "name=\(p.name) at=\(p.place):\(p.port) tls=\(p.secure ? 1 : 0) urf=\(urf.prefix(60)) n=\(found.count)")
    }
    private static func ipv4(_ l: [Data]) -> String? {
        for d in l where d.count >= 16 && d[d.startIndex + 1] == UInt8(AF_INET) { return d.dropFirst(4).prefix(4).map(String.init).joined(separator: ".") }
        return nil
    }
}

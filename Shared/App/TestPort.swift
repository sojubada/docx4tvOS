import Network
import UIKit

/// 기능 시험 연결 — 같은 망의 컴퓨터(MCP 서버)가 앱에 시험 명령을 보내고 결과·화면을 가져간다.
///
/// 켤 때만 열리고(진단 화면), 켤 때마다 여섯 자리 번호가 새로 정해진다. 번호를 다섯 번 틀리거나 두 시간 동안 쓰지 않으면 저절로 닫힌다.
/// 할 수 있는 일은 시험 문서 열기, 앱 안에서 누르고 치기, 화면·글·로그 보기뿐이다. 기기의 파일은 읽어 주지 않는다.
///
///     GET  /status            앱·화면·바쁜지
///     POST /open?name=…       본문의 바이트를 새 문서로 연다(저장 자리 없음)
///     POST /run               한 줄에 명령 하나(Autopilot 과 같은 말). 결과를 JSON 으로
///     GET  /texts · /screen · /doc · /log
final class TestPort {
    static let shared = TestPort()
    private var listener: NWListener?, last = Date(), wrong = 0, timer: Timer?
    private(set) var pin = ""
    private(set) var state = "꺼짐"
    var isOn: Bool { listener != nil }
    static var number: UInt16 { switch AppProfile.current.ext { case "docx": return 8761; case "xlsx": return 8762; default: return 8763 } }
    private let queue = DispatchQueue(label: "test.port")

    static func startIfAsked() {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-testport"), a.indices.contains(i + 1) { shared.start(pin: a[i + 1]) }
    }
    func start(pin p: String? = nil) {
        guard listener == nil else { return }
        pin = p ?? String(format: "%06d", Int.random(in: 0...999_999)); wrong = 0; last = Date()
        do {
            let o = NWParameters.tcp; o.allowLocalEndpointReuse = true
            let l = try NWListener(using: o, on: NWEndpoint.Port(rawValue: Self.number)!)
            l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.queue); self.receive(c, Data()) }
            l.stateUpdateHandler = { s in DispatchQueue.main.async {
                switch s { case .ready: self.state = "켜짐"; case .failed(let e): self.state = "열지 못함 — \(e.localizedDescription)"; self.stop(why: "failed"); default: break }
            } }
            l.start(queue: queue); listener = l
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in if let s = self, Date().timeIntervalSince(s.last) > 7200 { s.stop(why: "idle") } }
            DiagLog.info(.lifecycle, "test port on", detail: "port=\(Self.number)")
        } catch { state = "열지 못함 — \(error.localizedDescription)"; DiagLog.error(.lifecycle, "test port failed", error: error, detail: "port=\(Self.number)") }
    }
    func stop(why: String) {
        listener?.cancel(); listener = nil; timer?.invalidate(); timer = nil; pin = ""
        if !state.hasPrefix("열지") { state = "꺼짐" }
        DiagLog.info(.lifecycle, "test port off", detail: "port=\(Self.number) why=\(why)")
    }
    /// 이 기기의 집 안 주소(사람에게 보여 준다).
    static var addresses: [String] {
        var out: [String] = [], p: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&p) == 0 else { return [] }
        defer { freeifaddrs(p) }
        var c = p
        while let i = c {
            defer { c = i.pointee.ifa_next }
            guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.pointee.ifa_name).hasPrefix("en") else { continue }
            var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST) == 0 { out.append(String(cString: h)) }
        }
        return out
    }

    // MARK: HTTP — 한 연결에 한 요청

    private func receive(_ c: NWConnection, _ got: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] d, _, end, e in
            guard let self else { return }
            var all = got; if let d { all.append(d) }
            if let cut = all.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: all[..<cut.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                var f: [String: String] = [:]
                for l in head.dropFirst() { if let i = l.firstIndex(of: ":") { f[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
                let need = Int(f["content-length"] ?? "0") ?? 0
                guard need >= 0, need <= 80 << 20 else { return self.reply(c, 413, "text/plain", Data("too big".utf8)) }
                if all.count - cut.upperBound >= need { return self.handle(c, head[0], f, Data(all[cut.upperBound..<(cut.upperBound + need)])) }
            } else if all.count > 1 << 16 { return self.reply(c, 400, "text/plain", Data()) }
            if end || e != nil { c.cancel() } else { self.receive(c, all) }
        }
    }
    private func reply(_ c: NWConnection, _ code: Int, _ type: String, _ d: Data) {
        var out = Data("HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(d.count)\r\nConnection: close\r\n\r\n".utf8); out.append(d)
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }
    private func handle(_ c: NWConnection, _ line: String, _ h: [String: String], _ body: Data) {
        let p = line.split(separator: " ").map(String.init)
        func json(_ o: Any, _ code: Int = 200) { reply(c, code, "application/json; charset=utf-8", (try? JSONSerialization.data(withJSONObject: o)) ?? Data()) }
        guard p.count >= 2, let u = URLComponents(string: p[1]) else { return json(["error": "잘못된 요청"], 400) }
        DispatchQueue.main.async {
            guard self.isOn else { return json(["error": "꺼짐"], 403) }
            // 웹 페이지가 몰래 부르지 못하게: 브라우저가 붙이는 Origin 이 있으면 받지 않는다.
            guard h["origin"] == nil, h["x-pin"] == self.pin else {
                self.wrong += 1; if self.wrong >= 5 { self.stop(why: "wrong pin") }
                return json(["error": "번호가 다릅니다"], 403)
            }
            self.wrong = 0; self.last = Date()
            let q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
            DiagLog.debug(.lifecycle, "test port", detail: "\(p[0]) \(u.path) bytes=\(body.count)")
            switch (p[0], u.path) {
            case ("GET", "/status"):
                let e = Autopilot.editor
                json(["app": AppProfile.current.name, "ext": AppProfile.current.ext, "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "", "system": UIDevice.current.systemVersion,
                      "screen": e == nil ? "home" : "editor", "document": e?.ref.name ?? "", "dirty": e?.isDirty ?? false, "busy": e?.testBusy ?? false, "running": Autopilot.running])
            case ("POST", "/open"): Autopilot.open(body, name: q["name"] ?? "시험." + AppProfile.current.ext) { ok, why in json(["ok": ok, "message": why], ok ? 200 : 422) }
            case ("POST", "/run"):
                guard !Autopilot.running else { return json(["error": "다른 시험이 돌고 있습니다"], 409) }
                let s = String(decoding: body, as: UTF8.self).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
                let t = CACurrentMediaTime()
                Autopilot.run(s) { r in json(["ok": !r.contains { $0.hasPrefix("FAIL") }, "results": r, "seconds": ((CACurrentMediaTime() - t) * 10).rounded() / 10]) }
            case ("GET", "/texts"): json(["texts": Autopilot.texts()])
            case ("GET", "/commands"): json(["groups": (Autopilot.editor?.commandGroups ?? []).map { g in ["title": g.title, "items": g.items.map { ["title": $0.title, "on": $0.on, "enabled": $0.enabled, "hint": $0.hint] }] as [String: Any] }])
            case ("GET", "/screen"): if let d = Autopilot.picture() { self.reply(c, 200, "image/jpeg", d) } else { json(["error": "화면 없음"], 500) }
            case ("GET", "/doc"):
                guard let e = Autopilot.editor else { return json(["error": "열린 문서 없음"], 404) }
                e.commitEditing(); let job = e.saveJob()
                DispatchQueue.global().async { do { self.reply(c, 200, "application/octet-stream", try job().data) } catch { json(["error": error.localizedDescription], 500) } }
            case ("GET", "/log"):
                DiagFileSink.shared.recentLogURLs { l in
                    let d = l.last.flatMap { try? Data(contentsOf: $0) } ?? Data()
                    self.reply(c, 200, "text/plain; charset=utf-8", Data(d.suffix(200_000)))
                }
            default: json(["error": "없는 자리"], 404)
            }
        }
    }
}

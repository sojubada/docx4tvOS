import UIKit

/// 프린터와 IPP 로 말한다. 집 안 프린터의 인증서는 거의 자체 서명이라 검사하지 않는다.
final class PrinterClient: NSObject, URLSessionTaskDelegate {
    private(set) var printer: Printer
    private var session: URLSession!
    private var serial: UInt32 = 0
    private var progress: ((Double) -> Void)?
    private(set) var task: URLSessionTask?
    static let user = "Apple TV"

    init(_ p: Printer) {
        printer = p
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 90; c.timeoutIntervalForResource = 3600
        c.httpAdditionalHeaders = ["User-Agent": "Office4tvOS/0.1 (tvOS; IPP)"]
        session = URLSession(configuration: c, delegate: self, delegateQueue: .main)
    }
    /// 세션은 delegate 를 붙들므로 다 쓰면 놓아야 한다.
    func finish() { session.finishTasksAndInvalidate() }

    func message(_ op: IppMessage.Op) -> IppMessage { serial += 1; return IppMessage(op, id: serial, printer: printer.uri, user: Self.user) }

    func ability(_ done: @escaping (Result<PrinterAbility, Error>) -> Void) {
        send({ c in var m = c.message(.getPrinter); m.add(.operation, "requested-attributes", PrinterAbility.asked.map { .keyword($0) }); return m }, timeout: 12) { r in
            done(r.flatMap { $0.ok ? .success(PrinterAbility($0)) : .failure(ZipError($0.trouble)) })
        }
    }

    /// 보내고 답을 메인에서 받는다. 주소가 바뀌면 메시지 안의 printer-uri 도 바뀌어야 하므로 그때마다 새로 만든다.
    func send(_ make: @escaping (PrinterClient) -> IppMessage, document: URL? = nil, timeout: TimeInterval = 90, progress: ((Double) -> Void)? = nil, _ done: @escaping (Result<IppMessage, Error>) -> Void) {
        self.progress = progress
        attempt(make, document, timeout, hosts: printer.hosts, done)
    }
    private func attempt(_ make: @escaping (PrinterClient) -> IppMessage, _ doc: URL?, _ timeout: TimeInterval, hosts: [String], _ done: @escaping (Result<IppMessage, Error>) -> Void) {
        guard let h = hosts.first, let u = printer.url(h) else { return done(.failure(ZipError("프린터 주소가 맞지 않습니다"))) }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"; r.timeoutInterval = timeout
        r.setValue("application/ipp", forHTTPHeaderField: "Content-Type"); r.setValue("application/ipp", forHTTPHeaderField: "Accept")
        let head = make(self).encoded()
        let got: (Data?, URLResponse?, Error?) -> Void = { [weak self] d, resp, e in
            guard let self else { return }
            self.task = nil
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let e {
                let c = (e as? URLError)?.code
                // 문서를 보내다 끊겼을 때 다시 보내면 두 번 찍힐 수 있다. 아예 닿지 못했을 때만 다른 주소로 간다.
                let reach: [URLError.Code] = [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed] + (doc == nil ? [.timedOut, .networkConnectionLost, .notConnectedToInternet] : [])
                if let c, reach.contains(c), hosts.count > 1 {
                    DiagLog.warn(.print, "retry by address", detail: "code=\(c.rawValue) left=\(hosts.count - 1)")
                    return self.attempt(make, doc, timeout, hosts: Array(hosts.dropFirst()), done)
                }
                DiagLog.error(.print, "send failed", error: e, detail: "host=\(h) port=\(self.printer.port) doc=\(doc == nil ? 0 : 1)")
                return done(.failure(c == .cancelled ? e : ZipError("프린터와 연결하지 못했습니다. 프린터가 켜져 있고 같은 공유기에 있는지 확인해 주십시오. (\(e.localizedDescription))")))
            }
            // 암호화만 받는 프린터: 한 번 바꿔서 다시.
            if code == 426, !self.printer.secure { self.printer.secure = true; return self.attempt(make, doc, timeout, hosts: hosts, done) }
            guard code == 200, let d else {
                DiagLog.error(.print, "http", detail: "code=\(code) host=\(h) path=\(self.printer.path)")
                return done(.failure(ZipError(code == 401 || code == 403 ? "암호가 걸린 프린터입니다. 프린터 설정에서 IPP/AirPrint 암호를 풀어 주십시오." : code == 404 ? "이 주소에 프린터가 없습니다" : "프린터가 HTTP \(code) 로 답했습니다")))
            }
            // 통한 주소를 다음부터 먼저 쓴다.
            if h != self.printer.host, h == self.printer.ip { self.printer.host = h }
            done(Result { try IppMessage(d) })
        }
        if let doc {
            // 메시지 머리와 문서를 한 파일로 이어 올린다(길이를 알려야 받는 프린터가 많다).
            let joined = doc.deletingLastPathComponent().appendingPathComponent("send.ipp")
            do {
                try head.write(to: joined)
                let o = try FileHandle(forWritingTo: joined), i = try FileHandle(forReadingFrom: doc)
                try o.seekToEnd()
                while let part = try i.read(upToCount: 1 << 20), !part.isEmpty { try o.write(contentsOf: part) }
                try o.close(); try i.close()
            } catch { return done(.failure(error)) }
            task = session.uploadTask(with: r, fromFile: joined, completionHandler: got)
        } else { task = session.uploadTask(with: r, from: head, completionHandler: got) }
        task?.resume()
    }
    func cancel() { task?.cancel() }

    func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData n: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if totalBytesExpectedToSend > 0 { progress?(Double(totalBytesSent) / Double(totalBytesExpectedToSend)) }
    }
    func urlSession(_ s: URLSession, didReceive c: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let t = c.protectionSpace.serverTrust { completionHandler(.useCredential, URLCredential(trust: t)) }
        else { completionHandler(.performDefaultHandling, nil) }
    }

    /// 사람이 적은 주소에서 프린터를 찾는다. 흔한 길을 차례로 두드린다.
    static func probe(_ raw: String, _ done: @escaping (Result<(Printer, PrinterAbility), Error>) -> Void) {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let secure = t.hasPrefix("ipps://") || t.hasPrefix("https://")
        if !t.contains("://") { t = "ipp://" + t }
        guard let c = URLComponents(string: t), let h = c.host, !h.isEmpty else { return done(.failure(ZipError("주소를 확인해 주십시오. 예: 192.168.0.20"))) }
        let given = c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let paths = given.isEmpty ? ["ipp/print", "ipp/printer", "ipp", ""] : [given]
        func next(_ i: Int, _ last: Error?) {
            guard i < paths.count else { return done(.failure(last ?? ZipError("프린터를 찾지 못했습니다"))) }
            let client = PrinterClient(Printer(name: h, host: h, ip: nil, port: c.port ?? 631, path: paths[i], secure: secure, manual: true))
            client.ability { r in
                client.finish()
                switch r {
                case .success(let a): var p = client.printer; if !a.model.isEmpty { p.name = a.model }; done(.success((p, a)))
                case .failure(let e):
                    // 아예 닿지 않으면 다른 길도 소용없다.
                    if e.localizedDescription.contains("연결하지 못했습니다") { done(.failure(e)) } else { next(i + 1, e) }
                }
            }
        }
        next(0, nil)
    }
}

/// 인쇄 한 건: 문서 만들기 → 보내기 → 다 나올 때까지 지켜보기. 화면을 닫아도 끝까지 간다.
final class PrintJob {
    enum Phase: Equatable {
        case making(Int, Int), sending(Double), waiting, printing(String), done(String), failed(String), cancelled
        var over: Bool { switch self { case .done, .failed, .cancelled: return true; default: return false } }
        /// 프린터가 일을 받았는가(화면을 닫아도 되는가).
        var handed: Bool { if case .printing = self { return true }; return over }
    }
    private static var alive: [ObjectIdentifier: PrintJob] = [:]
    private let client: PrinterClient, ability: PrinterAbility, pages: [PrintPage], name: String
    private var ticket: PrintTicket, format: PrintFormat
    private(set) var phase = Phase.making(0, 1) { didSet { onChange?(phase) } }
    var onChange: ((Phase) -> Void)?
    private var file: URL?, jobID: Int32?, stopped = false, bare = false, tries = 0, silent = 0
    private let trace = DiagLog.newTrace(), started = CACurrentMediaTime()

    init(client: PrinterClient, ability: PrinterAbility, pages: [PrintPage], name: String, ticket: PrintTicket, format: PrintFormat) {
        self.client = client; self.ability = ability; self.pages = pages; self.name = name; self.ticket = ticket; self.format = format
    }

    func start() {
        Self.alive[ObjectIdentifier(self)] = self
        UIApplication.shared.isIdleTimerDisabled = true
        make()
    }
    func cancel() {
        guard !phase.over, !stopped else { return }
        stopped = true
        if let id = jobID {
            client.send({ c in var m = c.message(.cancelJob); m.add(.operation, "job-id", .int(id)); return m }, timeout: 15) { _ in self.end(.cancelled) }
        } else { client.cancel(); end(.cancelled) }
    }
    private func end(_ p: Phase) {
        guard !phase.over else { return }
        phase = p
        if let file { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        client.finish()
        UIApplication.shared.isIdleTimerDisabled = false
        Self.alive[ObjectIdentifier(self)] = nil
        let d = "phase=\(p) pages=\(pages.count) format=\(format) ms=\(Int((CACurrentMediaTime() - started) * 1000)) job=\(jobID ?? -1)"
        if case .failed = p { DiagLog.error(.print, "job end", traceId: trace, detail: d) } else { DiagLog.info(.print, "job end", traceId: trace, detail: d) }
    }

    private func make() {
        let u = URL(fileURLWithPath: FileStore.temp(format == .pdf ? "print.pdf" : "print.urf"))
        file = u
        let (pages, ticket, format, ability) = (self.pages, self.ticket, self.format, self.ability)
        phase = .making(0, pages.count)
        PrintRenderer.queue.async {
            let t = CACurrentMediaTime()
            let r = Result {
                try PrintRenderer.write(pages, ticket: ticket, ability: ability, format: format, name: self.name, to: u, stop: { self.stopped }) { n in
                    DispatchQueue.main.async { if !self.stopped, !self.phase.over { self.phase = .making(n, pages.count) } }
                }
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
            DispatchQueue.main.async {
                if self.stopped { return }
                DiagLog.info(.print, "document", traceId: self.trace, detail: "format=\(format) pages=\(pages.count) bytes=\(size) ms=\(Int((CACurrentMediaTime() - t) * 1000)) dpi=\(format == .urf ? ability.urfDPI : 0)")
                switch r {
                case .success: self.hand()
                case .failure(let e): self.end(.failed("인쇄할 문서를 만들지 못했습니다 — \(e.localizedDescription)"))
                }
            }
        }
    }
    private func hand() {
        guard !stopped, let file else { return }
        phase = .sending(0)
        client.send({ c in
            var m = c.message(.printJob)
            m.add(.operation, "job-name", .name(self.name)); m.add(.operation, "document-format", .mime(self.format.rawValue))
            if !self.bare { self.ability.apply(self.ticket, to: &m, format: self.format) }
            return m
        }, document: file, timeout: 300, progress: { p in if !self.stopped, case .sending = self.phase { self.phase = .sending(p) } }) { r in
            guard !self.stopped else { return }
            switch r {
            case .failure(let e): self.end(.failed(e.localizedDescription))
            case .success(let m) where m.ok:
                DiagLog.info(.print, "accepted", traceId: self.trace, detail: "status=\(m.code) job=\(m.number("job-id") ?? -1) state=\(m.number("job-state") ?? -1)")
                guard let id = m.number("job-id") else { return self.end(.done("프린터로 보냈습니다")) }
                self.jobID = Int32(id); self.phase = .printing("프린터가 문서를 받았습니다"); self.watch()
            case .success(let m):
                DiagLog.warn(.print, "refused", traceId: self.trace, detail: "status=0x\(String(m.code, radix: 16)) try=\(self.tries) bare=\(self.bare ? 1 : 0) why=\(m.string("status-message")?.prefix(80) ?? "-")")
                self.refused(m)
            }
        }
    }
    private func refused(_ m: IppMessage) {
        tries += 1
        let other: PrintFormat = format == .pdf ? .urf : .pdf
        if m.code == 0x0507 || m.code == 0x0506, tries < 60 {
            // 다른 문서를 찍는 중: 5초마다 다시 청한다(5분까지).
            phase = .waiting
            return DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if !self.stopped { self.hand() } }
        }
        if m.code == 0x040A, tries < 60, ability.supported.contains(other) { tries = 60; format = other; return make() }
        if m.code == 0x040B || m.code == 0x0400, !bare { bare = true; return hand() }
        end(.failed(m.trouble))
    }
    private func watch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard !self.stopped, let id = self.jobID else { return }
            self.client.send({ c in
                var m = c.message(.getJob); m.add(.operation, "job-id", .int(id))
                m.add(.operation, "requested-attributes", ["job-state", "job-state-reasons", "job-impressions-completed", "job-media-sheets-completed"].map { .keyword($0) }); return m
            }, timeout: 15) { r in
                guard !self.stopped else { return }
                guard case .success(let m) = r, m.ok else {
                    // 끝난 일을 바로 잊는 프린터가 있다. 몇 번 묻고도 답이 없으면 보낸 것으로 끝낸다.
                    self.silent += 1
                    if self.silent >= 4 { return self.end(.done("프린터로 보냈습니다")) }
                    return self.watch()
                }
                self.silent = 0
                let n = m.number("job-impressions-completed") ?? m.number("job-media-sheets-completed") ?? 0
                switch m.number("job-state") ?? 0 {
                case 9: self.end(.done("인쇄를 마쳤습니다"))
                case 7: self.end(.failed("프린터에서 취소했습니다"))
                case 8: self.end(.failed("프린터가 인쇄를 그만두었습니다" + (self.ability.supported.count > 1 ? ". ‘보내는 형식’을 \(self.format == .pdf ? "그림" : "PDF")(으)로 바꿔 다시 해 보십시오" : "") + self.why(m)))
                default: self.look(n > 0 ? "인쇄 중 · \(n)장째" : "인쇄 중")
                }
            }
        }
    }
    private func why(_ m: IppMessage) -> String {
        let l = m.strings("job-state-reasons").filter { $0 != "none" && !$0.hasPrefix("aborted-by") }
        return l.isEmpty ? "" : " (\(l.joined(separator: ", ")))"
    }
    /// 용지 없음·걸림 같은 까닭은 프린터에게 묻는다.
    private func look(_ base: String) {
        client.send({ c in var m = c.message(.getPrinter); m.add(.operation, "requested-attributes", [.keyword("printer-state"), .keyword("printer-state-reasons")]); return m }, timeout: 15) { r in
            guard !self.stopped, !self.phase.over else { return }
            let bad = (try? r.get()).map { $0.strings("printer-state-reasons").compactMap(PrinterAbility.reason) } ?? []
            let p = Phase.printing(bad.isEmpty ? base : "프린터를 봐 주십시오 — " + bad.joined(separator: ", "))
            if p != self.phase { self.phase = p }
            self.watch()
        }
    }
}

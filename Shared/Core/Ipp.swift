import Foundation

/// 인터넷 인쇄 규약(IPP, RFC 8010·8011) 메시지. AirPrint 프린터는 모두 이 말을 알아듣는다.
/// tvOS 에는 애플의 인쇄 화면(UIPrint*)이 없어 앱이 직접 만든다.
struct IppMessage {
    enum Op: UInt16 { case printJob = 0x0002, validateJob = 0x0004, cancelJob = 0x0008, getJob = 0x0009, getPrinter = 0x000B }
    enum Group: UInt8 { case operation = 1, job = 2, end = 3, printer = 4, unsupported = 5 }
    enum Value: Equatable {
        case int(Int32), bool(Bool), enumeration(Int32), range(Int32, Int32), resolution(Int32, Int32, Bool)      // true = dpi
        case text(UInt8, String)            // 태그(글·이름·낱말·주소…)와 글
        case none(UInt8)
        case raw(UInt8, [UInt8])

        static func keyword(_ s: String) -> Value { .text(0x44, s) }
        static func name(_ s: String) -> Value { .text(0x42, s) }
        static func uri(_ s: String) -> Value { .text(0x45, s) }
        static func mime(_ s: String) -> Value { .text(0x49, s) }
        var string: String? { if case .text(_, let s) = self { return s }; return nil }
        var number: Int? {
            switch self { case .int(let v), .enumeration(let v): return Int(v); case .range(_, let b): return Int(b); default: return nil }
        }
    }
    struct Attribute { let name: String; var values: [Value] }

    /// 요청이면 하는 일, 답이면 상태 번호.
    var code: UInt16
    var id: UInt32
    var groups: [(tag: UInt8, attributes: [Attribute])] = []

    init(_ op: Op, id: UInt32, printer: String, user: String) {
        code = op.rawValue; self.id = id
        groups = [(Group.operation.rawValue, [Attribute(name: "attributes-charset", values: [.text(0x47, "utf-8")]), Attribute(name: "attributes-natural-language", values: [.text(0x48, "ko")]),
                                              Attribute(name: "printer-uri", values: [.uri(printer)]), Attribute(name: "requesting-user-name", values: [.name(user)])])]
    }
    mutating func add(_ g: Group = .operation, _ name: String, _ v: Value...) { add(g, name, v) }
    mutating func add(_ g: Group = .operation, _ name: String, _ v: [Value]) {
        guard !v.isEmpty else { return }
        let a = Attribute(name: name, values: v)
        if let i = groups.firstIndex(where: { $0.tag == g.rawValue }) { groups[i].attributes.append(a) } else { groups.append((g.rawValue, [a])) }
    }

    // MARK: 바이트로

    func encoded() -> Data {
        var d = Data([2, 0])
        func u16(_ v: Int) { d.append(UInt8(truncatingIfNeeded: v >> 8)); d.append(UInt8(truncatingIfNeeded: v)) }
        func u32(_ v: Int32, _ o: inout [UInt8]) { let u = UInt32(bitPattern: v); o += [UInt8(u >> 24), UInt8(u >> 16 & 255), UInt8(u >> 8 & 255), UInt8(u & 255)] }
        u16(Int(code)); u16(Int(id >> 16)); u16(Int(id & 0xFFFF))
        for g in groups {
            d.append(g.tag)
            for a in g.attributes { for (i, v) in a.values.enumerated() {
                var tag: UInt8, b: [UInt8] = []
                switch v {
                case .int(let n): tag = 0x21; u32(n, &b)
                case .enumeration(let n): tag = 0x23; u32(n, &b)
                case .bool(let t): tag = 0x22; b = [t ? 1 : 0]
                case .range(let x, let y): tag = 0x33; u32(x, &b); u32(y, &b)
                case .resolution(let x, let y, let dpi): tag = 0x32; u32(x, &b); u32(y, &b); b.append(dpi ? 3 : 4)
                case .text(let t, let s): tag = t; b = Self.clip(s, t == 0x42 || t == 0x44 || t == 0x49 ? 255 : 1023)
                case .none(let t): tag = t
                case .raw(let t, let r): tag = t; b = r
                }
                d.append(tag)
                let n = i == 0 ? Array(a.name.utf8) : []
                u16(n.count); d.append(contentsOf: n); u16(b.count); d.append(contentsOf: b)
            } }
        }
        d.append(Group.end.rawValue)
        return d
    }
    /// 글자 가운데를 자르지 않고 바이트 수를 맞춘다.
    private static func clip(_ s: String, _ n: Int) -> [UInt8] {
        var t = Substring(s)
        while t.utf8.count > n { t = t.dropLast() }
        return Array(t.utf8)
    }

    // MARK: 바이트에서

    /// 남이 보낸 바이트이므로 길이를 믿지 않는다.
    init(_ data: Data) throws {
        let b = [UInt8](data)
        guard b.count >= 9, b[0] == 1 || b[0] == 2 else { throw ZipError("프린터의 답을 읽지 못했습니다") }
        var p = 8
        func u16() throws -> Int { guard p + 2 <= b.count else { throw ZipError("프린터의 답이 중간에 끊겼습니다") }; defer { p += 2 }; return Int(b[p]) << 8 | Int(b[p + 1]) }
        func take(_ n: Int) throws -> [UInt8] { guard p + n <= b.count else { throw ZipError("프린터의 답이 중간에 끊겼습니다") }; defer { p += n }; return Array(b[p..<p + n]) }
        func i32(_ r: [UInt8], _ o: Int) -> Int32 { Int32(bitPattern: UInt32(r[o]) << 24 | UInt32(r[o + 1]) << 16 | UInt32(r[o + 2]) << 8 | UInt32(r[o + 3])) }
        code = UInt16(b[2]) << 8 | UInt16(b[3])
        id = UInt32(b[4]) << 24 | UInt32(b[5]) << 16 | UInt32(b[6]) << 8 | UInt32(b[7])
        var depth = 0
        while p < b.count {
            let tag = b[p]; p += 1
            if tag == Group.end.rawValue { break }
            if tag < 0x10 { groups.append((tag, [])); depth = 0; continue }
            let name = String(decoding: try take(try u16()), as: UTF8.self), r = try take(try u16())
            // 묶음 값(collection)은 쓰지 않으므로 겉만 세고 넘어간다.
            if tag == 0x34 { if depth == 0, !name.isEmpty, !groups.isEmpty { groups[groups.count - 1].attributes.append(Attribute(name: name, values: [.none(0x34)])) }; depth += 1; continue }
            if tag == 0x37 { depth = max(0, depth - 1); continue }
            if depth > 0 { continue }
            let v: Value
            switch (tag, r.count) {
            case (0x21, 4): v = .int(i32(r, 0))
            case (0x23, 4): v = .enumeration(i32(r, 0))
            case (0x22, 1): v = .bool(r[0] != 0)
            case (0x33, 8): v = .range(i32(r, 0), i32(r, 4))
            case (0x32, 9): v = .resolution(i32(r, 0), i32(r, 4), r[8] == 3)
            case (0x35, 5...), (0x36, 5...):
                // 말이 붙은 글: 말 길이·말·글 길이·글
                let l = Int(r[0]) << 8 | Int(r[1])
                v = .text(tag, l + 4 <= r.count ? String(decoding: r[(l + 4)...], as: UTF8.self) : "")
            case (0x41...0x49, _): v = .text(tag, String(decoding: r, as: UTF8.self))
            case (0x10...0x1F, _): v = .none(tag)
            default: v = .raw(tag, r)
            }
            guard !groups.isEmpty else { throw ZipError("프린터의 답을 읽지 못했습니다") }
            let g = groups.count - 1
            if name.isEmpty { if !groups[g].attributes.isEmpty { groups[g].attributes[groups[g].attributes.count - 1].values.append(v) } }
            else { groups[g].attributes.append(Attribute(name: name, values: [v])) }
        }
    }

    // MARK: 찾기

    func values(_ name: String) -> [Value] {
        for g in groups where g.tag != Group.unsupported.rawValue { if let a = g.attributes.first(where: { $0.name == name }) { return a.values.filter { if case .none = $0 { return false }; return true } } }
        return []
    }
    func strings(_ name: String) -> [String] { values(name).compactMap(\.string) }
    func string(_ name: String) -> String? { strings(name).first }
    func number(_ name: String) -> Int? { values(name).first?.number }
    func flag(_ name: String) -> Bool? { if case .bool(let b)? = values(name).first { return b }; return nil }
    var ok: Bool { code < 0x0100 }

    /// 상태 번호를 사람 말로.
    var trouble: String {
        let s = string("status-message").map { $0.isEmpty ? "" : " (\($0))" } ?? ""
        switch code {
        case 0x0400, 0x0401, 0x0402, 0x0403: return (code == 0x0400 ? "프린터가 요청을 알아듣지 못했습니다" : "이 프린터를 쓸 권한이 없습니다. 프린터의 암호·접근 설정을 확인해 주십시오") + s
        case 0x0406: return "프린터 주소가 맞지 않습니다" + s
        case 0x0408: return "문서가 프린터가 받을 수 있는 크기를 넘었습니다" + s
        case 0x040A: return "프린터가 이 문서 형식을 받지 않습니다" + s
        case 0x040B: return "프린터가 고른 설정을 받지 않습니다" + s
        case 0x0502: return "프린터가 꺼지는 중이거나 서비스가 멈춰 있습니다" + s
        case 0x0504: return "프린터 장치에 문제가 있습니다" + s
        case 0x0506: return "프린터가 지금 일을 받지 않습니다" + s
        case 0x0507: return "프린터가 다른 문서를 인쇄하고 있습니다" + s
        default: return "프린터가 거절했습니다 — 0x" + String(code, radix: 16) + s
        }
    }
}

/// 용지. 이름(예: iso_a4_210x297mm)에 크기가 들어 있다.
struct PrintPaper: Equatable, Codable {
    let id: String
    let title: String
    let width: Double, height: Double           // pt, 늘 세로

    static let a4 = PrintPaper(id: "iso_a4_210x297mm")!
    private static let known: [(String, String)] = [("iso_a4_210x297mm", "A4"), ("iso_a3_297x420mm", "A3"), ("iso_a5_148x210mm", "A5"), ("jis_b4_257x364mm", "B4"), ("jis_b5_182x257mm", "B5"),
                                                    ("na_letter_8.5x11in", "레터"), ("na_legal_8.5x14in", "리걸"), ("na_ledger_11x17in", "11×17"), ("iso_a6_105x148mm", "A6"), ("iso_b5_176x250mm", "ISO B5")]
    static var common: [String] { known.map(\.0) }

    init?(id: String) {
        let base = id.hasSuffix("_borderless") ? String(id.dropLast(11)) : id
        guard let last = base.split(separator: "_").last else { return nil }
        let mm = last.hasSuffix("mm")
        guard mm || last.hasSuffix("in") else { return nil }
        let p = last.dropLast(2).split(separator: "x").compactMap { Double($0) }
        guard p.count == 2, p[0] > 0, p[1] > 0, p[0] < 5000, p[1] < 5000 else { return nil }
        let k = mm ? 72 / 25.4 : 72
        self.id = id
        title = Self.known.first { $0.0 == id }?.1 ?? "\(Self.short(p[0]))×\(Self.short(p[1]))\(mm ? "mm" : "인치")"
        width = min(p[0], p[1]) * k; height = max(p[0], p[1]) * k
    }
    private static func short(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }
    func matches(_ w: Double, _ h: Double) -> Bool { abs(min(w, h) - width) < 4 && abs(max(w, h) - height) < 4 }
}

enum PrintFormat: String, Codable { case pdf = "application/pdf", urf = "image/urf" }

/// 프린터가 알려 준 능력(Get-Printer-Attributes).
struct PrinterAbility {
    static let asked = ["printer-name", "printer-info", "printer-make-and-model", "printer-state", "printer-state-reasons", "printer-is-accepting-jobs", "document-format-supported", "urf-supported",
                        "media-supported", "media-ready", "media-default", "sides-supported", "print-color-mode-supported", "color-supported", "copies-supported", "job-creation-attributes-supported",
                        "multiple-document-handling-supported", "operations-supported", "ipp-versions-supported"]
    let model: String
    let formats: Set<String>
    let urf: [String]
    let papers: [PrintPaper], ready: Set<String>, defaultPaper: PrintPaper?
    let sides: Set<String>, color: Bool, colorModes: Set<String>
    let maxCopies: Int
    let accepts: Bool
    let state: Int, reasons: [String]
    private let creation: Set<String>, handling: Set<String>

    init(_ m: IppMessage) {
        model = m.string("printer-make-and-model") ?? m.string("printer-info") ?? m.string("printer-name") ?? ""
        formats = Set(m.strings("document-format-supported").map { $0.lowercased() })
        urf = m.strings("urf-supported").flatMap { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() } }
        let all = m.strings("media-supported"), r = m.strings("media-ready")
        ready = Set(r)
        var ids: [String] = []
        for i in r + PrintPaper.common.filter({ all.contains($0) }) where !ids.contains(i) { ids.append(i) }
        let l = ids.compactMap { PrintPaper(id: $0) }
        papers = l.isEmpty ? [.a4] : l
        defaultPaper = m.string("media-default").flatMap { PrintPaper(id: $0) }
        sides = Set(m.strings("sides-supported"))
        colorModes = Set(m.strings("print-color-mode-supported"))
        color = m.flag("color-supported") ?? (colorModes.contains("color") || urf.contains { $0.hasPrefix("SRGB") })
        maxCopies = max(1, m.number("copies-supported") ?? 1)
        accepts = m.flag("printer-is-accepting-jobs") ?? true
        state = m.number("printer-state") ?? 3
        reasons = m.strings("printer-state-reasons")
        creation = Set(m.strings("job-creation-attributes-supported"))
        handling = Set(m.strings("multiple-document-handling-supported"))
    }

    var duplex: Bool { sides.contains("two-sided-long-edge") }
    /// 보낼 형식. PDF 를 받으면 PDF(글자가 또렷하고 작다), 아니면 AirPrint 그림(URF).
    var supported: [PrintFormat] { [.pdf, .urf].filter { $0 == .pdf ? formats.contains("application/pdf") : formats.contains("image/urf") || !urf.isEmpty } }

    /// URF 해상도: 300dpi 가 있으면 300, 없으면 그보다 높은 것 중 가장 낮은 것.
    var urfDPI: Int {
        let l = urf.first { $0.hasPrefix("RS") }?.dropFirst(2).split(separator: "-").compactMap { Int($0) }.sorted() ?? []
        return l.first { $0 >= 300 } ?? l.last ?? 300
    }
    var urfGray: Bool { urf.isEmpty || urf.contains { $0.hasPrefix("W8") } }
    var urfColor: Bool { urf.isEmpty || urf.contains { $0.hasPrefix("SRGB24") } }
    /// 뒷면을 어떻게 돌려 보내야 하나(DM1 그대로 · DM2 뒤집기 · DM3 돌리기 · DM4 짧은 쪽만 돌리기).
    var urfBack: Int { for k in 1...4 where urf.contains("DM\(k)") { return k }; return 1 }

    /// 고른 설정을 일의 속성으로. 프린터가 모르는 것은 보내지 않는다.
    func apply(_ t: PrintTicket, to m: inout IppMessage, format: PrintFormat) {
        func may(_ n: String) -> Bool { creation.isEmpty || creation.contains(n) }
        if may("media") { m.add(.job, "media", .keyword(t.paper.id)) }
        if t.copies > 1, maxCopies >= t.copies, may("copies") {
            m.add(.job, "copies", .int(Int32(t.copies)))
            if may("multiple-document-handling"), handling.contains("separate-documents-collated-copies") { m.add(.job, "multiple-document-handling", .keyword("separate-documents-collated-copies")) }
        }
        if !sides.isEmpty, may("sides") { m.add(.job, "sides", .keyword(sides.contains(t.sides) ? t.sides : "one-sided")) }
        let mode = t.color && color ? "color" : "monochrome"
        if colorModes.contains(mode), may("print-color-mode") { m.add(.job, "print-color-mode", .keyword(mode)) }
    }
    /// 매수를 프린터가 못 세면 쪽을 되풀이해 보낸다.
    func repeats(_ copies: Int) -> Int { maxCopies >= copies && (creation.isEmpty || creation.contains("copies")) ? 1 : copies }

    var stateText: String { Self.stateText(state: state, reasons: reasons, accepts: accepts) }
    static func stateText(state: Int, reasons: [String], accepts: Bool = true) -> String {
        let t = reasons.compactMap(reason)
        let base = !accepts ? "일을 받지 않음" : state == 5 ? "멈춤" : state == 4 ? "인쇄 중" : "준비됨"
        return t.isEmpty ? base : base + " · " + t.joined(separator: ", ")
    }
    static func reason(_ r: String) -> String? {
        let k = r.replacingOccurrences(of: "-report", with: "").replacingOccurrences(of: "-warning", with: "").replacingOccurrences(of: "-error", with: "")
        switch k {
        case "none", "": return nil
        case "media-empty", "media-needed": return "용지 없음"
        case "media-low": return "용지 부족"
        case "media-jam": return "용지 걸림"
        case "cover-open", "door-open", "interlock-open": return "덮개 열림"
        case "toner-empty", "marker-supply-empty", "marker-supply-missing": return "토너·잉크 없음"
        case "toner-low", "marker-supply-low": return "토너·잉크 부족"
        case "output-area-full", "output-tray-missing": return "나온 종이함 가득 참"
        case "input-tray-missing": return "용지함 빠짐"
        case "paused", "moving-to-paused": return "일시 멈춤"
        case "offline", "shutdown", "timed-out", "connecting-to-device": return "연결 끊김"
        default: return k
        }
    }
}

/// 한 번 인쇄할 때의 설정.
struct PrintTicket: Equatable {
    enum Flip: String { case none, side, top }          // 한 면 · 책처럼 옆으로 · 달력처럼 위로
    var paper = PrintPaper.a4
    var copies = 1
    var color = true
    var flip = Flip.none
    /// 첫 쪽이 가로인가. 종이는 늘 세로로 들어가므로 넘기는 방향이 바뀐다.
    var landscape = false
    var sides: String { flip == .none ? "one-sided" : (flip == .side) != landscape ? "two-sided-long-edge" : "two-sided-short-edge" }
}

enum PageRange {
    /// "1-3, 5, 8-" → 쪽 번호(0부터). 비면 모두. 잘못 적었으면 nil.
    static func parse(_ s: String, count: Int) -> [Int]? {
        let t = s.replacingOccurrences(of: "~", with: "-").replacingOccurrences(of: "쪽", with: "").replacingOccurrences(of: " ", with: "")
        guard count > 0 else { return nil }
        if t.isEmpty { return Array(0..<count) }
        var out: [Int] = []
        for part in t.split(separator: ",") {
            let e = part.split(separator: "-", omittingEmptySubsequences: false)
            guard e.count <= 2 else { return nil }
            guard let a = e[0].isEmpty && e.count == 2 ? 1 : Int(e[0]), let b = e.count == 1 ? a : e[1].isEmpty ? count : Int(e[1]), a >= 1, b >= a, a <= count else { return nil }
            for i in a...min(b, count) where !out.contains(i - 1) { out.append(i - 1) }
        }
        return out.isEmpty ? nil : out
    }
}

/// AirPrint 그림 형식(URF, "UNIRAST"). 쪽마다 32바이트 머리와, 줄 되풀이 + 묶음 압축.
/// 형식은 CUPS(raster-stream.c)에서 확인했다. 한 줄씩 받아 메모리를 적게 쓴다.
struct UrfWriter {
    let bpp: Int                      // 화소당 바이트: 1 = 회색, 3 = sRGB
    private(set) var out = Data()
    private var last: [UInt8] = [], count = 0
    private var width = 0, left = 0

    init(pages: Int, color: Bool) {
        bpp = color ? 3 : 1
        out.append(contentsOf: Array("UNIRAST".utf8) + [0])
        put(pages)
    }
    private mutating func put(_ v: Int) { let u = UInt32(truncatingIfNeeded: v); out.append(contentsOf: [UInt8(u >> 24), UInt8(u >> 16 & 255), UInt8(u >> 8 & 255), UInt8(u & 255)]) }

    mutating func begin(width w: Int, height h: Int, dpi: Int, sides: String) {
        width = w; left = h; last = []; count = 0
        out.append(contentsOf: [UInt8(bpp * 8), bpp == 3 ? 1 : 0, sides == "two-sided-long-edge" ? 3 : sides == "two-sided-short-edge" ? 2 : 1, 4, 0, 0, 0, 0, 0, 0, 0, 0])
        put(w); put(h); put(dpi)
        out.append(contentsOf: [UInt8](repeating: 0, count: 8))
    }
    /// 한 줄(width × bpp 바이트).
    mutating func row(_ r: UnsafeBufferPointer<UInt8>) {
        guard left > 0, r.count == width * bpp else { return }
        left -= 1
        if count > 0, count < 256, last.withUnsafeBufferPointer({ memcmp($0.baseAddress!, r.baseAddress!, r.count) == 0 }) { count += 1 }
        else { flush(); last = Array(r); count = 1 }
        if left == 0 { flush() }
    }
    private mutating func flush() {
        guard count > 0 else { return }
        out.append(UInt8(count - 1))
        count = 0
        let n = width, b = bpp
        var o: [UInt8] = []; o.reserveCapacity(1024)
        last.withUnsafeBufferPointer { p in
            func same(_ i: Int, _ j: Int) -> Bool { b == 1 ? p[i] == p[j] : p[i * 3] == p[j * 3] && p[i * 3 + 1] == p[j * 3 + 1] && p[i * 3 + 2] == p[j * 3 + 2] }
            var i = 0
            while i < n {
                var k = 1
                if i + 1 < n, same(i, i + 1) {
                    while k < 128, i + k < n, same(i, i + k) { k += 1 }
                    o.append(UInt8(k - 1)); for x in 0..<b { o.append(p[i * b + x]) }
                } else {
                    // 다음 화소와 다른 동안 그대로 싣는다.
                    while k < 128, i + k < n, !(i + k + 1 < n && same(i + k, i + k + 1)) { k += 1 }
                    if k == 1 { o.append(0) } else { o.append(UInt8(257 - k)) }
                    o.append(contentsOf: UnsafeBufferPointer(rebasing: p[(i * b)..<((i + k) * b)]))
                }
                i += k
            }
        }
        out.append(contentsOf: o)
    }
    /// 지금까지 만든 것을 꺼내고 비운다(파일에 이어 쓰기).
    mutating func take() -> Data { defer { out = Data() }; return out }
}

/// 봉주르(Bonjour) 알림에 붙은 설명 글(TXT). 길이 + "이름=값" 이 이어진다.
enum TxtRecord {
    static func parse(_ d: Data?) -> [String: String] {
        let b = [UInt8](d ?? Data())
        var out: [String: String] = [:], p = 0
        while p < b.count {
            let n = Int(b[p]); p += 1
            guard p + n <= b.count else { break }
            let s = String(decoding: b[p..<p + n], as: UTF8.self); p += n
            guard let e = s.firstIndex(of: "=") else { continue }
            out[s[..<e].lowercased()] = String(s[s.index(after: e)...])
        }
        return out
    }
}

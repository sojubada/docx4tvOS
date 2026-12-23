import Foundation

/// 작은 XML 나무.
///
/// 애플TV 에는 XMLDocument 가 없다. 이름표(접두어)·속성 순서·빈칸을 읽은 그대로 들고 있다가 그대로 쓴다.
/// **읽은 뒤에는 고치지 않는다**: 되돌리기 저장분이 같은 마디를 나눠 쓰므로, 바꿀 때는 `copy()` 해서 새로 만든다.
final class XNode {
    enum Kind { case element, text, raw }
    let kind: Kind
    var name: String
    var attrs: [(name: String, value: String)]
    var children: [XNode]
    /// text: 풀어낸 글, raw: 주석·처리 명령을 원문 그대로.
    var text: String

    init(_ name: String, _ attrs: [(String, String)] = [], _ children: [XNode] = []) {
        kind = .element; self.name = name; self.attrs = attrs.map { (name: $0.0, value: $0.1) }
        self.children = children; text = ""
        local = XNode.localName(name)
    }
    init(text: String) { kind = .text; name = ""; attrs = []; children = []; self.text = text; local = "" }
    init(raw: String) { kind = .raw; name = ""; attrs = []; children = []; text = raw; local = "" }

    /// 접두어를 뺀 이름.
    let local: String
    static func localName(_ n: String) -> String {
        guard let i = n.firstIndex(of: ":") else { return n }
        return String(n[n.index(after: i)...])
    }
    var prefix: String {
        guard let i = name.firstIndex(of: ":") else { return "" }
        return String(name[...i])
    }

    /// 겉만 베낀다(자식 목록은 새 배열, 자식 마디는 나눠 쓴다).
    func copy() -> XNode {
        switch kind {
        case .element: return XNode(name, attrs.map { ($0.name, $0.value) }, children)
        case .text: return XNode(text: text)
        case .raw: return XNode(raw: text)
        }
    }
    func with(children c: [XNode]) -> XNode { let n = copy(); n.children = c; return n }

    var elements: [XNode] { children.filter { $0.kind == .element } }
    func child(_ l: String) -> XNode? { children.first { $0.kind == .element && $0.local == l } }
    func all(_ l: String) -> [XNode] { children.filter { $0.kind == .element && $0.local == l } }
    func path(_ ls: String...) -> XNode? {
        var n: XNode? = self
        for l in ls { n = n?.child(l) }
        return n
    }
    /// 접두어를 뺀 이름으로 찾는 속성(`w:val` 을 "val" 로).
    func attr(_ l: String) -> String? {
        if let a = attrs.first(where: { $0.name == l }) { return a.value }
        return attrs.first { $0.name.hasSuffix(":" + l) }?.value
    }
    /// 접두어가 붙은 것만(`r:id` 와 `id` 를 가른다).
    func prefixedAttr(_ l: String) -> String? { attrs.first { $0.name.hasSuffix(":" + l) }?.value }
    func set(_ n: String, _ v: String?) {
        if let i = attrs.firstIndex(where: { $0.name == n }) {
            if let v { attrs[i].value = v } else { attrs.remove(at: i) }
        } else if let v { attrs.append((name: n, value: v)) }
    }
    var allText: String {
        switch kind {
        case .text: return text
        case .raw: return ""
        case .element: return children.map(\.allText).joined()
        }
    }
    func first(where f: (XNode) -> Bool) -> XNode? {
        for c in children where c.kind == .element {
            if f(c) { return c }
            if let r = c.first(where: f) { return r }
        }
        return nil
    }
    func walk(_ f: (XNode) -> Void) {
        for c in children where c.kind == .element { f(c); c.walk(f) }
    }

    // MARK: 쓰기

    func write(to s: inout String) {
        switch kind {
        case .raw: s += text
        case .text: XNode.escape(text, attr: false, to: &s)
        case .element:
            s += "<"; s += name
            for a in attrs { s += " "; s += a.name; s += "=\""; XNode.escape(a.value, attr: true, to: &s); s += "\"" }
            if children.isEmpty { s += "/>"; return }
            s += ">"
            for c in children { c.write(to: &s) }
            s += "</"; s += name; s += ">"
        }
    }

    static func escape(_ t: String, attr: Bool, to s: inout String) {
        var plain = true
        for b in t.utf8 where b == 38 || b == 60 || b == 62 || b == 34 || b < 32 { plain = false; break }
        if plain { s += t; return }
        for u in t.unicodeScalars {
            switch u {
            case "&": s += "&amp;"
            case "<": s += "&lt;"
            case ">": s += "&gt;"
            case "\"": s += attr ? "&quot;" : "\""
            case "\r": s += "&#13;"
            case "\n": s += attr ? "&#10;" : "\n"
            case "\t": s += attr ? "&#9;" : "\t"
            default:
                // XML 이 금지한 조정 문자는 버린다. 하나만 들어가도 문서 전체가 열리지 않는다.
                if u.value < 32 || u.value == 0xFFFE || u.value == 0xFFFF { continue }
                s.unicodeScalars.append(u)
            }
        }
    }
}

struct XDocument {
    /// 뿌리 앞의 것(선언·주석). 원문 그대로.
    var prolog: String
    var root: XNode

    init(root: XNode) {
        prolog = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        self.root = root
    }

    init(_ data: Data) throws {
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            guard let s = String(data: data, encoding: .utf16) else { throw ZipError("XML 글자 부호를 읽지 못했습니다") }
            bytes = Array(s.utf8)
        }
        var p = XParser(b: bytes)
        (prolog, root) = try p.document()
        // UTF-16 이던 것을 UTF-8 로 쓴다.
        prolog = prolog.replacingOccurrences(of: "encoding=\"UTF-16\"", with: "encoding=\"UTF-8\"", options: .caseInsensitive)
    }

    func data() -> Data {
        var s = prolog
        root.write(to: &s)
        return Data(s.utf8)
    }

    /// 뿌리에 적힌 이름 공간 접두어("w:" 처럼 콜론까지). 끝말로 찾는다.
    func prefix(forNamespaceSuffix suffix: String) -> String? {
        for a in root.attrs where a.value.hasSuffix(suffix) {
            if a.name == "xmlns" { return "" }
            if a.name.hasPrefix("xmlns:") { return String(a.name.dropFirst(6)) + ":" }
        }
        return nil
    }
}

private struct XParser {
    let b: [UInt8]
    var i = 0
    init(b: [UInt8]) { self.b = b }

    func fail(_ m: String) -> ZipError { ZipError("XML 오류(\(i)바이트째): \(m)") }
    func str(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }

    func find(_ pat: String, from: Int) -> Int? {
        let p = Array(pat.utf8)
        var k = from
        while k + p.count <= b.count {
            if b[k] == p[0] {
                var ok = true
                for j in 1..<max(1, p.count) where b[k + j] != p[j] { ok = false; break }
                if ok { return k }
            }
            k += 1
        }
        return nil
    }
    func has(_ pat: StaticString) -> Bool {
        let n = pat.utf8CodeUnitCount
        guard i + n <= b.count else { return false }
        return pat.withUTF8Buffer { u in
            for j in 0..<n where b[i + j] != u[j] { return false }
            return true
        }
    }

    mutating func document() throws -> (String, XNode) {
        while i < b.count {
            guard let lt = b[i...].firstIndex(of: 60) else { break }
            i = lt
            if has("<?") {
                guard let e = find("?>", from: i) else { throw fail("선언이 닫히지 않음") }
                i = e + 2
            } else if has("<!--") {
                guard let e = find("-->", from: i) else { throw fail("주석이 닫히지 않음") }
                i = e + 3
            } else if has("<!") {
                // DTD 는 문서 파일에 쓰이지 않는다. 있으면 거절한다(개체 폭탄 방지).
                throw fail("DTD 는 지원하지 않음")
            } else {
                let prolog = str(0..<i)
                return (prolog, try element())
            }
        }
        throw fail("뿌리가 없음")
    }

    func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 10 || c == 13 || c == 9 }

    /// 재귀를 쓰지 않는다 — 깊게 겹친 문서에서 스택이 넘친다.
    mutating func element() throws -> XNode {
        var stack: [XNode] = []
        while true {
            guard i < b.count else { throw fail("끝나지 않은 문서") }
            if b[i] != 60 {
                let s = i
                while i < b.count, b[i] != 60 { i += 1 }
                if let top = stack.last { top.children.append(XNode(text: try decode(s..<i))) }
                continue
            }
            if has("</") {
                guard let e = b[i...].firstIndex(of: 62) else { throw fail("닫는 이름표가 깨짐") }
                var n = i + 2
                while n < e, !isSpace(b[n]) { n += 1 }
                let name = str((i + 2)..<n)
                i = e + 1
                guard let top = stack.popLast(), top.name == name else { throw fail("짝이 맞지 않는 </\(name)>") }
                if stack.isEmpty { return top }
                continue
            }
            if has("<!--") {
                guard let e = find("-->", from: i) else { throw fail("주석이 닫히지 않음") }
                stack.last?.children.append(XNode(raw: str(i..<(e + 3)))); i = e + 3; continue
            }
            if has("<![CDATA[") {
                guard let e = find("]]>", from: i) else { throw fail("CDATA 가 닫히지 않음") }
                stack.last?.children.append(XNode(text: str((i + 9)..<e))); i = e + 3; continue
            }
            if has("<?") {
                guard let e = find("?>", from: i) else { throw fail("처리 명령이 닫히지 않음") }
                stack.last?.children.append(XNode(raw: str(i..<(e + 2)))); i = e + 2; continue
            }
            // 여는 이름표
            i += 1
            let ns = i
            while i < b.count, !isSpace(b[i]), b[i] != 62, b[i] != 47 { i += 1 }
            guard i > ns, i < b.count else { throw fail("이름표가 깨짐") }
            let name = str(ns..<i)
            var attrs: [(String, String)] = []
            var closed = false
            while true {
                while i < b.count, isSpace(b[i]) { i += 1 }
                guard i < b.count else { throw fail("이름표가 끝나지 않음") }
                if b[i] == 62 { i += 1; break }
                if b[i] == 47 {
                    guard i + 1 < b.count, b[i + 1] == 62 else { throw fail("이름표가 깨짐") }
                    i += 2; closed = true; break
                }
                let a = i
                while i < b.count, b[i] != 61, !isSpace(b[i]), b[i] != 62 { i += 1 }
                let an = str(a..<i)
                while i < b.count, isSpace(b[i]) { i += 1 }
                guard i < b.count, b[i] == 61 else { throw fail("속성 값이 없음: \(an)") }
                i += 1
                while i < b.count, isSpace(b[i]) { i += 1 }
                guard i < b.count, b[i] == 34 || b[i] == 39 else { throw fail("속성 따옴표가 없음: \(an)") }
                let q = b[i]; i += 1
                let v = i
                while i < b.count, b[i] != q { i += 1 }
                guard i < b.count else { throw fail("속성이 끝나지 않음: \(an)") }
                attrs.append((an, try decode(v..<i)))
                i += 1
            }
            let n = XNode(name, attrs)
            stack.last?.children.append(n)
            if closed {
                if stack.isEmpty { return n }
            } else {
                stack.append(n)
                if stack.count > 2000 { throw fail("너무 깊은 문서") }
            }
        }
    }

    func decode(_ r: Range<Int>) throws -> String {
        guard b[r].contains(38) else { return str(r) }
        var out: [UInt8] = []
        out.reserveCapacity(r.count)
        var k = r.lowerBound
        while k < r.upperBound {
            if b[k] != 38 { out.append(b[k]); k += 1; continue }
            guard let e = b[k..<min(r.upperBound, k + 14)].firstIndex(of: 59) else { throw fail("& 뒤가 깨짐") }
            let ent = str((k + 1)..<e)
            switch ent {
            case "amp": out.append(38)
            case "lt": out.append(60)
            case "gt": out.append(62)
            case "quot": out.append(34)
            case "apos": out.append(39)
            default:
                let v: UInt32?
                if ent.hasPrefix("#x") || ent.hasPrefix("#X") { v = UInt32(ent.dropFirst(2), radix: 16) }
                else if ent.hasPrefix("#") { v = UInt32(ent.dropFirst()) }
                else { v = nil }
                guard let v, let u = UnicodeScalar(v) else { throw fail("모르는 개체 &\(ent);") }
                out.append(contentsOf: Array(String(Character(u)).utf8))
            }
            k = e + 1
        }
        return String(decoding: out, as: UTF8.self)
    }
}

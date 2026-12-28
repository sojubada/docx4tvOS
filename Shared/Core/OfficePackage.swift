import Foundation

/// OOXML 꾸러미 공통: 관계(rels)·내용 종류·부분 읽고 쓰기.
struct OfficePackage {
    var zip: ZipArchive
    init(data: Data) throws {
        zip = try ZipArchive(data: data)
        guard zip.contains("[Content_Types].xml") else { throw ZipError("오피스 문서가 아닙니다([Content_Types].xml 없음)") }
    }

    struct Rel { let id: String; let type: String; let target: String; let external: Bool }

    static func relsPath(_ part: String) -> String {
        let ns = part as NSString
        let dir = ns.deletingLastPathComponent
        return (dir.isEmpty ? "" : dir + "/") + "_rels/" + ns.lastPathComponent + ".rels"
    }
    static func resolve(_ part: String, _ target: String) -> String {
        if target.hasPrefix("/") { return String(target.dropFirst()) }
        var comps = (part as NSString).deletingLastPathComponent.split(separator: "/").map(String.init)
        for c in target.split(separator: "/") {
            if c == ".." { _ = comps.popLast() } else if c != "." { comps.append(String(c)) }
        }
        return comps.joined(separator: "/")
    }
    /// part 에서 target 으로 가는 상대 경로.
    static func relative(from part: String, to target: String) -> String {
        let a = (part as NSString).deletingLastPathComponent.split(separator: "/"), b = target.split(separator: "/")
        var k = 0
        while k < a.count, k < b.count - 1, a[k] == b[k] { k += 1 }
        return String(repeating: "../", count: a.count - k) + b[k...].joined(separator: "/")
    }

    func xml(_ part: String) throws -> XDocument { try XDocument(zip.read(part)) }
    func xmlIfPresent(_ part: String) -> XDocument? { zip.contains(part) ? try? xml(part) : nil }

    func rels(_ part: String) -> [String: Rel] {
        guard let d = xmlIfPresent(Self.relsPath(part)) else { return [:] }
        var out: [String: Rel] = [:]
        for r in d.root.all("Relationship") {
            guard let id = r.attr("Id"), let t = r.attr("Target") else { continue }
            let ext = r.attr("TargetMode") == "External"
            out[id] = Rel(id: id, type: (r.attr("Type") ?? "").components(separatedBy: "/").last ?? "",
                          target: ext ? t : Self.resolve(part, t), external: ext)
        }
        return out
    }
    func related(_ part: String, _ type: String) -> String? {
        rels(part).values.filter { $0.type == type && !$0.external }.map(\.target).sorted().first
    }
    /// 시작 부분(word/document.xml 등).
    func mainPart() -> String? { related("", "officeDocument") }

    @discardableResult
    mutating func addRel(_ part: String, type: String, target: String) throws -> String {
        let path = Self.relsPath(part)
        var d = xmlIfPresent(path) ?? XDocument(root: XNode("Relationships", [("xmlns", "http://schemas.openxmlformats.org/package/2006/relationships")]))
        let used = Set(d.root.all("Relationship").compactMap { $0.attr("Id") })
        var n = used.count + 1
        while used.contains("rId\(n)") { n += 1 }
        let node = XNode("Relationship", [("Id", "rId\(n)"),
            ("Type", type.contains("://") ? type : "http://schemas.openxmlformats.org/officeDocument/2006/relationships/" + type),
            ("Target", Self.relative(from: part, to: target))])
        d.root = d.root.with(children: d.root.children + [node])
        try zip.write(path, d.data())
        return "rId\(n)"
    }
    /// 번호를 정해서 잇는다(부분을 통째로 베낄 때).
    mutating func putRel(_ part: String, id: String, type: String, target: String, external: Bool = false) throws {
        let path = Self.relsPath(part)
        var d = xmlIfPresent(path) ?? XDocument(root: XNode("Relationships", [("xmlns", "http://schemas.openxmlformats.org/package/2006/relationships")]))
        let n = XNode("Relationship", [("Id", id), ("Type", type.contains("://") ? type : "http://schemas.openxmlformats.org/officeDocument/2006/relationships/" + type), ("Target", external ? target : Self.relative(from: part, to: target))])
        if external { n.set("TargetMode", "External") }
        d.root = d.root.with(children: d.root.children.filter { $0.attr("Id") != id } + [n])
        try zip.write(path, d.data())
    }
    /// 바깥 주소(링크).
    mutating func addExternalRel(_ part: String, type: String, target: String) throws -> String {
        var n = 1; let used = Set(rels(part).keys)
        while used.contains("rId\(n)") { n += 1 }
        try putRel(part, id: "rId\(n)", type: type, target: target, external: true)
        return "rId\(n)"
    }
    mutating func removeRel(_ part: String, id: String) throws {
        let path = Self.relsPath(part)
        guard var d = xmlIfPresent(path) else { return }
        d.root = d.root.with(children: d.root.children.filter { $0.attr("Id") != id })
        try zip.write(path, d.data())
    }
    mutating func setContentType(_ part: String, _ type: String?) throws {
        var d = try xml("[Content_Types].xml")
        var kids = d.root.children.filter { !($0.local == "Override" && $0.attr("PartName") == "/" + part) }
        if let type { kids.append(XNode(d.root.prefix + "Override", [("PartName", "/" + part), ("ContentType", type)])) }
        d.root = d.root.with(children: kids)
        try zip.write("[Content_Types].xml", d.data())
    }
    /// 확장자 기본 종류(vml 등).
    mutating func setDefaultType(_ ext: String, _ type: String) throws {
        var d = try xml("[Content_Types].xml")
        guard !d.root.all("Default").contains(where: { ($0.attr("Extension") ?? "").lowercased() == ext }) else { return }
        d.root = d.root.with(children: [XNode(d.root.prefix + "Default", [("Extension", ext), ("ContentType", type)])] + d.root.children)
        try zip.write("[Content_Types].xml", d.data())
    }
    func contentType(_ part: String) -> String? {
        xmlIfPresent("[Content_Types].xml")?.root.all("Override").first { $0.attr("PartName") == "/" + part }?.attr("ContentType")
    }
}

enum Num {
    static func hex(_ s: String?) -> UInt32? {
        guard let s, s.count == 6 || s.count == 8, let v = UInt32(s.suffix(6), radix: 16) else { return nil }
        return v
    }
    static func hex(_ v: UInt32) -> String { String(format: "%06X", v & 0xFFFFFF) }
    /// 켜고 끄는 속성: 있으면 켬, val 이 0·false·off·none 이면 끔.
    static func on(_ n: XNode?) -> Bool? {
        guard let n else { return nil }
        guard let v = n.attr("val") else { return true }
        return !["0", "false", "off", "none"].contains(v)
    }
}

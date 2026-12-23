import Foundation

/// 문서(docx) 읽기·쓰기. 본문만 고치고, 손대지 않은 문단은 원문을 그대로 다시 쓴다.
final class WordDocument {
    private(set) var package: OfficePackage
    let part: String
    private let xml: XDocument
    private let body: XNode
    let dialect: WordDialect
    let blocks: [Block]
    let memos: WordMemos

    struct Page { var w = 595.3, h = 841.9, top = 72.0, bottom = 72.0, left = 72.0, right = 72.0 }
    let page: Page

    init(data: Data) throws {
        package = try OfficePackage(data: data)
        guard let main = package.mainPart() else { throw ZipError("본문 부분을 찾지 못했습니다") }
        part = main
        xml = try package.xml(main)
        guard let b = xml.root.child("body") else { throw ZipError("워드 문서(docx)가 아닙니다") }
        body = b
        dialect = WordDialect(package: package, part: main, prefix: b.prefix)
        blocks = dialect.blocks(b.children)
        memos = WordMemos(package: package, part: main, body: b)
        var pg = Page()
        if let s = b.children.last(where: { $0.local == "sectPr" }) {
            func tw(_ n: XNode?, _ a: String) -> Double? { n?.attr(a).flatMap(Double.init).map { $0 / 20 } }
            let sz = s.child("pgSz"), m = s.child("pgMar")
            pg.w = tw(sz, "w") ?? pg.w; pg.h = tw(sz, "h") ?? pg.h
            pg.top = abs(tw(m, "top") ?? pg.top); pg.bottom = abs(tw(m, "bottom") ?? pg.bottom)
            pg.left = tw(m, "left") ?? pg.left; pg.right = tw(m, "right") ?? pg.right
        }
        if pg.w - pg.left - pg.right < 60 { pg.left = 36; pg.right = 36 }
        if pg.h - pg.top - pg.bottom < 60 { pg.top = 36; pg.bottom = 36 }
        page = pg
    }

    func image(_ part: String) -> Data? { try? package.zip.read(part) }

    func save(_ blocks: [Block], _ memos: WordMemos? = nil) throws -> Data { try saver(blocks, memos)() }

    /// 저장할 재료를 지금(메인에서) 떠 두고, 무거운 일은 돌려준 함수가 뒤에서 한다.
    func saver(_ source: [Block], _ m: WordMemos? = nil) throws -> () throws -> Data {
        var out = package
        try dialect.flush(into: &out)
        let memos = m ?? self.memos
        let blocks = dialect.tidy(source, known: Set(memos.list.keys))
        let (xml, body, part, dialect) = (self.xml, self.body, self.part, self.dialect)
        return {
            var out = out, doc = xml
            try memos.write(into: &out, part: part, w: dialect.w, alive: Set(WordDialect.spans(blocks).map(\.id)))
            let newBody = body.with(children: dialect.build(blocks))
            doc.root = xml.root.with(children: xml.root.children.map { $0 === body ? newBody : $0 })
            try out.zip.write(part, doc.data())
            return out.zip.serialized()
        }
    }

    /// 저장 검증에 쓰는 요약. 다시 연 문서와 이 값이 다르면 저장하지 않는다.
    static func digest(_ blocks: [Block]) -> String {
        var paras = 0, chars = 0, tables = 0, cells = 0, objects = 0, others = 0
        var h: UInt64 = 1469598103934665603
        func walk(_ l: [Block]) {
            for b in l {
                switch b {
                case .para(let p):
                    paras += 1; chars += p.length
                    for u in p.string.utf16 { h = (h ^ UInt64(u)) &* 1099511628211 }
                    for x in p.pieces {
                        if case .object = x.content { objects += 1; continue }
                        h = (h ^ UInt64((x.style.bold ? 1 : 0) + (x.style.italic ? 2 : 0) + Int(x.style.size * 8))) &* 1099511628211
                    }
                case .table(let t):
                    tables += 1
                    for r in t.rows { for c in r.cells { cells += 1; walk(c.blocks) } }
                case .other: others += 1
                }
            }
        }
        walk(blocks)
        return "문단 \(paras) 글자 \(chars) 표 \(tables) 칸 \(cells) 개체 \(objects) 기타 \(others) 지문 \(String(h, radix: 16))"
    }
}

final class WordDialect: TextDialect {
    let w: String                              // "w:" 같은 접두어
    private let package: OfficePackage
    private let rels: [String: OfficePackage.Rel]
    private var styles: [String: XNode] = [:]
    private var defaultPara: String?
    private var defaultTable: String?
    private var docRPr: XNode?, docPPr: XNode?
    private var headingIDs: [Int: String] = [:]
    private var fonts: [String: String] = [:]
    private(set) var numbering: XDocument?
    private var numberingPart: String?
    private var numberingChanged = false
    private var levels: [String: [Int: Level]] = [:]
    private let part: String

    struct Level { var format: String; var text: String; var start: Int; var left: Double?; var hanging: Double? }

    init(package: OfficePackage, part: String, prefix: String) {
        w = prefix; self.package = package; self.part = part
        rels = package.rels(part)
        if let p = package.related(part, "theme"), let t = package.xmlIfPresent(p) {
            for kind in ["major", "minor"] {
                guard let f = t.root.first(where: { $0.local == kind + "Font" }) else { continue }
                fonts[kind + "Ascii"] = f.child("latin")?.attr("typeface")
                let ea = f.child("ea")?.attr("typeface") ?? ""
                fonts[kind + "EastAsia"] = ea.isEmpty ? f.all("font").first { $0.attr("script") == "Hang" }?.attr("typeface") : ea
            }
        }
        if let p = package.related(part, "styles"), let s = package.xmlIfPresent(p) {
            docRPr = s.root.path("docDefaults", "rPrDefault", "rPr")
            docPPr = s.root.path("docDefaults", "pPrDefault", "pPr")
            for st in s.root.all("style") {
                guard let id = st.attr("styleId") else { continue }
                styles[id] = st
                let isDefault = st.attr("default") == "1" || st.attr("default") == "true"
                if isDefault, st.attr("type") == "paragraph" { defaultPara = id }
                if isDefault, st.attr("type") == "table" { defaultTable = id }
                if let n = st.child("name")?.attr("val")?.lowercased(), n.hasPrefix("heading "), let k = Int(n.dropFirst(8)) { headingIDs[k] = id }
            }
        }
        numberingPart = package.related(part, "numbering")
        numbering = numberingPart.flatMap { package.xmlIfPresent($0) }
        readNumbering()
    }

    // MARK: 문단 스타일 이름(도구 막대에 보인다)

    /// 이 문서에 있는 제목 1~3 과 본문.
    var paragraphStyles: [(name: String, id: String?)] {
        [("본문", nil)] + (1...3).compactMap { k in headingIDs[k].map { ("제목 \(k)", $0) } }
    }

    private func chain(_ id: String?) -> [XNode] {
        var out: [XNode] = [], cur = id, seen = Set<String>()
        while let c = cur, !seen.contains(c), let s = styles[c] {
            seen.insert(c); out.insert(s, at: 0); cur = s.child("basedOn")?.attr("val")
        }
        return out
    }

    // MARK: 글자 속성

    private func merge(_ s: inout CharStyle, _ r: XNode?) {
        guard let r else { return }
        for n in r.children where n.kind == .element {
            switch n.local {
            case "b": s.bold = Num.on(n) ?? s.bold
            case "i": s.italic = Num.on(n) ?? s.italic
            case "u": s.underline = (n.attr("val") ?? "single") != "none"
            case "strike", "dstrike": s.strike = Num.on(n) ?? s.strike
            case "sz": if let v = n.attr("val").flatMap(Double.init), v > 0 { s.size = v / 2 }
            case "color": s.color = n.attr("val") == "auto" ? nil : Num.hex(n.attr("val")) ?? s.color
            case "highlight": s.highlight = Self.highlights[n.attr("val") ?? ""]
            case "shd": if let f = Num.hex(n.attr("fill")) { s.highlight = f }
            case "vertAlign": s.vert = n.attr("val") == "superscript" ? 1 : n.attr("val") == "subscript" ? -1 : 0
            case "vanish": s.hidden = Num.on(n) ?? false
            case "rFonts":
                let ea = n.attr("eastAsia") ?? n.attr("eastAsiaTheme").flatMap { fonts[$0] }
                let la = n.attr("ascii") ?? n.attr("asciiTheme").flatMap { fonts[$0.replacingOccurrences(of: "HAnsi", with: "Ascii")] }
                if let f = ea ?? la { s.font = f }
            default: break
            }
        }
    }
    static let highlights: [String: UInt32] = [
        "yellow": 0xFFFF00, "green": 0x00FF00, "cyan": 0x00FFFF, "magenta": 0xFF00FF, "blue": 0x0000FF, "red": 0xFF0000,
        "darkBlue": 0x00008B, "darkCyan": 0x008B8B, "darkGreen": 0x006400, "darkMagenta": 0x8B008B, "darkRed": 0x8B0000,
        "darkYellow": 0x808000, "darkGray": 0xA9A9A9, "lightGray": 0xD3D3D3, "black": 0x000000, "white": 0xFFFFFF]

    /// 표 스타일이 주는 글자 기본값(머리줄 굵게·흰 글자 등). 표를 읽는 동안만 채워진다.
    private var tableRPr: [XNode] = []
    private var tablePPr: [XNode] = []

    func charStyle(rPr: XNode?, in para: ParaStyle) -> CharStyle {
        var s = para.base
        if let id = rPr?.child("rStyle")?.attr("val") { for st in chain(id) { merge(&s, st.child("rPr")) } }
        merge(&s, rPr)
        return s
    }

    private static let rOrder = ["rStyle", "rFonts", "b", "bCs", "i", "iCs", "caps", "smallCaps", "strike", "dstrike", "outline", "shadow",
        "emboss", "imprint", "noProof", "snapToGrid", "vanish", "webHidden", "color", "spacing", "w", "kern", "position", "sz", "szCs",
        "highlight", "u", "effect", "bdr", "shd", "fitText", "vertAlign", "rtl", "cs", "em", "lang", "eastAsianLayout", "specVanish", "oMath"]
    private static let pOrder = ["pStyle", "keepNext", "keepLines", "pageBreakBefore", "framePr", "widowControl", "numPr", "suppressLineNumbers",
        "pBdr", "shd", "tabs", "suppressAutoHyphens", "kinsoku", "wordWrap", "overflowPunct", "topLinePunct", "autoSpaceDE", "autoSpaceDN",
        "bidi", "adjustRightInd", "snapToGrid", "spacing", "ind", "contextualSpacing", "mirrorIndents", "suppressOverlap", "jc",
        "textDirection", "textAlignment", "textboxTightWrap", "outlineLvl", "divId", "cnfStyle", "rPr", "sectPr", "pPrChange"]

    func patched(rPr: XNode?, _ p: StylePatch) -> XNode? {
        var r = rPr ?? XNode(w + "rPr")
        func flag(_ name: String, _ v: Bool?) {
            guard let v else { return }
            for n in [name, name + "Cs"] where n != "strikeCs" {
                r = OOXMLText.put(r, n, XNode(w + n, v ? [] : [(w + "val", "0")]), order: Self.rOrder)
            }
        }
        flag("b", p.bold); flag("i", p.italic); flag("strike", p.strike)
        if let u = p.underline { r = OOXMLText.put(r, "u", XNode(w + "u", [(w + "val", u ? "single" : "none")]), order: Self.rOrder) }
        if let s = p.size {
            let v = String(Int((s * 2).rounded()))
            for n in ["sz", "szCs"] { r = OOXMLText.put(r, n, XNode(w + n, [(w + "val", v)]), order: Self.rOrder) }
        }
        if let c = p.color { r = OOXMLText.put(r, "color", XNode(w + "color", [(w + "val", c.map(Num.hex) ?? "auto")]), order: Self.rOrder) }
        if let h = p.highlight {
            r = OOXMLText.put(r, "shd", nil, order: Self.rOrder)
            let name = h.flatMap { v in Self.highlights.first { $0.value == v }?.key }
            r = OOXMLText.put(r, "highlight", XNode(w + "highlight", [(w + "val", name ?? (h == nil ? "none" : "yellow"))]), order: Self.rOrder)
        }
        return r.children.isEmpty ? nil : r
    }

    // MARK: 문단 속성

    private func merge(_ s: inout ParaStyle, _ p: XNode?) {
        guard let p else { return }
        func tw(_ n: XNode, _ a: String) -> Double? { n.attr(a).flatMap(Double.init).map { $0 / 20 } }
        for n in p.children where n.kind == .element {
            switch n.local {
            case "jc":
                switch n.attr("val") ?? "" {
                case "center": s.align = .center
                case "right", "end": s.align = .right
                case "both", "distribute": s.align = .justify
                default: s.align = .left
                }
            case "ind":
                if let v = tw(n, "left") ?? tw(n, "start") { s.left = v }
                if let v = tw(n, "right") ?? tw(n, "end") { s.right = v }
                if let v = tw(n, "firstLine") { s.first = v }
                if let v = tw(n, "hanging") { s.first = -v }
            case "spacing":
                if let v = tw(n, "before") { s.before = v }
                if let v = tw(n, "after") { s.after = v }
                if n.attr("beforeAutospacing") == "1" { s.before = 14 }
                if n.attr("afterAutospacing") == "1" { s.after = 14 }
                if let l = n.attr("line").flatMap(Double.init), l > 0 {
                    switch n.attr("lineRule") ?? "auto" {
                    case "exact": s.line = .exact(l / 20)
                    case "atLeast": s.line = .atLeast(l / 20)
                    default: s.line = .multiple(l / 240)
                    }
                }
            case "numPr":
                let id = n.child("numId")?.attr("val") ?? s.list?.num ?? "0"
                let lv = n.child("ilvl")?.attr("val").flatMap(Int.init) ?? s.list?.level ?? 0
                s.list = id == "0" ? nil : ListRef(num: id, level: lv)
            case "pageBreakBefore": s.pageBreakBefore = Num.on(n) ?? false
            case "shd": s.fill = Num.hex(n.attr("fill"))
            default: break
            }
        }
    }

    func paraStyle(pPr: XNode?) -> ParaStyle {
        var s = ParaStyle()
        s.base.size = 10
        merge(&s.base, docRPr); merge(&s, docPPr)
        for n in tablePPr { merge(&s, n) }
        for n in tableRPr { merge(&s.base, n) }
        let id = pPr?.child("pStyle")?.attr("val")
        s.styleID = id
        for st in chain(id ?? defaultPara) { merge(&s, st.child("pPr")); merge(&s.base, st.child("rPr")) }
        let own = pPr?.child("ind") != nil
        // 목록의 들여쓰기는 스타일보다 뒤, 문단 자신의 것보다 앞이다.
        var direct = s
        merge(&direct, pPr)
        if let l = direct.list, let lv = levels[l.num]?[l.level] {
            if let v = lv.left { s.left = v }
            if let v = lv.hanging { s.first = -v }
            if own { merge(&s, pPr) } else { let (a, b) = (s.left, s.first); merge(&s, pPr); s.left = a; s.first = b }
        } else { s = direct }
        return s
    }

    func patched(pPr: XNode?, _ p: ParaPatch, current: ParaStyle) -> XNode? {
        var r = pPr ?? XNode(w + "pPr")
        func put(_ n: String, _ x: XNode?) { r = OOXMLText.put(r, n, x, order: Self.pOrder) }
        if let a = p.align {
            let v = ["left": "left", "center": "center", "right": "right", "justify": "both"][a.rawValue] ?? "left"
            put("jc", XNode(w + "jc", [(w + "val", v)]))
        }
        if let s = p.styleID {
            put("pStyle", s.map { XNode(w + "pStyle", [(w + "val", $0)]) })
            put("outlineLvl", nil)
        }
        if let l = p.list {
            put("ind", nil)
            switch l {
            case .none: put("numPr", current.list == nil ? nil : numPr("0", 0))
            case .bullet: put("numPr", numPr(ensureList(bullet: true), current.list?.level ?? 0))
            case .number: put("numPr", numPr(ensureList(bullet: false), current.list?.level ?? 0))
            }
        }
        if let d = p.indentBy {
            if let l = current.list {
                put("ind", nil)
                put("numPr", numPr(l.num, min(8, max(0, l.level + d))))
            } else {
                let left = max(0, current.left + Double(d) * 20)
                var attrs = [(w + "left", String(Int(left * 20)))]
                if current.first != 0 { attrs.append((w + (current.first > 0 ? "firstLine" : "hanging"), String(Int(abs(current.first) * 20)))) }
                put("ind", XNode(w + "ind", attrs))
            }
        }
        return r.children.isEmpty ? nil : r
    }
    private func numPr(_ id: String, _ level: Int) -> XNode {
        XNode(w + "numPr", [], [XNode(w + "ilvl", [(w + "val", String(level))]), XNode(w + "numId", [(w + "val", id)])])
    }

    func propsAfterSplit(_ p: Para, atEnd: Bool) -> XNode? {
        guard let pr = p.pPr else { return nil }
        // 구역 끝 표시는 앞 문단에 남는다. 제목 끝에서 엔터를 치면 본문으로 이어진다.
        var kids = pr.children.filter { !["sectPr", "pageBreakBefore", "pPrChange"].contains($0.local) }
        if atEnd, let id = p.style.styleID, headingIDs.values.contains(id) {
            kids.removeAll { ["pStyle", "outlineLvl", "rPr"].contains($0.local) }
        }
        if kids.count == pr.children.count { return pr }
        return kids.isEmpty ? nil : pr.with(children: kids)
    }

    // MARK: 번호 매기기

    private func readNumbering() {
        levels = [:]
        guard let root = numbering?.root else { return }
        var abs: [String: XNode] = [:]
        for a in root.all("abstractNum") { if let id = a.attr("abstractNumId") { abs[id] = a } }
        func read(_ l: XNode) -> Level {
            let ind = l.path("pPr", "ind")
            func tw(_ a: String) -> Double? { ind?.attr(a).flatMap(Double.init).map { $0 / 20 } }
            return Level(format: l.child("numFmt")?.attr("val") ?? "decimal", text: l.child("lvlText")?.attr("val") ?? "",
                         start: l.child("start")?.attr("val").flatMap(Int.init) ?? 1, left: tw("left") ?? tw("start"), hanging: tw("hanging"))
        }
        for n in root.all("num") {
            guard let id = n.attr("numId"), let a = n.child("abstractNumId")?.attr("val").flatMap({ abs[$0] }) else { continue }
            var ls: [Int: Level] = [:]
            for l in a.all("lvl") { if let k = l.attr("ilvl").flatMap(Int.init) { ls[k] = read(l) } }
            for o in n.all("lvlOverride") {
                guard let k = o.attr("ilvl").flatMap(Int.init) else { continue }
                if let l = o.child("lvl") { ls[k] = read(l) }
                if let v = o.child("startOverride")?.attr("val").flatMap(Int.init) { ls[k]?.start = v }
            }
            levels[id] = ls
        }
    }

    func isBullet(_ l: ListRef) -> Bool { levels[l.num]?[l.level]?.format == "bullet" }

    private var madeLists: [Bool: String] = [:]
    private func ensureList(bullet: Bool) -> String {
        if let id = madeLists[bullet] { return id }
        let W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        var d = numbering ?? XDocument(root: XNode("w:numbering", [("xmlns:w", W)]))
        let q = d.root.prefix
        func next(_ el: String, _ a: String) -> Int { (d.root.all(el).compactMap { $0.attr(a).flatMap(Int.init) }.max() ?? 0) + 1 }
        let absID = next("abstractNum", "abstractNumId"), numID = next("num", "numId")
        let marks = ["•", "○", "■"], formats = ["decimal", "lowerLetter", "lowerRoman"]
        let lvls = (0..<9).map { k in
            XNode(q + "lvl", [(q + "ilvl", "\(k)")], [
                XNode(q + "start", [(q + "val", "1")]),
                XNode(q + "numFmt", [(q + "val", bullet ? "bullet" : formats[k % 3])]),
                XNode(q + "lvlText", [(q + "val", bullet ? marks[k % 3] : "%\(k + 1).")]),
                XNode(q + "lvlJc", [(q + "val", "left")]),
                XNode(q + "pPr", [], [XNode(q + "ind", [(q + "left", "\(400 * (k + 1))"), (q + "hanging", "400")])]),
            ])
        }
        let a = XNode(q + "abstractNum", [(q + "abstractNumId", "\(absID)")], [XNode(q + "multiLevelType", [(q + "val", "hybridMultilevel")])] + lvls)
        let n = XNode(q + "num", [(q + "numId", "\(numID)")], [XNode(q + "abstractNumId", [(q + "val", "\(absID)")])])
        var kids = d.root.children
        // abstractNum 은 모두 num 앞에 있어야 한다.
        kids.insert(a, at: kids.firstIndex { $0.local == "num" } ?? kids.firstIndex { $0.local == "numIdMacAtCleanup" } ?? kids.count)
        kids.insert(n, at: kids.firstIndex { $0.local == "numIdMacAtCleanup" } ?? kids.count)
        d.root = d.root.with(children: kids)
        numbering = d; numberingChanged = true
        readNumbering()
        madeLists[bullet] = "\(numID)"
        return "\(numID)"
    }
    func flush(into p: inout OfficePackage) throws {
        guard numberingChanged, let d = numbering else { return }
        let target = numberingPart ?? (part as NSString).deletingLastPathComponent + "/numbering.xml"
        try p.zip.write(target, d.data())
        if numberingPart == nil {
            try p.addRel(part, type: "numbering", target: target)
            try p.setContentType(target, "application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml")
        }
    }

    /// 목록 문단 앞에 보일 글(1. 가. • …). 문서 전체를 순서대로 훑어 번호를 센다.
    func labels(_ blocks: [Block]) -> [Path: String] {
        var out: [Path: String] = [:]
        var counters: [String: [Int]] = [:]
        for path in blocks.paragraphPaths() {
            guard let l = blocks.para(at: path)?.style.list, let ls = levels[l.num], let lv = ls[l.level] else { continue }
            var c = counters[l.num] ?? (0..<9).map { (ls[$0]?.start ?? 1) - 1 }
            guard l.level < c.count else { continue }
            c[l.level] += 1
            for k in (l.level + 1)..<max(l.level + 1, c.count) { c[k] = (ls[k]?.start ?? 1) - 1 }
            counters[l.num] = c
            if lv.format == "none" { continue }
            if lv.format == "bullet" { out[path] = OOXMLText.bullet(lv.text); continue }
            var t = lv.text
            for k in 0..<9 where t.contains("%\(k + 1)") {
                t = t.replacingOccurrences(of: "%\(k + 1)", with: OOXMLText.number(max(c[k], ls[k]?.start ?? 1), ls[k]?.format ?? "decimal"))
            }
            out[path] = t
        }
        return out
    }
    // MARK: 읽기

    func blocks(_ nodes: [XNode]) -> [Block] {
        nodes.compactMap { n in
            guard n.kind == .element else { return n.kind == .text && n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .other(n, "") }
            switch n.local {
            case "p": return .para(para(n))
            case "tbl": return .table(table(n))
            case "sdt":
                guard let c = n.child("sdtContent"), c.elements.contains(where: { ["p", "tbl", "sdt"].contains($0.local) }) else { return .other(n, "") }
                let cell = TableCell(shell: XNode(c.name, c.attrs.map { ($0.name, $0.value) }), tcPr: nil, blocks: blocks(c.children))
                let row = TableRow(shell: XNode(""), lead: [], cells: [cell])
                return .table(Table(shell: XNode(n.name, n.attrs.map { ($0.name, $0.value) }), lead: n.children.filter { $0.local != "sdtContent" },
                                    grid: [], rows: [row], source: n, padX: 0, isContainer: true))
            default: return .other(n, "")
            }
        }
    }

    func para(_ n: XNode) -> Para {
        let pPr = n.child("pPr")
        let st = paraStyle(pPr: pPr)
        var out: [Piece] = []
        // 필드 부호(fldChar)가 열려 있는 동안의 명령문은 보이지 않는다.
        func collect(_ kids: [XNode], _ wraps: [XNode]) {
            for c in kids where c.kind == .element && c !== pPr {
                switch c.local {
                case "r": run(c, wraps)
                case "hyperlink", "ins", "smartTag", "fldSimple", "moveTo":
                    collect(c.children, wraps + [XNode(c.name, c.attrs.map { ($0.name, $0.value) }, c.children.filter { $0.local.hasSuffix("Pr") })])
                case "proofErr": break
                case "sdt":
                    out.append(Piece(content: .object(Obj(.label(c.child("sdtContent")?.allText ?? "", w: 0, h: 0), c, inRun: false)), props: nil, wraps: wraps, style: st.base))
                case "oMath", "oMathPara":
                    out.append(Piece(content: .object(Obj(.label(c.allText.isEmpty ? "수식" : c.allText, w: 0, h: 0), c, inRun: false)), props: nil, wraps: wraps, style: st.base))
                default:
                    out.append(Piece(content: .object(Obj(.zero, c, inRun: false)), props: nil, wraps: wraps, style: st.base))
                }
            }
        }
        func run(_ r: XNode, _ wraps: [XNode]) {
            let rPr = r.child("rPr")
            let cs = charStyle(rPr: rPr, in: st)
            func add(_ c: Piece.Content) { out.append(Piece(content: c, props: rPr, wraps: wraps, style: cs)) }
            for c in r.children where c.kind == .element && c !== rPr {
                switch c.local {
                case "t":
                    let t = c.allText.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: "")
                    if !t.isEmpty { add(.text(t)) }
                case "tab", "ptab": add(.object(Obj(.tab, c, inRun: true)))
                case "br": add(.object(Obj(c.attr("type") == "page" ? .pageBreak : c.attr("type") == "column" ? .zero : .lineBreak, c, inRun: true)))
                case "cr": add(.object(Obj(.lineBreak, c, inRun: true)))
                case "noBreakHyphen": add(.text("\u{2011}"))
                case "drawing", "pict", "object", "AlternateContent": add(.object(Obj(drawing(c), c, inRun: true)))
                case "sym":
                    let v = c.attr("char").flatMap { UInt32($0, radix: 16) }.flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? "•"
                    add(.object(Obj(.label(OOXMLText.bullet(v), w: 0, h: 0), c, inRun: true)))
                case "footnoteReference", "endnoteReference":
                    add(.object(Obj(.label("[주]", w: 0, h: 0), c, inRun: true)))
                default: add(.object(Obj(.zero, c, inRun: true)))
                }
            }
        }
        collect(n.children, [])
        return Para(shell: XNode(n.name, n.attrs.map { ($0.name, $0.value) }), pPr: pPr, pieces: out, style: st, source: n)
    }

    private func drawing(_ n: XNode) -> Obj.Kind {
        // AlternateContent 는 새 형식(Choice)을 먼저 본다.
        let src = n.local == "AlternateContent" ? (n.child("Choice") ?? n) : n
        var w = 0.0, h = 0.0
        if let e = src.first(where: { $0.local == "extent" }) {
            w = (e.attr("cx").flatMap(Double.init) ?? 0) / 12700; h = (e.attr("cy").flatMap(Double.init) ?? 0) / 12700
        } else if let s = src.first(where: { $0.local == "shape" || $0.local == "rect" })?.attr("style") {
            for kv in s.split(separator: ";") {
                let p = kv.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
                guard p.count == 2 else { continue }
                let num = Double(p[1].trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.-").inverted)) ?? 0
                let v = p[1].hasSuffix("in") ? num * 72 : p[1].hasSuffix("mm") ? num * 72 / 25.4 : num
                if p[0] == "width" { w = v }
                if p[0] == "height" { h = v }
            }
        }
        let rid = src.first(where: { $0.local == "blip" })?.attr("embed") ?? src.first(where: { $0.local == "imagedata" })?.prefixedAttr("id")
        if let rid, let r = rels[rid], !r.external, ["png", "jpg", "jpeg", "gif", "bmp", "tif", "tiff", "heic"].contains((r.target as NSString).pathExtension.lowercased()) {
            return .image(part: r.target, w: w > 1 ? w : 120, h: h > 1 ? h : 90)
        }
        let text = src.first(where: { $0.local == "txbxContent" })?.all("p").map(\.allText).joined(separator: " ") ?? ""
        let what = src.first(where: { $0.local == "chart" }) != nil ? "차트" : !text.isEmpty ? text : rid != nil ? "그림(EMF·WMF)" : "도형"
        return .label(what, w: max(w, 60), h: max(h, 20))
    }

    private func table(_ n: XNode) -> Table {
        let pr = n.child("tblPr")
        let styleNodes = chain(pr?.child("tblStyle")?.attr("val") ?? defaultTable)
        var borders: [String: CellEdge] = [:]
        func readBorders(_ b: XNode?, _ into: inout [String: CellEdge]) {
            for e in b?.elements ?? [] {
                let v = e.attr("val") ?? "none"
                let key = e.local == "start" ? "left" : e.local == "end" ? "right" : e.local
                into[key] = ["none", "nil"].contains(v) ? CellEdge()
                    : CellEdge(width: max(0.5, (e.attr("sz").flatMap(Double.init) ?? 4) / 8), color: Num.hex(e.attr("color")) ?? 0)
            }
        }
        for s in styleNodes { readBorders(s.path("tblPr", "tblBorders"), &borders) }
        readBorders(pr?.child("tblBorders"), &borders)
        func tw(_ x: XNode?, _ a: String) -> Double? { x?.attr(a).flatMap(Double.init).map { $0 / 20 } }
        var pad = 5.4
        for s in styleNodes { pad = tw(s.path("tblPr", "tblCellMar", "left"), "w") ?? pad }
        pad = tw(pr?.path("tblCellMar", "left"), "w") ?? pad
        let grid = n.child("tblGrid")?.all("gridCol").map { tw($0, "w") ?? 60 } ?? []
        let rowNodes = n.all("tr")
        let look = pr?.child("tblLook")
        let lookBits = look?.attr("val").flatMap { Int($0, radix: 16) } ?? 0x04A0
        func lookOn(_ a: String, _ bit: Int) -> Bool { look?.attr(a).map { $0 == "1" } ?? (lookBits & bit != 0) }
        let firstRow = lookOn("firstRow", 0x20), firstCol = lookOn("firstColumn", 0x80), bands = !lookOn("noHBand", 0x200)
        func cond(_ t: String) -> [XNode] { styleNodes.flatMap { $0.all("tblStylePr").filter { $0.attr("type") == t } } }
        let c1 = cond("firstRow"), cc = cond("firstCol"), b1 = cond("band1Horz"), b2 = cond("band2Horz")

        let (savedR, savedP) = (tableRPr, tablePPr)
        defer { tableRPr = savedR; tablePPr = savedP }
        var rows: [TableRow] = []
        for (ri, r) in rowNodes.enumerated() {
            let trPr = r.child("trPr")
            var cells: [TableCell] = []
            var lead: [XNode] = []
            var col = trPr?.child("gridBefore")?.attr("val").flatMap(Int.init) ?? 0
            let skip = col
            for c in r.children where c.kind == .element {
                guard c.local == "tc" else { lead.append(c); continue }
                let tcPr = c.child("tcPr")
                var use = styleNodes
                if bands { use += (ri - (firstRow ? 1 : 0)) % 2 == 0 ? b1 : b2 }
                if firstCol, col == 0 { use += cc }
                if firstRow, ri == 0 { use += c1 }
                tableRPr = use.compactMap { $0.child("rPr") }; tablePPr = use.compactMap { $0.child("pPr") }
                var cell = TableCell(shell: XNode(c.name, c.attrs.map { ($0.name, $0.value) }), tcPr: tcPr,
                                     blocks: blocks(c.children.filter { $0 !== tcPr }))
                cell.span = max(1, tcPr?.child("gridSpan")?.attr("val").flatMap(Int.init) ?? 1)
                if let v = tcPr?.child("vMerge") { cell.merge = v.attr("val") == "restart" ? .start : .cont }
                for s in use { if let f = Num.hex(s.path("tcPr", "shd")?.attr("fill")) { cell.fill = f } }
                if let shd = tcPr?.child("shd") { cell.fill = Num.hex(shd.attr("fill")) }
                cell.valign = ["center": 1, "bottom": 2][tcPr?.child("vAlign")?.attr("val") ?? ""] ?? 0
                var own: [String: CellEdge] = [:]
                for s in use { readBorders(s.path("tcPr", "tcBorders"), &own) }
                readBorders(tcPr?.child("tcBorders"), &own)
                let last = ri == rowNodes.count - 1, lastCol = col + cell.span >= max(grid.count, 1)
                cell.borders.top = own["top"] ?? borders[ri == 0 ? "top" : "insideH"] ?? CellEdge()
                cell.borders.bottom = own["bottom"] ?? borders[last ? "bottom" : "insideH"] ?? CellEdge()
                cell.borders.left = own["left"] ?? borders[col == 0 ? "left" : "insideV"] ?? CellEdge()
                cell.borders.right = own["right"] ?? borders[lastCol ? "right" : "insideV"] ?? CellEdge()
                col += cell.span
                cells.append(cell)
            }
            var row = TableRow(shell: XNode(r.name, r.attrs.map { ($0.name, $0.value) }), lead: lead, cells: cells)
            row.minHeight = tw(trPr?.child("trHeight"), "val") ?? 0
            row.skipBefore = skip
            rows.append(row)
        }
        var g = grid
        let need = rows.map { $0.skipBefore + $0.cells.reduce(0) { $0 + $1.span } }.max() ?? 0
        while g.count < need { g.append(g.last ?? 80) }
        let jc = pr?.child("jc")?.attr("val")
        return Table(shell: XNode(n.name, n.attrs.map { ($0.name, $0.value) }), lead: n.children.filter { $0.kind == .element && $0.local != "tr" },
                     grid: g, rows: rows, source: n, align: jc == "center" ? .center : ["right", "end"].contains(jc) ? .right : .left,
                     indent: tw(pr?.child("tblInd"), "w") ?? 0, padX: pad)
    }

    // MARK: 쓰기

    func build(_ blocks: [Block]) -> [XNode] {
        blocks.map { b in
            switch b {
            case .para(let p): return build(p)
            case .other(let n, _): return n
            case .table(let t):
                if let s = t.source { return s }
                if t.isContainer {
                    let c = t.rows[0].cells[0]
                    return t.shell.with(children: t.lead + [c.shell.with(children: build(c.blocks))])
                }
                return t.shell.with(children: t.lead + t.rows.map { r in
                    r.shell.with(children: r.lead + r.cells.map { c in
                        var kids = build(c.blocks)
                        // 칸은 반드시 문단으로 끝나야 한다.
                        if kids.last(where: { $0.kind == .element })?.local != "p" { kids.append(XNode(w + "p")) }
                        return c.shell.with(children: (c.tcPr.map { [$0] } ?? []) + kids)
                    })
                })
            }
        }
    }

    func build(_ p: Para) -> XNode {
        if let s = p.source { return s }
        var kids: [XNode] = p.pPr.map { [$0] } ?? []
        var lastProps: (XNode, XNode?)?
        // 같은 껍데기(하이퍼링크 등)에 든 이웃 조각을 다시 묶는다.
        func emit(_ ps: ArraySlice<Piece>, depth: Int) -> [XNode] {
            var out: [XNode] = []
            var i = ps.startIndex
            while i < ps.endIndex {
                if ps[i].wraps.count > depth {
                    let wrap = ps[i].wraps[depth]
                    var j = i
                    while j < ps.endIndex, ps[j].wraps.count > depth, ps[j].wraps[depth] === wrap { j += 1 }
                    out.append(wrap.with(children: wrap.children + emit(ps[i..<j], depth: depth + 1)))
                    i = j; continue
                }
                let q = ps[i]
                func run(_ kid: XNode) {
                    if let l = out.last, l.local == "r", let made = lastProps, made.0 === l, made.1 === q.props { l.children.append(kid) }
                    else {
                        let r = XNode(w + "r", [], (q.props.map { [$0] } ?? []) + [kid])
                        out.append(r); lastProps = (r, q.props)
                    }
                }
                switch q.content {
                case .text(let t):
                    let edge = t.first?.isWhitespace == true || t.last?.isWhitespace == true || t.contains("  ")
                    run(XNode(w + "t", edge ? [("xml:space", "preserve")] : [], [XNode(text: t)]))
                case .object(let o):
                    if o.inRun { run(o.node) } else { out.append(o.node) }
                }
                i += 1
            }
            return out
        }
        kids += emit(p.pieces[...], depth: 0)
        return p.shell.with(children: kids)
    }

    func makeBreak(_ k: Obj.Kind) -> Obj {
        switch k {
        case .tab: return Obj(.tab, XNode(w + "tab"), inRun: true)
        case .pageBreak: return Obj(.pageBreak, XNode(w + "br", [(w + "type", "page")]), inRun: true)
        default: return Obj(.lineBreak, XNode(w + "br"), inRun: true)
        }
    }

    /// 새 표(테두리 있는 rows×cols).
    func makeTable(rows: Int, cols: Int, width: Double) -> Block {
        let tw = Int(width * 20) / max(cols, 1)
        let edges = ["top", "left", "bottom", "right", "insideH", "insideV"].map {
            XNode(w + $0, [(w + "val", "single"), (w + "sz", "4"), (w + "space", "0"), (w + "color", "auto")])
        }
        let pr = XNode(w + "tblPr", [], [XNode(w + "tblW", [(w + "w", "0"), (w + "type", "auto")]), XNode(w + "tblBorders", [], edges)])
        let grid = XNode(w + "tblGrid", [], (0..<cols).map { _ in XNode(w + "gridCol", [(w + "w", "\(tw)")]) })
        let tr = { XNode(self.w + "tr", [], (0..<cols).map { _ in
            XNode(self.w + "tc", [], [XNode(self.w + "tcPr", [], [XNode(self.w + "tcW", [(self.w + "w", "\(tw)"), (self.w + "type", "dxa")])]), XNode(self.w + "p")])
        }) }
        return .table(table(XNode(w + "tbl", [], [pr, grid] + (0..<rows).map { _ in tr() })))
    }
}

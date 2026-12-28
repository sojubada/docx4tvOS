import Foundation

/// 쪽 설정·머리글·변경 추적·보호.
extension WordEditor {
    static let sOrder = ["headerReference", "footerReference", "footnotePr", "endnotePr", "type", "pgSz", "pgMar", "paperSrc", "pgBorders", "lnNumType", "pgNumType", "cols", "formProt", "vAlign", "noEndnote", "titlePg", "textDirection", "bidi", "rtlGutter", "docGrid", "printerSettings", "sectPrChange"]

    static func sect(_ b: [Block]) -> XNode? { for x in b.reversed() { if case .other(let n, _) = x, n.local == "sectPr" { return n } }; return nil }
    var page: WordDocument.Page { WordDocument.page(Self.sect(model.blocks)) }
    /// 모든 구역의 설정을 고친다.
    private func sections(_ a: WordDocument.Extras? = nil, _ f: (XNode) -> XNode) {
        model.change(attachment: a) { b in
            if Self.sect(b) == nil { b.append(.other(XNode(w + "sectPr", [], [XNode(w + "pgSz", [(w + "w", "11906"), (w + "h", "16838")]), XNode(w + "pgMar", [(w + "top", "1440"), (w + "right", "1440"), (w + "bottom", "1440"), (w + "left", "1440"), (w + "header", "720"), (w + "footer", "720"), (w + "gutter", "0")])]), "")) }
            for i in b.indices {
                if case .other(let n, let s) = b[i], n.local == "sectPr" { b[i] = .other(f(n), s) }
                if case .para(let p) = b[i], let pp = p.pPr, let s = pp.child("sectPr") { b[i] = .para(Para(shell: p.shell, pPr: pp.with(children: pp.children.map { $0 === s ? f(s) : $0 }), pieces: p.pieces, tail: p.tail, style: p.style)) }
            }
            return nil
        }
    }
    private func put(_ s: XNode, _ n: String, _ a: [(String, String)]?, _ kids: [XNode] = []) -> XNode { OOXMLText.put(s, n, a.map { XNode(w + n, $0.map { (w + $0.0, $0.1) }, kids) }, order: Self.sOrder) }
    private func merged(_ s: XNode, _ n: String, _ a: [(String, String?)]) -> XNode {
        let x = s.child(n)?.copy() ?? XNode(w + n)
        for (k, v) in a { x.attrs.removeAll { XNode.localName($0.name) == k }; if let v { x.attrs.append((w + k, v)) } }
        return OOXMLText.put(s, n, x, order: Self.sOrder)
    }
    private func tw(_ d: Double) -> String { String(Int((d * 20).rounded())) }
    func margins(left: Double, right: Double, top: Double, bottom: Double) { sections { merged($0, "pgMar", [("left", tw(left)), ("right", tw(right)), ("top", tw(top)), ("bottom", tw(bottom)), ("header", $0.child("pgMar")?.attr("header") ?? "720"), ("footer", $0.child("pgMar")?.attr("footer") ?? "720"), ("gutter", $0.child("pgMar")?.attr("gutter") ?? "0")]) } }
    func paper(_ a: Double, _ b: Double) { let land = page.w > page.h; sections { merged($0, "pgSz", [("w", tw(land ? max(a, b) : min(a, b))), ("h", tw(land ? min(a, b) : max(a, b))), ("code", nil), ("orient", land ? "landscape" : nil)]) } }
    func turn(landscape l: Bool) {
        let p = page; guard (p.w > p.h) != l else { return }
        sections { s in let x = merged(s, "pgSz", [("w", tw(p.h)), ("h", tw(p.w)), ("orient", l ? "landscape" : nil)]); return merged(x, "pgMar", [("top", tw(l ? p.left : p.right)), ("bottom", tw(l ? p.right : p.left)), ("left", tw(l ? p.bottom : p.top)), ("right", tw(l ? p.top : p.bottom))]) }
    }
    func pageBorder(_ style: String?, color: UInt32 = 0) {
        sections { put($0, "pgBorders", style == nil ? nil : [("offsetFrom", "page")], ["top", "left", "bottom", "right"].map { XNode(w + $0, [(w + "val", style ?? "single"), (w + "sz", "8"), (w + "space", "24"), (w + "color", color == 0 ? "auto" : Num.hex(color))]) }) }
    }
    static func border(_ s: XNode?) -> CellEdge? { guard let t = s?.child("pgBorders")?.elements.first, !["none", "nil"].contains(t.attr("val") ?? "none") else { return nil }; return CellEdge(width: max(0.5, (t.attr("sz").flatMap(Double.init) ?? 4) / 8), color: Num.hex(t.attr("color")) ?? 0) }
    func lineNumbers(_ on: Bool) { sections { put($0, "lnNumType", on ? [("countBy", "5"), ("restart", "newPage")] : nil) } }
    var hasLineNumbers: Bool { Self.sect(model.blocks)?.child("lnNumType") != nil }
    /// 쪽 색. 워드가 화면에 보이도록 설정도 켠다.
    func pageColor(_ c: UInt32?) throws {
        var e = extras; e.background = c; e.backgroundChanged = true
        try settings(&e) { $0 = OOXMLText.put($0, "displayBackgroundShape", c == nil ? nil : XNode($0.prefix + "displayBackgroundShape"), order: Self.setOrder) }
        model.change(attachment: e) { _ in nil }
    }

    // MARK: 설정(settings.xml)

    static let setOrder = ["writeProtection", "view", "zoom", "removePersonalInformation", "removeDateAndTime", "doNotDisplayPageBoundaries", "displayBackgroundShape", "printPostScriptOverText", "printFractionalCharacterWidth", "printFormsData", "embedTrueTypeFonts", "embedSystemFonts", "saveSubsetFonts", "saveFormsData", "mirrorMargins", "alignBordersAndEdges", "bordersDoNotSurroundHeader", "bordersDoNotSurroundFooter", "gutterAtTop", "hideSpellingErrors", "hideGrammaticalErrors", "activeWritingStyle", "proofState", "formsDesign", "attachedTemplate", "linkStyles", "stylePaneFormatFilter", "stylePaneSortMethod", "documentType", "mailMerge", "revisionView", "trackRevisions", "doNotTrackMoves", "doNotTrackFormatting", "documentProtection", "autoFormatOverride", "styleLockTheme", "styleLockQFSet", "defaultTabStop", "autoHyphenation"]
    func settings(_ e: inout WordDocument.Extras, _ f: (inout XNode) -> Void) throws {
        let p = e.package.related(part, "settings") ?? "word/settings.xml", W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        var x = e.package.xmlIfPresent(p) ?? XDocument(root: XNode("w:settings", [("xmlns:w", W)]))
        let new = !e.package.zip.contains(p)
        f(&x.root); try e.package.zip.write(p, x.data())
        if new { try e.package.addRel(part, type: "settings", target: p); try e.package.setContentType(p, "application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml") }
    }
    private func setting(_ n: String) -> XNode? { let e = extras; return e.package.related(part, "settings").flatMap { e.package.xmlIfPresent($0) }?.root.child(n) }
    func setSetting(_ n: String, _ a: [(String, String)]?) throws { var e = extras; try settings(&e) { r in let q = r.prefix; r = OOXMLText.put(r, n, a.map { XNode(q + n, $0.map { (q + $0.0, $0.1) }) }, order: Self.setOrder) }; model.change(attachment: e) { _ in nil } }
    var isProtected: Bool { setting("documentProtection").map { ["1", "true", "on"].contains($0.attr("enforcement") ?? "") } ?? false }
    func protect(_ on: Bool) throws { try setSetting("documentProtection", on ? [("edit", "readOnly"), ("enforcement", "1")] : nil) }
    var tracksInFile: Bool { Num.on(setting("trackRevisions")) ?? false }
    var hyphenates: Bool { Num.on(setting("autoHyphenation")) ?? false }

    // MARK: 머리글·바닥글

    /// 머리글(꼬리글)을 왼쪽·가운데·오른쪽 글로 본 것. {쪽} {전체} {날짜} 는 필드다. 그림이나 표가 든 것은 nil.
    func band(footer: Bool) -> (left: String, center: String, right: String)? {
        guard let p = Self.bandPart(model.blocks, extras.package, part, footer: footer, first: false), let x = extras.package.xmlIfPresent(p) else { return ("", "", "") }
        if x.root.first(where: { ["tbl", "drawing", "pict", "object"].contains($0.local) }) != nil, x.root.first(where: { $0.attr("id") == "TvWatermark" }) == nil { return nil }
        var t: [String] = [""]
        for q in x.root.all("p") {
            var depth = 0, code = "", shown = true
            func walk(_ n: XNode) {
                for c in n.elements {
                    switch c.local {
                    case "fldSimple": t[t.count - 1] += Self.token(c.attr("instr") ?? "") ?? c.allText
                    case "fldChar": switch c.attr("fldCharType") { case "begin": depth += 1; code = ""; shown = false; case "separate": if let k = Self.token(code) { t[t.count - 1] += k; shown = false } else { shown = true }; default: depth -= 1; shown = true }
                    case "instrText": code += c.allText
                    case "tab": if depth == 0 { t.append("") }
                    case "t": if shown { t[t.count - 1] += c.allText }
                    case "pPr", "rPr", "pict", "AlternateContent": break
                    default: walk(c)
                    }
                }
            }
            walk(q)
            if t.joined().isEmpty { t = [""] } else if t.count == 1 { let jc = q.child("pPr")?.child("jc")?.attr("val"); return jc == "center" ? ("", t[0], "") : jc == "right" ? ("", "", t[0]) : (t[0], "", "") } else { break }
        }
        t += ["", "", ""]; return (t[0], t[1], t[2])
    }
    private static func token(_ i: String) -> String? { let k = i.trimmingCharacters(in: .whitespaces).uppercased(); return k.hasPrefix("PAGE") && !k.hasPrefix("PAGEREF") ? "{쪽}" : k.hasPrefix("NUMPAGES") ? "{전체}" : k.hasPrefix("DATE") ? "{날짜}" : nil }
    /// 이 문서가 쓰는 머리글 부분(맨 뒤 구역).
    static func bandPart(_ b: [Block], _ p: OfficePackage, _ part: String, footer: Bool, first: Bool) -> String? {
        guard let s = sect(b) else { return nil }
        let l = s.all(footer ? "footerReference" : "headerReference"), kind = first && Num.on(s.child("titlePg")) == true ? "first" : "default"
        guard let r = l.first(where: { ($0.attr("type") ?? "default") == kind }), let id = r.prefixedAttr("id") else { return nil }
        return p.rels(part)[id]?.target
    }
    private func fieldRuns(_ t: String) -> [XNode] {
        let codes: [(token: String, instr: String, shown: String)] = [("{쪽}", " PAGE ", "1"), ("{전체}", " NUMPAGES ", "1"), ("{날짜}", " DATE \\@ \"yyyy-MM-dd\" ", Self.today)]
        var out: [XNode] = [], rest: String = t
        while !rest.isEmpty {
            var best: (range: Range<String.Index>, instr: String, shown: String)?
            for c in codes {
                guard let r = rest.range(of: c.token) else { continue }
                if best == nil || r.lowerBound < best!.range.lowerBound { best = (r, c.instr, c.shown) }
            }
            guard let h = best else { out += textRuns(rest); break }
            out += textRuns(String(rest[..<h.range.lowerBound]))
            out.append(XNode(w + "fldSimple", [(w + "instr", h.instr)], textRuns(h.shown)))
            rest = String(rest[h.range.upperBound...])
        }
        return out
    }
    static var today: String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }
    private func bandRoot(_ e: inout WordDocument.Extras, footer: Bool) throws -> (part: String, doc: XDocument, id: String?) {
        if let p = Self.bandPart(model.blocks, e.package, part, footer: footer, first: false), let x = e.package.xmlIfPresent(p) { return (p, x, nil) }
        let n = footer ? "ftr" : "hdr", kind = footer ? "footer" : "header", p = Self.free(e.package, (part as NSString).deletingLastPathComponent + "/" + kind + "Tv", "xml"), W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        let x = XDocument(root: XNode("w:" + n, [("xmlns:w", W), ("xmlns:r", Self.R), ("xmlns:v", "urn:schemas-microsoft-com:vml"), ("xmlns:o", "urn:schemas-microsoft-com:office:office")], [XNode("w:p")]))
        try e.package.setContentType(p, "application/vnd.openxmlformats-officedocument.wordprocessingml.\(kind)+xml")
        return (p, x, try e.package.addRel(part, type: kind, target: p))
    }
    private func attach(_ e: WordDocument.Extras, _ id: String?, footer: Bool) {
        d.sync(e.package)
        guard let id else { return model.change(attachment: e) { _ in nil } }
        let n = footer ? "footerReference" : "headerReference"
        sections(e) { s in
            let r = XNode(w + n, [("xmlns:r", Self.R), (w + "type", "default"), ("r:id", id)])
            let kids = s.children.filter { !($0.local == n && ($0.attr("type") ?? "default") == "default") }
            return s.with(children: footer ? kids.filter { $0.local == "headerReference" } + [r] + kids.filter { $0.local != "headerReference" } : [r] + kids)
        }
    }
    func setBand(footer: Bool, _ l: String, _ c: String, _ r: String) throws {
        var e = extras; var (p, x, id) = try bandRoot(&e, footer: footer)
        let pg = page, room = pg.w - pg.left - pg.right, mark = x.root.children.filter { $0.first { $0.attr("id") == "TvWatermark" } != nil }
        let tab = XNode(w + "r", [], [XNode(w + "tab")]), only = l.isEmpty && r.isEmpty
        let pPr = XNode(w + "pPr", [], only ? [XNode(w + "jc", [(w + "val", "center")])] : [XNode(w + "tabs", [], [XNode(w + "tab", [(w + "val", "center"), (w + "pos", tw(room / 2))]), XNode(w + "tab", [(w + "val", "right"), (w + "pos", tw(room))])])])
        let body = XNode(w + "p", [], [pPr] + (only ? fieldRuns(c) : fieldRuns(l) + (c.isEmpty && r.isEmpty ? [] : [tab] + fieldRuns(c)) + (r.isEmpty ? [] : [tab] + fieldRuns(r))))
        x.root = x.root.with(children: [body] + mark); try e.package.zip.write(p, x.data()); id = id ?? nil
        attach(e, id, footer: footer)
    }
    /// 모든 쪽 뒤에 비스듬한 옅은 글. nil 이면 지운다.
    func watermark(_ t: String?) throws {
        var e = extras; var (p, x, id) = try bandRoot(&e, footer: false)
        x.root = x.root.with(children: x.root.children.filter { $0.first { $0.attr("id") == "TvWatermark" } == nil })
        if let t, !t.isEmpty {
            let W = max(200, min(460, Double(t.unicodeScalars.reduce(0) { $0 + ($1.value > 0x1100 ? 80 : 45) })))
            let style = "position:absolute;margin-left:0;margin-top:0;width:\(Int(W))pt;height:\(Int(W / Double(max(2, t.count)) * 1.1))pt;rotation:315;z-index:-251654144;mso-position-horizontal:center;mso-position-horizontal-relative:margin;mso-position-vertical:center;mso-position-vertical-relative:margin"
            let v = XNode("v:shape", [("xmlns:v", "urn:schemas-microsoft-com:vml"), ("xmlns:o", "urn:schemas-microsoft-com:office:office"), ("id", "TvWatermark"), ("o:spid", "_x0000_s2049"), ("type", "#_x0000_t136"), ("style", style), ("o:allowincell", "f"), ("fillcolor", "silver"), ("stroked", "f")],
                          [XNode("v:fill", [("opacity", ".5")]), XNode("v:textpath", [("style", "font-family:\"맑은 고딕\";font-size:1pt"), ("string", t)])])
            let type = XNode("v:shapetype", [("xmlns:v", "urn:schemas-microsoft-com:vml"), ("xmlns:o", "urn:schemas-microsoft-com:office:office"), ("id", "_x0000_t136"), ("coordsize", "21600,21600"), ("o:spt", "136"), ("adj", "10800"), ("path", "m@7,l@8,m@5,21600l@6,21600e")], [
                XNode("v:formulas", [], ["sum #0 0 10800", "prod #0 2 1", "sum 21600 0 @1", "sum 0 0 @2", "sum 21600 0 @3", "if @0 @3 0", "if @0 21600 @1", "if @0 0 @2", "if @0 @4 21600", "mid @5 @6", "mid @8 @5", "mid @7 @8", "mid @6 @7", "sum @6 0 @5"].map { XNode("v:f", [("eqn", $0)]) }),
                XNode("v:path", [("textpathok", "t"), ("o:connecttype", "custom"), ("o:connectlocs", "@9,0;@10,10800;@11,21600;@12,10800"), ("o:connectangles", "270,180,90,0")]), XNode("v:textpath", [("on", "t"), ("fitshape", "t")])])
            x.root.children.append(XNode(w + "p", [], [XNode(w + "r", [], [XNode(w + "pict", [], [type, v])])]))
        }
        if x.root.all("p").isEmpty { x.root.children.append(XNode(w + "p")) }
        try e.package.zip.write(p, x.data()); id = id ?? nil; attach(e, id, footer: false)
    }
    static func watermark(_ b: [Block], _ p: OfficePackage, _ part: String) -> String? {
        guard let h = bandPart(b, p, part, footer: false, first: false), let x = p.xmlIfPresent(h) else { return nil }
        return x.root.first { $0.local == "textpath" && $0.attr("string") != nil }?.attr("string")
    }
    var watermark: String? { Self.watermark(model.blocks, extras.package, part) }

    // MARK: 변경 추적

    /// 바꾼 곳의 수.
    var changes: Int {
        var n = 0, last: XNode?
        for p in model.paths { for x in model.para(p)?.pieces ?? [] {
            if case .object(let o) = x.content, case .deleted = o.kind { n += 1; last = nil; continue }
            let i = x.wraps.first { $0.local == "ins" || $0.local == "moveTo" }
            if let i, i !== last { n += 1 }; last = i
        } }
        return n
    }
    /// 고른 곳(또는 문서 전체)의 바뀐 것을 받아들이거나 되돌린다.
    func settle(accept: Bool, all: Bool) {
        let sel = all ? model.paths.map { ($0, 0..<(model.para($0)?.length ?? 0)) } : model.hasSelection ? model.selectedRanges() : [(model.focus.path, 0..<(model.focusPara?.length ?? 0))]
        model.change { b in
            for (path, r) in sel { b.edit(path) { l, i in
                guard case .para(let p) = l[i] else { return }
                let (up, right) = p.split(r.upperBound), (left, mid) = p.with(pieces: up).split(r.lowerBound); var hit = false
                let new = mid.flatMap { x -> [Piece] in
                    if case .object(let o) = x.content, case .deleted = o.kind { hit = true; return accept ? [] : restored(o.node, p) }
                    guard let k = x.wraps.firstIndex(where: { $0.local == "ins" || $0.local == "moveTo" }) else { return [x] }
                    hit = true; guard accept else { return [] }
                    var q = x; q.wraps.remove(at: k); q.style.tracked = 0; return [q]
                }
                let marks = p.pPr?.child("rPr")?.children.contains { ["ins", "del"].contains($0.local) } ?? false
                guard hit || marks || p.pPr?.child("pPrChange") != nil else { return }
                let pp = p.pPr.map { n in n.with(children: n.children.compactMap { c in c.local == "pPrChange" ? nil : c.local == "rPr" ? c.with(children: c.children.filter { !["ins", "del"].contains($0.local) }) : c }) }
                l[i] = .para(Para(shell: p.shell, pPr: pp, pieces: left + new + right, tail: p.tail, style: p.style))
            } }
            return nil
        }
    }
    private func restored(_ n: XNode, _ p: Para) -> [Piece] {
        let back = n.deep(); back.walk { if $0.local == "delText" { $0.name = w + "t" } }
        // 이름을 바꿨으니 다시 읽는다(local 은 만들 때 정해진다).
        let runs = back.children.map { r in r.local == "r" ? XNode(r.name, r.attrs.map { ($0.name, $0.value) }, r.children.map { c in c.name == w + "t" ? XNode(w + "t", [("xml:space", "preserve")], c.children) : c }) : r }
        return d.para(XNode(w + "p", [], (p.pPr.map { [$0] } ?? []) + runs)).pieces
    }
}

/// 변경 추적을 켠 동안 넣고 지우는 것에 표시를 단다.
final class WordTracker: TextTracking {
    let w: String, author: String
    private var id = 90_000
    private var wrap: XNode?
    init(w: String, author: String) { self.w = w; self.author = author }
    private func mark(_ n: String) -> XNode {
        id += 1; let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
        return XNode(w + n, [(w + "id", String(id)), (w + "author", author), (w + "date", f.string(from: Date()))])
    }
    func inserted(_ p: Piece) -> Piece {
        if p.wraps.contains(where: { $0.local == "ins" }) { return p }
        var q = p; let m = wrap ?? mark("ins"); wrap = m; q.wraps.insert(m, at: 0); q.style.tracked = 1; return q
    }
    func deleted(_ l: [Piece]) -> [Piece] {
        var out: [Piece] = [], runs: [XNode] = [], style = CharStyle()
        func flush() {
            guard !runs.isEmpty else { return }
            let n = mark("del"); n.children = runs; out.append(Piece(content: .object(Obj(.deleted(WordDialect.deletedText(n)), n, inRun: false)), props: nil, style: style)); runs = []
        }
        for p in l {
            switch p.content {
            case .object(let o):
                if case .deleted = o.kind { flush(); out.append(p); continue }
                if p.wraps.contains(where: { $0.local == "ins" }) { continue }
                if o.kind == .tab || o.kind == .lineBreak { style = p.style; runs.append(XNode(w + "r", [], (p.props.map { [$0] } ?? []) + [o.node])) }     // 그림 등은 바로 지운다
            case .text(let t):
                if p.wraps.contains(where: { $0.local == "ins" }) { continue }      // 방금 넣은 글은 그냥 사라진다
                style = p.style; runs.append(XNode(w + "r", [], (p.props.map { [$0] } ?? []) + [XNode(w + "delText", [("xml:space", "preserve")], [XNode(text: t)])]))
            }
        }
        flush(); wrap = nil
        return out
    }
}

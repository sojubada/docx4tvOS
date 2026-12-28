import Foundation

extension WordEditor {
    static let R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", A = "http://schemas.openxmlformats.org/drawingml/2006/main"
    static let WP = "http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
    private func piece(_ o: Obj) -> Piece { var p = model.focusPara?.template(at: model.focus.offset) ?? Piece(content: .text(""), props: nil, style: CharStyle()); p.content = .object(o); return p }
    private func text(_ t: String, wrap: XNode? = nil) -> Piece { var p = model.focusPara?.template(at: model.focus.offset) ?? Piece(content: .text(""), props: nil, style: CharStyle()); p.content = .text(t); if let wrap { p.wraps.append(wrap) }; return p }
    static func free(_ p: OfficePackage, _ stem: String, _ ext: String) -> String { var n = 1; while p.zip.contains("\(stem)\(n).\(ext)") { n += 1 }; return "\(stem)\(n).\(ext)" }
    private var dir: String { (part as NSString).deletingLastPathComponent + "/" }
    private var nextID: Int { var m = 0; for n in d.build(model.blocks) { n.walk { if $0.local == "docPr", let v = $0.attr("id").flatMap(Int.init) { m = max(m, v) } } }; return m + 1 }
    var room: Double { let p = page; return p.w - p.left - p.right }

    // MARK: 그림·도형·차트

    private func inline(_ w0: Double, _ h0: Double, name: String, _ uri: String, _ inner: XNode) -> XNode {
        let cx = String(Int(w0 * 12700)), cy = String(Int(h0 * 12700)), id = String(nextID)
        return XNode(w + "drawing", [], [XNode("wp:inline", [("xmlns:wp", Self.WP), ("xmlns:a", Self.A), ("xmlns:r", Self.R), ("distT", "0"), ("distB", "0"), ("distL", "0"), ("distR", "0")], [
            XNode("wp:extent", [("cx", cx), ("cy", cy)]), XNode("wp:effectExtent", [("l", "0"), ("t", "0"), ("r", "0"), ("b", "0")]), XNode("wp:docPr", [("id", id), ("name", name)]), XNode("wp:cNvGraphicFramePr"),
            XNode("a:graphic", [], [XNode("a:graphicData", [("uri", uri)], [inner])])])])
    }
    private static func geometry(_ p: String, _ cx: Double, _ cy: Double, _ preset: String) -> [XNode] {
        [XNode("a:xfrm", [], [XNode("a:off", [("x", "0"), ("y", "0")]), XNode("a:ext", [("cx", String(Int(cx * 12700))), ("cy", String(Int(cy * 12700)))])]), XNode("a:prstGeom", [("prst", preset)], [XNode("a:avLst")])]
    }
    func addPicture(_ data: Data, ext: String, name: String, w w0: Double, h h0: Double) throws {
        var e = extras; let path = Self.free(e.package, dir + "media/tvimage", ext)
        try e.package.zip.write(path, data); try e.package.setDefaultType(ext, "image/" + (ext == "jpg" ? "jpeg" : ext))
        let rid = try e.package.addRel(part, type: "image", target: path), k = min(1, room / max(w0, 1)), (a, b) = (w0 * k, h0 * k), P = "http://schemas.openxmlformats.org/drawingml/2006/picture"
        let pic = XNode("pic:pic", [("xmlns:pic", P)], [
            XNode("pic:nvPicPr", [], [XNode("pic:cNvPr", [("id", "0"), ("name", name)]), XNode("pic:cNvPicPr")]),
            XNode("pic:blipFill", [], [XNode("a:blip", [("r:embed", rid)]), XNode("a:stretch", [], [XNode("a:fillRect")])]), XNode("pic:spPr", [], Self.geometry("a", a, b, "rect"))])
        d.sync(e.package); model.insert(pieces: [piece(d.object(inline(a, b, name: name, P, pic)))], attachment: e)
    }
    func addShape(_ preset: String, _ t: String, w a: Double, h b: Double) {
        let U = "http://schemas.microsoft.com/office/word/2010/wordprocessingShape", box = preset == "textBox"
        let para = XNode(w + "p", [], [XNode(w + "pPr", [], [XNode(w + "jc", [(w + "val", box ? "left" : "center")])])] + textRuns(t))
        let ws = XNode("wps:wsp", [], [XNode("wps:cNvSpPr", box ? [("txBox", "1")] : []),
            XNode("wps:spPr", [], Self.geometry("a", a, b, box ? "rect" : preset) + [XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", box ? "FFFFFF" : "4472C4")])]), XNode("a:ln", [("w", box ? "9525" : "12700")], [XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", box ? "7F7F7F" : "2F528F")])])])]),
            XNode("wps:txbx", [], [XNode(w + "txbxContent", [], [para])]), XNode("wps:bodyPr", [("rot", "0"), ("vert", "horz"), ("wrap", "square"), ("lIns", "91440"), ("tIns", "45720"), ("rIns", "91440"), ("bIns", "45720"), ("anchor", box ? "t" : "ctr"), ("anchorCtr", "0")])])
        let n = XNode("mc:AlternateContent", [("xmlns:mc", WordMemos.mc), ("xmlns:wps", U)], [XNode("mc:Choice", [("Requires", "wps")], [inline(a, b, name: box ? "글상자" : "도형", U, ws)]), XNode("mc:Fallback", [], [XNode(w + "t", [], [XNode(text: t)])])])
        model.insert(pieces: [piece(d.object(n))])
    }
    func addChart(_ spec: ChartSpec) throws {
        var s = spec
        var e = extras; let path = Self.free(e.package, dir + "charts/tvchart", "xlsx").replacingOccurrences(of: ".xlsx", with: ".xml"), book = Self.free(e.package, dir + "embeddings/tvbook", "xlsx")
        try e.package.zip.write(book, s.book()); try e.package.setDefaultType("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        let r = try e.package.addRel(path, type: "package", target: book)
        try e.package.zip.write(path, s.xml(embed: r)); try e.package.setContentType(path, "application/vnd.openxmlformats-officedocument.drawingml.chart+xml")
        let rid = try e.package.addRel(part, type: "chart", target: path), C = "http://schemas.openxmlformats.org/drawingml/2006/chart"
        d.sync(e.package); model.insert(pieces: [piece(d.object(inline(min(room, 400), 240, name: "차트", C, XNode("c:chart", [("xmlns:c", C), ("r:id", rid)]))))], attachment: e)
    }
    func chart(_ p: String) -> ChartSpec? { (try? extras.package.zip.read(p)).flatMap(ChartSpec.init(xml:)) }
    /// 차트의 자료·종류를 고친다. 엑셀 자료도 새로 적는다.
    func setChart(_ p: String, _ spec: ChartSpec) throws {
        var s = spec
        var e = extras; let old = e.package.rels(p).values.first { $0.type == "package" }, book = old?.target ?? Self.free(e.package, dir + "embeddings/tvbook", "xlsx")
        try e.package.zip.write(book, s.book()); if old == nil { try e.package.setDefaultType("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet") }
        let r = try old?.id ?? e.package.addRel(p, type: "package", target: book)
        try e.package.zip.write(p, s.xml(embed: r)); model.change(attachment: e) { _ in nil }
    }

    // MARK: 고른 개체 고치기

    private func editObject(_ a: WordDocument.Extras? = nil, _ f: (XNode) -> Void) throws {
        guard let (p, at, o) = model.objectHere else { throw fail("그림이나 도형 옆에 커서를 두고 하십시오") }
        let n = o.node.deep(); f(n); if let a { d.sync(a.package) }
        model.replaceObject(p, at, with: d.object(n), attachment: a)
    }
    var objectSize: (Double, Double)? { switch model.objectHere?.obj.kind { case .image(_, let w, let h)?, .chart(_, let w, let h)?, .shape(_, let w, let h)?, .label(_, let w, let h)? : return w > 0 ? (w, h) : nil; default: return nil } }
    func resize(_ a: Double, _ b: Double) throws {
        let cx = String(Int(max(8, a) * 12700)), cy = String(Int(max(8, b) * 12700))
        try editObject { n in n.walk { x in if x.local == "extent" || (x.local == "ext" && x.attr("cx") != nil) { x.set("cx", cx); x.set("cy", cy) } } }
    }
    func rotate(by g: Double) throws { let now = model.objectHere?.obj.turn ?? 0; try editObject { n in n.first { $0.local == "xfrm" }?.set("rot", { let v = (now + g).truncatingRemainder(dividingBy: 360); return v == 0 ? nil : String(Int((v < 0 ? v + 360 : v) * 60000)) }()) } }
    func crop(_ c: [Double]) throws {
        try editObject { n in
            guard let f = n.first(where: { $0.local == "blipFill" }) else { return }
            let q = f.child("stretch")?.prefix ?? "a:"
            f.children.removeAll { $0.local == "srcRect" }
            if c.contains(where: { $0 > 0 }) { f.children.insert(XNode(q + "srcRect", zip(["l", "t", "r", "b"], c).map { ($0, String(Int($1 * 100_000))) }), at: (f.children.firstIndex { $0.local == "blip" } ?? -1) + 1) }
        }
    }
    func objectLine(_ c: UInt32?, width: Double) throws {
        try editObject { n in
            guard let s = n.first(where: { $0.local == "spPr" }) else { return }
            let q = s.elements.first?.prefix ?? "a:", l = XNode(q + "ln", [("w", String(Int(width * 12700)))], [c.map { XNode(q + "solidFill", [], [XNode(q + "srgbClr", [("val", Num.hex($0))])]) } ?? XNode(q + "noFill")])
            s.children.removeAll { $0.local == "ln" }; s.children.insert(l, at: s.children.firstIndex { ["effectLst", "effectDag", "scene3d", "sp3d"].contains($0.local) } ?? s.children.count)
        }
    }
    func objectFill(_ c: UInt32?) throws {
        try editObject { n in
            guard let s = n.first(where: { $0.local == "spPr" }) else { return }
            let q = s.elements.first?.prefix ?? "a:"
            s.children.removeAll { ["solidFill", "gradFill", "pattFill", "blipFill", "noFill"].contains($0.local) }
            s.children.insert(c.map { XNode(q + "solidFill", [], [XNode(q + "srgbClr", [("val", Num.hex($0))])]) } ?? XNode(q + "noFill"), at: (s.children.lastIndex { ["xfrm", "prstGeom", "custGeom"].contains($0.local) } ?? -1) + 1)
        }
    }
    func shapeText(_ t: String) throws {
        try editObject { n in n.walk { x in
            guard x.local == "txbxContent" else { return }
            let p = x.child("p"), r = p?.child("r")?.child("rPr"), pp = p?.child("pPr")
            x.children = t.components(separatedBy: "\n").map { XNode(w + "p", [], (pp.map { [$0] } ?? []) + textRuns($0, r)) }
        } }
    }
    var altText: String { model.objectHere?.obj.node.first { $0.local == "docPr" }?.attr("descr") ?? "" }
    func setAlt(_ t: String) throws { try editObject { $0.first { $0.local == "docPr" }?.set("descr", t.isEmpty ? nil : t) } }
    func replacePicture(_ data: Data, ext: String) throws {
        var e = extras; let path = Self.free(e.package, dir + "media/tvimage", ext)
        try e.package.zip.write(path, data); try e.package.setDefaultType(ext, "image/" + ext); let rid = try e.package.addRel(part, type: "image", target: path)
        try editObject(e) { n in n.first { $0.local == "blip" }?.set("embed", rid) }
    }
    func deleteObject() { if let (p, at, _) = model.objectHere { model.replaceObject(p, at, with: nil) } }

    // MARK: 링크·책갈피·필드

    var linkHere: String? {
        guard let p = model.focusPara, let h = p.template(at: model.hasSelection ? model.ordered.0.offset + 1 : model.focus.offset).wraps.last(where: { $0.local == "hyperlink" }) else { return nil }
        if let a = h.attr("anchor") { return "#" + a }
        return h.prefixedAttr("id").flatMap { d.rels[$0]?.target }
    }
    /// 고른 글(없으면 새 글)에 링크. 빈 주소면 푼다.
    func setLink(_ to: String, text t: String) throws {
        var e = extras, wrap: XNode?
        if to.hasPrefix("#") { wrap = XNode(w + "hyperlink", [(w + "anchor", String(to.dropFirst())), (w + "history", "1")]) }
        else if !to.isEmpty { let id = try e.package.addExternalRel(part, type: "hyperlink", target: to); wrap = XNode(w + "hyperlink", [("xmlns:r", Self.R), ("r:id", id), (w + "history", "1")]) }
        d.sync(e.package)
        var look = StylePatch(underline: wrap != nil); look.color = .some(wrap == nil ? nil : 0x0563C1)
        func dress(_ x: Piece, _ st: ParaStyle) -> Piece {
            var q = x; q.wraps.removeAll { $0.local == "hyperlink" }; if let wrap { q.wraps.append(wrap) }
            q.props = d.patched(rPr: x.props, look); q.style = d.charStyle(rPr: q.props, in: st); q.style.link = wrap != nil; return q
        }
        if !model.hasSelection, linkHere == nil {
            guard wrap != nil else { return }
            return model.insert(pieces: [dress(text(t.isEmpty ? to : t), model.currentParaStyle)], attachment: e)
        }
        // 고르지 않았으면 커서가 든 링크 전체.
        let old = model.focusPara?.template(at: model.focus.offset).wraps.last { $0.local == "hyperlink" }, sel = model.hasSelection ? model.selectedRanges() : [(model.focus.path, 0..<(model.focusPara?.length ?? 0))], whole = !model.hasSelection
        model.change(attachment: e) { b in
            for (path, r) in sel { b.edit(path) { l, i in
                guard case .para(let p) = l[i] else { return }
                let (up, right) = p.split(r.upperBound), (left, mid) = p.with(pieces: up).split(r.lowerBound)
                l[i] = .para(p.with(pieces: left + mid.map { x in whole && !x.wraps.contains(where: { $0 === old }) ? x : dress(x, p.style) } + right))
            } }
            return nil
        }
    }
    /// 책갈피 이름과 자리.
    var bookmarks: [(name: String, at: Pos)] {
        model.paths.flatMap { path -> [(name: String, at: Pos)] in
            var pos = 0, out: [(name: String, at: Pos)] = []
            for x in model.para(path)?.pieces ?? [] {
                if case .object(let o) = x.content, o.node.local == "bookmarkStart", let n = o.node.attr("name"), !n.hasPrefix("_") { out.append((n, Pos(path: path, offset: pos))) }
                pos += x.length
            }
            return out
        }
    }
    private var nextMark: Int { var m = 0; for p in model.paths { for x in model.para(p)?.pieces ?? [] { if case .object(let o) = x.content, o.node.local.hasPrefix("bookmark") { m = max(m, o.node.attr("id").flatMap(Int.init) ?? 0) } } }; return m + 1 }
    func addBookmark(_ name: String) throws {
        let ok = name.range(of: "^[A-Za-z가-힣][A-Za-z0-9가-힣_]{0,39}$", options: .regularExpression) != nil
        guard ok else { throw fail("책갈피 이름은 글자로 시작하고 글자·숫자·밑줄만 쓸 수 있습니다") }
        guard !bookmarks.contains(where: { $0.name == name }) else { throw fail("이미 있는 이름입니다") }
        let id = String(nextMark), (a, b) = model.ordered
        func mark(_ n: String, _ at: [(String, String)]) -> Piece { Piece(content: .object(Obj(.zero, XNode(w + n, at), inRun: false)), props: nil, style: CharStyle()) }
        model.change { l in
            l.edit(b.path) { k, i in if case .para(let p) = k[i] { k[i] = .para(p.replacing(b.offset..<b.offset, with: [mark("bookmarkEnd", [(w + "id", id)])])) } }
            l.edit(a.path) { k, i in if case .para(let p) = k[i] { let (x, y) = p.split(a.offset); k[i] = .para(p.with(pieces: x + [mark("bookmarkStart", [(w + "id", id), (w + "name", name)])] + y)) } }
            return nil
        }
    }
    func removeBookmark(_ name: String) {
        var id: String?
        for p in model.paths { for x in model.para(p)?.pieces ?? [] { if case .object(let o) = x.content, o.node.local == "bookmarkStart", o.node.attr("name") == name { id = o.node.attr("id") } } }
        guard let id else { return }
        model.change { b in
            for p in b.paragraphPaths() { b.edit(p) { l, i in
                guard case .para(let q) = l[i] else { return }
                let k = q.pieces.filter { x in if case .object(let o) = x.content, o.node.local.hasPrefix("bookmark"), o.node.attr("id") == id { return false }; return true }
                if k.count != q.pieces.count { l[i] = .para(q.with(pieces: k)) }
            } }
            return nil
        }
    }
    /// 책갈피가 가리키는 글.
    func bookmarkText(_ name: String) -> String {
        guard let at = bookmarks.first(where: { $0.name == name })?.at, let p = model.para(at.path) else { return name }
        let t = p.string.replacingOccurrences(of: "\u{FFFC}", with: ""); return t.isEmpty ? name : String(t.prefix(60))
    }
    func insertField(_ instr: String, _ result: String) { model.insert(pieces: [text(result, wrap: XNode(w + "fldSimple", [(w + "instr", " \(instr) ")]))]) }
    func insertPlain(_ t: String) { model.insert(t) }

    /// 캡션: 그림·표 번호를 저절로 센다.
    func caption(_ kind: String, _ t: String) {
        var n = 1
        for p in model.paths { for x in model.para(p)?.pieces ?? [] { if x.wraps.contains(where: { $0.local == "fldSimple" && ($0.attr("instr") ?? "").contains("SEQ \(kind)") }), !Pos.less(model.focus, Pos(path: p, offset: 0)) { n += 1 } } }
        let style = d.styleOrder.first { d.styles[$0]?.child("name")?.attr("val")?.lowercased() == "caption" }
        let pPr = XNode(w + "pPr", [], (style.map { [XNode(w + "pStyle", [(w + "val", $0)])] } ?? []) + [XNode(w + "jc", [(w + "val", "center")])])
        let x = XNode(w + "p", [], [pPr] + textRuns(kind + " ") + [XNode(w + "fldSimple", [(w + "instr", " SEQ \(kind) \\* ARABIC ")], textRuns("\(n)"))] + textRuns("  " + t))
        model.change { b in var at = model.focus.path; if model.tableSpot != nil { at = Array(at.prefix(1)) }; b.edit(at) { l, i in l.insert(.para(d.para(x)), at: i + 1) }; at[at.count - 1] += 1; return Pos(path: at, offset: 9999) }
    }

    // MARK: 각주·미주

    private func notePart(_ e: inout WordDocument.Extras, end: Bool) throws -> String {
        let n = end ? "endnote" : "footnote"
        if let p = e.package.related(part, n + "s") { return p }
        let p = dir + n + "s.xml", q = "w:", W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        func sep(_ id: String, _ t: String, _ el: String) -> XNode { XNode(q + n, [(q + "type", t), (q + "id", id)], [XNode(q + "p", [], [XNode(q + "r", [], [XNode(q + el)])])]) }
        try e.package.zip.write(p, XDocument(root: XNode(q + n + "s", [("xmlns:w", W), ("xmlns:r", Self.R)], [sep("-1", "separator", "separator"), sep("0", "continuationSeparator", "continuationSeparator")])).data())
        try e.package.addRel(part, type: n + "s", target: p); try e.package.setContentType(p, "application/vnd.openxmlformats-officedocument.wordprocessingml.\(n)s+xml")
        return p
    }
    private func noteNode(_ q: String, _ n: String, _ id: String, _ t: String) -> XNode {
        XNode(q + n, [(q + "id", id)], t.components(separatedBy: "\n").enumerated().map { i, l in
            let ref = XNode(q + "r", [], [XNode(q + "rPr", [], [XNode(q + "vertAlign", [(q + "val", "superscript")])]), XNode(q + n + "Ref")])
            return XNode(q + "p", [], (i == 0 ? [ref] : []) + [XNode(q + "r", [], [XNode(q + "t", [("xml:space", "preserve")], [XNode(text: (i == 0 ? " " : "") + l)])])])
        })
    }
    func addNote(_ t: String, end: Bool) throws {
        var e = extras; let n = end ? "endnote" : "footnote", p = try notePart(&e, end: end); var x = try e.package.xml(p)
        let id = String((x.root.all(n).compactMap { $0.attr("id").flatMap(Int.init) }.max() ?? 0) + 1)
        x.root = x.root.with(children: x.root.children + [noteNode(x.root.prefix, n, id, t)]); try e.package.zip.write(p, x.data()); d.sync(e.package)
        var o = piece(Obj(.label(end ? "[미주]" : "[주]", w: 0, h: 0), XNode(w + n + "Reference", [(w + "id", id)]), inRun: true))
        o.props = d.patched(rPr: o.props, StylePatch(vert: 1)); model.insert(pieces: [o], attachment: e)
    }
    /// 본문에 나오는 차례대로.
    var notes: [(id: String, end: Bool, text: String, at: Pos)] {
        let e = extras; func texts(_ n: String) -> [String: String] {
            guard let p = e.package.related(part, n + "s"), let x = e.package.xmlIfPresent(p) else { return [:] }
            return Dictionary(x.root.all(n).compactMap { k in k.attr("id").map { ($0, k.all("p").map(\.allText).joined(separator: "\n").trimmingCharacters(in: .whitespaces)) } }, uniquingKeysWith: { a, _ in a })
        }
        let f = texts("footnote"), g = texts("endnote")
        return model.paths.flatMap { path -> [(id: String, end: Bool, text: String, at: Pos)] in
            var pos = 0, out: [(id: String, end: Bool, text: String, at: Pos)] = []
            for x in model.para(path)?.pieces ?? [] {
                if case .object(let o) = x.content, o.node.local.hasSuffix("noteReference"), let id = o.node.attr("id") { let end = o.node.local.hasPrefix("end"); out.append((id, end, (end ? g : f)[id] ?? "", Pos(path: path, offset: pos))) }
                pos += x.length
            }
            return out
        }
    }
    func setNote(_ id: String, end: Bool, _ t: String) throws {
        var e = extras; let n = end ? "endnote" : "footnote"; guard let p = e.package.related(part, n + "s") else { return }; var x = try e.package.xml(p)
        x.root = x.root.with(children: x.root.children.map { $0.local == n && $0.attr("id") == id ? noteNode(x.root.prefix, n, id, t) : $0 })
        try e.package.zip.write(p, x.data()); model.change(attachment: e) { _ in nil }
    }
    func removeNote(_ at: Pos) { model.change { b in b.edit(at.path) { l, i in if case .para(let p) = l[i] { l[i] = .para(p.replacing(at.offset..<(at.offset + 1), with: [])) } }; return at } }

    // MARK: 목차

    /// 제목 문단(단계, 글, 자리).
    var headings: [(level: Int, text: String, at: Path)] {
        let ids = Dictionary(d.headingIDs.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return model.blocks.enumerated().compactMap { i, b in
            guard case .para(let p) = b, let id = p.style.styleID, let k = ids[id] else { return nil }
            let t = p.string.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : (k, t, [i])
        }
    }
    private var tocAt: Int? { model.blocks.firstIndex { if case .table(let t) = $0, t.isContainer, let s = t.source ?? d.build([$0]).first { return s.first { $0.local == "docPartGallery" }?.attr("val") == "Table of Contents" }; return false } }
    var hasToc: Bool { tocAt != nil }
    /// 목차를 넣거나 새로 고친다. page(자리) = 그 제목이 있는 쪽.
    func toc(page number: (Path) -> Int) throws {
        let h = headings.filter { $0.level <= 3 }; guard !h.isEmpty else { throw fail("제목 스타일을 쓴 문단이 없습니다. 문단 모양에서 제목 1~3을 먼저 주십시오.") }
        let end = String(Int(room * 20))
        func run(_ k: XNode) -> XNode { XNode(w + "r", [], [k]) }
        func fld(_ t: String) -> XNode { run(XNode(w + "fldChar", [(w + "fldCharType", t)])) }
        var ps = [XNode(w + "p", [], [XNode(w + "pPr", [], [XNode(w + "spacing", [(w + "after", "120")])])] + [XNode(w + "r", [], [XNode(w + "rPr", [], [XNode(w + "b"), XNode(w + "sz", [(w + "val", "32")])]), XNode(w + "t", [], [XNode(text: "목차")])])])]
        for (i, x) in h.enumerated() {
            let pPr = XNode(w + "pPr", [], [XNode(w + "tabs", [], [XNode(w + "tab", [(w + "val", "right"), (w + "leader", "dot"), (w + "pos", end)])]), XNode(w + "ind", [(w + "left", String((x.level - 1) * 400))])])
            ps.append(XNode(w + "p", [], [pPr] + (i == 0 ? [fld("begin"), run(XNode(w + "instrText", [("xml:space", "preserve")], [XNode(text: " TOC \\o \"1-3\" \\h \\z \\u ")])), fld("separate")] : []) + textRuns("\(x.text)\t\(number(x.at))") + (i == h.count - 1 ? [fld("end")] : [])))
        }
        let sdt = XNode(w + "sdt", [], [XNode(w + "sdtPr", [], [XNode(w + "docPartObj", [], [XNode(w + "docPartGallery", [(w + "val", "Table of Contents")]), XNode(w + "docPartUnique")])]), XNode(w + "sdtContent", [], ps)])
        let made = d.blocks([sdt]), old = tocAt
        model.change { b in
            if let i = old { b.replaceSubrange(i...i, with: made); return nil }
            let i = model.focus.path[0]; b.insert(contentsOf: made, at: i); return Pos(path: [i + made.count], offset: 0)
        }
    }

    // MARK: 표지

    func cover(_ title: String, _ sub: String, _ who: String, _ date: String) {
        func p(_ t: String, size: Int, bold: Bool, before: Int, color: String = "auto") -> XNode {
            XNode(w + "p", [], [XNode(w + "pPr", [], [XNode(w + "spacing", [(w + "before", String(before)), (w + "after", "120")]), XNode(w + "jc", [(w + "val", "center")])])] + (t.isEmpty ? [] : textRuns(t, XNode(w + "rPr", [], (bold ? [XNode(w + "b")] : []) + [XNode(w + "color", [(w + "val", color)]), XNode(w + "sz", [(w + "val", String(size * 2))])]))))
        }
        let l = [p(title, size: 34, bold: true, before: 3600, color: "1F3864"), p(sub, size: 18, bold: false, before: 200, color: "595959"), p(who, size: 14, bold: false, before: 4200), p(date, size: 14, bold: false, before: 60),
                 XNode(w + "p", [], [XNode(w + "r", [], [XNode(w + "br", [(w + "type", "page")])])])]
        model.change { b in b.insert(contentsOf: d.blocks(l), at: 0); return Pos(path: [0], offset: 0) }
    }
}

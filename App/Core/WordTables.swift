import Foundation

extension XNode {
    func deep() -> XNode { let n = copy(); n.children = children.map { $0.deep() }; return n }
}

/// 워드 문서를 고치는 일들(표·삽입·쪽·변경 추적). 모두 되돌리기 한 번으로 돌아간다.
struct WordEditor {
    let model: TextEditorModel, d: WordDialect
    var w: String { d.w }
    var part: String { d.part }
    var extras: WordDocument.Extras {
        get { model.attachment as! WordDocument.Extras }
    }
    func fail(_ s: String) -> ZipError { ZipError(s) }

    // MARK: 표 — XML 로 고쳐서 다시 읽는다(테두리·스타일이 새로 계산된다)

    static let tcOrder = ["cnfStyle", "tcW", "gridSpan", "hMerge", "vMerge", "tcBorders", "shd", "noWrap", "tcMar", "textDirection", "tcFitText", "vAlign", "hideMark"]
    static let tblOrder = ["tblStyle", "tblpPr", "tblOverlap", "bidiVisual", "tblStyleRowBandSize", "tblStyleColBandSize", "tblW", "jc", "tblCellSpacing", "tblInd", "tblBorders", "shd", "tblLayout", "tblCellMar", "tblLook"]

    /// 고른 칸들의 네모: 행 범위와 격자 열 범위.
    struct Box { var rows: ClosedRange<Int>; var cols: Range<Int> }
    var table: (path: Path, t: Table)? {
        guard let s = model.tableSpot, case .table(let t)? = model.blocks.block(at: s.table) else { return nil }
        return (s.table, t)
    }
    private static func starts(_ r: TableRow) -> [Range<Int>] { var g = r.skipBefore; return r.cells.map { c in defer { g += c.span }; return g..<(g + c.span) } }
    var box: Box? {
        guard let (path, t) = table else { return nil }
        let (a, b) = model.ordered
        func at(_ p: Path) -> (Int, Range<Int>)? { guard p.starts(with: path), p.count > path.count + 2 else { return nil }; let r = p[path.count], c = p[path.count + 1]; return (r, Self.starts(t.rows[r])[c]) }
        guard let x = at(a.path) ?? at(b.path), let y = at(b.path) ?? at(a.path) else { return nil }
        return Box(rows: min(x.0, y.0)...max(x.0, y.0), cols: min(x.1.lowerBound, y.1.lowerBound)..<max(x.1.upperBound, y.1.upperBound))
    }
    /// f 가 표 원문의 복사본을 고친다. 돌려준 (행, 칸)에 커서를 둔다. false 를 받으면 표를 지운다.
    private func edit(_ f: (XNode, Box) throws -> (row: Int, cell: Int)?) throws {
        guard let (path, t) = table, let b = box else { throw fail("표 안에 커서를 두고 하십시오") }
        let n = d.build([.table(t)])[0].deep()
        let at = try f(n, b)
        model.change { l in
            l.edit(path) { k, i in
                if n.all("tr").isEmpty { k.remove(at: i); if k.isEmpty { k.append(.para(d.para(XNode(w + "p")))) } } else { k[i] = .table(d.table(from: n)) }
            }
            if n.all("tr").isEmpty { return l.paragraphPaths().last { $0.first! <= path[0] }.map { Pos(path: $0, offset: 0) } ?? Pos(path: l.paragraphPaths().first ?? [0], offset: 0) }
            guard let at else { return nil }
            let want = path + [at.row, at.cell]
            return l.paragraphPaths().first { $0.starts(with: want) }.map { Pos(path: $0, offset: 0) }
        }
    }
    private func tcPr(_ c: XNode, _ n: String, _ x: XNode?) {
        let old = c.child("tcPr") ?? XNode(w + "tcPr"), new = OOXMLText.put(old, n, x, order: Self.tcOrder)
        c.children = [new] + c.children.filter { $0.local != "tcPr" }
    }
    private func tblPr(_ t: XNode, _ n: String, _ x: XNode?) {
        let old = t.child("tblPr") ?? XNode(w + "tblPr"), new = OOXMLText.put(old, n, x, order: Self.tblOrder)
        t.children = [new] + t.children.filter { $0.local != "tblPr" }
    }
    private func trPr(_ r: XNode, _ n: String, _ x: XNode?) {
        let old = r.child("trPr") ?? XNode(w + "trPr"), new = old.with(children: old.children.filter { $0.local != n } + (x.map { [$0] } ?? []))
        r.children = r.children.filter { $0.local == "tblPrEx" } + (new.children.isEmpty ? [] : [new]) + r.children.filter { $0.local != "trPr" && $0.local != "tblPrEx" }
    }
    private func span(_ c: XNode) -> Int { max(1, c.child("tcPr")?.child("gridSpan")?.attr("val").flatMap(Int.init) ?? 1) }
    private func setSpan(_ c: XNode, _ n: Int) { tcPr(c, "gridSpan", n > 1 ? XNode(w + "gridSpan", [(w + "val", String(n))]) : nil) }
    private func vmerge(_ c: XNode) -> Int { guard let v = c.child("tcPr")?.child("vMerge") else { return 0 }; return v.attr("val") == "restart" ? 1 : 2 }
    private func setMerge(_ c: XNode, _ k: Int) { tcPr(c, "vMerge", k == 0 ? nil : XNode(w + "vMerge", k == 1 ? [(w + "val", "restart")] : [])) }
    private func places(_ r: XNode) -> [(XNode, Range<Int>)] {
        var g = r.child("trPr")?.child("gridBefore")?.attr("val").flatMap(Int.init) ?? 0
        return r.all("tc").map { c in let s = span(c); defer { g += s }; return (c, g..<(g + s)) }
    }
    private func grid(_ t: XNode) -> [Double] { t.child("tblGrid")?.all("gridCol").map { $0.attr("w").flatMap(Double.init) ?? 1200 } ?? [] }
    /// 격자를 새로 적고 칸 너비를 맞춘다(twip).
    private func setGrid(_ t: XNode, _ g: [Double]) {
        let n = XNode(w + "tblGrid", [], g.map { XNode(w + "gridCol", [(w + "w", String(Int($0.rounded())))]) })
        t.children = t.children.filter { $0.local != "tblGrid" }
        t.children.insert(n, at: (t.children.firstIndex { $0.local == "tblPr" } ?? -1) + 1)
        for r in t.all("tr") { for (c, x) in places(r) where x.upperBound <= g.count { tcPr(c, "tcW", XNode(w + "tcW", [(w + "w", String(Int(g[x].reduce(0, +).rounded()))), (w + "type", "dxa")])) } }
    }
    /// 내용을 비운 같은 모양의 칸.
    private func empty(_ c: XNode) -> XNode {
        let p = c.children.first { $0.local == "p" }, pPr = p?.child("pPr"), n = XNode(w + "p", [], pPr.map { [$0] } ?? [])
        return XNode(c.name, c.attrs.map { ($0.name, $0.value) }, (c.child("tcPr").map { [$0.deep()] } ?? []) + [n])
    }

    func insertRows(above: Bool) throws {
        try edit { t, b in
            let rows = t.all("tr"), at = above ? b.rows.lowerBound : b.rows.upperBound, model = rows[at], next = above ? model : rows.indices.contains(at + 1) ? rows[at + 1] : nil
            for _ in b.rows {
                let r = XNode(model.name, model.attrs.filter { !["paraId", "textId"].contains(XNode.localName($0.name)) }.map { ($0.name, $0.value) }, (model.child("trPr").map { [$0.deep()] } ?? []))
                trPr(r, "tblHeader", nil)
                for (c, x) in places(model) {
                    let e = empty(c)
                    // 세로로 합친 칸의 한가운데에 끼면 이어진 칸으로 둔다.
                    let inside = next.map { places($0).contains { $0.1.lowerBound == x.lowerBound && vmerge($0.0) == 2 } } ?? false
                    setMerge(e, inside ? 2 : 0); r.children.append(e)
                }
                let i = t.children.firstIndex { $0 === rows[at] }!; t.children.insert(r, at: above ? i : i + 1)
            }
            return (above ? at : at + 1, 0)
        }
    }
    func deleteRows() throws {
        try edit { t, b in
            let rows = t.all("tr")
            // 지우는 줄에서 시작한 세로 합침은 남는 줄로 넘긴다.
            if rows.indices.contains(b.rows.upperBound + 1) {
                for (c, x) in places(rows[b.rows.upperBound + 1]) where vmerge(c) == 2 {
                    let k = places(rows[b.rows.lowerBound]).first { $0.1.lowerBound == x.lowerBound }.map { vmerge($0.0) } ?? 0
                    if k != 2 { setMerge(c, 1) }
                }
            }
            t.children.removeAll { n in rows[b.rows].contains { $0 === n } }
            return (max(0, min(b.rows.lowerBound, rows.count - b.rows.count - 1)), 0)
        }
    }
    func insertCols(left: Bool) throws {
        try edit { t, b in
            var g = grid(t); let at = left ? b.cols.lowerBound : b.cols.upperBound, n = b.cols.count
            let old = g.reduce(0, +), add = Array(repeating: b.cols.map { g.indices.contains($0) ? g[$0] : 1200 }.reduce(0, +) / Double(n), count: n)
            var cell = 0
            for (ri, r) in t.all("tr").enumerated() {
                let l = places(r)
                if let (c, x) = l.first(where: { $0.1.lowerBound < at && $0.1.upperBound > at }) { setSpan(c, x.count + n); continue }
                let near = left ? l.first { $0.1.lowerBound == at } ?? l.last : l.last { $0.1.upperBound == at } ?? l.last
                guard let near else { continue }
                let i = r.children.firstIndex { $0 === near.0 }!, new = (0..<n).map { _ -> XNode in let e = empty(near.0); setSpan(e, 1); setMerge(e, 0); return e }
                r.children.insert(contentsOf: new, at: left && near.1.lowerBound == at ? i : i + 1)
                if ri == b.rows.lowerBound { cell = r.all("tc").firstIndex { $0 === new[0] } ?? 0 }
            }
            g.insert(contentsOf: add, at: min(at, g.count))
            let k = old / max(1, g.reduce(0, +)); setGrid(t, g.map { $0 * k })
            return (b.rows.lowerBound, cell)
        }
    }
    func deleteCols() throws {
        try edit { t, b in
            var g = grid(t)
            for r in t.all("tr") {
                for (c, x) in places(r) {
                    let over = x.clamped(to: b.cols).count
                    guard over > 0 else { continue }
                    if over == x.count { r.children.removeAll { $0 === c } } else { setSpan(c, x.count - over) }
                }
                if r.all("tc").isEmpty { t.children.removeAll { $0 === r } }
            }
            g.removeSubrange(b.cols.clamped(to: 0..<g.count)); if !t.all("tr").isEmpty { setGrid(t, g) }
            let rows = t.all("tr"); guard !rows.isEmpty else { return nil }
            let r = min(b.rows.lowerBound, rows.count - 1)
            return (r, max(0, min(places(rows[r]).firstIndex { $0.1.upperBound > b.cols.lowerBound } ?? 99, rows[r].all("tc").count - 1)))
        }
    }
    func deleteTable() throws { try edit { t, _ in t.children.removeAll { $0.local == "tr" }; return nil } }

    func merge() throws {
        try edit { t, b in
            let rows = t.all("tr"); guard b.rows.count > 1 || b.cols.count > 1 else { throw fail("합칠 칸을 여러 개 고르십시오 (Shift + 방향키)") }
            // 합친 칸에 걸치면 범위를 넓힌다.
            var cols = b.cols
            for r in rows[b.rows] { for (_, x) in places(r) where x.overlaps(cols) { cols = min(cols.lowerBound, x.lowerBound)..<max(cols.upperBound, x.upperBound) } }
            var kept: [XNode] = [], first: XNode?, at = 0
            for (k, r) in rows[b.rows].enumerated() {
                let l = places(r).filter { cols.contains($0.1.lowerBound) }; guard let head = l.first?.0 else { continue }
                for (c, _) in l where vmerge(c) != 2 { kept += c.children.filter { n in n.kind == .element && n.local != "tcPr" && !(n.local == "p" && n.first { ["r", "hyperlink", "sdt"].contains($0.local) } == nil) } }
                for (c, _) in l.dropFirst() { r.children.removeAll { $0 === c } }
                setSpan(head, cols.count); setMerge(head, b.rows.count == 1 ? 0 : k == 0 ? 1 : 2)
                if k == 0 { first = head; at = r.all("tc").firstIndex { $0 === head } ?? 0 } else { head.children = (head.child("tcPr").map { [$0] } ?? []) + [XNode(w + "p")] }
            }
            if let f = first, !kept.isEmpty { if kept.last?.local != "p" { kept.append(XNode(w + "p")) }; f.children = (f.child("tcPr").map { [$0] } ?? []) + kept }
            setGrid(t, grid(t))
            return (b.rows.lowerBound, at)
        }
    }
    /// 합친 칸이면 도로 나누고, 아니면 rows × cols 로 나눈다.
    func split(rows n: Int, cols m: Int) throws {
        try edit { t, b in
            let rows = t.all("tr"), r0 = b.rows.lowerBound
            guard let (c, x) = places(rows[r0]).first(where: { $0.1.contains(b.cols.lowerBound) }) else { return nil }
            if x.count > 1 || vmerge(c) == 1 {
                var r = r0
                repeat {
                    guard let (k, y) = places(rows[r]).first(where: { $0.1.lowerBound == x.lowerBound }) else { break }
                    let i = rows[r].children.firstIndex { $0 === k }!
                    setSpan(k, 1); setMerge(k, 0); rows[r].children.insert(contentsOf: (1..<max(1, y.count)).map { _ in empty(k) }, at: i + 1)
                    r += 1
                } while vmerge(c) != 0 && false || r < rows.count && places(rows[r]).contains { $0.1.lowerBound == x.lowerBound && vmerge($0.0) == 2 }
                setGrid(t, grid(t)); return (r0, rows[r0].all("tc").firstIndex { $0 === c } ?? 0)
            }
            if m > 1 {
                var g = grid(t); let w0 = g[x.lowerBound]
                g.replaceSubrange(x.lowerBound...x.lowerBound, with: Array(repeating: w0 / Double(m), count: m))
                for (ri, r) in rows.enumerated() {
                    guard let (k, y) = places(r).first(where: { $0.1.contains(x.lowerBound) }) else { continue }
                    if ri == r0 { let i = r.children.firstIndex { $0 === k }!; r.children.insert(contentsOf: (1..<m).map { _ in empty(k) }, at: i + 1) } else { setSpan(k, y.count + m - 1) }
                }
                setGrid(t, g)
            }
            if n > 1 {
                let parts = places(rows[r0]).filter { $0.1.lowerBound >= x.lowerBound && $0.1.lowerBound < x.lowerBound + m }.map(\.0)
                for _ in 1..<n {
                    let r = XNode(rows[r0].name, [], [])
                    for (k, _) in places(rows[r0]) { let e = empty(k); if !parts.contains(where: { $0 === k }) { setMerge(e, 2) }; r.children.append(e) }
                    t.children.insert(r, at: t.children.firstIndex { $0 === rows[r0] }! + 1)
                }
                for (k, _) in places(rows[r0]) where !parts.contains(where: { $0 === k }) && vmerge(k) == 0 { setMerge(k, 1) }
            }
            return (r0, rows[r0].all("tc").firstIndex { $0 === c } ?? 0)
        }
    }
    private func each(_ f: @escaping (XNode) -> Void) throws { try edit { t, b in for r in t.all("tr")[b.rows] { for (c, x) in places(r) where x.overlaps(b.cols) { f(c) } }; return nil } }
    func shade(_ c: UInt32?) throws { try each { tcPr($0, "shd", c.map { XNode(w + "shd", [(w + "val", "clear"), (w + "color", "auto"), (w + "fill", Num.hex($0))]) }) } }
    func valign(_ v: String) throws { try each { tcPr($0, "vAlign", XNode(w + "vAlign", [(w + "val", v)])) } }
    func direction(_ v: String?) throws { try each { tcPr($0, "textDirection", v.map { XNode(w + "textDirection", [(w + "val", $0)]) }) } }
    /// sides: all·out·in·top·bottom·left·right. style nil = 지움.
    func borders(_ what: String, _ style: String?, width: Int = 4, color: UInt32 = 0) throws {
        try edit { t, b in
            for (ri, r) in t.all("tr").enumerated() where b.rows.contains(ri) {
                for (c, x) in places(r) where x.overlaps(b.cols) {
                    let edge = ["top": ri == b.rows.lowerBound, "bottom": ri == b.rows.upperBound, "left": x.lowerBound <= b.cols.lowerBound, "right": x.upperBound >= b.cols.upperBound]
                    var n = c.child("tcPr")?.child("tcBorders") ?? XNode(w + "tcBorders")
                    for s in ["top", "left", "bottom", "right"] where what == "all" || (what == "out" && edge[s]!) || (what == "in" && !edge[s]!) || (what == s && edge[s]!) {
                        n = OOXMLText.put(n, s, XNode(w + s, style == nil ? [(w + "val", "nil")] : [(w + "val", style!), (w + "sz", String(width)), (w + "space", "0"), (w + "color", color == 0 ? "auto" : Num.hex(color))]), order: ["top", "left", "bottom", "right"])
                    }
                    if !n.children.isEmpty { tcPr(c, "tcBorders", n) }
                }
            }
            return nil
        }
    }
    func rowHeight(_ pt: Double?) throws { try edit { t, b in for r in t.all("tr")[b.rows] { trPr(r, "trHeight", pt.map { XNode(w + "trHeight", [(w + "val", String(Int($0 * 20))), (w + "hRule", "atLeast")]) }) }; return nil } }
    func colWidth(_ pt: Double) throws { try edit { t, b in var g = grid(t); for i in b.cols where g.indices.contains(i) { g[i] = pt * 20 }; setGrid(t, g); fixed(t); return nil } }
    private func fixed(_ t: XNode) { tblPr(t, "tblLayout", XNode(w + "tblLayout", [(w + "type", "fixed")])) }
    func evenCols() throws { try edit { t, b in var g = grid(t); let a = b.cols.count > 1 ? b.cols : 0..<g.count, m = g[a].reduce(0, +) / Double(a.count); for i in a { g[i] = m }; setGrid(t, g); return nil } }
    /// 내용에 맞추기(글자 수로 어림) · 쪽 너비에 맞추기.
    func autofit(content: Bool, page: Double) throws {
        try edit { t, _ in
            var g = grid(t)
            if content {
                var need = g.map { _ in 500.0 }
                for r in t.all("tr") { for (c, x) in places(r) where x.count == 1 && need.indices.contains(x.lowerBound) {
                    let m = c.all("p").map { p in p.allText.unicodeScalars.reduce(0.0) { $0 + ($1.value > 0x1100 ? 200 : 110) } }.max() ?? 0
                    need[x.lowerBound] = max(need[x.lowerBound], m + 260)
                } }
                let s = need.reduce(0, +); g = s > page * 20 ? need.map { $0 * page * 20 / s } : need
                tblPr(t, "tblW", XNode(w + "tblW", [(w + "w", "0"), (w + "type", "auto")]))
            } else {
                let s = max(1, g.reduce(0, +)); g = g.map { $0 * page * 20 / s }
                tblPr(t, "tblW", XNode(w + "tblW", [(w + "w", "5000"), (w + "type", "pct")]))
            }
            tblPr(t, "tblLayout", nil); setGrid(t, g); return nil
        }
    }
    func headerRows(_ on: Bool) throws { try edit { t, b in for (i, r) in t.all("tr").enumerated() { trPr(r, "tblHeader", on && i <= b.rows.upperBound ? XNode(w + "tblHeader") : nil) }; return nil } }
    var hasHeaderRow: Bool { table?.t.rows.first?.lead.contains { $0.local == "trPr" && $0.child("tblHeader") != nil } ?? false }
    func alignTable(_ a: String) throws { try edit { t, _ in tblPr(t, "jc", XNode(w + "jc", [(w + "val", a)])); return nil } }

    /// 표 스타일. 문서에 없는 기본 스타일은 만들어 넣는다.
    static let looks: [(name: String, id: String, color: UInt32)] = [("파랑 머리줄", "TvBlue", 0x4472C4), ("주황 머리줄", "TvOrange", 0xED7D31), ("초록 머리줄", "TvGreen", 0x70AD47), ("회색 머리줄", "TvGray", 0x7F7F7F), ("진한 남색", "TvNavy", 0x1F3864)]
    func tableStyle(_ id: String) throws {
        var e = extras
        if let l = Self.looks.first(where: { $0.id == id }), d.styles[id] == nil { try addStyleNode(&e.package, Self.lookNode(w, l)) ; d.sync(e.package) }
        guard let (path, t) = table else { throw fail("표 안에 커서를 두고 하십시오") }
        let n = d.build([.table(t)])[0].deep()
        tblPr(n, "tblStyle", XNode(w + "tblStyle", [(w + "val", id)])); tblPr(n, "tblBorders", nil)
        tblPr(n, "tblLook", XNode(w + "tblLook", [(w + "val", "04A0"), (w + "firstRow", "1"), (w + "lastRow", "0"), (w + "firstColumn", "1"), (w + "lastColumn", "0"), (w + "noHBand", "0"), (w + "noVBand", "1")]))
        for r in n.all("tr") { for c in r.all("tc") { tcPr(c, "tcBorders", nil); tcPr(c, "shd", nil) } }
        model.change(attachment: e) { l in l.edit(path) { k, i in k[i] = .table(d.table(from: n)) }; return nil }
    }
    private static func lookNode(_ w: String, _ l: (name: String, id: String, color: UInt32)) -> XNode {
        func v(_ n: String, _ x: String) -> XNode { XNode(w + n, [(w + "val", x)]) }
        func shd(_ c: UInt32) -> XNode { XNode(w + "shd", [(w + "val", "clear"), (w + "color", "auto"), (w + "fill", Num.hex(c))]) }
        let light = [16, 8, 0].reduce(UInt32(0)) { r, s in let a = Double(l.color >> UInt32(s) & 255); return r | UInt32(a + (255 - a) * 0.82) << UInt32(s) }
        let edge = ["top", "left", "bottom", "right", "insideH", "insideV"].map { XNode(w + $0, [(w + "val", "single"), (w + "sz", "4"), (w + "space", "0"), (w + "color", Num.hex(l.color))]) }
        func cond(_ t: String, _ k: [XNode]) -> XNode { XNode(w + "tblStylePr", [(w + "type", t)], k) }
        let bold = XNode(w + "rPr", [], [XNode(w + "b")])
        return XNode(w + "style", [(w + "type", "table"), (w + "customStyle", "1"), (w + "styleId", l.id)], [
            v("name", l.name), XNode(w + "tblPr", [], [v("tblStyleRowBandSize", "1"), v("tblStyleColBandSize", "1"), XNode(w + "tblBorders", [], edge),
                XNode(w + "tblCellMar", [], ["left", "right"].map { XNode(w + $0, [(w + "w", "108"), (w + "type", "dxa")]) })]),
            cond("firstRow", [XNode(w + "rPr", [], [XNode(w + "b"), XNode(w + "color", [(w + "val", "FFFFFF")])]), XNode(w + "tcPr", [], [shd(l.color)])]),
            cond("firstCol", [bold]), cond("band1Horz", [XNode(w + "tcPr", [], [shd(light)])])])
    }

    /// 이 열로 줄 정렬. 첫 줄은 제목으로 둔다.
    func sortRows(desc: Bool) throws {
        try edit { t, b in
            let rows = t.all("tr"); guard rows.count > 2 else { throw fail("정렬할 줄이 없습니다") }
            guard !rows.contains(where: { $0.all("tc").contains { vmerge($0) != 0 } }) else { throw fail("세로로 합친 칸이 있는 표는 정렬할 수 없습니다") }
            func key(_ r: XNode) -> String { places(r).first { $0.1.contains(b.cols.lowerBound) }?.0.allText ?? "" }
            let body = rows.dropFirst().enumerated().sorted { x, y in
                let r = Self.compare(key(x.element), key(y.element)); return r == .orderedSame ? x.offset < y.offset : (r == .orderedAscending) != desc
            }.map(\.element)
            let first = t.children.firstIndex { $0 === rows[1] }!
            t.children.removeAll { n in rows.dropFirst().contains { $0 === n } }; t.children.insert(contentsOf: body, at: first)
            return (b.rows.lowerBound, 0)
        }
    }
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " ₩$%원"))) }
        if let x = num(a), let y = num(b) { return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame }
        return a.localizedStandardCompare(b)
    }
    /// 위(또는 왼쪽) 칸들의 합계·평균·개수를 계산해 필드로 넣는다.
    func formula(_ f: String, above: Bool) throws {
        guard let (_, t) = table, let b = box, let s = model.tableSpot else { throw fail("표 안에 커서를 두고 하십시오") }
        func value(_ c: TableCell) -> Double? { let x = c.blocks.compactMap { $0.para?.string }.joined().replacingOccurrences(of: ",", with: ""); return Double(x.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.-").inverted)) }
        var v: [Double] = []
        if above { for r in t.rows[..<s.row] { if let i = Self.starts(r).firstIndex(where: { $0.contains(b.cols.lowerBound) }), let x = value(r.cells[i]) { v.append(x) } } } else { v = t.rows[s.row].cells[..<s.cell].compactMap(value) }
        guard !v.isEmpty else { throw fail("계산할 숫자가 없습니다") }
        let r: Double; switch f { case "AVERAGE": r = v.reduce(0, +) / Double(v.count); case "COUNT": r = Double(v.count); case "MAX": r = v.max()!; case "MIN": r = v.min()!; default: r = v.reduce(0, +) }
        let n = NumberFormatter(); n.numberStyle = .decimal; n.maximumFractionDigits = 2; n.locale = Locale(identifier: "ko_KR")
        insertField("=\(f)(\(above ? "ABOVE" : "LEFT"))", n.string(from: NSNumber(value: r)) ?? "\(r)")
    }
    func toText() throws {
        guard let (path, t) = table else { throw fail("표 안에 커서를 두고 하십시오") }
        let lines = t.rows.map { r in r.cells.map { c in c.blocks.compactMap { $0.para?.string }.joined(separator: " ") }.joined(separator: "\t") }
        model.change { l in
            l.edit(path) { k, i in k.replaceSubrange(i...i, with: lines.map { s in .para(d.para(XNode(w + "p", [], textRuns(s)))) }) }
            return Pos(path: path, offset: 0)
        }
    }
    func fromText(_ sep: String) throws {
        let l = model.selectedRanges().map(\.0); guard let a = l.first, l.allSatisfy({ $0.count == a.count && $0.dropLast() == a.dropLast() }) else { throw fail("표로 만들 문단들을 고르십시오") }
        let data = l.map { (model.para($0)?.string ?? "").components(separatedBy: sep) }, n = data.map(\.count).max() ?? 1, p = page
        guard case .table(let made) = d.makeTable(rows: data.count, cols: n, width: p.w - p.left - p.right) else { return }
        let x = d.build([.table(made)])[0].deep()
        for (r, row) in x.all("tr").enumerated() { for (c, cell) in row.all("tc").enumerated() where c < data[r].count { cell.children = cell.children.map { $0.local == "p" ? XNode(w + "p", [], textRuns(data[r][c])) : $0 } } }
        model.change { b in b.edit(a) { k, i in k.replaceSubrange(i...(i + l.count - 1), with: [.table(d.table(from: x))]); if i + 1 >= k.count || k[i + 1].para == nil { k.insert(.para(d.para(XNode(w + "p"))), at: i + 1) } }; return Pos(path: a + [0, 0, 0], offset: 0) }
    }
    /// 탭이 든 글 → 글줄.
    func textRuns(_ s: String, _ rPr: XNode? = nil) -> [XNode] {
        s.components(separatedBy: "\t").enumerated().flatMap { i, t in
            (i > 0 ? [XNode(w + "r", [], (rPr.map { [$0] } ?? []) + [XNode(w + "tab")])] : []) + (t.isEmpty ? [] : [XNode(w + "r", [], (rPr.map { [$0] } ?? []) + [XNode(w + "t", [("xml:space", "preserve")], [XNode(text: t)])])])
        }
    }

    // MARK: 문단 정렬(가나다순)

    func sortParas(desc: Bool) throws {
        let l = model.selectedRanges().map(\.0); guard l.count > 1, let a = l.first, l.allSatisfy({ $0.dropLast() == a.dropLast() }), l.last!.last! - a.last! == l.count - 1 else { throw fail("정렬할 문단을 두 개 이상 고르십시오") }
        let ps = l.compactMap { model.para($0) }.enumerated().sorted { x, y in let r = Self.compare(x.element.string, y.element.string); return r == .orderedSame ? x.offset < y.offset : (r == .orderedAscending) != desc }.map(\.element)
        model.change { b in b.edit(a) { k, i in k.replaceSubrange(i...(i + l.count - 1), with: ps.map { .para($0) }) }; return nil }
    }

    /// 서식 붓: 고른 글에는 글자 모양만, 고르지 않았으면 문단 전체에 글자·문단 모양을.
    func paint(rPr: XNode?, pPr: XNode?) {
        let whole = !model.hasSelection, l = whole ? [(model.focus.path, 0..<(model.focusPara?.length ?? 0))] : model.selectedRanges()
        model.change { b in
            for (path, r) in l { b.edit(path) { k, i in
                guard case .para(let p) = k[i] else { return }
                let pp = whole ? pPr.map { $0.with(children: $0.children.filter { !["sectPr", "pPrChange"].contains($0.local) }) } : p.pPr, st = whole ? d.paraStyle(pPr: pp) : p.style
                let (up, right) = p.split(r.upperBound), (left, mid) = p.with(pieces: up).split(r.lowerBound)
                k[i] = .para(Para(shell: p.shell, pPr: pp, pieces: left + mid.map { x in var q = x; q.props = rPr; q.style = d.charStyle(rPr: rPr, in: st); q.style.link = x.style.link; q.style.tracked = x.style.tracked; return q } + right, tail: p.tail, style: st))
            } }
            return nil
        }
    }

    // MARK: 스타일

    func addStyleNode(_ p: inout OfficePackage, _ n: XNode) throws {
        guard let part = d.stylesPart, var x = p.xmlIfPresent(part) else { throw fail("이 문서에는 스타일 부분이 없습니다") }
        x.root = x.root.with(children: x.root.children.filter { !($0.local == "style" && $0.attr("styleId") == n.attr("styleId")) } + [n]); try p.zip.write(part, x.data())
    }
    private func styleBody(_ p: Para) -> [XNode] {
        // 문단 자신과 첫 글자에 직접 준 서식을 스타일로 옮긴다.
        let r = p.pieces.first { if case .text = $0.content { return true }; return false }?.props
        let pp = p.pPr.map { $0.with(children: $0.children.filter { !["pStyle", "rPr", "sectPr", "numPr", "pPrChange"].contains($0.local) }) }, rr = r.map { $0.with(children: $0.children.filter { $0.local != "rStyle" }) }
        return [pp, rr].compactMap { $0 }.filter { !$0.children.isEmpty }.map { $0.deep() }
    }
    /// 커서가 있는 문단의 모양으로 새 스타일.
    func makeStyle(_ name: String) throws {
        guard let p = model.focusPara else { return }
        guard !name.isEmpty, !d.styles.values.contains(where: { $0.child("name")?.attr("val")?.lowercased() == name.lowercased() }) else { throw fail("이름이 비었거나 이미 있는 스타일입니다") }
        var id = "", k = 1; repeat { id = "Custom\(k)"; k += 1 } while d.styles[id] != nil
        var e = extras; let base = p.style.styleID ?? d.defaultPara
        try addStyleNode(&e.package, XNode(w + "style", [(w + "type", "paragraph"), (w + "customStyle", "1"), (w + "styleId", id)], [XNode(w + "name", [(w + "val", name)])] + (base.map { [XNode(w + "basedOn", [(w + "val", $0)])] } ?? []) + [XNode(w + "qFormat")] + styleBody(p)))
        d.sync(e.package)
        restyle(e, only: { $0 === p }, clearRuns: false) { _ in var q = ParaPatch(styleID: .some(id)); q.clear = true; return q }
    }
    /// 이 스타일을 커서가 있는 문단의 모양으로 고친다. 같은 스타일의 문단이 모두 따라 바뀐다.
    func updateStyle() throws {
        guard let p = model.focusPara, let id = p.style.styleID ?? d.defaultPara, let old = d.styles[id] else { throw fail("고칠 스타일이 없습니다") }
        var e = extras; let add = styleBody(p); guard !add.isEmpty else { throw fail("이 문단에는 스타일과 다른 서식이 없습니다") }
        var n = old.deep()
        for x in add {
            let order = x.local == "rPr" ? WordDialect.rOrder : WordDialect.pOrder
            var cur = n.child(x.local) ?? XNode(x.name)
            for c in x.elements { cur = OOXMLText.put(cur, c.local, c, order: order) }
            n = OOXMLText.put(n, x.local, cur, order: ["name", "aliases", "basedOn", "next", "link", "autoRedefine", "hidden", "uiPriority", "semiHidden", "unhideWhenUsed", "qFormat", "locked", "personal", "personalCompose", "personalReply", "rsid", "pPr", "rPr", "tblPr", "trPr", "tcPr", "tblStylePr"])
        }
        try addStyleNode(&e.package, n); d.sync(e.package)
        restyle(e, only: { $0 === p }, clearRuns: true) { _ in var q = ParaPatch(styleID: .some(id == d.defaultPara ? nil : id)); q.clear = true; return q }
    }
    /// 스타일이 바뀐 뒤 모든 문단의 모양을 다시 계산한다.
    private func restyle(_ e: WordDocument.Extras, only: @escaping (Para) -> Bool, clearRuns: Bool, _ patch: @escaping (Para) -> ParaPatch) {
        model.change(attachment: e) { b in
            for path in b.paragraphPaths() {
                b.edit(path) { l, i in
                    guard case .para(let p) = l[i] else { return }
                    let me = only(p), pPr = me ? d.patched(pPr: p.pPr, patch(p), current: p.style) : p.pPr, st = d.paraStyle(pPr: pPr)
                    let ps = p.pieces.map { x -> Piece in var q = x; if me, clearRuns { q.props = nil }; q.style = d.charStyle(rPr: q.props, in: st); q.style.tracked = x.style.tracked; q.style.link = x.style.link; return q }
                    l[i] = .para(Para(shell: p.shell, pPr: pPr, pieces: ps, tail: p.tail, style: st, source: me ? nil : p.source))
                }
            }
            return nil
        }
    }
}

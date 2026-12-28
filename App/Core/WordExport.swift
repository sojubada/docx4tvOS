import Foundation

/// 다른 형식으로 내보내기: 글(txt)·웹(html)·RTF. 글·글자 모양·표·그림까지.
enum WordExport {
    static func text(_ b: [Block], _ labels: [Path: String], _ prefix: Path = []) -> String {
        b.enumerated().compactMap { i, x -> String? in
            switch x {
            case .para(let p): return (labels[prefix + [i]].map { $0 + " " } ?? "") + p.string.replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{FFFC}", with: "")
            case .table(let t):
                if t.isContainer { return text(t.rows[0].cells[0].blocks, labels, prefix + [i, 0, 0]) }
                return t.rows.enumerated().map { r, row in row.cells.enumerated().map { c, k in text(k.blocks, labels, prefix + [i, r, c]).replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t") }.joined(separator: "\n")
            case .other: return nil
            }
        }.joined(separator: "\n")
    }

    static func escape(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    static func html(_ b: [Block], _ d: WordDialect, _ pkg: OfficePackage, title: String) -> Data {
        let labels = d.labels(b)
        func css(_ s: CharStyle, base: CharStyle) -> String {
            var l: [String] = []
            if s.bold { l.append("font-weight:bold") }; if s.italic { l.append("font-style:italic") }
            let deco = (s.underline ? ["underline"] : []) + (s.strike ? ["line-through"] : []); if !deco.isEmpty { l.append("text-decoration:" + deco.joined(separator: " ")) }
            if s.size != base.size { l.append("font-size:\(s.size)pt") }; if let c = s.color { l.append("color:#" + Num.hex(c)) }; if let h = s.highlight { l.append("background:#" + Num.hex(h)) }
            if let f = s.font { l.append("font-family:'\(f.replacingOccurrences(of: "'", with: ""))'") }; if s.vert != 0 { l.append("vertical-align:" + (s.vert > 0 ? "super" : "sub") + ";font-size:70%") }
            return l.joined(separator: ";")
        }
        func para(_ p: Para, _ label: String?) -> String {
            let level = d.headingIDs.first { $0.value == p.style.styleID }?.key, tag = level.map { "h\(min(6, $0))" } ?? "p"
            var st = ["margin:\(p.style.before)pt 0 \(p.style.after)pt \(p.style.left)pt"]
            let al: [Align: String] = [.center: "center", .right: "right", .justify: "justify", .distribute: "justify"]; if let a = al[p.style.align] { st.append("text-align:" + a) }
            if p.style.first != 0 { st.append("text-indent:\(p.style.first)pt") }; if case .multiple(let k) = p.style.line, k != 1 { st.append("line-height:\(k * 1.3)") }; if let f = p.style.fill { st.append("background:#" + Num.hex(f)) }
            st.append("font-size:\(p.style.base.size)pt")
            var out = "<\(tag) style=\"\(escape(st.joined(separator: ";")))\">" + (label.map { escape($0) + "&nbsp; " } ?? "")
            for x in p.pieces {
                switch x.content {
                case .text(let t):
                    let c = css(x.style, base: p.style.base), body = escape(t).replacingOccurrences(of: "  ", with: " &nbsp;")
                    var h = c.isEmpty ? body : "<span style=\"\(escape(c))\">\(body)</span>"
                    if let a = x.wraps.last(where: { $0.local == "hyperlink" }), let u = a.prefixedAttr("id").flatMap({ d.rels[$0] }), u.external, u.target.range(of: "^(https?|mailto):", options: .regularExpression) != nil { h = "<a href=\"\(escape(u.target))\">\(h)</a>" }
                    out += h
                case .object(let o):
                    switch o.kind {
                    case .tab: out += "&emsp;"
                    case .lineBreak: out += "<br>"
                    case .image(let part, let w, let h):
                        if let data = try? pkg.zip.read(part) { let e = (part as NSString).pathExtension.lowercased(); out += "<img style=\"width:\(w)pt;height:\(h)pt\" src=\"data:image/\(e == "jpg" ? "jpeg" : e);base64,\(data.base64EncodedString())\">" }
                    case .label(let s, _, _): out += escape(s)
                    case .shape(let s, _, _): out += "<span style=\"border:1px solid #888;padding:4px\">\(escape(s.text))</span>"
                    case .chart: out += "[차트]"
                    default: break
                    }
                }
            }
            return out + (p.length == 0 ? "&nbsp;" : "") + "</\(tag)>"
        }
        func walk(_ l: [Block], _ prefix: Path) -> String {
            l.enumerated().map { i, x -> String in
                switch x {
                case .para(let p): return para(p, labels[prefix + [i]])
                case .table(let t):
                    if t.isContainer { return walk(t.rows[0].cells[0].blocks, prefix + [i, 0, 0]) }
                    var s = "<table style=\"border-collapse:collapse;margin:6pt 0\">"
                    for (r, row) in t.rows.enumerated() {
                        s += "<tr>"
                        for (c, k) in row.cells.enumerated() where k.merge != .cont {
                            var down = 1; if k.merge == .start { while r + down < t.rows.count, t.rows[r + down].cells.indices.contains(c), t.rows[r + down].cells[c].merge == .cont { down += 1 } }
                            func e(_ n: String, _ v: CellEdge) -> String { v.width > 0 ? "border-\(n):\(v.width)pt solid #\(Num.hex(v.color));" : "" }
                            s += "<td" + (k.span > 1 ? " colspan=\(k.span)" : "") + (down > 1 ? " rowspan=\(down)" : "") + " style=\"padding:2pt 5pt;" + e("top", k.borders.top) + e("left", k.borders.left) + e("bottom", k.borders.bottom) + e("right", k.borders.right) + (k.fill.map { "background:#" + Num.hex($0) } ?? "") + "\">" + walk(k.blocks, prefix + [i, r, c]) + "</td>"
                        }
                        s += "</tr>"
                    }
                    return s + "</table>"
                case .other: return ""
                }
            }.joined(separator: "\n")
        }
        return Data("<!DOCTYPE html>\n<html lang=\"ko\"><head><meta charset=\"utf-8\"><title>\(escape(title))</title></head>\n<body style=\"max-width:720px;margin:24px auto;font-family:'맑은 고딕',sans-serif\">\n\(walk(b, []))\n</body></html>\n".utf8)
    }

    static func rtf(_ b: [Block], _ labels: [Path: String]) -> Data {
        var colors: [UInt32] = []
        func color(_ c: UInt32) -> Int { if let i = colors.firstIndex(of: c) { return i + 1 }; colors.append(c); return colors.count }
        func esc(_ t: String) -> String {
            var s = ""
            for u in t.utf16 { switch u { case 0x5C: s += "\\\\"; case 0x7B: s += "\\{"; case 0x7D: s += "\\}"; case 0x20...0x7E: s.unicodeScalars.append(UnicodeScalar(UInt8(u))); default: s += "\\u\(Int16(bitPattern: u))?" } }
            return s
        }
        func runs(_ p: Para, _ label: String?) -> String {
            var s = label.map { esc($0) + "\\tab " } ?? ""
            for x in p.pieces {
                let c = x.style
                switch x.content {
                case .text(let t):
                    s += "{\\fs\(Int(c.size * 2))" + (c.bold ? "\\b" : "") + (c.italic ? "\\i" : "") + (c.underline ? "\\ul" : "") + (c.strike ? "\\strike" : "") + (c.vert > 0 ? "\\super" : c.vert < 0 ? "\\sub" : "") + (c.color.map { "\\cf\(color($0))" } ?? "") + (c.highlight.map { "\\highlight\(color($0))" } ?? "") + " " + esc(t) + "}"
                case .object(let o): switch o.kind { case .tab: s += "\\tab "; case .lineBreak: s += "\\line "; case .pageBreak: s += "\\page "; case .label(let t, _, _): s += esc(t); case .shape(let k, _, _): s += esc(k.text); default: break }
                }
            }
            return s
        }
        func form(_ p: Para) -> String { "\\pard" + ([.center: "\\qc", .right: "\\qr", .justify: "\\qj", .distribute: "\\qd"][p.style.align] ?? "\\ql") + "\\li\(Int(p.style.left * 20))\\fi\(Int(p.style.first * 20))\\sb\(Int(p.style.before * 20))\\sa\(Int(p.style.after * 20)) " }
        func walk(_ l: [Block], _ prefix: Path) -> String {
            l.enumerated().map { i, x -> String in
                switch x {
                case .para(let p): return form(p) + runs(p, labels[prefix + [i]]) + "\\par\n"
                case .table(let t):
                    if t.isContainer { return walk(t.rows[0].cells[0].blocks, prefix + [i, 0, 0]) }
                    return t.rows.enumerated().map { r, row in
                        var s = "\\trowd\\trgaph108", at = 0.0, col = row.skipBefore
                        for k in row.cells { at += t.grid[min(col, t.grid.count)..<min(t.grid.count, col + k.span)].reduce(0, +); col += k.span; s += (k.merge == .start ? "\\clvmgf" : k.merge == .cont ? "\\clvmrg" : "") + "\\clbrdrt\\brdrs\\clbrdrl\\brdrs\\clbrdrb\\brdrs\\clbrdrr\\brdrs\\cellx\(Int(at * 20))" }
                        for (c, k) in row.cells.enumerated() { s += "\\pard\\intbl " + k.blocks.enumerated().compactMap { j, y in y.para.map { runs($0, labels[prefix + [i, r, c, j]]) } }.joined(separator: "\\par ") + "\\cell " }
                        return s + "\\row\n"
                    }.joined() + "\\pard\n"
                case .other: return ""
                }
            }.joined()
        }
        let body = walk(b, []), table = colors.map { "\\red\($0 >> 16 & 255)\\green\($0 >> 8 & 255)\\blue\($0 & 255);" }.joined()
        return Data("{\\rtf1\\ansi\\ansicpg949\\deff0{\\fonttbl{\\f0\\fnil\\fcharset129 \\u-14798?\\u-15588? \\u-20444?\\u-10596?;}}{\\colortbl;\(table)}\\uc1\n\(body)}".utf8)
    }
    /// 글 파일(txt·md)을 문서로.
    static func document(fromText d: Data, blank: Data) throws -> Data {
        var t = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncodingSafe)) ?? String(decoding: d, as: UTF8.self)
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        let w = try WordDocument(data: blank), q = w.dialect.w
        let ps = t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n").map { l -> Block in
            let kids = l.components(separatedBy: "\t").enumerated().flatMap { i, s -> [XNode] in (i > 0 ? [XNode(q + "r", [], [XNode(q + "tab")])] : []) + (s.isEmpty ? [] : [XNode(q + "r", [], [XNode(q + "t", [("xml:space", "preserve")], [XNode(text: TextEditorModel.clean(s))])])]) }
            return .para(w.dialect.para(XNode(q + "p", [], kids)))
        }
        return try w.save(ps + w.blocks.filter { if case .other = $0 { return true }; return false })
    }
    /// CP949(DOS 한글).
    private static let CFStringConvertEncodingToNSStringEncodingSafe: UInt = 0x8000_0422
}

/// 새 문서의 본보기.
enum WordTemplates {
    static let list: [(String, (Data) throws -> Data)] = [
        ("보고서", { try make($0) { w, p, t in
            [p("보고서 제목", 24, true, "center", 0), p("작성자 · 부서 · 날짜", 11, false, "center", 0), p("", 11, false, "left", 0), p("1. 개요", 0, true, "left", 1), p("배경과 목적을 적습니다.", 11, false, "left", 0), p("2. 현황", 0, true, "left", 1), t([["구분", "내용", "비고"], ["", "", ""], ["", "", ""]]), p("3. 검토 결과", 0, true, "left", 1), p("", 11, false, "left", 0), p("4. 향후 계획", 0, true, "left", 1), p("", 11, false, "left", 0)] } }),
        ("회의록", { try make($0) { w, p, t in
            [p("회 의 록", 22, true, "center", 0), t([["회의 이름", "", "날짜", ""], ["곳", "", "적은 이", ""], ["참석", "", "", ""]]), p("", 11, false, "left", 0), p("안건", 0, true, "left", 2), p("", 11, false, "left", 0), p("논의한 내용", 0, true, "left", 2), p("", 11, false, "left", 0), p("결정한 것과 할 일", 0, true, "left", 2), t([["할 일", "맡은 이", "마감"], ["", "", ""], ["", "", ""]])] } }),
        ("공문", { try make($0) { w, p, t in
            [p("기 관 이 름", 22, true, "center", 0), p("", 11, false, "left", 0), p("수신  ", 11, false, "left", 0), p("(경유)", 11, false, "left", 0), p("제목  ", 11, true, "left", 0), p("", 11, false, "left", 0), p("1. 귀 기관의 무궁한 발전을 기원합니다.", 11, false, "left", 0), p("2. ", 11, false, "left", 0), p("", 11, false, "left", 0), p("붙임  1부.  끝.", 11, false, "left", 0), p("", 11, false, "left", 0), p("기 관 장", 20, true, "center", 0)] } }),
        ("이력서", { try make($0) { w, p, t in
            [p("이 력 서", 24, true, "center", 0), t([["이름", "", "생년월일", ""], ["전화", "", "메일", ""], ["주소", "", "", ""]]), p("학력", 0, true, "left", 2), t([["기간", "학교", "전공"], ["", "", ""], ["", "", ""]]), p("경력", 0, true, "left", 2), t([["기간", "회사", "한 일"], ["", "", ""], ["", "", ""]]), p("자격·기타", 0, true, "left", 2), p("", 11, false, "left", 0)] } }),
    ]
    private static func make(_ blank: Data, _ f: (String, (String, Double, Bool, String, Int) -> XNode, ([[String]]) -> XNode) -> [XNode]) throws -> Data {
        let w = try WordDocument(data: blank), d = w.dialect, q = d.w
        func p(_ t: String, _ size: Double, _ bold: Bool, _ align: String, _ level: Int) -> XNode {
            let r = XNode(q + "rPr", [], (bold ? [XNode(q + "b")] : []) + (size > 0 ? [XNode(q + "sz", [(q + "val", String(Int(size * 2)))])] : []))
            return XNode(q + "p", [], [XNode(q + "pPr", [], (level > 0 ? d.headingIDs[level].map { [XNode(q + "pStyle", [(q + "val", $0)])] } ?? [] : []) + [XNode(q + "jc", [(q + "val", align)])])] + (t.isEmpty ? [] : [XNode(q + "r", [], [r, XNode(q + "t", [("xml:space", "preserve")], [XNode(text: t)])])]))
        }
        func t(_ rows: [[String]]) -> XNode {
            guard case .table(let k) = d.makeTable(rows: rows.count, cols: rows[0].count, width: w.page.w - w.page.left - w.page.right) else { return XNode(q + "p") }
            let n = d.build([.table(k)])[0].deep()
            for (r, row) in n.all("tr").enumerated() { for (c, cell) in row.all("tc").enumerated() {
                let s = rows[r][c], head = !s.isEmpty
                cell.children = [XNode(q + "tcPr", [], (cell.child("tcPr")?.children ?? []) + (head ? [XNode(q + "shd", [(q + "val", "clear"), (q + "color", "auto"), (q + "fill", "E8EEF7")])] : []))] + [p(s, 11, head, head ? "center" : "left", 0)]
            } }
            return n
        }
        return try w.save(d.blocks(f(q, p, t)) + w.blocks.filter { if case .other = $0 { return true }; return false })
    }
}

import Foundation

/// 차트 하나의 내용. 세 앱이 같은 것으로 만들고 고친다.
struct ChartSpec: Equatable {
    enum Kind: String, CaseIterable {
        case column, stacked, bar, line, area, pie, doughnut, scatter
        var title: String { switch self { case .column: return "세로 막대"; case .stacked: return "누적 막대"; case .bar: return "가로 막대"; case .line: return "꺾은선"; case .area: return "영역"; case .pie: return "원"; case .doughnut: return "도넛"; case .scatter: return "분산" } }
        var round: Bool { self == .pie || self == .doughnut }
    }
    struct Series: Equatable { var name: String; var nameRef: String? = nil; var values: [Double?]; var ref: String? = nil }
    var kind = Kind.column
    var title = ""
    var categories: [String] = []
    var categoryRef: String?
    var series: [Series] = []
    var legend = true
    var labels = false

    static let palette: [UInt32] = [0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x264478, 0x9E480E]
    private static let c = "http://schemas.openxmlformats.org/drawingml/2006/chart", a = "http://schemas.openxmlformats.org/drawingml/2006/main", r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    /// 차트 부분(chartN.xml). embed 는 안에 넣은 통합 문서의 연결 번호(워드·파워포인트).
    func xml(embed: String? = nil) -> Data {
        func v(_ n: String, _ x: String) -> XNode { XNode("c:" + n, [("val", x)]) }
        func t(_ n: String, _ x: String) -> XNode { XNode("c:" + n, [], [XNode(text: x)]) }
        func num(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : "\(d)" }
        func strs(_ l: [String], _ ref: String?) -> XNode {
            let pts = [v("ptCount", String(l.count))] + l.enumerated().map { XNode("c:pt", [("idx", String($0.offset))], [t("v", $0.element)]) }
            return ref.map { XNode("c:strRef", [], [t("f", $0), XNode("c:strCache", [], pts)]) } ?? XNode("c:strLit", [], pts)
        }
        func nums(_ l: [Double?], _ ref: String?) -> XNode {
            let pts = [t("formatCode", "General"), v("ptCount", String(l.count))] + l.enumerated().compactMap { i, d in d.map { XNode("c:pt", [("idx", String(i))], [t("v", num($0))]) } }
            return ref.map { XNode("c:numRef", [], [t("f", $0), XNode("c:numCache", [], pts)]) } ?? XNode("c:numLit", [], pts)
        }
        func solid(_ i: Int) -> XNode { XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", Num.hex(Self.palette[i % Self.palette.count]))])]) }
        let dl = XNode("c:dLbls", [], [v("showLegendKey", "0"), v("showVal", kind.round ? "0" : "1"), v("showCatName", "0"), v("showSerName", "0"), v("showPercent", kind.round ? "1" : "0"), v("showBubbleSize", "0")])
        let ser = (kind.round ? Array(series.prefix(1)) : series).enumerated().map { i, s -> XNode in
            var k = [v("idx", String(i)), v("order", String(i))]
            if !s.name.isEmpty { k.append(XNode("c:tx", [], [s.nameRef == nil ? t("v", s.name) : strs([s.name], s.nameRef)])) }
            switch kind {
            case .line: k += [XNode("c:spPr", [], [XNode("a:ln", [("w", "28575"), ("cap", "rnd")], [solid(i), XNode("a:round")])]), XNode("c:marker", [], [v("symbol", "circle"), v("size", "5")])]
            case .scatter: k += [XNode("c:spPr", [], [XNode("a:ln", [("w", "19050")], [XNode("a:noFill")])]), XNode("c:marker", [], [v("symbol", "circle"), v("size", "7"), XNode("c:spPr", [], [solid(i)])])]
            case .pie, .doughnut: k += s.values.indices.map { XNode("c:dPt", [], [v("idx", String($0)), v("bubble3D", "0"), XNode("c:spPr", [], [solid($0)])]) }
            case .column, .stacked, .bar: k += [XNode("c:spPr", [], [solid(i)]), v("invertIfNegative", "0")]
            case .area: k.append(XNode("c:spPr", [], [solid(i)]))
            }
            if labels { k.append(dl) }
            let cat = categories.isEmpty ? nil : strs(categories, categoryRef)
            if kind == .scatter {
                let x = categories.map { Double($0.replacingOccurrences(of: ",", with: "")) }
                if !x.isEmpty, x.allSatisfy({ $0 != nil }) { k.append(XNode("c:xVal", [], [nums(x, categoryRef)])) }
                k.append(XNode("c:yVal", [], [nums(s.values, s.ref)])); k.append(v("smooth", "0"))
            } else {
                if let cat { k.append(XNode("c:cat", [], [cat])) }
                k.append(XNode("c:val", [], [nums(s.values, s.ref)]))
                if kind == .line { k.append(v("smooth", "0")) }
            }
            return XNode("c:ser", [], k)
        }
        var plot: [XNode] = [XNode("c:layout")]
        let ax = [v("axId", "111111111"), v("axId", "222222222")]
        switch kind {
        case .column, .stacked, .bar:
            plot.append(XNode("c:barChart", [], [v("barDir", kind == .bar ? "bar" : "col"), v("grouping", kind == .stacked ? "stacked" : "clustered"), v("varyColors", "0")] + ser + [v("gapWidth", kind == .stacked ? "80" : "120")] + (kind == .stacked ? [v("overlap", "100")] : []) + ax))
        case .line: plot.append(XNode("c:lineChart", [], [v("grouping", "standard"), v("varyColors", "0")] + ser + [v("marker", "1")] + ax))
        case .area: plot.append(XNode("c:areaChart", [], [v("grouping", "standard"), v("varyColors", "0")] + ser + ax))
        case .pie: plot.append(XNode("c:pieChart", [], [v("varyColors", "1")] + ser + [v("firstSliceAng", "0")]))
        case .doughnut: plot.append(XNode("c:doughnutChart", [], [v("varyColors", "1")] + ser + [v("firstSliceAng", "0"), v("holeSize", "55")]))
        case .scatter: plot.append(XNode("c:scatterChart", [], [v("scatterStyle", "lineMarker"), v("varyColors", "0")] + ser + ax))
        }
        if !kind.round {
            let flat = kind == .bar
            func axis(_ n: String, _ id: Int, _ cross: Int, _ pos: String, _ grid: Bool) -> XNode {
                var k = [v("axId", String(repeating: String(id), count: 9)), XNode("c:scaling", [], [v("orientation", "minMax")]), v("delete", "0"), v("axPos", pos)]
                if grid { k.append(XNode("c:majorGridlines", [], [XNode("c:spPr", [], [XNode("a:ln", [("w", "9525")], [XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", "D9D9D9")])])])])])) }
                k += [XNode("c:numFmt", [("formatCode", "General"), ("sourceLinked", "1")]), v("majorTickMark", "none"), v("minorTickMark", "none"), v("tickLblPos", "nextTo"), v("crossAx", String(repeating: String(cross), count: 9)), v("crosses", "autoZero")]
                k += n == "catAx" ? [v("auto", "1"), v("lblAlgn", "ctr"), v("lblOffset", "100"), v("noMultiLvlLbl", "0")] : [v("crossBetween", kind == .scatter ? "midCat" : "between")]
                return XNode("c:" + n, [], k)
            }
            plot += [axis(kind == .scatter ? "valAx" : "catAx", 1, 2, flat ? "l" : "b", false), axis("valAx", 2, 1, flat ? "b" : "l", true)]
        }
        var chart: [XNode] = []
        if !title.isEmpty {
            chart.append(XNode("c:title", [], [XNode("c:tx", [], [XNode("c:rich", [], [XNode("a:bodyPr"), XNode("a:p", [], [XNode("a:pPr", [], [XNode("a:defRPr", [("sz", "1400"), ("b", "1")])]), XNode("a:r", [], [XNode("a:rPr", [("lang", "ko-KR"), ("sz", "1400"), ("b", "1")]), XNode("a:t", [], [XNode(text: title)])])])])]), v("overlay", "0")]))
        }
        chart += [v("autoTitleDeleted", title.isEmpty ? "1" : "0"), XNode("c:plotArea", [], plot)]
        if legend { chart.append(XNode("c:legend", [], [v("legendPos", kind.round ? "r" : "b"), v("overlay", "0")])) }
        chart += [v("plotVisOnly", "1"), v("dispBlanksAs", "gap")]
        var kids = [v("date1904", "0"), v("roundedCorners", "0"), XNode("c:chart", [], chart), XNode("c:spPr", [], [XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", "FFFFFF")])]), XNode("a:ln", [("w", "9525")], [XNode("a:solidFill", [], [XNode("a:srgbClr", [("val", "D9D9D9")])])])])]
        if let embed { kids.append(XNode("c:externalData", [("r:id", embed)], [v("autoUpdate", "0")])) }
        return XDocument(root: XNode("c:chartSpace", [("xmlns:c", Self.c), ("xmlns:a", Self.a), ("xmlns:r", Self.r)], kids)).data()
    }

    /// 있는 차트를 읽는다(종류·제목·자료를 고치려고). 모르는 종류면 nil.
    init?(xml d: Data) {
        guard let root = (try? XDocument(d))?.root, let chart = root.child("chart"), let plot = chart.child("plotArea"), let g = plot.elements.first(where: { $0.local.hasSuffix("Chart") }) else { return nil }
        switch g.local {
        case "barChart", "bar3DChart": kind = g.child("barDir")?.attr("val") == "bar" ? .bar : (g.child("grouping")?.attr("val") ?? "").contains("tacked") ? .stacked : .column
        case "lineChart", "line3DChart": kind = .line
        case "areaChart", "area3DChart": kind = .area
        case "pieChart", "pie3DChart", "ofPieChart": kind = .pie
        case "doughnutChart": kind = .doughnut
        case "scatterChart", "bubbleChart": kind = .scatter
        default: return nil
        }
        var text = ""; chart.child("title")?.walk { if $0.local == "t" || $0.local == "v" { text += $0.allText } }
        title = text
        legend = chart.child("legend") != nil
        func points(_ n: XNode?) -> [String?] {
            guard let k = n?.elements.first else { return [] }
            let l = k.child("strCache") ?? k.child("numCache") ?? k.child("multiLvlStrCache")?.child("lvl") ?? k
            let c = (k.child("multiLvlStrCache") ?? l).child("ptCount")?.attr("val").flatMap(Int.init) ?? l.all("pt").count
            var out = [String?](repeating: nil, count: min(max(c, 0), 100_000))
            for p in l.all("pt") { if let i = p.attr("idx").flatMap(Int.init), out.indices.contains(i) { out[i] = p.child("v")?.allText } }
            return out
        }
        for s in plot.elements.filter({ $0.local.hasSuffix("Chart") }).flatMap({ $0.all("ser") }) {
            let cat = s.child("cat") ?? s.child("xVal"), val = s.child("val") ?? s.child("yVal")
            if categories.isEmpty { categories = points(cat).map { $0 ?? "" }; categoryRef = cat?.elements.first?.child("f")?.allText }
            let tx = s.child("tx")
            series.append(Series(name: points(tx).first.flatMap { $0 } ?? tx?.child("v")?.allText ?? "", nameRef: tx?.child("strRef")?.child("f")?.allText, values: points(val).map { $0.flatMap(Double.init) }, ref: val?.elements.first?.child("f")?.allText))
            if s.child("dLbls")?.elements.contains(where: { ["showVal", "showPercent"].contains($0.local) && $0.attr("val") == "1" }) ?? false { labels = true }
        }
    }
    init() {}
    static func example(_ k: Kind) -> ChartSpec {
        var s = ChartSpec(); s.kind = k; s.title = "차트 제목"; s.categories = ["1분기", "2분기", "3분기", "4분기"]
        s.series = [Series(name: "계열 1", values: [4.3, 2.5, 3.5, 4.5])] + (k.round ? [] : [Series(name: "계열 2", values: [2.4, 4.4, 1.8, 2.8])])
        return s
    }

    /// 표 글(첫 줄 = 계열 이름, 첫 열 = 항목)과 오간다. 고치는 창에서 쓴다.
    var table: String { ([[""] + series.map(\.name)] + categories.indices.map { i in [categories[i]] + series.map { $0.values.indices.contains(i) ? $0.values[i].map { $0 == $0.rounded() && abs($0) < 1e15 ? String(Int64($0)) : "\($0)" } ?? "" : "" } }).map { $0.joined(separator: ", ") }.joined(separator: "\n") }
    mutating func setTable(_ t: String) -> Bool {
        let rows = t.split(whereSeparator: \.isNewline).map { $0.split(separator: $0.contains("\t") ? "\t" : ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } }
        guard rows.count > 1, let w = rows.map(\.count).max(), w > 1 else { return false }
        func at(_ r: Int, _ c: Int) -> String { rows[r].indices.contains(c) ? rows[r][c] : "" }
        categories = rows.indices.dropFirst().map { at($0, 0) }; categoryRef = nil
        series = (1..<w).map { c in Series(name: at(0, c), values: rows.indices.dropFirst().map { Double(at($0, c)) }) }
        return true
    }
    /// 워드·파워포인트의 차트 안에 넣는 작은 통합 문서와, 거기에 맞춘 참조.
    mutating func book() throws -> Data {
        let n = categories.count
        func col(_ i: Int) -> String { var c = i + 1, s = ""; while c > 0 { s = String(UnicodeScalar(UInt8(65 + (c - 1) % 26))) + s; c = (c - 1) / 26 }; return s }
        categoryRef = n > 0 ? "Sheet1!$A$2:$A$\(n + 1)" : nil
        for i in series.indices { series[i].nameRef = "Sheet1!$\(col(i + 1))$1"; series[i].ref = "Sheet1!$\(col(i + 1))$2:$\(col(i + 1))$\(max(2, series[i].values.count + 1))" }
        func s(_ r: String, _ t: String) -> XNode { XNode("c", [("r", r), ("t", "inlineStr")], [XNode("is", [], [XNode("t", [], [XNode(text: t)])])]) }
        var rows = [XNode("row", [("r", "1")], series.enumerated().map { s(col($0.offset + 1) + "1", $0.element.name) })]
        for i in 0..<n { rows.append(XNode("row", [("r", String(i + 2))], [s("A\(i + 2)", categories[i])] + series.enumerated().compactMap { k, x in x.values.indices.contains(i) ? x.values[i].map { XNode("c", [("r", "\(col(k + 1))\(i + 2)")], [XNode("v", [], [XNode(text: "\($0)")])]) } : nil })) }
        let m = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", ct = "application/vnd.openxmlformats-officedocument.spreadsheetml."
        var z = ZipArchive()
        try z.write("[Content_Types].xml", XDocument(root: XNode("Types", [("xmlns", "http://schemas.openxmlformats.org/package/2006/content-types")], [XNode("Default", [("Extension", "rels"), ("ContentType", "application/vnd.openxmlformats-package.relationships+xml")]), XNode("Default", [("Extension", "xml"), ("ContentType", "application/xml")]),
            XNode("Override", [("PartName", "/xl/workbook.xml"), ("ContentType", ct + "sheet.main+xml")]), XNode("Override", [("PartName", "/xl/worksheets/sheet1.xml"), ("ContentType", ct + "worksheet+xml")])])).data())
        func rels(_ id: String, _ type: String, _ to: String) -> Data { XDocument(root: XNode("Relationships", [("xmlns", "http://schemas.openxmlformats.org/package/2006/relationships")], [XNode("Relationship", [("Id", id), ("Type", Self.r + "/" + type), ("Target", to)])])).data() }
        try z.write("_rels/.rels", rels("rId1", "officeDocument", "xl/workbook.xml"))
        try z.write("xl/workbook.xml", XDocument(root: XNode("workbook", [("xmlns", m), ("xmlns:r", Self.r)], [XNode("sheets", [], [XNode("sheet", [("name", "Sheet1"), ("sheetId", "1"), ("r:id", "rId1")])])])).data())
        try z.write("xl/_rels/workbook.xml.rels", rels("rId1", "worksheet", "worksheets/sheet1.xml"))
        try z.write("xl/worksheets/sheet1.xml", XDocument(root: XNode("worksheet", [("xmlns", m)], [XNode("sheetData", [], rows)])).data())
        return z.serialized()
    }
}

/// 문서 정보(docProps/core.xml).
struct DocInfo: Equatable {
    static let keys: [(String, String, String)] = [("title", "제목", "dc:"), ("subject", "주제", "dc:"), ("creator", "만든 이", "dc:"), ("keywords", "열쇳말", "cp:"), ("description", "설명", "dc:"), ("lastModifiedBy", "마지막 저장", "cp:")]
    var values: [String: String] = [:]
    static func read(_ p: OfficePackage) -> DocInfo {
        var d = DocInfo()
        let r = p.related("", "core-properties").flatMap { p.xmlIfPresent($0) }?.root
        for (k, _, _) in keys { d.values[k] = r?.child(k)?.allText ?? "" }
        return d
    }
    func write(_ p: inout OfficePackage) throws {
        let part = p.related("", "core-properties") ?? "docProps/core.xml"
        var x = p.xmlIfPresent(part) ?? XDocument(root: XNode("cp:coreProperties", [("xmlns:cp", "http://schemas.openxmlformats.org/package/2006/metadata/core-properties"), ("xmlns:dc", "http://purl.org/dc/elements/1.1/"), ("xmlns:dcterms", "http://purl.org/dc/terms/"), ("xmlns:xsi", "http://www.w3.org/2001/XMLSchema-instance")]))
        let r = x.root.copy()
        // 이름 공간이 자식마다 따로 적힌 파일도 있다. 뿌리에 있어야 새로 넣는 것도 읽힌다.
        for (n, u) in [("xmlns:cp", "http://schemas.openxmlformats.org/package/2006/metadata/core-properties"), ("xmlns:dc", "http://purl.org/dc/elements/1.1/")] where r.attr(n) == nil { r.set(n, u) }
        for (k, _, q) in Self.keys {
            let v = values[k] ?? ""
            let old = r.children.firstIndex { $0.local == k }
            if v.isEmpty { if let old { r.children.remove(at: old) }; continue }
            let n = XNode(q + k, [], [XNode(text: v)])
            if let old { r.children[old] = n } else { r.children.append(n) }
        }
        x.root = r
        try p.zip.write(part, x.data())
        if p.related("", "core-properties") == nil {
            _ = try p.putRel("", id: "rIdCore", type: "http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties", target: part)
            try p.setContentType(part, "application/vnd.openxmlformats-package.core-properties+xml")
        }
    }
}

import XCTest
@testable import OfficeCore

final class WordOpsTests: XCTestCase {
    static let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static func blank() throws -> Data { try Data(contentsOf: here.appendingPathComponent("../../App/Resources/blank.docx")) }
    private func open(_ d: Data? = nil) throws -> (WordDocument, TextEditorModel, WordEditor) {
        let f = try WordDocument(data: d ?? Self.blank()), m = TextEditorModel(blocks: f.blocks, dialect: f.dialect); m.attachment = f.extras
        return (f, m, WordEditor(model: m, d: f.dialect))
    }
    /// 저장하고 다시 열어 화면의 모습(요약)이 같은지.
    @discardableResult private func reopen(_ f: WordDocument, _ m: TextEditorModel, _ name: String) throws -> WordDocument {
        let d = try f.saver(m.blocks, m.attachment as! WordDocument.Extras)(), g = try WordDocument(data: d)
        XCTAssertEqual(WordDocument.digest(g.blocks), WordDocument.digest(m.blocks), name)
        if let o = ProcessInfo.processInfo.environment["WORD_OUT"] { try d.write(to: URL(fileURLWithPath: "\(o)/\(name).docx")) }
        return g
    }
    private func part(_ d: WordDocument, _ p: String) -> String { (try? d.package.zip.read(p)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    func testCharacterAndParagraph() throws {
        let (f, m, e) = try open()
        m.insert("Hello world 가나다"); m.newline(); m.insert("둘째 문단"); m.newline(); m.insert("셋째")
        m.setSelection(anchor: Pos(path: [0], offset: 0), focus: Pos(path: [0], offset: 5))
        var p = StylePatch(); p.font = "바탕"; p.underlineKind = "double"; p.underlineColor = .some(0xFF0000); p.spacing = 2; p.scale = 0.9; p.caps = 2; p.shade = .some(0xFFF2CC); p.boxed = true; p.outline = true; p.vert = 1
        m.apply(p)
        var s = m.currentStyle
        XCTAssertEqual(s.font, "바탕"); XCTAssertEqual(s.underlineKind, "double"); XCTAssertEqual(s.underlineColor, 0xFF0000); XCTAssertEqual(s.spacing, 2); XCTAssertEqual(s.scale, 0.9); XCTAssertEqual(s.vert, 1); XCTAssertTrue(s.boxed)
        m.mapText { $0.uppercased() }; XCTAssertEqual(m.para([0])!.string, "HELLO world 가나다")
        m.setSelection(anchor: Pos(path: [0], offset: 6), focus: Pos(path: [0], offset: 11)); m.apply(StylePatch(bold: true)); m.apply(StylePatch(clear: true)); XCTAssertFalse(m.currentStyle.bold)
        m.moveTo(Pos(path: [1], offset: 0))
        var q = ParaPatch(align: .distribute); q.line = .multiple(1.6); q.before = 12; q.after = 6; q.left = 20; q.first = 10; q.fill = .some(0xDDEBF7); q.border = (["top", "bottom"], "single", 0x4472C4); q.keepNext = true; q.tabs = [TabStop(at: 100, align: .right, leader: "dot")]
        m.apply(q)
        let st = m.currentParaStyle
        XCTAssertEqual(st.align, .distribute); XCTAssertEqual(st.line, .multiple(1.6)); XCTAssertEqual(st.before, 12); XCTAssertEqual(st.first, 10); XCTAssertEqual(st.fill, 0xDDEBF7); XCTAssertNotNil(st.borders); XCTAssertTrue(st.keepNext); XCTAssertEqual(st.tabs.first?.at, 100)
        m.apply(ParaPatch(list: .custom(bullet: false, format: "ganada", text: "%1."))); XCTAssertEqual(f.dialect.labels(m.blocks)[[1]], "가.")
        m.moveTo(Pos(path: [2], offset: 0)); m.apply(ParaPatch(list: .custom(bullet: false, format: "ganada", text: "%1."))); XCTAssertEqual(f.dialect.labels(m.blocks)[[2]], "나.")
        m.apply(ParaPatch(restart: 1)); XCTAssertEqual(f.dialect.labels(m.blocks)[[2]], "가.")
        m.apply(ParaPatch(list: .outline)); XCTAssertEqual(f.dialect.labels(m.blocks)[[2]], "1.")
        // 스타일
        m.moveTo(Pos(path: [1], offset: 1)); try e.makeStyle("내 모양"); let id = try XCTUnwrap(m.para([1])!.style.styleID)
        m.moveTo(Pos(path: [0], offset: 3)); m.apply(ParaPatch(styleID: .some(id))); XCTAssertEqual(m.para([0])!.style.before, 12)
        var z = ParaPatch(); z.before = 30; m.apply(z); try e.updateStyle(); XCTAssertEqual(m.para([1])!.style.before, 30)
        m.undo(); f.dialect.sync((m.attachment as! WordDocument.Extras).package); XCTAssertEqual(m.para([1])!.style.before, 12); m.redo()
        s = m.currentStyle
        // 정렬
        m.setSelection(anchor: Pos(path: [0], offset: 0), focus: Pos(path: [2], offset: 1)); try e.sortParas(desc: true); XCTAssertEqual(m.para([2])!.string, "HELLO world 가나다")
        try reopen(f, m, "format")
    }

    func testTable() throws {
        let (f, m, e) = try open()
        m.insert("앞"); m.insertBlocks([f.dialect.makeTable(rows: 3, cols: 3, width: 450)])
        func cell(_ r: Int, _ c: Int) -> String { guard case .table(let t) = m.blocks[1] else { return "" }; return t.rows[r].cells[c].blocks.compactMap { $0.para?.string }.joined(separator: "/") }
        func table() -> Table { guard case .table(let t) = m.blocks[1] else { fatalError() }; return t }
        for (r, row) in [["이름", "수", "값"], ["나", "2", "20"], ["가", "10", "5"]].enumerated() { for (c, t) in row.enumerated() { m.moveTo(Pos(path: [1, r, c, 0], offset: 0)); m.insert(t) } }
        m.moveTo(Pos(path: [1, 1, 0, 0], offset: 0)); try e.sortRows(desc: false); XCTAssertEqual(cell(1, 0), "가")
        m.moveTo(Pos(path: [1, 1, 1, 0], offset: 0)); try e.insertCols(left: false); XCTAssertEqual(table().grid.count, 4); XCTAssertEqual(cell(1, 3), "5"); XCTAssertEqual(table().grid.reduce(0, +), 450, accuracy: 3)
        try e.insertRows(above: true); XCTAssertEqual(table().rows.count, 4); XCTAssertEqual(cell(2, 0), "가")
        // 2×2 합치고 나누기
        m.setSelection(anchor: Pos(path: [1, 2, 0, 0], offset: 0), focus: Pos(path: [1, 3, 1, 0], offset: 1)); try e.merge()
        XCTAssertEqual(table().rows[2].cells.count, 3); XCTAssertEqual(table().rows[2].cells[0].span, 2); XCTAssertEqual(table().rows[2].cells[0].merge, .start); XCTAssertEqual(table().rows[3].cells[0].merge, .cont); XCTAssertEqual(cell(2, 0), "가/10/나/2")
        try reopen(f, m, "merged")
        try e.split(rows: 1, cols: 1); XCTAssertEqual(table().rows[2].cells.count, 4); XCTAssertEqual(table().rows[3].cells.count, 4)
        m.moveTo(Pos(path: [1, 0, 0, 0], offset: 0)); try e.split(rows: 2, cols: 2); XCTAssertEqual(table().rows.count, 5); XCTAssertEqual(table().grid.count, 5); XCTAssertEqual(table().rows[0].cells.count, 5); XCTAssertEqual(table().rows[2].cells[0].span, 2)
        try e.shade(0xFFFF00); XCTAssertEqual(table().rows[0].cells[0].fill, 0xFFFF00)
        try e.borders("out", "double", width: 12, color: 0xFF0000); XCTAssertEqual(table().rows[0].cells[0].borders.left.color, 0xFF0000)
        try e.valign("center"); XCTAssertEqual(table().rows[0].cells[0].valign, 1)
        try e.rowHeight(40); XCTAssertEqual(table().rows[0].minHeight, 40); try e.headerRows(true); XCTAssertTrue(e.hasHeaderRow); try e.alignTable("center"); XCTAssertEqual(table().align, .center)
        try e.direction("tbRlV"); try e.colWidth(80); try e.evenCols(); try e.autofit(content: true, page: 450); try e.autofit(content: false, page: 450); XCTAssertEqual(table().grid.reduce(0, +), 450, accuracy: 3)
        try e.tableStyle("TvBlue"); XCTAssertEqual(table().rows[0].cells[0].fill, 0x4472C4); XCTAssertFalse(f.dialect.tableStyles.isEmpty)
        try reopen(f, m, "table")
        m.moveTo(Pos(path: [1, 4, 0, 0], offset: 0)); let n = table().rows.count; try e.deleteRows(); XCTAssertEqual(table().rows.count, n - 1)
        m.moveTo(Pos(path: [1, 0, 0, 0], offset: 0)); try e.deleteCols(); XCTAssertEqual(table().grid.count, 4)
        try e.toText(); XCTAssertNotNil(m.para([1]))
        m.setSelection(anchor: Pos(path: [1], offset: 0), focus: Pos(path: [2], offset: 1)); try e.fromText("\t"); XCTAssertTrue(m.inTable)
        try e.deleteTable(); XCTAssertFalse(m.inTable); for _ in 0..<60 { m.undo() }; XCTAssertEqual(m.blocks.count, f.blocks.count)
    }

    func testFormula() throws {
        let (f, m, e) = try open(); m.insertBlocks([f.dialect.makeTable(rows: 3, cols: 2, width: 300)])
        for (r, t) in ["1,200", "34.5"].enumerated() { m.moveTo(Pos(path: [1, r, 1, 0], offset: 0)); m.insert(t) }
        m.moveTo(Pos(path: [1, 2, 1, 0], offset: 0)); try e.formula("SUM", above: true); XCTAssertEqual(m.focusPara?.string, "1,234.5"); XCTAssertThrowsError(try e.formula("SUM", above: false))
        try reopen(f, m, "formula")
    }

    func testInsert() throws {
        let (f, m, e) = try open(), png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
        m.insert("첫 줄 "); try e.setLink("https://example.com/a?b=1&c=2", text: "누리집"); XCTAssertEqual(e.linkHere, "https://example.com/a?b=1&c=2"); XCTAssertEqual(m.para([0])!.string, "첫 줄 누리집")
        m.newline(); try e.addPicture(png, ext: "png", name: "점.png", w: 200, h: 100); XCTAssertEqual(e.objectSize?.0, 200)
        try e.resize(120, 60); try e.rotate(by: 90); XCTAssertEqual(m.objectHere?.obj.turn, 90); try e.crop([0.1, 0, 0.2, 0]); try e.setAlt("노란 점"); XCTAssertEqual(e.altText, "노란 점"); try e.objectLine(0xFF0000, width: 2); XCTAssertEqual(e.objectSize?.0, 120); XCTAssertEqual(m.objectHere!.obj.crop[2], 0.2)
        try e.replacePicture(png, ext: "png")
        m.newline(); e.addShape("ellipse", "타원 글", w: 120, h: 60); if case .shape(let s, _, _)? = m.objectHere?.obj.kind { XCTAssertEqual(s.preset, "ellipse"); XCTAssertEqual(s.text, "타원 글"); XCTAssertEqual(s.fill, 0x4472C4) } else { XCTFail() }
        try e.objectFill(0x70AD47); try e.shapeText("새 글"); e.addShape("textBox", "상자", w: 100, h: 40)
        m.newline(); try e.addChart(.example(.column)); if case .chart(let p, _, _)? = m.objectHere?.obj.kind { var c = try XCTUnwrap(e.chart(p)); c.title = "바꾼 제목"; c.kind = .pie; try e.setChart(p, c); XCTAssertEqual(e.chart(p)?.title, "바꾼 제목") } else { XCTFail() }
        m.newline(); try e.addBookmark("자리1"); XCTAssertEqual(e.bookmarks.map(\.name), ["자리1"]); XCTAssertThrowsError(try e.addBookmark("1x"))
        m.insert("각주가 달릴 글"); try e.addNote("각주 내용", end: false); try e.addNote("미주 내용", end: true); XCTAssertEqual(e.notes.map(\.text), ["각주 내용", "미주 내용"]); try e.setNote(e.notes[0].id, end: false, "고친 각주"); XCTAssertEqual(e.notes[0].text, "고친 각주")
        e.caption("그림", "설명"); e.caption("그림", "둘째"); XCTAssertTrue(m.focusPara!.string.hasPrefix("그림 2"))
        m.newline(); m.apply(ParaPatch(styleID: .some(f.dialect.headingIDs[1]))); m.insert("큰 제목"); XCTAssertEqual(e.headings.map(\.text), ["큰 제목"])
        try e.toc { _ in 3 }; XCTAssertTrue(e.hasToc); try e.toc { _ in 4 }; XCTAssertEqual(m.blocks.filter { if case .table(let t) = $0 { return t.isContainer }; return false }.count, 1)
        e.cover("표지 제목", "부제", "이름", "2026"); XCTAssertEqual(m.para([0])!.string, "표지 제목")
        e.insertField("DATE \\@ \"yyyy-MM-dd\"", "2026-12-28")
        let g = try reopen(f, m, "insert")
        XCTAssertTrue(part(g, "word/footnotes.xml").contains("고친 각주"))
        e.removeBookmark("자리1"); XCTAssertTrue(e.bookmarks.isEmpty)
    }

    func testPage() throws {
        let (f, m, e) = try open(); m.insert("본문")
        e.turn(landscape: true); XCTAssertGreaterThan(e.page.w, e.page.h); e.paper(515.9, 728.5); XCTAssertEqual(e.page.w, 728.5, accuracy: 0.1); e.turn(landscape: false)
        e.margins(left: 40, right: 41, top: 42, bottom: 43); XCTAssertEqual(e.page.right, 41); XCTAssertEqual(e.page.top, 42)
        try e.setBand(footer: true, "", "{쪽} / {전체}", ""); XCTAssertEqual(e.band(footer: true)?.center, "{쪽} / {전체}")
        try e.setBand(footer: false, "왼쪽", "", "{날짜}"); XCTAssertEqual(e.band(footer: false)?.left, "왼쪽"); XCTAssertEqual(e.band(footer: false)?.right, "{날짜}")
        try e.watermark("대외비"); XCTAssertEqual(e.watermark, "대외비"); XCTAssertEqual(e.band(footer: false)?.left, "왼쪽")
        try e.setBand(footer: false, "다시", "", ""); XCTAssertEqual(e.watermark, "대외비")
        try e.pageColor(0xFFF8E7); e.pageBorder("double", color: 0x1F3864); e.lineNumbers(true); try e.protect(true); XCTAssertTrue(e.isProtected); try e.setSetting("autoHyphenation", []); XCTAssertTrue(e.hyphenates)
        let g = try reopen(f, m, "page"); XCTAssertEqual(g.page.left, 40); XCTAssertEqual(g.extras.background, 0xFFF8E7)
        try e.watermark(nil); XCTAssertNil(e.watermark); try e.protect(false); XCTAssertFalse(e.isProtected)
    }

    func testTracking() throws {
        let (f, m, e) = try open(); m.insert("처음 글입니다")
        m.tracker = WordTracker(w: f.dialect.w, author: "로브")
        m.moveTo(Pos(path: [0], offset: 3)); m.insert("넣"); m.insert("은 "); m.setSelection(anchor: Pos(path: [0], offset: 0), focus: Pos(path: [0], offset: 2)); m.deleteForward()
        XCTAssertEqual(e.changes, 2); XCTAssertEqual(m.para([0])!.string, "\u{FFFC} 넣은 글입니다")
        // 방금 넣은 글을 지우면 그냥 없어진다. 이미 지운 것을 다시 지워도 그대로다.
        m.setSelection(anchor: Pos(path: [0], offset: 0), focus: Pos(path: [0], offset: 3)); m.deleteForward(); XCTAssertEqual(m.para([0])!.string, "\u{FFFC}\u{FFFC}은 글입니다")
        m.moveTo(Pos(path: [0], offset: m.para([0])!.length)); m.deleteBackward(); m.deleteBackward(); XCTAssertTrue(m.para([0])!.string.hasSuffix("입\u{FFFC}\u{FFFC}"), m.para([0])!.string)
        let g = try reopen(f, m, "track"), x = part(g, "word/document.xml"); XCTAssertTrue(x.contains("<w:ins ") && x.contains("w:delText") && x.contains("로브"))
        m.tracker = nil; e.settle(accept: false, all: true); XCTAssertEqual(m.para([0])!.string, "처음 글입니다"); XCTAssertEqual(e.changes, 0)
        m.undo(); e.settle(accept: true, all: true); XCTAssertEqual(m.para([0])!.string, "은 글입"); try reopen(f, m, "accepted")
    }

    func testExportAndTemplates() throws {
        for (n, make) in WordTemplates.list { let d = try make(Self.blank()), (f, m, _) = try open(d); XCTAssertGreaterThan(m.paths.count, 5, n); try reopen(f, m, "본-" + n)
            let l = f.dialect.labels(m.blocks), h = String(decoding: WordExport.html(m.blocks, f.dialect, f.package, title: n), as: UTF8.self), r = String(decoding: WordExport.rtf(m.blocks, l), as: UTF8.self)
            XCTAssertTrue(h.contains("<table") || n == "공문"); XCTAssertEqual(r.filter { $0 == "{" }.count, r.filter { $0 == "}" }.count); XCTAssertFalse(WordExport.text(m.blocks, l).isEmpty)
            if let o = ProcessInfo.processInfo.environment["WORD_OUT"] { try Data(h.utf8).write(to: URL(fileURLWithPath: "\(o)/\(n).html")); try Data(r.utf8).write(to: URL(fileURLWithPath: "\(o)/\(n).rtf")) }
        }
        let (_, m, _) = try open(try WordExport.document(fromText: Data("하나\n둘\t셋\n".utf8), blank: Self.blank())); XCTAssertEqual(m.para([1])!.string, "둘\t셋")
    }
}

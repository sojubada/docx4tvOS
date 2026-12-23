import XCTest
@testable import OfficeCore

let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures")
func out(_ n: String, _ d: Data) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFICE_OUT"] else { return }
    try d.write(to: URL(fileURLWithPath: dir).appendingPathComponent(n))
}

final class WordTests: XCTestCase {
    func open() throws -> (WordDocument, TextEditorModel) {
        let d = try WordDocument(data: Data(contentsOf: fixtures.appendingPathComponent("1-sample.docx")))
        return (d, TextEditorModel(blocks: d.blocks, dialect: d.dialect))
    }
    func path(_ m: TextEditorModel, _ s: String) -> Path { m.paths.first { m.para($0)!.string.contains(s) }! }

    func testUntouchedSaveKeepsEverything() throws {
        let src = try Data(contentsOf: fixtures.appendingPathComponent("1-sample.docx"))
        let (d, m) = try open()
        let saved = try d.save(m.blocks)
        let a = try ZipArchive(data: src), b = try ZipArchive(data: saved)
        XCTAssertEqual(a.names, b.names)
        for n in a.names where n != "word/document.xml" { XCTAssertEqual(try a.read(n), try b.read(n), n) }
        // 본문 XML 도 글자까지 같아야 한다(빈 이름표 표기만 빼고).
        let x = String(decoding: try a.read("word/document.xml"), as: UTF8.self), y = String(decoding: try b.read("word/document.xml"), as: UTF8.self)
        XCTAssertEqual(x, y)
    }

    func testTypingStyleSplitJoinUndo() throws {
        let (d, m) = try open()
        let p = path(m, "이 문서는")
        let before = m.para(p)!.string
        m.moveTo(Pos(path: p, offset: 5))
        m.insert("정말 ")
        XCTAssertTrue(m.para(p)!.string.hasPrefix("이 문서는정말  굵은") || m.para(p)!.string.hasPrefix("이 문서는정말"))
        m.undo(); XCTAssertEqual(m.para(p)!.string, before); XCTAssertFalse(m.isDirty)
        m.redo(); m.undo()
        // 굵은 글 앞뒤로 나누고 다시 붙이면 원래 글이 된다.
        m.moveTo(Pos(path: p, offset: 8)); m.newline()
        XCTAssertEqual(m.focus.offset, 0)
        m.deleteBackward()
        XCTAssertEqual(m.para(p)!.string, before)
        // 서식
        m.setSelection(anchor: Pos(path: p, offset: 0), focus: Pos(path: p, offset: 3))
        m.apply(StylePatch(bold: true, size: 20, color: .some(0x3366CC)))
        XCTAssertTrue(m.currentStyle.bold); XCTAssertEqual(m.currentStyle.size, 20)
        m.moveTo(Pos(path: path(m, "가운데"), offset: 0)); m.apply(ParaPatch(align: .right, list: .number))
        let saved = try d.save(m.blocks)
        try out("typed.docx", saved)
        let again = try WordDocument(data: saved)
        XCTAssertEqual(WordDocument.digest(again.blocks), WordDocument.digest(m.blocks))
        let s = String(decoding: try ZipArchive(data: saved).read("word/document.xml"), as: UTF8.self)
        XCTAssertTrue(s.contains("<w:hyperlink ")); XCTAssertTrue(s.contains("w:bookmarkStart"))
    }

    func testHangulAndPendingStyle() throws {
        let (_, m) = try open()
        let p = path(m, "그림 앞")
        m.moveTo(Pos(path: p, offset: 4))
        m.apply(StylePatch(bold: true))
        for c in "gksrmf" { m.jamo(HangulComposer.jamo(forLatin: c)!) }
        XCTAssertEqual(m.para(p)!.string, "그림 앞한글")
        XCTAssertTrue(m.currentStyle.bold)
        m.deleteBackward(); XCTAssertEqual(m.para(p)!.string, "그림 앞한그")
        m.insert(" "); m.undo()
        XCTAssertFalse(m.para(p)!.string.contains("한그"))
    }

    func testDeleteAcrossParagraphsAndTable() throws {
        let (d, m) = try open()
        m.setSelection(anchor: Pos(path: path(m, "첫째"), offset: 1), focus: Pos(path: path(m, "셋째"), offset: 1))
        m.deleteBackward()
        XCTAssertNotNil(m.paths.first { m.para($0)!.string == "첫째 항목" })
        // 표 안
        let c = path(m, "값 1-1")
        m.moveTo(Pos(path: c, offset: 0)); m.insert("A"); XCTAssertEqual(m.para(c)!.string, "A값 1-1")
        m.insertRowBelow(); m.insert("새 줄")
        XCTAssertTrue(m.moveCell(forward: true))
        if case .table(let t)? = m.blocks.first(where: { if case .table = $0 { return true }; return false }) { XCTAssertEqual(t.rows.map { $0.cells[0].merge }, [.none, .start, .cont, .cont]) }
        m.selectAll(); m.apply(StylePatch(underline: true))
        let saved = try d.save(m.blocks); try out("table.docx", saved)
        XCTAssertEqual(WordDocument.digest(try WordDocument(data: saved).blocks), WordDocument.digest(m.blocks))
        m.deleteRow()
        XCTAssertEqual(m.find("a값"), true); XCTAssertEqual(m.selectedText, "A값")
        XCTAssertGreaterThan(m.replaceAll("문단", with: "단락"), 25)
    }

    func testListLabelsAndTable() throws {
        let (d, m) = try open()
        let l = d.dialect.labels(m.blocks)
        XCTAssertEqual(l[path(m, "첫째")], "•"); XCTAssertEqual(l[path(m, "하나")], "1."); XCTAssertEqual(l[path(m, "둘")] ?? "", "•")
        guard case .table(let t)? = m.blocks.first(where: { if case .table = $0 { return true }; return false }) else { return XCTFail() }
        XCTAssertEqual(t.rows[1].cells[0].merge, .start); XCTAssertEqual(t.rows[2].cells[0].merge, .cont)
        XCTAssertGreaterThan(t.rows[1].cells[1].borders.bottom.width, 0)
        m.moveTo(Pos(path: path(m, "그림 앞"), offset: 0)); m.insertBlocks([d.dialect.makeTable(rows: 2, cols: 2, width: 400)])
        m.insert("칸"); try out("newtable.docx", try d.save(m.blocks))
    }

    func testBroken() throws {
        let src = try Data(contentsOf: fixtures.appendingPathComponent("1-sample.docx"))
        var rng = SystemRandomNumberGenerator()
        for k in 0..<60 {
            var d = src
            if k % 2 == 0 { d = d.prefix(Int.random(in: 0..<d.count, using: &rng)) }
            else { for _ in 0..<20 { d[Int.random(in: 0..<d.count, using: &rng)] = UInt8.random(in: 0...255, using: &rng) } }
            _ = try? WordDocument(data: Data(d))
        }
        XCTAssertThrowsError(try XDocument(Data("<a><b></a>".utf8)))
        XCTAssertThrowsError(try XDocument(Data("<!DOCTYPE x><a/>".utf8)))
    }
}

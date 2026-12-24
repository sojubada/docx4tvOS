import XCTest
@testable import OfficeCore

final class PrintTests: XCTestCase {
    func testMessageRoundTrip() throws {
        var m = IppMessage(.printJob, id: 7, printer: "ipp://h/ipp/print", user: "로브")
        m.add(.operation, "document-format", .mime("application/pdf"))
        m.add(.job, "copies", .int(3)); m.add(.job, "page-ranges", .range(1, 4)); m.add(.job, "x", [.keyword("a"), .keyword("b")])
        let r = try IppMessage(m.encoded())
        XCTAssertEqual(r.code, 2); XCTAssertEqual(r.id, 7)
        XCTAssertEqual(r.string("requesting-user-name"), "로브"); XCTAssertEqual(r.number("copies"), 3); XCTAssertEqual(r.strings("x"), ["a", "b"])
        // 끊기거나 뒤집힌 답에도 죽지 않는다.
        let b = [UInt8](m.encoded())
        for n in 0..<b.count { _ = try? IppMessage(Data(b[0..<n])); var c = b; c[n] ^= 0xFF; _ = try? IppMessage(Data(c)) }
        // 이름 길이 제한은 글자 가운데를 자르지 않는다.
        m.add(.operation, "job-name", .name(String(repeating: "한", count: 200)))
        XCTAssertEqual(try IppMessage(m.encoded()).string("job-name"), String(repeating: "한", count: 85))
    }
    func testAbility() {
        var m = IppMessage(.getPrinter, id: 1, printer: "", user: "")
        m.add(.printer, "document-format-supported", .mime("image/urf"), .mime("image/jpeg"))
        m.add(.printer, "urf-supported", .keyword("CP1"), .keyword("RS300-600"), .keyword("SRGB24"), .keyword("W8"), .keyword("DM3"))
        m.add(.printer, "media-supported", .keyword("na_letter_8.5x11in"), .keyword("iso_a4_210x297mm"), .keyword("custom_min_1x1in"), .keyword("jis_b5_182x257mm"))
        m.add(.printer, "media-ready", .keyword("na_letter_8.5x11in"))
        m.add(.printer, "sides-supported", .keyword("one-sided"), .keyword("two-sided-long-edge"), .keyword("two-sided-short-edge"))
        m.add(.printer, "copies-supported", .range(1, 1)); m.add(.printer, "printer-state-reasons", .keyword("media-empty-error"))
        let a = PrinterAbility(m)
        XCTAssertEqual(a.supported, [.urf]); XCTAssertEqual(a.urfDPI, 300); XCTAssertEqual(a.urfBack, 3); XCTAssertTrue(a.color && a.duplex)
        XCTAssertEqual(a.papers.map(\.title), ["레터", "A4", "B5"]); XCTAssertEqual(a.repeats(3), 3); XCTAssertEqual(a.stateText, "준비됨 · 용지 없음")
        XCTAssertTrue(PrintPaper.a4.matches(841.9, 595.3))
        var t = PrintTicket(); t.flip = .side
        XCTAssertEqual(t.sides, "two-sided-long-edge"); t.landscape = true; XCTAssertEqual(t.sides, "two-sided-short-edge")
    }
    func testTxt() {
        let e = ["txtvers=1", "rp=ipp/print", "URF=W8,SRGB24", "ty=복합기", "flag", ""].flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) }
        XCTAssertEqual(TxtRecord.parse(Data(e)), ["txtvers": "1", "rp": "ipp/print", "urf": "W8,SRGB24", "ty": "복합기"])
        XCTAssertEqual(TxtRecord.parse(Data([200, 1])), [:]); XCTAssertEqual(TxtRecord.parse(nil), [:])
    }
    func testRange() {
        XCTAssertEqual(PageRange.parse("", count: 3), [0, 1, 2]); XCTAssertEqual(PageRange.parse("1-2, 5~", count: 6), [0, 1, 4, 5]); XCTAssertEqual(PageRange.parse("-2", count: 6), [0, 1])
        for s in ["0", "9", "a", "3-1", "1-2-3", ","] { XCTAssertNil(PageRange.parse(s, count: 6), s) }
    }
    /// 바깥 도구(CUPS)로 풀어 볼 파일을 남긴다.
    func testUrf() throws {
        for color in [true, false] {
            let bpp = color ? 3 : 1, w = 700, h = 900
            var u = UrfWriter(pages: 2, color: color), raw: [UInt8] = []
            for page in 0..<2 {
                u.begin(width: w, height: h, dpi: 300, sides: "two-sided-long-edge")
                for y in 0..<h {
                    var r = [UInt8](repeating: 255, count: w * bpp)
                    if y > 300, y < 620 { for x in 0..<w * bpp where (x / bpp) % 97 > 40 { r[x] = UInt8(truncatingIfNeeded: x / bpp * (y / 20) * (page + 1) + x % bpp * 50) } }
                    if y > 700 { for x in 0..<w * bpp { r[x] = UInt8.random(in: 0...3) * 60 } }
                    raw += r
                    r.withUnsafeBufferPointer { u.row($0) }
                }
            }
            if let d = ProcessInfo.processInfo.environment["PRINT_OUT"] {
                try u.out.write(to: URL(fileURLWithPath: "\(d)/\(bpp).urf")); try Data(raw).write(to: URL(fileURLWithPath: "\(d)/\(bpp).raw"))
            }
            XCTAssertEqual(Array(u.out.prefix(12)), Array("UNIRAST".utf8) + [0, 0, 0, 0, 2])
        }
        if let d = ProcessInfo.processInfo.environment["PRINT_OUT"], let uri = ProcessInfo.processInfo.environment["PRINT_URI"] {
            var g = IppMessage(.getPrinter, id: 1, printer: uri, user: "시험"); g.add(.operation, "requested-attributes", PrinterAbility.asked.map { .keyword($0) })
            try g.encoded().write(to: URL(fileURLWithPath: d + "/get.ipp"))
            if let a = try? Data(contentsOf: URL(fileURLWithPath: d + "/get.answer")) {
                let r = PrinterAbility(try IppMessage(a))
                print("ABILITY", r.model, r.supported, r.urf, r.papers.map(\.title), r.ready, r.sides, r.color, r.maxCopies, r.stateText)
                for (f, n) in [(PrintFormat.urf, "3.urf"), (.pdf, "a.pdf")] {
                    var j = IppMessage(.printJob, id: 2, printer: uri, user: "시험"); j.add(.operation, "job-name", .name("시험 문서")); j.add(.operation, "document-format", .mime(f.rawValue))
                    var t = PrintTicket(); t.copies = 2; t.flip = .side
                    r.apply(t, to: &j, format: f)
                    try (j.encoded() + ((try? Data(contentsOf: URL(fileURLWithPath: d + "/" + n))) ?? Data("%PDF-1.4".utf8))).write(to: URL(fileURLWithPath: d + "/job-\(f == .pdf ? "pdf" : "urf").ipp"))
                }
            }
            for n in ["urf", "pdf"] { if let a = try? Data(contentsOf: URL(fileURLWithPath: d + "/job-\(n).answer")) { let m = try IppMessage(a); print("JOB", n, m.code, m.trouble, m.number("job-id") ?? -1, m.number("job-state") ?? -1) } }
        }
    }
}

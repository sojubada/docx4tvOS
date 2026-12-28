import CoreText
import UIKit

/// 인쇄할 쪽 하나. 원점은 왼쪽 위, y 는 아래로, 단위 pt. 그리기는 뒤 스레드에서 불린다.
struct PrintPage {
    let size: CGSize
    let draw: (CGContext) -> Void
    static let blank = PrintPage(size: CGSize(width: 595, height: 842)) { _ in }
    var landscape: Bool { size.width > size.height + 1 }
}

/// 앱마다 다른 고를 거리(맞춤, 시트, 한 장에 몇 장…).
struct PrintChoice {
    let id: String, icon: String, title: String
    let items: [String]
    var at: Int
}

/// 앱이 채우는 것: 종이가 정해지면 쪽을 나눠 준다.
protocol PrintSource: AnyObject {
    var choices: [PrintChoice] { get set }
    /// 문서에 적힌 용지 크기(pt). 프린터에 같은 것이 있으면 그것으로 시작한다.
    var wanted: CGSize? { get }
    /// 메인에서 불러 지금 설정을 담고, 돌려준 일은 뒤에서 한다.
    func plan(_ paper: PrintPaper) -> () throws -> [PrintPage]
}

enum PrintRenderer {
    static let queue = DispatchQueue(label: "print.render", qos: .userInitiated)

    /// 세로 종이 위에 쪽을 앉힌다. 문맥은 종이의 왼쪽 아래가 원점, 단위 pt.
    /// 가로 쪽은 왼쪽으로 90도 돌리고(IPP 의 landscape 와 같은 방향), 크기가 다르면 비율대로 맞춘다.
    static func place(_ page: PrintPage, on paper: PrintPaper, _ c: CGContext) {
        var w = CGFloat(paper.width), h = CGFloat(paper.height)
        c.saveGState()
        if page.landscape { c.translateBy(x: w, y: 0); c.rotate(by: .pi / 2); swap(&w, &h) }
        c.translateBy(x: 0, y: h); c.scaleBy(x: 1, y: -1)
        if abs(w - page.size.width) > 4 || abs(h - page.size.height) > 4 {
            let k = min(w / page.size.width, h / page.size.height)
            c.translateBy(x: (w - page.size.width * k) / 2, y: (h - page.size.height * k) / 2); c.scaleBy(x: k, y: k)
        }
        c.clip(to: CGRect(origin: .zero, size: page.size))
        page.draw(c)
        c.restoreGState()
    }

    private static func bitmap(_ w: Int, _ h: Int, color: Bool) -> CGContext? {
        color ? CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
              : CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)
    }
    private static func white(_ c: CGContext) { c.setFillColor(UIColor.white.cgColor); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height)) }

    /// 미리보기: 보낼 때와 같은 길로 그린다. 가로 쪽은 읽기 좋게 가로로 보여 준다.
    static func preview(_ page: PrintPage, paper: PrintPaper, color: Bool, side: CGFloat) -> CGImage? {
        let k = side / CGFloat(paper.height), w = Int((CGFloat(paper.width) * k).rounded()), h = Int(side)
        guard let c = page.landscape ? bitmap(h, w, color: color) : bitmap(w, h, color: color) else { return nil }
        white(c)
        if page.landscape { c.translateBy(x: 0, y: CGFloat(w)); c.rotate(by: -.pi / 2) }
        c.scaleBy(x: k, y: k)
        c.interpolationQuality = .high
        place(page, on: paper, c)
        return c.makeImage()
    }

    static func write(_ pages: [PrintPage], ticket t: PrintTicket, ability a: PrinterAbility, format: PrintFormat, name: String, to u: URL, stop: @escaping () -> Bool, progress: @escaping (Int) -> Void) throws {
        var list = pages
        let times = a.repeats(t.copies)
        if times > 1 {
            if t.flip != .none, list.count % 2 == 1 { list.append(.blank) }
            list = Array(repeating: list, count: times).flatMap { $0 }
        }
        switch format {
        case .pdf: try pdf(list, t, name, u, stop, progress)
        case .urf: try urf(list, t, a, u, stop, progress)
        }
        if stop() { throw ZipError("취소했습니다") }
    }

    /// PDF 로 내보내기: 쪽마다 제 크기 그대로(가로는 가로로).
    static func pdfData(_ pages: [PrintPage], name: String) throws -> Data {
        let d = NSMutableData()
        guard let to = CGDataConsumer(data: d as CFMutableData), let c = CGContext(consumer: to, mediaBox: nil, [kCGPDFContextTitle: name, kCGPDFContextCreator: AppProfile.current.name] as CFDictionary) else { throw ZipError("PDF 를 만들지 못했습니다") }
        for p in pages {
            autoreleasepool {
                var box = CGRect(origin: .zero, size: p.size)
                c.beginPage(mediaBox: &box)
                c.translateBy(x: 0, y: p.size.height); c.scaleBy(x: 1, y: -1); c.clip(to: box)
                p.draw(c)
                c.endPage()
            }
        }
        c.closePDF()
        return d as Data
    }

    private static func pdf(_ pages: [PrintPage], _ t: PrintTicket, _ name: String, _ u: URL, _ stop: () -> Bool, _ progress: (Int) -> Void) throws {
        var box = CGRect(x: 0, y: 0, width: t.paper.width, height: t.paper.height)
        guard let c = CGContext(u as CFURL, mediaBox: &box, [kCGPDFContextTitle: name, kCGPDFContextCreator: AppProfile.current.name] as CFDictionary) else { throw ZipError("PDF 를 만들지 못했습니다") }
        for (i, p) in pages.enumerated() where !stop() {
            autoreleasepool { c.beginPDFPage(nil); place(p, on: t.paper, c); c.endPDFPage() }
            progress(i + 1)
        }
        c.closePDF()
    }

    /// AirPrint 그림. 한 쪽을 가로띠로 나눠 그려 600dpi 에서도 메모리를 64MB 안쪽으로 쓴다.
    private static func urf(_ pages: [PrintPage], _ t: PrintTicket, _ a: PrinterAbility, _ u: URL, _ stop: () -> Bool, _ progress: (Int) -> Void) throws {
        let color = t.color ? a.urfColor : !a.urfGray, dpi = a.urfDPI, k = CGFloat(dpi) / 72
        let w = Int((CGFloat(t.paper.width) * k).rounded()), h = Int((CGFloat(t.paper.height) * k).rounded())
        let per = color ? 4 : 1, band = min(h, max(64, 64_000_000 / (w * per)))
        guard let c = bitmap(w, band, color: color), let base = c.data?.assumingMemoryBound(to: UInt8.self) else { throw ZipError("메모리가 모자랍니다") }
        FileManager.default.createFile(atPath: u.path, contents: nil)
        let f = try FileHandle(forWritingTo: u)
        defer { try? f.close() }
        var out = UrfWriter(pages: pages.count, color: color)
        var row = [UInt8](repeating: 255, count: w * out.bpp)
        // 뒷면을 거꾸로 받는 프린터가 있다(PWG 5102.4 의 sheet-back 과 같은 규칙).
        var sx: CGFloat = 1, sy: CGFloat = 1
        switch (a.urfBack, t.sides) {
        case (2, "two-sided-long-edge"): sy = -1
        case (2, "two-sided-short-edge"): sx = -1
        case (3, "two-sided-long-edge"), (4, "two-sided-short-edge"): sx = -1; sy = -1
        default: break
        }
        for (i, p) in pages.enumerated() where !stop() {
            out.begin(width: w, height: h, dpi: dpi, sides: t.sides)
            var top = 0
            while top < h {
                let n = min(band, h - top)
                autoreleasepool {
                    c.saveGState()
                    white(c)
                    c.translateBy(x: 0, y: CGFloat(band - h + top))
                    if i % 2 == 1, sx < 0 || sy < 0 { c.translateBy(x: sx < 0 ? CGFloat(w) : 0, y: sy < 0 ? CGFloat(h) : 0); c.scaleBy(x: sx, y: sy) }
                    c.scaleBy(x: k, y: k)
                    c.interpolationQuality = .high
                    place(p, on: t.paper, c)
                    c.restoreGState()
                    c.flush()
                }
                for y in 0..<n {
                    let s = base + y * c.bytesPerRow
                    if color {
                        row.withUnsafeMutableBufferPointer { r in
                            var j = 0
                            for x in 0..<w { r[j] = s[x * 4]; r[j + 1] = s[x * 4 + 1]; r[j + 2] = s[x * 4 + 2]; j += 3 }
                        }
                        row.withUnsafeBufferPointer { out.row($0) }
                    } else { out.row(UnsafeBufferPointer(start: s, count: w)) }
                }
                try f.write(contentsOf: out.take())
                top += n
            }
            progress(i + 1)
        }
    }
}

/// 메모 목록을 인쇄할 쪽으로 만든다(문서 맨 뒤에 붙인다).
enum MemoPages {
    static func make(_ l: [MemoThread], title: String, paper: PrintPaper) -> [PrintPage] {
        let t = NSMutableAttributedString()
        func add(_ s: String, _ size: CGFloat, _ bold: Bool, _ color: UIColor = .black, indent: CGFloat = 0, before: CGFloat = 0) {
            let p = NSMutableParagraphStyle(); p.firstLineHeadIndent = indent; p.headIndent = indent; p.paragraphSpacingBefore = before; p.lineSpacing = 2
            var st = CharStyle(); st.size = Double(size); st.bold = bold
            t.append(NSAttributedString(string: s + "\n", attributes: [.init(kCTFontAttributeName as String): FontBook.font(st), .init(kCTForegroundColorAttributeName as String): color.cgColor, .paragraphStyle: p]))
        }
        add("메모 — \(title)", 15, true)
        for (i, m) in l.enumerated() {
            add("\(i + 1). \(m.place)" + (m.done ? "  [해결]" : ""), 11, true, before: 12)
            if !m.quote.isEmpty { add("“\(m.quote.prefix(200).replacingOccurrences(of: "\n", with: " "))”", 9.5, false, .darkGray, indent: 14) }
            for (k, x) in m.items.enumerated() {
                add((k == 0 ? "" : "↳ ") + "\(x.author)   \(MemoDate.shown(x.date))", 9.5, true, UIColor(white: 0.25, alpha: 1), indent: k == 0 ? 14 : 28, before: 4)
                add(x.text.replacingOccurrences(of: "\n", with: "\u{2028}"), 10.5, false, indent: k == 0 ? 14 : 28)
            }
        }
        let size = CGSize(width: paper.width, height: paper.height), box = CGRect(origin: .zero, size: size).insetBy(dx: 50, dy: 50)
        let setter = CTFramesetterCreateWithAttributedString(t)
        var out: [PrintPage] = [], at = 0
        while at < t.length, out.count < 200 {
            let f = CTFramesetterCreateFrame(setter, CFRange(location: at, length: 0), CGPath(rect: box, transform: nil), nil)
            let n = CTFrameGetVisibleStringRange(f).length
            guard n > 0 else { break }
            at += n
            out.append(PrintPage(size: size) { c in
                c.textMatrix = .identity
                c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)
                CTFrameDraw(f, c)
            })
        }
        return out
    }
}

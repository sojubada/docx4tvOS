import CoreText
import UIKit

/// 종이에 늘 있는 것: 머리글·바닥글·쪽 번호, 워터마크, 쪽 테두리. 화면과 인쇄가 같이 쓴다.
final class PageFurniture {
    private struct Band { let root: XNode; let dialect: WordDialect; let hasFields: Bool }
    private var bands: [String: Band] = [:], made: [String: FlowLayout] = [:]
    private let page: WordDocument.Page, border: CellEdge?, mark: String?, package: OfficePackage
    private let names: (header: String?, footer: String?, firstHeader: String?, firstFooter: String?)
    private let titled: Bool, painter = FlowPainter()

    init(blocks: [Block], extras e: WordDocument.Extras, part: String) {
        let s = WordEditor.sect(blocks)
        page = WordDocument.page(s); border = WordEditor.border(s); mark = WordEditor.watermark(blocks, e.package, part); package = e.package
        titled = Num.on(s?.child("titlePg")) ?? false
        func name(_ f: Bool, _ first: Bool) -> String? { WordEditor.bandPart(blocks, e.package, part, footer: f, first: first) }
        names = (name(false, false), name(true, false), name(false, true), name(true, true))
        for p in Set([names.header, names.footer, names.firstHeader, names.firstFooter].compactMap { $0 }) {
            guard let x = e.package.xmlIfPresent(p) else { continue }
            var f = false; x.root.walk { if $0.local == "fldSimple" || $0.local == "fldChar" { f = true } }
            bands[p] = Band(root: x.root, dialect: WordDialect(package: e.package, part: p, prefix: x.root.prefix), hasFields: f)
        }
        painter.image = { try? e.package.zip.read($0) }
    }

    func draw(_ c: CGContext, _ r: CGRect, _ i: Int, _ n: Int) {
        if let mark { watermark(c, mark, r) }
        let first = titled && i == 0
        if let h = first ? names.firstHeader : names.header { band(c, h, r, i, n, footer: false) }
        if let f = first ? names.firstFooter : names.footer { band(c, f, r, i, n, footer: true) }
        if let b = border { c.setStrokeColor(Theme.rgb(b.color).cgColor); c.setLineWidth(CGFloat(b.width)); c.stroke(r.insetBy(dx: 24, dy: 24)) }
    }
    private func band(_ c: CGContext, _ p: String, _ r: CGRect, _ i: Int, _ n: Int, footer: Bool) {
        guard let b = bands[p] else { return }
        let key = b.hasFields ? "\(p)|\(i)|\(n)" : p
        let l: FlowLayout
        if let old = made[key] { l = old } else {
            let blocks = b.dialect.blocks(Self.fill(b.root, page: i + 1, of: n).children)
            l = FlowLayout(blocks: blocks, geometry: .init(width: CGFloat(page.w), height: nil, insets: UIEdgeInsets(top: 0, left: CGFloat(page.left), bottom: 0, right: CGFloat(page.right))), labels: b.dialect.labels(blocks), textColor: Theme.rgb(0x404040))
            if made.count > 200 { made.removeAll() }
            made[key] = l
        }
        let y = footer ? r.minY + CGFloat(page.h - page.footer) - l.size.height : r.minY + CGFloat(page.header)
        c.saveGState(); c.translateBy(x: r.minX, y: y)
        let all = CGRect(x: 0, y: -1000, width: 5000, height: 5000)
        painter.back(c, l, all); painter.text(c, l, all); c.restoreGState()
    }
    /// 쪽 번호 필드의 결과를 이 쪽의 것으로.
    private static func fill(_ root: XNode, page: Int, of n: Int) -> XNode {
        func value(_ code: String) -> String? { let k = code.trimmingCharacters(in: .whitespaces).uppercased(); return k.hasPrefix("PAGE") && !k.hasPrefix("PAGEREF") ? String(page) : k.hasPrefix("NUMPAGES") || k.hasPrefix("SECTIONPAGES") ? String(n) : nil }
        let r = root.deep(); var code = "", put: String?, state = 0
        func walk(_ x: XNode) {
            if x.local == "fldSimple", let v = value(x.attr("instr") ?? "") { var done = false; x.walk { if $0.local == "t" { $0.children = [XNode(text: done ? "" : v)]; done = true } }; return }
            for c in x.elements {
                switch c.local {
                case "fldChar": switch c.attr("fldCharType") { case "begin": code = ""; state = 1; case "separate": put = value(code); state = 2; default: state = 0; put = nil }
                case "instrText": code += c.allText
                case "t" where state == 2 && put != nil: c.children = [XNode(text: put!)]; put = ""
                default: walk(c)
                }
            }
        }
        walk(r); return r
    }
    private func watermark(_ c: CGContext, _ t: String, _ r: CGRect) {
        let w = r.width * 0.62, f0 = CTFontCreateWithName("Pretendard-Bold" as CFString, 100, nil)
        func line(_ f: CTFont) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): f, .init(kCTForegroundColorAttributeName as String): UIColor(white: 0.75, alpha: 0.5).cgColor])) }
        let k = min(1.6, w / max(1, CGFloat(CTLineGetTypographicBounds(line(f0), nil, nil, nil)))), f = CTFontCreateWithName("Pretendard-Bold" as CFString, 100 * k, nil), l = line(f), real = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
        c.saveGState(); c.translateBy(x: r.midX, y: r.midY); c.rotate(by: -.pi / 4); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: -real / 2, y: 35 * k); CTLineDraw(l, c); c.restoreGState()
    }
}

import CoreText
import ImageIO
import UIKit

/// 배치가 끝난 글을 그린다. 화면(FlowView)과 인쇄가 같은 것을 쓴다.
final class FlowPainter {
    let textColor: UIColor
    var image: ((String) -> Data?)?
    var chart: ((String) -> ChartSpec?)?
    private var images: [String: CGImage] = [:]
    private var badImages = Set<String>()

    init(textColor: UIColor = .black) { self.textColor = textColor }

    /// 글 뒤의 칠과 테두리. view 는 문서 좌표(pt, y 아래로).
    func back(_ c: CGContext, _ layout: FlowLayout, _ view: CGRect) {
        for d in layout.decos where d.rect.maxY >= view.minY && d.rect.minY <= view.maxY {
            if let f = d.fill { c.setFillColor(Theme.rgb(f).cgColor); c.fill(d.rect) }
        }
        for d in layout.decos where d.rect.maxY >= view.minY && d.rect.minY <= view.maxY { if let b = d.borders { Self.stroke(c, d.rect, b) } }
    }
    func text(_ c: CGContext, _ layout: FlowLayout, _ view: CGRect) {
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for f in layout.frames where f.bottom >= view.minY && f.top <= view.maxY {
            for (i, l) in f.layout.lines.enumerated() where f.tops[i] + l.height >= view.minY && f.tops[i] <= view.maxY { drawLine(c, f, i, l) }
            if ParaLayout.showsMarks, let l = f.layout.lines.last {
                let m = CTLineCreateWithAttributedString(NSAttributedString(string: "↵", attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, CGFloat(f.para.style.base.size) * 0.8, nil), .init(kCTForegroundColorAttributeName as String): Theme.rgb(0x5B8DEF).cgColor]))
                c.textPosition = CGPoint(x: f.x + l.x + l.width + 1, y: (f.tops.last ?? 0) + l.baseline); CTLineDraw(m, c)
            }
            if let lb = f.layout.label, let l0 = f.layout.lines.first, f.top + l0.height >= view.minY {
                c.textPosition = CGPoint(x: f.x + lb.x, y: f.top + l0.baseline); CTLineDraw(lb.line, c)
            }
        }
    }

    private static func stroke(_ c: CGContext, _ r: CGRect, _ b: CellBorders) {
        func line(_ e: CellEdge, _ a: CGPoint, _ z: CGPoint) {
            guard e.width > 0 else { return }
            c.setStrokeColor(Theme.rgb(e.color).cgColor); c.setLineWidth(CGFloat(e.width))
            c.move(to: a); c.addLine(to: z); c.strokePath()
        }
        line(b.top, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)); line(b.bottom, CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY))
        line(b.left, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)); line(b.right, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
    }

    private func drawLine(_ c: CGContext, _ f: FlowLayout.ParaFrame, _ i: Int, _ l: ParaLayout.Line) {
        guard !l.range.isEmpty else { return }
        let base = CGPoint(x: f.x + l.x, y: f.tops[i] + l.baseline)
        let runs = CTLineGetGlyphRuns(l.ct) as? [CTRun] ?? []
        var over: [() -> Void] = []
        for run in runs {
            let at = CTRunGetAttributes(run) as NSDictionary
            let hl = at[ParaLayout.highlightKey.rawValue], st = at[ParaLayout.strikeKey.rawValue], bx = at[ParaLayout.boxKey.rawValue], ob = at[ParaLayout.objectKey.rawValue] as? Obj
            guard hl != nil || st != nil || ob != nil || bx != nil else { continue }
            var a: CGFloat = 0, d: CGFloat = 0
            let w = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &a, &d, nil))
            let r = CTRunGetStringRange(run)
            let x = base.x + CGFloat(CTLineGetOffsetForStringIndex(l.ct, r.location, nil))
            if let hl { c.setFillColor(hl as! CGColor); c.fill(CGRect(x: x, y: base.y - a, width: w, height: a + d)) }
            if st != nil { over.append { c.setFillColor(self.textColor.cgColor); c.fill(CGRect(x: x, y: base.y - a * 0.32, width: w, height: max(0.6, a * 0.05))) } }
            if bx != nil { c.setStrokeColor(textColor.cgColor); c.setLineWidth(0.5); c.stroke(CGRect(x: x - 0.5, y: base.y - a, width: w + 1, height: a + d)) }
            if let ob { over.append { self.drawObject(c, ob, CGRect(x: x, y: base.y - a, width: w, height: a)) } }
        }
        c.textPosition = base
        CTLineDraw(l.ct, c)
        for f in over { f() }
    }

    private func drawObject(_ c: CGContext, _ o: Obj, _ r: CGRect) {
        switch o.kind {
        case .image(let part, _, _):
            guard var img = picture(part) else { return placeholder(c, "그림", r) }
            if o.crop.contains(where: { $0 > 0 }) {
                let w = CGFloat(img.width), h = CGFloat(img.height), k = o.crop.map { CGFloat($0) }
                if let x = img.cropping(to: CGRect(x: w * k[0], y: h * k[1], width: max(1, w * (1 - k[0] - k[2])), height: max(1, h * (1 - k[1] - k[3])))) { img = x }
            }
            let side = o.turn.truncatingRemainder(dividingBy: 180) != 0 && o.turn.truncatingRemainder(dividingBy: 90) == 0, w = side ? r.height : r.width, h = side ? r.width : r.height
            c.saveGState(); c.translateBy(x: r.midX, y: r.midY); c.rotate(by: CGFloat(o.turn) * .pi / 180); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high
            c.draw(img, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)); c.restoreGState()
            if let l = o.node.first(where: { $0.local == "spPr" })?.child("ln"), l.child("noFill") == nil, let v = Num.hex(l.first { $0.local == "srgbClr" }?.attr("val")) {
                c.setStrokeColor(Theme.rgb(v).cgColor); c.setLineWidth(CGFloat(l.attr("w").flatMap(Double.init) ?? 9525) / 12700); c.stroke(r)
            }
        case .chart(let part, _, _):
            if let s = chart?(part) { ChartPainter.draw(c, s, r) } else { placeholder(c, "차트", r) }
        case .shape(let s, _, _):
            c.saveGState(); c.translateBy(x: r.midX, y: r.midY); c.rotate(by: CGFloat(o.turn) * .pi / 180); c.translateBy(x: -r.midX, y: -r.midY)
            let p = Self.outline(s.preset, r.insetBy(dx: CGFloat(s.lineWidth) / 2, dy: CGFloat(s.lineWidth) / 2))
            if let f = s.fill { c.addPath(p); c.setFillColor(Theme.rgb(f).cgColor); c.fillPath() }
            if let l = s.line { c.addPath(p); c.setStrokeColor(Theme.rgb(l).cgColor); c.setLineWidth(CGFloat(s.lineWidth)); c.strokePath() }
            Self.words(c, s.text, r.insetBy(dx: 7, dy: 4), size: CGFloat(s.size), color: Theme.rgb(s.textColor), center: o.node.first { $0.local == "bodyPr" }?.attr("anchor") == "ctr")
            c.restoreGState()
        case .deleted(let t):
            guard ParaLayout.showsTracked else { return }
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, max(5, r.height * 1.04), nil), .init(kCTForegroundColorAttributeName as String): Theme.rgb(0xC0392B).cgColor]))
            c.saveGState(); c.clip(to: r.insetBy(dx: 0, dy: -4)); c.textPosition = CGPoint(x: r.minX, y: r.maxY); CTLineDraw(l, c); c.restoreGState()
            c.setFillColor(Theme.rgb(0xC0392B).cgColor); c.fill(CGRect(x: r.minX, y: r.midY + r.height * 0.12, width: r.width, height: 0.9))
        case .label(let s, let w, _):
            if w > 0 { placeholder(c, s, r); return }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
                .init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, max(6, r.height * 1.05), nil), .init(kCTForegroundColorAttributeName as String): textColor.cgColor]))
            c.textPosition = CGPoint(x: r.minX, y: r.maxY); CTLineDraw(line, c)
        default: break
        }
    }
    /// 자주 쓰는 도형의 테두리. 모르는 것은 네모.
    static func outline(_ p: String, _ r: CGRect) -> CGPath {
        let m = CGMutablePath()
        func poly(_ l: [(CGFloat, CGFloat)]) { m.addLines(between: l.map { CGPoint(x: r.minX + r.width * $0.0, y: r.minY + r.height * $0.1) }); m.closeSubpath() }
        switch p {
        case "ellipse": m.addEllipse(in: r)
        case "roundRect", "flowChartAlternateProcess": let k = min(r.width, r.height) * 0.166; m.addRoundedRect(in: r, cornerWidth: k, cornerHeight: k)
        case "triangle": poly([(0.5, 0), (1, 1), (0, 1)])
        case "rtTriangle": poly([(0, 0), (1, 1), (0, 1)])
        case "diamond", "flowChartDecision": poly([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
        case "rightArrow": poly([(0, 0.25), (0.65, 0.25), (0.65, 0), (1, 0.5), (0.65, 1), (0.65, 0.75), (0, 0.75)])
        case "leftArrow": poly([(1, 0.25), (0.35, 0.25), (0.35, 0), (0, 0.5), (0.35, 1), (0.35, 0.75), (1, 0.75)])
        case "downArrow": poly([(0.25, 0), (0.25, 0.65), (0, 0.65), (0.5, 1), (1, 0.65), (0.75, 0.65), (0.75, 0)])
        case "upArrow": poly([(0.25, 1), (0.25, 0.35), (0, 0.35), (0.5, 0), (1, 0.35), (0.75, 0.35), (0.75, 1)])
        case "star5": poly((0..<10).map { i in let a = CGFloat(i) * .pi / 5 - .pi / 2, k: CGFloat = i % 2 == 0 ? 0.5 : 0.2; return (0.5 + cos(a) * k, 0.5 + sin(a) * k) })
        case "hexagon": poly([(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)])
        case "line", "straightConnector1": m.move(to: CGPoint(x: r.minX, y: r.minY)); m.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        case "wedgeRoundRectCallout", "wedgeRectCallout": poly([(0, 0), (1, 0), (1, 0.8), (0.42, 0.8), (0.25, 1), (0.2, 0.8), (0, 0.8)])
        default: m.addRect(r)
        }
        return m
    }
    static func words(_ c: CGContext, _ t: String, _ r: CGRect, size: CGFloat, color: UIColor, center: Bool) {
        guard !t.isEmpty, r.width > 4, r.height > 4 else { return }
        var al = center ? CTTextAlignment.center : .left
        let ps = withUnsafeMutableBytes(of: &al) { b -> CTParagraphStyle in var s = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: b.baseAddress!)]; return CTParagraphStyleCreate(&s, 1) }
        let a = NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): color.cgColor, .init(kCTParagraphStyleAttributeName as String): ps])
        let f = CTFramesetterCreateWithAttributedString(a), h = min(r.height, CTFramesetterSuggestFrameSizeWithConstraints(f, CFRange(), nil, CGSize(width: r.width, height: 1e5), nil).height + 1)
        let y = center ? r.midY - h / 2 : r.minY
        c.saveGState(); c.translateBy(x: r.minX, y: y + h); c.scaleBy(x: 1, y: -1); c.textMatrix = .identity
        CTFrameDraw(CTFramesetterCreateFrame(f, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: r.width, height: h), transform: nil), nil), c)
        c.restoreGState(); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }
    private func placeholder(_ c: CGContext, _ s: String, _ r: CGRect) {
        c.setFillColor(UIColor(white: 0.93, alpha: 1).cgColor); c.fill(r)
        c.setStrokeColor(UIColor(white: 0.7, alpha: 1).cgColor); c.setLineWidth(0.6); c.stroke(r.insetBy(dx: 0.3, dy: 0.3))
        c.saveGState(); c.clip(to: r)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
            .init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, 9, nil), .init(kCTForegroundColorAttributeName as String): UIColor.darkGray.cgColor]))
        c.textPosition = CGPoint(x: r.minX + 5, y: r.midY + 3); CTLineDraw(line, c)
        c.restoreGState()
    }
    private func picture(_ part: String) -> CGImage? {
        if let i = images[part] { return i }
        guard !badImages.contains(part) else { return nil }
        guard let i = ImageDecode.image(image?(part), max: 2400) else {
            badImages.insert(part); DiagLog.warn(.render, "image failed", detail: "part=\(DiagLog.safePath(part)) n=\(badImages.count)"); return nil
        }
        if images.count > 40 { images.removeAll() }
        images[part] = i
        return i
    }
}

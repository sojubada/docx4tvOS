import CoreText
import ImageIO
import UIKit

/// 배치가 끝난 글을 그린다. 화면(FlowView)과 인쇄가 같은 것을 쓴다.
final class FlowPainter {
    let textColor: UIColor
    var image: ((String) -> Data?)?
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
            let hl = at[ParaLayout.highlightKey.rawValue], st = at[ParaLayout.strikeKey.rawValue], ob = at[ParaLayout.objectKey.rawValue] as? Obj
            guard hl != nil || st != nil || ob != nil else { continue }
            var a: CGFloat = 0, d: CGFloat = 0
            let w = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &a, &d, nil))
            let r = CTRunGetStringRange(run)
            let x = base.x + CGFloat(CTLineGetOffsetForStringIndex(l.ct, r.location, nil))
            if let hl { c.setFillColor(hl as! CGColor); c.fill(CGRect(x: x, y: base.y - a, width: w, height: a + d)) }
            if st != nil { over.append { c.setFillColor(self.textColor.cgColor); c.fill(CGRect(x: x, y: base.y - a * 0.32, width: w, height: max(0.6, a * 0.05))) } }
            if let ob { over.append { self.drawObject(c, ob, CGRect(x: x, y: base.y - a, width: w, height: a)) } }
        }
        c.textPosition = base
        CTLineDraw(l.ct, c)
        for f in over { f() }
    }

    private func drawObject(_ c: CGContext, _ o: Obj, _ r: CGRect) {
        switch o.kind {
        case .image(let part, _, _):
            if let img = picture(part) {
                c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high
                c.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height)); c.restoreGState()
            } else { placeholder(c, "그림", r) }
        case .label(let s, let w, _):
            if w > 0 { placeholder(c, s, r); return }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
                .init(kCTFontAttributeName as String): CTFontCreateWithName("Pretendard-Regular" as CFString, max(6, r.height * 1.05), nil), .init(kCTForegroundColorAttributeName as String): textColor.cgColor]))
            c.textPosition = CGPoint(x: r.minX, y: r.maxY); CTLineDraw(line, c)
        default: break
        }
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

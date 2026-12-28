import CoreText
import UIKit

/// 차트를 간단히 그린다(문서 앱의 화면·인쇄). 모양은 오피스 기본 차트를 따른다.
enum ChartPainter {
    static let colors: [UInt32] = [0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x264478, 0x9E480E, 0x636363, 0x997300]
    private static func label(_ c: CGContext, _ t: String, _ p: CGPoint, size: CGFloat = 8, align: CGFloat = 0.5, bold: Bool = false, color: UIColor = .darkGray) {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName((bold ? "Pretendard-Bold" : "Pretendard-Regular") as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): color.cgColor]))
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        c.textPosition = CGPoint(x: p.x - CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) * align, y: p.y); CTLineDraw(l, c)
    }
    private static func number(_ v: Double) -> String { let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = abs(v) < 10 ? 2 : 0; return f.string(from: NSNumber(value: v)) ?? "\(v)" }
    /// 보기 좋은 눈금 간격.
    private static func step(_ range: Double) -> Double {
        guard range > 0 else { return 1 }
        let r = range / 5, m = pow(10, floor(log10(r))), k = r / m
        return (k <= 1 ? 1 : k <= 2 ? 2 : k <= 5 ? 5 : 10) * m
    }
    static func draw(_ c: CGContext, _ s: ChartSpec, _ r: CGRect) {
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to: r); c.setFillColor(UIColor.white.cgColor); c.fill(r); c.setStrokeColor(UIColor(white: 0.85, alpha: 1).cgColor); c.setLineWidth(0.6); c.stroke(r.insetBy(dx: 0.3, dy: 0.3))
        var a = r.insetBy(dx: 10, dy: 8)
        if !s.title.isEmpty { label(c, s.title, CGPoint(x: r.midX, y: a.minY + 11), size: 12, bold: true); a.origin.y += 18; a.size.height -= 18 }
        let names = s.kind.round ? s.categories : s.series.map(\.name)
        if s.legend, !names.isEmpty {
            let w = names.prefix(10).map { min(90, CGFloat($0.unicodeScalars.reduce(0) { $0 + ($1.value > 0x1100 ? 8 : 5) }) + 18) }, all = w.reduce(0, +)
            var x = max(a.minX, a.midX - all / 2)
            for (i, n) in names.prefix(10).enumerated() where x < a.maxX - 10 { c.setFillColor(Theme.rgb(colors[i % colors.count]).cgColor); c.fill(CGRect(x: x, y: a.maxY - 7, width: 6, height: 6)); label(c, String(n.prefix(10)), CGPoint(x: x + 9, y: a.maxY - 1), align: 0); x += w[i] }
            a.size.height -= 14
        }
        guard a.width > 30, a.height > 24, !s.series.isEmpty else { return }
        if s.kind.round { return pie(c, s, a) }
        let n = max(s.categories.count, s.series.map(\.values.count).max() ?? 0); guard n > 0 else { return }
        let xy = s.kind == .scatter, all: [Double]
        if s.kind == .stacked { all = (0..<n).flatMap { i -> [Double] in let v = s.series.compactMap { $0.values.indices.contains(i) ? $0.values[i] : nil }; return [v.filter { $0 > 0 }.reduce(0, +), v.filter { $0 < 0 }.reduce(0, +)] } } else { all = s.series.flatMap { $0.values.compactMap { $0 } } }
        var lo = min(0, all.min() ?? 0), hi = max(0, all.max() ?? 1); if hi == lo { hi = lo + 1 }
        let d = step(hi - lo); lo = (lo / d).rounded(.down) * d; hi = (hi / d).rounded(.up) * d
        let flat = s.kind == .bar, p = CGRect(x: a.minX + (flat ? 54 : 34), y: a.minY + 4, width: a.width - (flat ? 60 : 38), height: a.height - 18)
        func y(_ v: Double) -> CGFloat { p.maxY - p.height * CGFloat((v - lo) / (hi - lo)) }
        func x(_ v: Double) -> CGFloat { p.minX + p.width * CGFloat((v - lo) / (hi - lo)) }
        c.setLineWidth(0.4); c.setStrokeColor(UIColor(white: 0.85, alpha: 1).cgColor)
        var v = lo
        while v <= hi + d * 0.01 {
            if flat { c.move(to: CGPoint(x: x(v), y: p.minY)); c.addLine(to: CGPoint(x: x(v), y: p.maxY)); label(c, number(v), CGPoint(x: x(v), y: p.maxY + 10)) }
            else { c.move(to: CGPoint(x: p.minX, y: y(v))); c.addLine(to: CGPoint(x: p.maxX, y: y(v))); label(c, number(v), CGPoint(x: p.minX - 4, y: y(v) + 3), align: 1) }
            v += d
        }
        c.strokePath()
        let slot = (flat ? p.height : p.width) / CGFloat(n), every = max(1, Int((34 / max(slot, 1)).rounded(.up)))
        // 분산: 첫 항목 열이 x 값.
        let xs = s.categories.compactMap(Double.init), xl = xs.min() ?? 0, xh = max(xs.max() ?? 1, xl + 1e-9)
        func cx(_ i: Int) -> CGFloat { xy && xs.count == n ? p.minX + p.width * CGFloat((xs[i] - xl) / (xh - xl)) : p.minX + slot * (CGFloat(i) + 0.5) }
        for i in stride(from: 0, to: min(n, s.categories.count), by: flat ? 1 : every) {
            let t = String(s.categories[i].prefix(10))
            flat ? label(c, t, CGPoint(x: p.minX - 4, y: p.minY + slot * (CGFloat(i) + 0.5) + 3), align: 1) : label(c, t, CGPoint(x: cx(i), y: p.maxY + 10))
        }
        let bars = [.column, .stacked, .bar].contains(s.kind), m = s.kind == .stacked ? 1 : CGFloat(s.series.count), bw = slot * 0.66 / max(m, 1)
        var up = Array(repeating: 0.0, count: n), down = up
        for (k, q) in s.series.enumerated() {
            let col = Theme.rgb(colors[k % colors.count]).cgColor
            c.setFillColor(col); c.setStrokeColor(col)
            if bars {
                for (i, o) in q.values.enumerated() where i < n {
                    guard let v = o else { continue }
                    if s.kind == .stacked {
                        let b = v >= 0 ? up[i] : down[i]; if v >= 0 { up[i] += v } else { down[i] += v }
                        c.fill(CGRect(x: cx(i) - slot * 0.3, y: min(y(b), y(b + v)), width: slot * 0.6, height: abs(y(b) - y(b + v))))
                    } else if flat {
                        let t = p.minY + slot * CGFloat(i) + slot * 0.17 + bw * CGFloat(k); c.fill(CGRect(x: min(x(0), x(v)), y: t, width: abs(x(v) - x(0)), height: bw * 0.94))
                        if s.labels { label(c, number(v), CGPoint(x: x(v) + 3, y: t + bw / 2 + 3), size: 7, align: 0) }
                    } else {
                        let t = p.minX + slot * CGFloat(i) + slot * 0.17 + bw * CGFloat(k); c.fill(CGRect(x: t, y: min(y(0), y(v)), width: bw * 0.94, height: abs(y(v) - y(0))))
                        if s.labels { label(c, number(v), CGPoint(x: t + bw / 2, y: y(v) - 2), size: 7) }
                    }
                    c.setFillColor(col)
                }
            } else {
                let pts = q.values.enumerated().compactMap { i, v in i < n ? v.map { CGPoint(x: cx(i), y: y($0)) } : nil }
                if s.kind == .area, let f = pts.first, let l = pts.last { c.beginPath(); c.move(to: CGPoint(x: f.x, y: y(0))); pts.forEach { c.addLine(to: $0) }; c.addLine(to: CGPoint(x: l.x, y: y(0))); c.closePath(); c.setAlpha(0.75); c.fillPath(); c.setAlpha(1) }
                else if !xy, pts.count > 1 { c.setLineWidth(1.8); c.addLines(between: pts); c.strokePath() }
                if s.kind != .area { for q in pts { c.fillEllipse(in: CGRect(x: q.x - 2.2, y: q.y - 2.2, width: 4.4, height: 4.4)) } }
                if s.labels { for (q, v) in zip(pts, q.values.compactMap { $0 }) { label(c, number(v), CGPoint(x: q.x, y: q.y - 5), size: 7) }; c.setFillColor(col) }
            }
        }
        c.setStrokeColor(UIColor(white: 0.55, alpha: 1).cgColor); c.setLineWidth(0.7)
        if flat { c.move(to: CGPoint(x: x(0), y: p.minY)); c.addLine(to: CGPoint(x: x(0), y: p.maxY)) } else { c.move(to: CGPoint(x: p.minX, y: y(0))); c.addLine(to: CGPoint(x: p.maxX, y: y(0))) }
        c.strokePath()
    }
    private static func pie(_ c: CGContext, _ s: ChartSpec, _ a: CGRect) {
        let v = (s.series.first?.values ?? []).map { max(0, $0 ?? 0) }, sum = v.reduce(0, +); guard sum > 0 else { return }
        let r = min(a.width, a.height) / 2 - 3, m = CGPoint(x: a.midX, y: a.midY); var t = -CGFloat.pi / 2
        for (i, x) in v.enumerated() where x > 0 {
            let e = t + CGFloat(x / sum) * 2 * .pi
            c.move(to: m); c.addArc(center: m, radius: r, startAngle: t, endAngle: e, clockwise: false); c.closePath()
            c.setFillColor(Theme.rgb(colors[i % colors.count]).cgColor); c.setStrokeColor(UIColor.white.cgColor); c.setLineWidth(1); c.drawPath(using: .fillStroke)
            if s.labels { let h = (t + e) / 2; label(c, "\(Int((x / sum * 100).rounded()))%", CGPoint(x: m.x + cos(h) * r * 0.75, y: m.y + sin(h) * r * 0.75 + 3), size: 8, color: .white) }
            t = e
        }
        if s.kind == .doughnut { c.setFillColor(UIColor.white.cgColor); c.fillEllipse(in: CGRect(x: m.x - r * 0.55, y: m.y - r * 0.55, width: r * 1.1, height: r * 1.1)) }
    }
}

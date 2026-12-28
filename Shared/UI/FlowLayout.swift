import CoreText
import UIKit

/// 글 배치. 단위는 문서 포인트(1/72인치), 화면 배율은 그릴 때 곱한다.
final class ParaLayout {
    struct Line {
        let ct: CTLine
        let range: Range<Int>
        let x: CGFloat
        let top: CGFloat          // 문단 위에서부터
        let height: CGFloat
        let baseline: CGFloat     // 줄 위에서부터
        let width: CGFloat
        let breakAfter: Bool
    }
    let width: CGFloat
    let lines: [Line]
    let height: CGFloat
    let label: (line: CTLine, x: CGFloat)?
    let key: String

    static let objectKey = NSAttributedString.Key("office.object")
    static let highlightKey = NSAttributedString.Key("office.highlight")
    static let boxKey = NSAttributedString.Key("office.box")
    /// 변경 추적: 넣은 글에 색을 입히고 지운 글을 보일까. 부호 보기: 문단 끝·탭·빈칸.
    static var showsTracked = true { didSet { epoch += 1 } }
    static var showsMarks = false { didSet { epoch += 1 } }
    private static var epoch = 0
    static let strikeKey = NSAttributedString.Key("office.strike")

    static func make(_ p: Para, width: CGFloat, label: String?, defaultColor: UIColor) -> ParaLayout {
        let key = "\(width)|\(label ?? "")|\(epoch)"
        if let l = p.layout as? ParaLayout, l.key == key { return l }
        let l = ParaLayout(p, width: width, label: label, color: defaultColor, key: key)
        p.layout = l
        return l
    }

    private final class Box { let w: CGFloat, h: CGFloat; init(_ w: CGFloat, _ h: CGFloat) { self.w = w; self.h = h } }
    private static func delegate(_ w: CGFloat, _ h: CGFloat) -> CTRunDelegate? {
        var cb = CTRunDelegateCallbacks(version: kCTRunDelegateCurrentVersion, dealloc: { Unmanaged<Box>.fromOpaque($0).release() },
                                        getAscent: { Unmanaged<Box>.fromOpaque($0).takeUnretainedValue().h }, getDescent: { _ in 0 },
                                        getWidth: { Unmanaged<Box>.fromOpaque($0).takeUnretainedValue().w })
        return CTRunDelegateCreate(&cb, Unmanaged.passRetained(Box(w, h)).toOpaque())
    }

    private init(_ p: Para, width: CGFloat, label: String?, color: UIColor, key: String) {
        self.width = width; self.key = key
        let st = p.style
        var left = CGFloat(max(0, st.left)), first = CGFloat(st.first)
        let right = CGFloat(max(0, st.right))
        if left > width * 0.7 { left = 0; first = 0 }
        let avail = max(20, width - left - right)
        func attrs(_ s: CharStyle) -> [NSAttributedString.Key: Any] {
            var a: [NSAttributedString.Key: Any] = [
                .init(kCTFontAttributeName as String): FontBook.font(s),
                .init(kCTForegroundColorAttributeName as String): (s.hidden ? UIColor.lightGray : s.color.map { Theme.rgb($0) } ?? color).cgColor]
            if s.underline || s.tracked == 1 {
                let k: [String: Int32] = ["double": CTUnderlineStyle.double.rawValue, "thick": CTUnderlineStyle.thick.rawValue, "dotted": CTUnderlineStyle.single.rawValue | CTUnderlineStyleModifiers.patternDot.rawValue,
                                          "dash": CTUnderlineStyle.single.rawValue | CTUnderlineStyleModifiers.patternDash.rawValue, "wave": CTUnderlineStyle.single.rawValue | CTUnderlineStyleModifiers.patternDashDotDot.rawValue]
                a[.init(kCTUnderlineStyleAttributeName as String)] = k[s.underlineKind] ?? CTUnderlineStyle.single.rawValue
                if let c = s.underlineColor { a[.init(kCTUnderlineColorAttributeName as String)] = Theme.rgb(c).cgColor }
            }
            if s.tracked == 1, Self.showsTracked { a[.init(kCTForegroundColorAttributeName as String)] = Theme.rgb(0xC0392B).cgColor }
            if s.spacing != 0 { a[.init(kCTKernAttributeName as String)] = CGFloat(s.spacing) }
            if s.outline { a[.init(kCTStrokeWidthAttributeName as String)] = 3.0 }
            if s.boxed { a[Self.boxKey] = true }
            if s.strike { a[Self.strikeKey] = true }
            if let h = s.highlight { a[Self.highlightKey] = Theme.rgb(h).cgColor }
            if s.vert != 0 { a[.init(kCTBaselineOffsetAttributeName as String)] = CGFloat(s.size) * (s.vert > 0 ? 0.33 : -0.14) }
            return a
        }
        let text = NSMutableAttributedString()
        for piece in p.pieces {
            switch piece.content {
            case .text(var t):
                if piece.style.caps > 0 { let u = t.uppercased(); if u.utf16.count == t.utf16.count { t = u } }
                if Self.showsMarks { t = t.replacingOccurrences(of: " ", with: "·") }
                text.append(NSAttributedString(string: t, attributes: attrs(piece.style)))
            case .object(let o):
                var a = attrs(piece.style)
                switch o.kind {
                case .zero: continue
                case .tab: text.append(NSAttributedString(string: "\t", attributes: a)); continue
                case .lineBreak: text.append(NSAttributedString(string: "\u{2028}", attributes: a)); continue
                case .pageBreak: if let d = Self.delegate(0, CGFloat(piece.style.size)) { a[.init(kCTRunDelegateAttributeName as String)] = d }
                case .deleted(let t):
                    let f = FontBook.font(piece.style), line = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): f]))
                    if let d = Self.delegate(Self.showsTracked ? min(avail, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))) : 0, CTFontGetAscent(f)) { a[.init(kCTRunDelegateAttributeName as String)] = d }
                case .image(_, let w, let h) where o.turn.truncatingRemainder(dividingBy: 180) != 0 && o.turn.truncatingRemainder(dividingBy: 90) == 0:
                    let k = min(1, avail / CGFloat(max(h, 1)))
                    if let d = Self.delegate(CGFloat(h) * k, CGFloat(w) * k) { a[.init(kCTRunDelegateAttributeName as String)] = d }
                case .image(_, let w, let h), .chart(_, let w, let h), .shape(_, let w, let h):
                    let k = min(1, avail / CGFloat(max(w, 1)))
                    if let d = Self.delegate(CGFloat(w) * k, CGFloat(h) * k) { a[.init(kCTRunDelegateAttributeName as String)] = d }
                case .label(let s, let w, let h):
                    let f = FontBook.font(piece.style)
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): f]))
                    let tw = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + (w > 0 ? 12 : 0)
                    let k = min(1, avail / max(CGFloat(w), 1))
                    if let d = Self.delegate(min(avail, w > 0 ? CGFloat(w) * k : tw), h > 0 ? CGFloat(h) * k : CTFontGetAscent(f)) { a[.init(kCTRunDelegateAttributeName as String)] = d }
                }
                a[Self.objectKey] = o
                text.append(NSAttributedString(string: "\u{FFFC}", attributes: a))
            }
        }
        // 탭: 정해 둔 자리가 있으면 그 자리, 그 뒤로는 40pt 마다.
        var interval: CGFloat = 40
        let stops = st.tabs.filter { $0.at > st.left }.map { t in CTTextTabCreate(t.align == .center ? .center : t.align == .right ? .right : .left, Double(CGFloat(t.at) - left), nil) } as CFArray
        let tabs = withUnsafeMutableBytes(of: &interval) { raw -> CTParagraphStyle in
            withUnsafePointer(to: stops) { sp in
                var s = [CTParagraphStyleSetting(spec: .defaultTabInterval, valueSize: MemoryLayout<CGFloat>.size, value: raw.baseAddress!)]
                if !st.tabs.isEmpty { s.append(CTParagraphStyleSetting(spec: .tabStops, valueSize: MemoryLayout<CFArray>.size, value: sp)) }
                return CTParagraphStyleCreate(&s, s.count)
            }
        }
        text.addAttribute(.init(kCTParagraphStyleAttributeName as String), value: tabs, range: NSRange(location: 0, length: text.length))

        let bf = FontBook.font(st.base)
        let baseA = CTFontGetAscent(bf), baseD = CTFontGetDescent(bf) + CTFontGetLeading(bf)
        func lineBox(_ a: CGFloat, _ d: CGFloat) -> (CGFloat, CGFloat) {
            let n = a + d
            switch st.line {
            case .multiple(let k): let h = n * CGFloat(k); return (h, a + (h - n) * (k >= 1 ? 0.8 : 1))
            case .exact(let v): return (CGFloat(v), CGFloat(v) - d)
            case .atLeast(let v): let h = max(n, CGFloat(v)); return (h, a + (h - n))
            }
        }
        var out: [Line] = []
        var y: CGFloat = 0
        let n = text.length
        if n == 0 {
            let (h, b) = lineBox(baseA, baseD)
            let x = left + first + (st.align == .center ? (avail - first) / 2 : st.align == .right ? avail - first : 0)
            out.append(Line(ct: CTLineCreateWithAttributedString(NSAttributedString(string: "")), range: 0..<0, x: max(0, x), top: 0, height: h, baseline: b, width: 0, breakAfter: false))
            y = h
        } else {
            let setter = CTTypesetterCreateWithAttributedString(text)
            let s = text.string as NSString
            var i = 0
            while i < n {
                let indent = left + (i == 0 && label == nil ? first : 0)
                let w = max(10, left + avail - indent)
                var count = CTTypesetterSuggestLineBreak(setter, i, Double(w))
                if count <= 0 { count = 1 }
                // 쪽 나누기 글자에서 줄을 끊는다.
                var pb = false
                for k in i..<(i + count) where s.character(at: k) == 0xFFFC {
                    if let o = text.attribute(Self.objectKey, at: k, effectiveRange: nil) as? Obj, o.kind == .pageBreak { count = k + 1 - i; pb = true; break }
                }
                var line = CTTypesetterCreateLine(setter, CFRange(location: i, length: count))
                var a: CGFloat = 0, d: CGFloat = 0, g: CGFloat = 0
                var lw = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &g))
                let trail = CGFloat(CTLineGetTrailingWhitespaceWidth(line))
                let last = i + count >= n || s.character(at: i + count - 1) == 0x2028
                if st.align == .justify && !last && lw - trail > w * 0.6 || st.align == .distribute && lw - trail > w * 0.2, let j = CTLineCreateJustifiedLine(line, 1, Double(w)) { line = j; lw = w }
                let vis = lw - trail
                let x = st.align == .center ? indent + (w - vis) / 2 : st.align == .right ? indent + w - vis : indent
                let (h, b) = lineBox(max(a, count == 1 && s.character(at: i) == 0x2028 ? baseA : 0), d + g)
                out.append(Line(ct: line, range: i..<(i + count), x: max(0, x), top: y, height: h, baseline: b, width: lw, breakAfter: pb))
                y += h
                i += count
            }
            // 줄바꿈으로 끝나면 커서가 설 빈 줄이 하나 더 있다.
            if s.character(at: n - 1) == 0x2028 {
                let (h, b) = lineBox(baseA, baseD)
                out.append(Line(ct: CTLineCreateWithAttributedString(NSAttributedString(string: "")), range: n..<n, x: left, top: y, height: h, baseline: b, width: 0, breakAfter: false))
                y += h
            }
        }
        lines = out
        height = y
        if let label, let l0 = out.first {
            var s = st.base
            if let p0 = p.pieces.first(where: { $0.length > 0 }) { s = p0.style }
            s.underline = false; s.strike = false; s.highlight = nil; s.vert = 0
            let ln = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs(s)))
            let lw = CGFloat(CTLineGetTypographicBounds(ln, nil, nil, nil))
            let x = st.align == .left || st.align == .justify ? left + min(first, 0) : l0.x - lw - 8
            self.label = (ln, max(0, min(x, l0.x - lw - 3)))
        } else { self.label = nil }
    }

    func lineIndex(_ offset: Int) -> Int {
        // 줄 경계의 자리는 뒷줄의 첫머리로 본다.
        lines.lastIndex { $0.range.lowerBound <= offset } ?? 0
    }
    func x(_ offset: Int, line i: Int) -> CGFloat {
        let l = lines[i]
        return l.x + (l.range.isEmpty ? 0 : CGFloat(CTLineGetOffsetForStringIndex(l.ct, min(offset, l.range.upperBound), nil)))
    }
    func offset(atX x: CGFloat, line i: Int) -> Int {
        let l = lines[i]
        if l.range.isEmpty { return l.range.lowerBound }
        let k = CTLineGetStringIndexForPosition(l.ct, CGPoint(x: x - l.x, y: 0))
        if k == kCFNotFound { return l.range.lowerBound }
        // 줄 끝을 눌렀을 때 다음 줄로 넘어가지 않게 한다.
        if k >= l.range.upperBound, i + 1 < lines.count, !lines[i + 1].range.isEmpty || lines[i + 1].range.lowerBound == k { return max(l.range.lowerBound, l.range.upperBound - 1) }
        return min(max(k, l.range.lowerBound), l.range.upperBound)
    }
}

final class FlowLayout {
    struct Page { var rect: CGRect; var bodyTop: CGFloat; var bodyBottom: CGFloat }
    struct Geometry { var width: CGFloat; var height: CGFloat?; var insets: UIEdgeInsets; var gap: CGFloat = 18 }
    struct ParaFrame {
        let path: Path
        let para: Para
        let layout: ParaLayout
        let x: CGFloat
        /// 줄마다 문서 좌표의 위쪽.
        let tops: [CGFloat]
        var top: CGFloat { tops.first ?? 0 }
        var bottom: CGFloat { (tops.last ?? 0) + (layout.lines.last?.height ?? 0) }
        func moved(_ dx: CGFloat, _ dy: CGFloat, _ prefix: Path) -> ParaFrame {
            ParaFrame(path: prefix + path, para: para, layout: layout, x: x + dx, tops: tops.map { $0 + dy })
        }
    }
    struct Deco { let rect: CGRect; let fill: UInt32?; let borders: CellBorders? }

    private(set) var frames: [ParaFrame] = []
    private(set) var decos: [Deco] = []
    private(set) var pages: [Page] = []
    private(set) var size = CGSize.zero
    let textColor: UIColor

    /// 표 하나를 배치한 결과(표 왼쪽 위 기준, 경로는 표 안쪽만). 표가 바뀌지 않으면 다시 쓴다.
    private final class RowBox { var frames: [ParaFrame] = []; var decos: [Deco] = []; var height: CGFloat = 0 }
    private final class TableBox { var rows: [RowBox] = []; var width: CGFloat = 0; var x: CGFloat = 0 }
    private static let tables = NSMapTable<AnyObject, AnyObject>.weakToStrongObjects()
    private static var tableWidth: [ObjectIdentifier: CGFloat] = [:]

    init(blocks: [Block], geometry g: Geometry, labels: [Path: String], textColor: UIColor = .black) {
        self.textColor = textColor
        let w = max(40, g.width - g.insets.left - g.insets.right)
        var top: CGFloat = 0
        func newPage() {
            let h = g.height ?? 0
            pages.append(Page(rect: CGRect(x: 0, y: top, width: g.width, height: h), bodyTop: top + g.insets.top, bodyBottom: g.height == nil ? .greatestFiniteMagnitude : top + h - g.insets.bottom))
        }
        newPage()
        var y = pages[0].bodyTop
        func turn() {
            // 쪽보다 큰 내용이 있던 쪽은 그만큼 길게 그린다.
            var p = pages[pages.count - 1]
            p.rect.size.height = max(p.rect.height, y + g.insets.bottom - p.rect.minY)
            pages[pages.count - 1] = p
            top = p.rect.maxY + g.gap
            newPage()
            y = pages[pages.count - 1].bodyTop
        }
        func fresh() -> Bool { y <= pages[pages.count - 1].bodyTop + 0.5 }
        for (i, b) in blocks.enumerated() {
            switch b {
            case .other: continue
            case .para(let p):
                if p.style.pageBreakBefore, !fresh() { turn() }
                let l = ParaLayout.make(p, width: w, label: labels[[i]], defaultColor: textColor)
                if !fresh() { y += CGFloat(p.style.before) }
                var tops: [CGFloat] = []
                for line in l.lines {
                    if y + line.height > pages[pages.count - 1].bodyBottom, !fresh() { turn() }
                    tops.append(y)
                    y += line.height
                    if line.breakAfter { turn() }
                }
                let f = ParaFrame(path: [i], para: p, layout: l, x: g.insets.left, tops: tops)
                if let b = p.style.borders { decos.append(Deco(rect: CGRect(x: g.insets.left + CGFloat(p.style.left) - 3, y: f.top - 1, width: w - CGFloat(p.style.left + p.style.right) + 6, height: f.bottom - f.top + 2), fill: nil, borders: b)) }
                if let c = p.style.fill { decos.append(Deco(rect: CGRect(x: g.insets.left, y: f.top, width: w, height: f.bottom - f.top), fill: c, borders: nil)) }
                frames.append(f)
                y += CGFloat(p.style.after)
            case .table(let t):
                let tb = Self.table(t, width: w, labels: labels, prefix: [i], color: textColor)
                for r in tb.rows {
                    if y + r.height > pages[pages.count - 1].bodyBottom, !fresh() { turn() }
                    let dx = g.insets.left + tb.x
                    frames += r.frames.map { $0.moved(dx, y, [i]) }
                    decos += r.decos.map { Deco(rect: $0.rect.offsetBy(dx: dx, dy: y), fill: $0.fill, borders: $0.borders) }
                    y += r.height
                }
            }
        }
        var p = pages[pages.count - 1]
        p.rect.size.height = max(p.rect.height, y + g.insets.bottom - p.rect.minY)
        pages[pages.count - 1] = p
        size = CGSize(width: g.width, height: p.rect.maxY)
    }

    /// 칸 안의 덩이들. 쪽 나눔은 하지 않는다.
    private static func stack(_ blocks: [Block], width: CGFloat, labels: [Path: String], prefix: Path, color: UIColor) -> RowBox {
        let out = RowBox()
        var y: CGFloat = 0
        for (i, b) in blocks.enumerated() {
            switch b {
            case .other: continue
            case .para(let p):
                let l = ParaLayout.make(p, width: width, label: labels[prefix + [i]], defaultColor: color)
                if i > 0 { y += CGFloat(p.style.before) }
                out.frames.append(ParaFrame(path: [i], para: p, layout: l, x: 0, tops: l.lines.map { y + $0.top }))
                y += l.height + CGFloat(p.style.after)
            case .table(let t):
                let tb = table(t, width: width, labels: labels, prefix: prefix + [i], color: color)
                for r in tb.rows {
                    out.frames += r.frames.map { $0.moved(tb.x, y, [i]) }
                    out.decos += r.decos.map { Deco(rect: $0.rect.offsetBy(dx: tb.x, dy: y), fill: $0.fill, borders: $0.borders) }
                    y += r.height
                }
            }
        }
        out.height = y
        return out
    }

    private static func table(_ t: Table, width: CGFloat, labels: [Path: String], prefix: Path, color: UIColor) -> TableBox {
        let hasLabels = labels.keys.contains { $0.starts(with: prefix) && $0.count > prefix.count }
        if !hasLabels, let b = tables.object(forKey: t) as? TableBox, b.width == width { return b }
        let out = TableBox()
        out.width = width
        if t.isContainer {
            let r = stack(t.rows[0].cells[0].blocks, width: width, labels: labels, prefix: prefix + [0, 0], color: color)
            r.frames = r.frames.map { $0.moved(0, 0, [0, 0]) }
            out.rows = [r]
        } else {
            let sum = t.grid.reduce(0, +)
            let k = sum > 0 ? min(1, Double(width) * 1.04 / sum) : 1       // 종이보다 넓은 표는 줄인다
            let grid = t.grid.map { CGFloat($0 * k) }
            let total = grid.reduce(0, +)
            out.x = t.align == .center ? (width - total) / 2 : t.align == .right ? width - total : CGFloat(t.indent)
            let pad = CGFloat(t.padX)
            struct Placed { var box: RowBox; var x: CGFloat; var w: CGFloat; var cell: TableCell; var c: Int; var span: Int }
            var rows: [[Placed]] = []
            var heights: [CGFloat] = []
            for (ri, r) in t.rows.enumerated() {
                var col = r.skipBefore
                var x = grid.prefix(col).reduce(0, +)
                var list: [Placed] = []
                var h = CGFloat(r.minHeight)
                for (ci, c) in r.cells.enumerated() {
                    let w = grid.indices.contains(col) ? grid[col..<min(grid.count, col + c.span)].reduce(0, +) : 40
                    let box = c.merge == .cont ? RowBox() : stack(c.blocks, width: max(12, w - pad * 2), labels: labels, prefix: prefix + [ri, ci], color: color)
                    if c.merge == .none { h = max(h, box.height + 2) }
                    list.append(Placed(box: box, x: x, w: w, cell: c, c: ci, span: 1))
                    x += w; col += c.span
                }
                rows.append(list); heights.append(max(h, 6))
            }
            // 세로로 합친 칸: 덮는 줄 수를 세고, 모자란 높이는 마지막 줄에 더한다.
            for ri in rows.indices {
                for pi in rows[ri].indices where rows[ri][pi].cell.merge == .start {
                    let x = rows[ri][pi].x
                    var e = ri + 1
                    while e < rows.count, rows[e].contains(where: { $0.cell.merge == .cont && abs($0.x - x) < 0.5 }) { e += 1 }
                    rows[ri][pi].span = e - ri
                    let have = heights[ri..<e].reduce(0, +)
                    if rows[ri][pi].box.height + 2 > have { heights[e - 1] += rows[ri][pi].box.height + 2 - have }
                }
            }
            for ri in rows.indices {
                let rb = RowBox()
                rb.height = heights[ri]
                for p in rows[ri] where p.cell.merge != .cont {
                    let h = heights[ri..<(ri + p.span)].reduce(0, +)
                    let dy = p.cell.valign == 1 ? max(0, (h - p.box.height) / 2) : p.cell.valign == 2 ? max(0, h - p.box.height - 1) : 1
                    rb.decos.append(Deco(rect: CGRect(x: p.x, y: 0, width: p.w, height: h), fill: p.cell.fill, borders: p.cell.borders))
                    rb.decos += p.box.decos.map { Deco(rect: $0.rect.offsetBy(dx: p.x + pad, dy: dy), fill: $0.fill, borders: $0.borders) }
                    rb.frames += p.box.frames.map { $0.moved(p.x + pad, dy, [ri, p.c]) }
                }
                out.rows.append(rb)
            }
        }
        if !hasLabels { tables.setObject(out, forKey: t) }
        return out
    }

    // MARK: 찾기

    func frame(_ path: Path) -> ParaFrame? { frames.first { $0.path == path } }

    func caret(_ p: Pos) -> CGRect? {
        guard let f = frame(p.path) else { return nil }
        let i = f.layout.lineIndex(p.offset), l = f.layout.lines[i]
        return CGRect(x: f.x + f.layout.x(p.offset, line: i), y: f.tops[i], width: 0, height: l.height)
    }
    /// 문서 좌표에서 가장 가까운 글자 자리.
    func position(at q: CGPoint) -> Pos? {
        var best: (CGFloat, Int, Int)?
        for (k, f) in frames.enumerated() {
            let x0 = f.x, x1 = f.x + f.layout.width
            let dx = q.x < x0 ? x0 - q.x : q.x > x1 ? q.x - x1 : 0
            guard q.y > f.top - 400, q.y < f.bottom + 400 || best == nil else { continue }
            for (i, t) in f.tops.enumerated() {
                let b = t + f.layout.lines[i].height
                let dy = q.y < t ? t - q.y : q.y > b ? q.y - b : 0
                let s = dy * 4 + dx
                if best == nil || s < best!.0 { best = (s, k, i) }
            }
        }
        guard let (_, k, i) = best else { return nil }
        return Pos(path: frames[k].path, offset: frames[k].layout.offset(atX: q.x - frames[k].x, line: i))
    }
    /// 위아래 줄로. x 는 유지할 가로 자리.
    func vertical(from p: Pos, down: Bool, x: CGFloat) -> Pos? {
        guard let k = frames.firstIndex(where: { $0.path == p.path }) else { return nil }
        let f = frames[k], i = f.layout.lineIndex(p.offset), j = i + (down ? 1 : -1)
        if f.layout.lines.indices.contains(j) { return Pos(path: p.path, offset: f.layout.offset(atX: x - f.x, line: j)) }
        // 같은 칸(또는 본문)의 다음 문단을 먼저, 없으면 아래·위로 가장 가까운 문단.
        let edge = down ? f.bottom : f.top
        var best: (CGFloat, Int)?
        for (n, g) in frames.enumerated() where n != k {
            let gap = down ? g.top - edge : edge - g.bottom
            guard gap > -1 else { continue }
            let dx = x < g.x ? g.x - x : x > g.x + g.layout.width ? x - g.x - g.layout.width : 0
            let s = gap + dx * 3
            if best == nil || s < best!.0 { best = (s, n) }
            if gap > 3000 { if down { break } }
        }
        guard let (_, n) = best else { return nil }
        let g = frames[n]
        return Pos(path: g.path, offset: g.layout.offset(atX: x - g.x, line: down ? 0 : g.layout.lines.count - 1))
    }
    func page(atY y: CGFloat) -> Int { max(0, pages.lastIndex { $0.rect.minY <= y } ?? 0) }
}

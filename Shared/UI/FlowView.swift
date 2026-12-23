import CoreText
import ImageIO
import UIKit

/// 글 편집판 — 문서 본문과 발표 앱의 글상자가 같이 쓴다. 그리기·커서·선택·키·마우스.
final class FlowView: UIView {
    enum Style { case pages, box }      // 종이(쪽) / 글상자 하나

    let model: TextEditorModel
    private(set) var layout: FlowLayout
    var geometry: FlowLayout.Geometry { didSet { relayout() } }
    var zoom: CGFloat = 1 { didSet { offset.y *= zoom / oldValue; clampOffset(); placeCaret(); setNeedsDisplay(); onMove?() } }
    private(set) var offset = CGPoint.zero
    let style: Style
    var paper = UIColor.white
    var textColor = UIColor.black
    var labels: (([Block]) -> [Path: String])?
    var image: ((String) -> Data?)?
    /// 커서·글이 바뀔 때.
    var onMove: (() -> Void)?
    var editable = true { didSet { caret.isHidden = !editable } }

    /// 메모가 달린 범위. 글 위에 옅은 색과 오른쪽 여백의 말풍선으로 보인다.
    struct Mark { let id: String; let from: Pos; let to: Pos; let done: Bool }
    var marks: [Mark] = [] { didSet { setNeedsDisplay() } }
    private var bubbles: [(id: String, rect: CGRect)] = []
    func bubble(at p: CGPoint) -> String? { let d = toDoc(p); return bubbles.first { $0.rect.insetBy(dx: -4, dy: -4).contains(d) }?.id }

    private let caret = CALayer()
    private var goalX: CGFloat?
    private var images: [String: CGImage] = [:]
    private var badImages = Set<String>()
    private var lastDraw = 0.0

    init(model: TextEditorModel, geometry: FlowLayout.Geometry, style: Style, labels: (([Block]) -> [Path: String])?, textColor: UIColor = .black) {
        self.model = model; self.geometry = geometry; self.style = style; self.labels = labels; self.textColor = textColor
        layout = FlowLayout(blocks: model.blocks, geometry: geometry, labels: labels?(model.blocks) ?? [:], textColor: textColor)
        super.init(frame: .zero)
        isOpaque = style == .pages
        backgroundColor = style == .pages ? AppProfile.current.desk : .clear
        contentMode = .redraw
        caret.backgroundColor = Theme.accent.cgColor
        caret.zPosition = 10
        layer.addSublayer(caret)
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0.15, 0.15]; blink.keyTimes = [0, 0.55, 0.6, 1]; blink.duration = 1.1; blink.repeatCount = .infinity
        caret.add(blink, forKey: "blink")
        model.onChange = { [weak self] in self?.relayout(); self?.reveal() }
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override var canBecomeFocused: Bool { true }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        caret.isHidden = !editable
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clampOffset(); placeCaret()
    }

    func relayout() {
        let t = CACurrentMediaTime()
        layout = FlowLayout(blocks: model.blocks, geometry: geometry, labels: labels?(model.blocks) ?? [:], textColor: textColor)
        let ms = (CACurrentMediaTime() - t) * 1000
        if ms > 60 { DiagLog.warn(.layout, "layout slow", detail: "ms=\(Int(ms)) paras=\(layout.frames.count) pages=\(layout.pages.count)") }
        clampOffset(); placeCaret(); setNeedsDisplay(); onMove?()
    }

    // MARK: 화면 ↔ 문서 좌표

    private var originX: CGFloat {
        let w = layout.size.width * zoom
        return w < bounds.width ? (bounds.width - w) / 2 : -offset.x
    }
    private var padTop: CGFloat { style == .pages ? 24 : 0 }
    private func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * zoom + originX, y: p.y * zoom - offset.y + padTop) }
    private func toDoc(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - originX) / zoom, y: (p.y + offset.y - padTop) / zoom) }

    private func clampOffset() {
        let h = layout.size.height * zoom + padTop * 2, w = layout.size.width * zoom
        offset.y = min(max(0, offset.y), max(0, h - bounds.height))
        offset.x = min(max(0, offset.x), max(0, w - bounds.width))
    }
    func scroll(by dy: CGFloat) {
        offset.y += dy; clampOffset(); placeCaret(); setNeedsDisplay(); onMove?()
    }
    /// 커서가 화면 안에 오게 한다.
    func reveal() {
        guard bounds.height > 0, let c = layout.caret(model.focus) else { return }
        let top = c.minY * zoom + padTop, bottom = c.maxY * zoom + padTop, m = min(80, bounds.height * 0.12)
        if top - offset.y < m { offset.y = top - m } else if bottom - offset.y > bounds.height - m { offset.y = bottom - bounds.height + m }
        let x = c.minX * zoom
        if layout.size.width * zoom > bounds.width {
            if x - offset.x < 40 { offset.x = x - 120 } else if x - offset.x > bounds.width - 40 { offset.x = x - bounds.width + 120 }
        }
        clampOffset(); placeCaret(); setNeedsDisplay(); onMove?()
    }
    private func placeCaret() {
        guard let c = layout.caret(model.focus) else { caret.frame = .zero; return }
        let p = toView(c.origin)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        caret.isHidden = !editable
        caret.frame = CGRect(x: p.x - 1.5, y: p.y + c.height * zoom * 0.06, width: 3.5, height: c.height * zoom * 0.88)
        CATransaction.commit()
    }
    var pageText: String { "\(layout.page(atY: (offset.y + bounds.height * 0.4) / zoom) + 1) / \(layout.pages.count)쪽" }

    // MARK: 그리기

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let t = CACurrentMediaTime()
        if style == .pages { c.setFillColor((backgroundColor ?? .black).cgColor); c.fill(rect) }
        c.saveGState()
        c.translateBy(x: originX, y: padTop - offset.y)
        c.scaleBy(x: zoom, y: zoom)
        let view = CGRect(origin: toDoc(rect.origin), size: CGSize(width: rect.width / zoom, height: rect.height / zoom))
        for p in layout.pages where p.rect.maxY >= view.minY && p.rect.minY <= view.maxY {
            c.setFillColor(paper.cgColor)
            if style == .pages { c.setShadow(offset: CGSize(width: 0, height: 2), blur: 10, color: UIColor.black.withAlphaComponent(0.35).cgColor) }
            c.fill(p.rect)
            c.setShadow(offset: .zero, blur: 0, color: nil)
        }
        for d in layout.decos where d.rect.maxY >= view.minY && d.rect.minY <= view.maxY {
            if let f = d.fill { c.setFillColor(Theme.rgb(f).cgColor); c.fill(d.rect) }
        }
        for d in layout.decos where d.rect.maxY >= view.minY && d.rect.minY <= view.maxY { if let b = d.borders { Self.stroke(c, d.rect, b) } }
        drawMarks(c, view)
        drawSelection(c, view)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for f in layout.frames where f.bottom >= view.minY && f.top <= view.maxY {
            for (i, l) in f.layout.lines.enumerated() where f.tops[i] + l.height >= view.minY && f.tops[i] <= view.maxY { drawLine(c, f, i, l) }
            if let lb = f.layout.label, let l0 = f.layout.lines.first {
                c.textPosition = CGPoint(x: f.x + lb.x, y: f.top + l0.baseline); CTLineDraw(lb.line, c)
            }
        }
        c.restoreGState()
        lastDraw = (CACurrentMediaTime() - t) * 1000
        if lastDraw > 80 { DiagLog.debug(.render, "draw slow", detail: "ms=\(Int(lastDraw)) zoom=\(zoom)") }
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

    private func drawMarks(_ c: CGContext, _ view: CGRect) {
        bubbles = []
        guard !marks.isEmpty else { return }
        for f in layout.frames where f.bottom >= view.minY && f.top <= view.maxY {
            for m in marks where !Pos.less(Pos(path: f.path, offset: f.para.length), m.from) && !Pos.less(m.to, Pos(path: f.path, offset: 0)) {
                let lo = m.from.path == f.path ? m.from.offset : 0, hi = m.to.path == f.path ? m.to.offset : f.para.length
                let col = Theme.rgb(m.done ? 0xB0B0B8 : 0xFFB300)
                for (i, l) in f.layout.lines.enumerated() {
                    let a = max(lo, l.range.lowerBound), b = min(hi, l.range.upperBound)
                    guard a < b else { continue }
                    let x0 = f.layout.x(a, line: i), x1 = f.layout.x(b, line: i)
                    c.setFillColor(col.withAlphaComponent(0.26).cgColor); c.fill(CGRect(x: f.x + x0, y: f.tops[i], width: x1 - x0, height: l.height))
                    c.setFillColor(col.cgColor); c.fill(CGRect(x: f.x + x0, y: f.tops[i] + l.height - 1.4, width: x1 - x0, height: 1.4))
                }
                guard m.to.path == f.path, style == .pages else { continue }
                let i = f.layout.lineIndex(min(m.to.offset, f.para.length))
                var r = CGRect(x: geometry.width - 27, y: f.tops[i], width: 17, height: 13)
                while bubbles.contains(where: { $0.rect.intersects(r) }) { r.origin.x -= 20 }
                bubbles.append((m.id, r))
                c.setFillColor(col.cgColor); c.addPath(UIBezierPath(roundedRect: r, cornerRadius: 3).cgPath); c.fillPath()
                c.move(to: CGPoint(x: r.minX + 3, y: r.maxY - 0.5)); c.addLine(to: CGPoint(x: r.minX + 3, y: r.maxY + 4)); c.addLine(to: CGPoint(x: r.minX + 8, y: r.maxY - 0.5)); c.closePath(); c.fillPath()
                c.setFillColor(UIColor.white.cgColor)
                for k in 0..<3 { c.fill(CGRect(x: r.minX + 3.5, y: r.minY + 3 + CGFloat(k) * 3, width: k == 2 ? 6 : 10, height: 1.3)) }
            }
        }
    }

    private func drawSelection(_ c: CGContext, _ view: CGRect) {
        guard model.hasSelection else { return }
        c.setFillColor(Theme.accent.withAlphaComponent(0.30).cgColor)
        var want: [Path: Range<Int>] = [:]
        for (p, r) in model.selectedRanges() { want[p] = r }
        for f in layout.frames where f.bottom >= view.minY && f.top <= view.maxY {
            guard let r = want[f.path] else { continue }
            for (i, l) in f.layout.lines.enumerated() {
                let a = max(r.lowerBound, l.range.lowerBound), b = min(r.upperBound, l.range.upperBound)
                if a > b || (a == b && !(l.range.isEmpty && r.lowerBound <= a && r.upperBound >= a)) { continue }
                let x0 = f.layout.x(a, line: i), x1 = max(x0 + 5, f.layout.x(b, line: i))
                c.fill(CGRect(x: f.x + x0, y: f.tops[i], width: x1 - x0, height: l.height))
            }
        }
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
        // 조합 중인 글자 밑줄
        if let m = model.composing, f.path == model.focus.path, m.lowerBound >= l.range.lowerBound, m.upperBound <= l.range.upperBound {
            let x0 = f.x + f.layout.x(m.lowerBound, line: i), x1 = f.x + f.layout.x(m.upperBound, line: i)
            c.setFillColor(Theme.accent.cgColor); c.fill(CGRect(x: x0, y: base.y + 2, width: x1 - x0, height: 1.4))
        }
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

    // MARK: 커서 옮기기

    func moveVertical(down: Bool, extend: Bool, lines: Int = 1) {
        model.commit()
        guard let c = layout.caret(model.focus) else { return }
        let x = goalX ?? c.minX
        var p = model.focus
        for _ in 0..<lines { guard let q = layout.vertical(from: p, down: down, x: x) else { break }; p = q }
        if p == model.focus, let f = layout.frame(p.path) { p.offset = down ? f.para.length : 0 }
        model.moveTo(p, extend: extend)
        goalX = x
        reveal()
    }
    func moveLineEdge(end: Bool, extend: Bool) {
        model.commit()
        guard let f = layout.frame(model.focus.path) else { return }
        let l = f.layout.lines[f.layout.lineIndex(model.focus.offset)]
        var o = end ? l.range.upperBound : l.range.lowerBound
        if end, o < f.para.length || (o > 0 && o == f.para.length && f.para.ns.character(at: o - 1) == 0x2028) { o = max(l.range.lowerBound, o - 1) }
        model.moveTo(Pos(path: f.path, offset: o), extend: extend)
        goalX = nil; reveal()
    }
    func movePage(down: Bool, extend: Bool, part: CGFloat = 0.85) {
        guard let c = layout.caret(model.focus) else { return }
        let h = bounds.height * part / zoom
        if let p = layout.position(at: CGPoint(x: goalX ?? c.minX, y: c.midY + (down ? h : -h))) { model.moveTo(p, extend: extend) }
        offset.y += (down ? h : -h) * zoom
        clampOffset(); reveal()
    }
    private func after(_ f: () -> Void) -> Bool { goalX = nil; f(); reveal(); return true }

    // MARK: 마우스

    private var lastDown: (time: Double, point: CGPoint, count: Int) = (0, .zero, 0)
    func pointerDown(_ p: CGPoint, extend: Bool = false) {
        guard let pos = layout.position(at: toDoc(p)) else { return }
        let now = CACurrentMediaTime()
        let near = hypot(p.x - lastDown.point.x, p.y - lastDown.point.y) < 14
        let n = now - lastDown.time < 0.45 && near ? lastDown.count + 1 : 1
        lastDown = (now, p, n)
        goalX = nil
        switch n {
        case 2: model.selectWord(at: pos)
        case 3: model.setSelection(anchor: Pos(path: pos.path, offset: 0), focus: Pos(path: pos.path, offset: model.para(pos.path)?.length ?? 0))
        default: model.moveTo(pos, extend: extend)
        }
        placeCaret(); setNeedsDisplay(); onMove?()
    }
    func pointerDrag(_ p: CGPoint) {
        guard lastDown.count == 1, let pos = layout.position(at: toDoc(p)), pos != model.focus else { return }
        model.moveTo(pos, extend: true)
        placeCaret(); setNeedsDisplay(); onMove?()
    }

    // MARK: 키

    /// 글 편집 키. 처리했으면 true. 단축키(⌘·Ctrl)는 shortcut 이 참일 때만 온다.
    func handleKey(_ code: Int, shift: Bool, alt: Bool, shortcut: Bool) -> Bool {
        let k = HIDKey.self
        switch code {
        case k.left, k.right:
            return after { shortcut && !alt && KeyboardProfileStore.shared.macLike ? moveLineEdge(end: code == k.right, extend: shift)
                : model.moveHorizontal(forward: code == k.right, extend: shift, word: alt || shortcut) }
        case k.up, k.down:
            if shortcut { return after { model.moveToDocumentEdge(end: code == k.down, extend: shift) } }
            moveVertical(down: code == k.down, extend: shift); return true
        case k.home, k.end:
            if shortcut { return after { model.moveToDocumentEdge(end: code == k.end, extend: shift) } }
            moveLineEdge(end: code == k.end, extend: shift); return true
        case k.pageUp, k.pageDown: movePage(down: code == k.pageDown, extend: shift); return true
        case k.backspace: return after { model.deleteBackward(word: alt || shortcut) }
        case k.deleteForward: return after { model.deleteForward(word: alt || shortcut) }
        case k.returnKey, k.keypadEnter:
            return after { shortcut ? model.insertBreak(style == .pages ? .pageBreak : .lineBreak) : shift ? model.insertBreak(.lineBreak) : model.newline() }
        case k.tab:
            return after {
                if model.inTable { _ = model.moveCell(forward: !shift) }
                else if model.currentParaStyle.list != nil || model.currentParaStyle.bullet != nil || shift { model.apply(ParaPatch(indentBy: shift ? -1 : 1)) }
                else { model.insertBreak(.tab) }
            }
        default: break
        }
        if shortcut {
            guard let l = LatinKeyMap.latin(code: code, shift: false) else { return false }
            switch l {
            case "a": return after { model.selectAll() }
            case "c": copySelection(); return true
            case "x": return after { copySelection(); if model.hasSelection { model.deleteBackward() } }
            case "v": return after { if shift { AppClipboard.text.map(model.paste) } else { pasteRich() } }
            case "z": return after { _ = shift ? model.redo() : model.undo() }
            case "y": return after { model.redo() }
            case "b": return after { model.apply(StylePatch(bold: !model.currentStyle.bold)) }
            case "i": return after { model.apply(StylePatch(italic: !model.currentStyle.italic)) }
            case "u": return after { model.apply(StylePatch(underline: !model.currentStyle.underline)) }
            case "l": return after { model.apply(ParaPatch(align: .left)) }
            case "e": return after { model.apply(ParaPatch(align: .center)) }
            case "r": return after { model.apply(ParaPatch(align: .right)) }
            case "j": return after { model.apply(ParaPatch(align: .justify)) }
            case "]", ".": return after { model.apply(StylePatch(size: TextSizes.step(model.currentStyle.size, 1))) }
            case "[", ",": return after { model.apply(StylePatch(size: TextSizes.step(model.currentStyle.size, -1))) }
            default: return false
            }
        }
        if KeyboardProfileStore.shared.isHangulToggle(code) || (shift && code == k.space) {
            model.commit(); model.hangulMode.toggle(); setNeedsDisplay(); onMove?(); return true
        }
        guard let ch = KeyInput.latin(code, shift: shift) else { return false }
        return after {
            if model.hangulMode, let c = ch.first, ch.count == 1, let j = HangulComposer.jamo(forLatin: c) { model.jamo(j) } else { model.insert(ch) }
        }
    }
    func copySelection() {
        guard model.hasSelection else { return }
        AppClipboard.set(text: model.selectedText, rich: model.fragment(), owner: model)
    }
    func pasteRich() {
        if let r = AppClipboard.rich(for: model) { model.paste(fragment: r) } else if let t = AppClipboard.text { model.paste(t) }
    }
}

/// 숫자판까지 포함한 키 → 글자.
enum KeyInput {
    static func latin(_ code: Int, shift: Bool) -> String? {
        switch code {
        case 0x54: return "/"
        case 0x55: return "*"
        case 0x56: return "-"
        case 0x57: return "+"
        case 0x59...0x61: return String(code - 0x58)
        case 0x62: return "0"
        case 0x63: return "."
        default: return LatinKeyMap.latin(code: code, shift: shift)
        }
    }
}

enum TextSizes {
    static let all: [Double] = [6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 44, 48, 54, 60, 66, 72, 80, 96]
    static func step(_ s: Double, _ d: Int) -> Double { d > 0 ? all.first { $0 > s + 0.01 } ?? s : all.last { $0 < s - 0.01 } ?? s }
}

/// 앱 안 클립보드. 애플TV 에는 UIPasteboard 가 없다.
enum AppClipboard {
    private(set) static var text: String?
    private static var pieces: [[Piece]]?
    private static weak var owner: AnyObject?
    static func set(text t: String, rich: [[Piece]]? = nil, owner o: AnyObject? = nil) { text = t; pieces = rich; owner = o }
    /// 서식째 붙이기는 같은 문서 안에서만(다른 문서의 스타일 이름은 뜻이 다르다).
    static func rich(for o: AnyObject) -> [[Piece]]? { owner === o ? pieces : nil }
}

enum ImageDecode {
    /// 큰 그림은 줄여서 푼다. 압축 폭탄은 열지 않는다.
    static func image(_ d: Data?, max side: Int) -> CGImage? {
        guard let d, let src = CGImageSourceCreateWithData(d as CFData, nil), CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 30_000, h <= 30_000, w * h <= 120_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: min(side, max(w, h))] as [CFString: Any] as CFDictionary)
    }
}

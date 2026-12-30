import UIKit

/// 작은 입력 창 — 문서를 가리지 않는다. 키보드로 칸에 바로 친다(한글 포함). 키보드가 없으면 칸에서 가운데 단추를 눌러 시스템 입력 창으로 쓴다.
final class AskBox: UIViewController, KeyCommandTarget, PointerContentTarget {
    private final class Field: UIView {
        let model: TextEditorModel, flow: FlowView, name: String
        private var tall: NSLayoutConstraint!
        init(_ name: String, _ value: String, width: CGFloat) {
            self.name = name
            let d = PlainDialect(size: 12.5)
            model = TextEditorModel(blocks: d.blocks(value), dialect: d)
            flow = FlowView(model: model, geometry: .init(width: width / 2, height: nil, insets: UIEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)), style: .box, labels: nil)
            super.init(frame: .zero)
            backgroundColor = .white; layer.cornerRadius = 7; clipsToBounds = true; layer.borderColor = Theme.accent.cgColor
            flow.zoom = 2; flow.editable = false; flow.accessibilityLabel = name
            flow.translatesAutoresizingMaskIntoConstraints = false; addSubview(flow)
            tall = heightAnchor.constraint(equalToConstant: 48)
            NSLayoutConstraint.activate([tall, flow.leadingAnchor.constraint(equalTo: leadingAnchor), flow.trailingAnchor.constraint(equalTo: trailingAnchor), flow.topAnchor.constraint(equalTo: topAnchor), flow.bottomAnchor.constraint(equalTo: bottomAnchor)])
            if value.isEmpty { model.moveToDocumentEdge(end: true, extend: false) } else { model.selectAll() }
            fit()
        }
        required init?(coder: NSCoder) { fatalError("쓰지 않음") }
        /// 길면 넉 줄까지 늘어난다.
        func fit() { tall.constant = min(170, max(48, (flow.layout.size.height * 2).rounded(.up))) }
        var text: String { model.commit(); return model.plainText.replacingOccurrences(of: "\n", with: " ") }
        func replace(_ t: String) { model.selectAll(); if t.isEmpty { model.deleteBackward() } else { model.paste(t) }; fit() }
        var active = false { didSet { flow.editable = active; layer.borderWidth = active ? 4 : 0; if !active { model.commit() }; flow.setNeedsDisplay() } }
    }
    private let name: String, text: String, spec: [(String, String, Bool)], okTitle: String, done: ([String]) -> Void, place: PopPlace
    private let box = UIStackView(), hint = UILabel()
    private var fields: [Field] = [], buttons: [RowButton] = [], now = 0, typing = 0, closed = false
    private static var hangul = true

    init(_ title: String, _ text: String?, _ fields: [(String, String, Bool)], ok: String, place: PopPlace, _ done: @escaping ([String]) -> Void) {
        name = title; self.text = text ?? ""; spec = fields; okTitle = ok; self.place = place; self.done = done
        super.init(nibName: nil, bundle: nil); modalPresentationStyle = .overFullScreen
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let w: CGFloat = 620
        box.axis = .vertical; box.spacing = 10; box.isLayoutMarginsRelativeArrangement = true; box.layoutMargins = UIEdgeInsets(top: 16, left: 22, bottom: 18, right: 22)
        box.backgroundColor = Theme.shell; box.layer.cornerRadius = max(10, Theme.radius); box.layer.borderWidth = 2; box.layer.borderColor = Theme.accent.withAlphaComponent(0.65).cgColor
        box.layer.shadowColor = UIColor.black.cgColor; box.layer.shadowOpacity = 0.55; box.layer.shadowRadius = 18
        func label(_ t: String, _ s: CGFloat, _ weight: UIFont.Weight, _ c: UIColor) -> UILabel { let l = UILabel(); l.text = t; l.font = Theme.font(s, weight); l.textColor = c; l.numberOfLines = 0; return l }
        box.addArrangedSubview(label(name, 25, .heavy, Theme.text))
        if !text.isEmpty { box.addArrangedSubview(label(text, 20, .medium, Theme.dim)) }
        let side: CGFloat = spec.count > 1 ? 150 : 0
        for s in spec {
            let f = Field(s.0, s.1, width: w - 44 - (side > 0 ? side + 12 : 0)); fields.append(f)
            f.model.hangulMode = Self.hangul
            f.flow.onMove = { [weak self, weak f] in f?.fit(); self?.tell() }
            if side > 0 {
                let l = label(s.0, 21, .bold, Theme.dim), r = UIStackView(arrangedSubviews: [l, f]); l.widthAnchor.constraint(equalToConstant: side).isActive = true; l.numberOfLines = 2; r.spacing = 12; r.alignment = .center; box.addArrangedSubview(r)
            } else { box.addArrangedSubview(f) }
        }
        hint.font = Theme.font(17, .semibold); hint.textColor = Theme.dim; box.addArrangedSubview(hint)
        buttons = [RowButton(icon: "ic.rv.accept", title: okTitle, height: 52) { [weak self] in self?.finish(true) }, RowButton(icon: "ic.fl.close", title: "취소", height: 52) { [weak self] in self?.finish(false) }]
        for b in buttons { b.titleLabel.font = Theme.font(23, .bold) }
        let row = UIStackView(arrangedSubviews: buttons); row.spacing = 12; row.distribution = .fillEqually; box.addArrangedSubview(row)
        box.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(box)
        box.widthAnchor.constraint(equalToConstant: w).isActive = true
        let h = box.systemLayoutSizeFitting(CGSize(width: w, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        // 칸이 늘어날 자리까지 보고 정한다.
        let r = place.frame(CGSize(width: w, height: h + 40), in: view.bounds)
        NSLayoutConstraint.activate([box.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: r.minX), box.topAnchor.constraint(equalTo: view.topAnchor, constant: r.minY)])
        activate(0); DiagLog.info(.ui, "ask", detail: "name=\(name) fields=\(fields.count) at=\(Int(r.minX)),\(Int(r.minY))")
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { now < fields.count ? [fields[now].flow] : [buttons[min(1, now - fields.count)]] }
    private func tell() {
        guard now < fields.count else { hint.text = "◀ ▶ 고르기 · Enter 누르기"; return }
        hint.text = (fields[now].model.hangulMode ? "가 한글" : "A 영문") + (fields.count > 1 ? " · Tab 다음 칸" : "") + " · Enter \(okTitle) · Esc 취소"
    }
    private func activate(_ i: Int) { now = i; if i < fields.count { typing = i }; for (k, f) in fields.enumerated() { f.active = k == i }; tell() }
    private func go(_ i: Int) {
        let n = fields.count + buttons.count; activate((i + n) % n)
        FocusDriver.shared.settle(on: { [weak self] in self?.preferredFocusEnvironments.first as? UIView }, in: self)
    }
    private func finish(_ ok: Bool) {
        guard !closed else { return }; closed = true
        if let f = fields.first { Self.hangul = f.model.hangulMode }
        let v = fields.map(\.text); PopPlace.remember(place)
        dismiss(animated: false) { if ok { self.done(v) } }
    }
    /// 시험 운전이 칸을 채운다.
    func fill(_ i: Int, _ t: String) -> Bool { guard fields.indices.contains(i) else { return false }; fields[i].replace(t); return true }
    func point(_ i: Int) -> CGPoint? { fields.indices.contains(i) ? fields[i].convert(CGPoint(x: 30, y: fields[i].bounds.midY), to: nil) : nil }
    private func system() {
        let v = fields.map(\.text)
        askSystem(name, text.isEmpty ? nil : text, fields: zip(spec, v).map { ($0.0, $1, false) }, ok: "넣기") { [weak self] r in
            guard let self else { return }
            for (f, t) in zip(self.fields, r) { f.replace(t) }
            self.go(self.fields.count)
        }
    }
    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        let k = HIDKey.self, sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift), inField = now < fields.count
        switch code {
        case k.escape: finish(false); return true
        case k.tab: go(now + (sh ? -1 : 1)); return true
        case k.returnKey, k.keypadEnter: if now == fields.count + 1 { finish(false) } else { finish(true) }; return true
        case k.down: go(inField ? now + 1 : 0); return true
        case k.up: go(inField ? now - 1 : fields.count - 1); return true
        case k.left where !inField, k.right where !inField: go(now == fields.count ? now + 1 : fields.count); return true
        default: break
        }
        if !inField {
            if code == k.space { finish(now == fields.count); return true }
            go(typing)      // 단추에 있을 때 글자를 치면 치던 칸으로
        }
        if KeyboardProfileStore.shared.isStray(m), KeyInput.latin(code, shift: false) != nil { return true }
        if sc, let l = LatinKeyMap.latin(code: code, shift: false), !["a", "c", "x", "v", "z", "y"].contains(l) { return true }
        return fields[now].flow.handleKey(code, shift: sh, alt: m.contains(.alternate), shortcut: sc)
    }
    override func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) {
        if p.contains(where: { $0.type == .menu }) { return finish(false) }
        if p.contains(where: { $0.type == .select }), now < fields.count, fields[now].flow.isFocused { return system() }
        super.pressesBegan(p, with: e)
    }
    override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { if !p.contains(where: { $0.type == .menu }) { super.pressesEnded(p, with: e) } }
    override func didUpdateFocus(in c: UIFocusUpdateContext, with q: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: c, with: q)
        if let i = fields.firstIndex(where: { $0.flow === c.nextFocusedView }) { if i != now { activate(i) } } else if let i = buttons.firstIndex(where: { $0 === c.nextFocusedView }), now != fields.count + i, !PointerController.shared.isDriving { activate(fields.count + i) }
    }
    private func field(_ p: CGPoint) -> Int? { fields.firstIndex { $0.bounds.contains($0.convert(p, from: nil)) } }
    // 밖을 눌러도 닫지 않는다(적던 글이 날아가지 않게).
    func pointerContentContains(_ p: CGPoint) -> Bool { presentedViewController == nil && (field(p) != nil || !box.bounds.contains(box.convert(p, from: nil))) }
    func pointerDown(at p: CGPoint) { guard let i = field(p) else { return }; if i != now { go(i) }; let f = fields[i].flow; f.pointerDown(f.convert(p, from: nil)) }
    func pointerDrag(to p: CGPoint) { if now < fields.count { let f = fields[now].flow; f.pointerDrag(f.convert(p, from: nil)) } }
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) {}
    func pointerSecondary(at p: CGPoint) -> Bool {
        guard let i = field(p) else { return true }
        if i != now { go(i) }
        PopPlace.click(at: p); popMenu("", nil, fields[i].flow.editItems); return true
    }
    var pointerSecondaryOutsideClicks: Bool { true }
}

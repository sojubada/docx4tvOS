import UIKit

/// 메모에 적을 이름. 오피스에서 작성자로 보인다.
enum MemoAuthor {
    private static let key = "memo.author"
    static var name: String? {
        get { UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    /// 이름이 없으면 한 번 묻고 이어서 한다.
    static func ensure(_ vc: UIViewController, _ go: @escaping (String) -> Void) { if let n = name { go(n) } else { ask(vc, go) } }
    static func ask(_ vc: UIViewController, _ go: ((String) -> Void)? = nil) {
        vc.ask("메모에 쓸 이름", "워드·엑셀·파워포인트에서 작성자로 보입니다.", fields: [("이름", name ?? "", false)]) { v in
            let n = TextEditorModel.clean(v[0]).trimmingCharacters(in: .whitespaces)
            guard !n.isEmpty else { return }
            name = n; go?(n)
        }
    }
}

/// 메모 한 줄기를 담은 카드. 포커스를 받으면 흰 판이 된다.
final class MemoCard: UIControl {
    let thread: MemoThread
    var onFocus: ((MemoCard) -> Void)?
    var isHere = false { didSet { restyle() } }
    private var strong: [UILabel] = [], soft: [UILabel] = [], body: [UILabel] = []
    private let edge = UIView(), head = UILabel()

    init(_ t: MemoThread) {
        thread = t
        super.init(frame: .zero)
        layer.cornerRadius = min(Theme.radius, 16)
        let s = UIStackView(); s.axis = .vertical; s.spacing = 6; s.isUserInteractionEnabled = false
        let at = [t.place, t.quote.isEmpty ? "" : "‘" + t.quote.replacingOccurrences(of: "\n", with: " ").prefix(60) + "’"].filter { !$0.isEmpty }.joined(separator: "  ")
        head.text = (t.done ? "✓ 해결됨   " : "") + at; head.font = Theme.font(20, .bold); head.numberOfLines = 2; head.isHidden = head.text!.isEmpty
        s.addArrangedSubview(head)
        for (k, m) in t.items.enumerated() {
            let who = UILabel(), text = UILabel(), when = UILabel()
            who.text = (k == 0 ? "" : "↳ ") + (m.author.isEmpty ? "이름 없음" : m.author); who.font = Theme.font(21, .bold); who.lineBreakMode = .byTruncatingTail
            when.text = MemoDate.shown(m.date); when.font = Theme.font(18, .medium); when.setContentCompressionResistancePriority(.required, for: .horizontal)
            text.text = m.text; text.font = Theme.font(25, .semibold); text.numberOfLines = 0
            let line = UIStackView(arrangedSubviews: [who, UIView(), when]); line.spacing = 10
            if k > 0, let l = s.arrangedSubviews.last { s.setCustomSpacing(14, after: l) }
            s.addArrangedSubview(line); s.addArrangedSubview(text)
            strong.append(who); soft.append(when); body.append(text)
        }
        edge.layer.cornerRadius = 3
        for v in [edge, s] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; v.isUserInteractionEnabled = false; addSubview(v) }
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: leadingAnchor), edge.widthAnchor.constraint(equalToConstant: 6), edge.topAnchor.constraint(equalTo: topAnchor, constant: 12), edge.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18), s.topAnchor.constraint(equalTo: topAnchor, constant: 14), s.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
        isAccessibilityElement = true; accessibilityLabel = "메모 " + t.items.map { $0.author + ": " + $0.text }.joined(separator: ", 답글 "); accessibilityTraits = .button
        restyle()
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override var canBecomeFocused: Bool { true }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        restyle()
        if isFocused { onFocus?(self) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else { super.pressesEnded(presses, with: event); return }
        sendActions(for: .primaryActionTriggered)
    }
    private func restyle() {
        backgroundColor = isFocused ? .white : isHere ? AppProfile.current.accentSoft : Theme.raised
        let c = isFocused ? Theme.ink : Theme.text, d = isFocused ? UIColor(white: 0.35, alpha: 1) : Theme.dim
        edge.backgroundColor = thread.done ? Theme.dim : Theme.accent
        head.textColor = isFocused ? UIColor(white: 0.3, alpha: 1) : Theme.accent
        for l in strong { l.textColor = c }; for l in soft { l.textColor = d }; for l in body { l.textColor = c }
        alpha = thread.done && !isFocused ? 0.6 : 1
    }
}

/// 문서 오른쪽의 메모 목록.
final class MemoPanel: UIView {
    static let width: CGFloat = 500
    private let title = UILabel(), empty = UILabel(), scroll = UIScrollView(), stack = UIStackView()
    let addButton: RowButton
    private(set) var cards: [MemoCard] = []
    private(set) var threads: [MemoThread] = []
    var onOpen: ((MemoThread) -> Void)?
    var onFocus: ((MemoThread) -> Void)?

    init(add: @escaping () -> Void) {
        addButton = RowButton(icon: "ic.rv.memoadd", title: "메모 달기", height: 62, action: add)
        super.init(frame: .zero)
        backgroundColor = Theme.panel
        title.font = Theme.font(28, .heavy); title.textColor = Theme.text
        empty.font = Theme.font(24, .medium); empty.textColor = Theme.dim; empty.numberOfLines = 0
        empty.text = "아직 메모가 없습니다.\n글이나 칸, 개체를 고르고 '메모 달기'를 누르면 의견을 남길 수 있습니다."
        stack.axis = .vertical; stack.spacing = 14
        scroll.clipsToBounds = true; scroll.showsVerticalScrollIndicator = false
        scroll.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [title, addButton, scroll, empty] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24), title.topAnchor.constraint(equalTo: topAnchor, constant: 18), title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            addButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20), addButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40), addButton.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.topAnchor.constraint(equalTo: addButton.bottomAnchor, constant: 10), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 20), stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -60), stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 8), stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -30),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26), empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40), empty.topAnchor.constraint(equalTo: addButton.bottomAnchor, constant: 28),
        ])
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    func set(_ l: [MemoThread]) {
        guard l != threads || title.text == nil else { return }
        threads = l
        let left = l.filter { !$0.done }.count
        title.text = l.isEmpty ? "메모" : "메모 \(l.count)" + (left < l.count ? "  (남은 것 \(left))" : "")
        empty.isHidden = !l.isEmpty
        for c in cards { c.removeFromSuperview() }
        cards = l.map { t in
            let c = MemoCard(t)
            c.addAction(UIAction { [weak self] _ in self?.onOpen?(t) }, for: .primaryActionTriggered)
            c.onFocus = { [weak self] c in self?.onFocus?(c.thread) }
            stack.addArrangedSubview(c)
            return c
        }
    }
    /// 커서가 놓인 메모를 밝히고 보이게 한다.
    func mark(_ id: String?) {
        for c in cards where c.isHere != (c.thread.id == id) { c.isHere = c.thread.id == id; if c.isHere, !holdsFocus { reveal(c) } }
    }
    private func reveal(_ c: MemoCard) {
        layoutIfNeeded()
        let r = stack.convert(c.frame, to: scroll)
        scroll.scrollRectToVisible(CGRect(x: 0, y: r.minY - 12, width: 1, height: min(r.height + 24, scroll.bounds.height)), animated: true)
    }
    var stops: [UIView] { [addButton] + cards }
    var holdsFocus: Bool { stops.contains { $0.isFocused } }
    func card(_ id: String?) -> MemoCard? { cards.first { $0.thread.id == id } }
    func wheel(_ n: Int) {
        let maxY = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(0, scroll.contentOffset.y - CGFloat(n) * 110), maxY)), animated: false)
    }
}

/// 메모 쓰기 창. 문서에서 치던 방식 그대로(한글 두벌식·여러 줄·마우스).
final class MemoComposer: UIViewController, KeyCommandTarget, PointerContentTarget {
    private let heading: String, quote: String, done: (String) -> Void
    private let model: TextEditorModel
    private let flow: FlowView
    private let box = UIView(), hint = UILabel()
    private var buttons: [RowButton] = []
    private var onButtons = false
    private static var hangul = true

    init(title: String, quote: String, text: String = "", done: @escaping (String) -> Void) {
        heading = title; self.quote = quote; self.done = done
        let d = PlainDialect(size: 15)
        model = TextEditorModel(blocks: d.blocks(text), dialect: d)
        flow = FlowView(model: model, geometry: .init(width: 540, height: nil, insets: UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)), style: .box, labels: nil)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen; modalTransitionStyle = .crossDissolve
        model.hangulMode = Self.hangul
        model.moveToDocumentEdge(end: true, extend: false)
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        let plate = UIView(); plate.backgroundColor = Theme.panel; plate.layer.cornerRadius = max(14, Theme.radius)
        let t = UILabel(), q = UILabel()
        t.text = heading; t.font = Theme.font(36, .heavy); t.textColor = Theme.text
        q.text = quote; q.font = Theme.font(23, .medium); q.textColor = Theme.accent; q.numberOfLines = 2
        hint.font = Theme.font(21, .semibold); hint.textColor = Theme.dim
        box.backgroundColor = .white; box.layer.cornerRadius = 10; box.clipsToBounds = true; box.layer.borderColor = Theme.accent.cgColor
        flow.zoom = 2; flow.onMove = { [weak self] in self?.refresh() }
        box.addSubview(flow); flow.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([flow.leadingAnchor.constraint(equalTo: box.leadingAnchor), flow.trailingAnchor.constraint(equalTo: box.trailingAnchor), flow.topAnchor.constraint(equalTo: box.topAnchor), flow.bottomAnchor.constraint(equalTo: box.bottomAnchor)])
        buttons = [RowButton(icon: "ic.rv.accept", title: "남기기", detail: "⌘/Ctrl+Enter", height: 66) { [weak self] in self?.finish() },
                   RowButton(icon: "ic.tl.keyboard", title: "리모컨으로 쓰기", height: 66) { [weak self] in self?.system() },
                   RowButton(icon: "ic.fl.close", title: "취소", detail: "Esc", height: 66) { [weak self] in self?.cancel() }]
        let row = UIStackView(arrangedSubviews: buttons); row.spacing = 20; row.distribution = .fillEqually
        view.addSubview(plate); plate.translatesAutoresizingMaskIntoConstraints = false
        for v in [t, q, box, hint, row] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; plate.addSubview(v) }
        NSLayoutConstraint.activate([
            plate.centerXAnchor.constraint(equalTo: view.centerXAnchor), plate.centerYAnchor.constraint(equalTo: view.centerYAnchor), plate.widthAnchor.constraint(equalToConstant: 1160),
            t.topAnchor.constraint(equalTo: plate.topAnchor, constant: 32), t.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: 40), t.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -40),
            q.topAnchor.constraint(equalTo: t.bottomAnchor, constant: 8), q.leadingAnchor.constraint(equalTo: t.leadingAnchor), q.trailingAnchor.constraint(equalTo: t.trailingAnchor),
            box.topAnchor.constraint(equalTo: q.bottomAnchor, constant: 18), box.leadingAnchor.constraint(equalTo: t.leadingAnchor), box.widthAnchor.constraint(equalToConstant: 1080), box.heightAnchor.constraint(equalToConstant: 320),
            hint.topAnchor.constraint(equalTo: box.bottomAnchor, constant: 12), hint.leadingAnchor.constraint(equalTo: t.leadingAnchor),
            row.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 20), row.leadingAnchor.constraint(equalTo: t.leadingAnchor), row.trailingAnchor.constraint(equalTo: t.trailingAnchor), row.bottomAnchor.constraint(equalTo: plate.bottomAnchor, constant: -34),
        ])
        refresh()
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { onButtons ? [buttons[0]] : [flow] }
    private func refresh() {
        box.layer.borderWidth = onButtons ? 0 : 5
        hint.text = "\(model.hangulMode ? "가 한글" : "A 영문")   ·   Enter = 줄 바꿈   ·   Tab = 단추로   ·   가운데 단추 = 리모컨으로 쓰기"
    }
    private func toButtons(_ on: Bool) {
        onButtons = on; model.commit()
        FocusDriver.shared.settle(on: { [weak self] in self.map { on ? $0.buttons[0] : $0.flow } }, in: self)
        refresh()
    }
    private func close(_ then: (() -> Void)? = nil) { Self.hangul = model.hangulMode; dismiss(animated: true) { then?() } }
    private func finish() {
        model.commit()
        let t = model.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { hint.text = "내용을 적어 주십시오"; return }
        let f = done
        close { f(t) }
    }
    private func cancel() {
        model.commit()
        guard model.isDirty else { return close() }
        choose("쓰던 메모를 버릴까요?", nil, [("버리기", { self.close() })], cancel: "계속 쓰기")
    }
    private func system() {
        ask(heading, "블루투스 키보드가 있으면 창에 바로 칠 수 있습니다.", fields: [("내용", model.plainText.replacingOccurrences(of: "\n", with: " "), false)]) { v in
            self.model.selectAll(); if v[0].isEmpty { self.model.deleteBackward() } else { self.model.paste(v[0]) }
            self.toButtons(true)
        }
    }

    // MARK: 입력

    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        if KeyboardProfile.isModifierCode(code) { return true }
        let sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift)
        if sc, code == HIDKey.returnKey || code == HIDKey.keypadEnter { finish(); return true }
        if code == HIDKey.escape { if onButtons { toButtons(false) } else { cancel() }; return true }
        if code == HIDKey.tab { toButtons(!onButtons); return true }
        if onButtons {
            if [HIDKey.left, HIDKey.right, HIDKey.returnKey, HIDKey.keypadEnter, HIDKey.space].contains(code) { return false }
            toButtons(false)
            if code == HIDKey.up || code == HIDKey.down { return true }
        }
        if sc, let l = LatinKeyMap.latin(code: code, shift: false), !["a", "c", "x", "v", "z", "y"].contains(l) { return true }
        return flow.handleKey(code, shift: sh, alt: m.contains(.alternate), shortcut: sc)
    }
    func pointerContentContains(_ w: CGPoint) -> Bool { presentedViewController == nil && box.bounds.contains(box.convert(w, from: nil)) }
    func pointerDown(at p: CGPoint) { if onButtons { toButtons(false) }; flow.pointerDown(flow.convert(p, from: nil)) }
    func pointerDrag(to p: CGPoint) { flow.pointerDrag(flow.convert(p, from: nil)) }
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) { flow.scroll(by: CGFloat(-n) * 60) }
    func pointerSecondary(at p: CGPoint) -> Bool { true }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) { cancel(); return }
        if flow.isFocused, presses.contains(where: { $0.type == .select }) { system(); return }
        super.pressesBegan(presses, with: event)
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { if !presses.contains(where: { $0.type == .menu }) { super.pressesEnded(presses, with: event) } }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard let v = context.nextFocusedView else { return }
        let b = buttons.contains { v === $0 }
        if b != onButtons, b || v === flow { onButtons = b; refresh() }
    }
}

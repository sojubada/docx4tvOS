import UIKit

/// 메모에 적을 이름. 오피스에서 작성자로 보인다.
enum MemoAuthor {
    private static let key = "memo.author"
    static var name: String? {
        get { UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    /// 이름이 없으면 한 번 묻고 이어서 한다.
    static func ensure(_ vc: UIViewController, _ go: @escaping (String) -> Void) { if let n = name ?? (TestPort.shared.isOn ? "시험" : nil) { go(n) } else { ask(vc, go) } }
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
    private let title = UILabel(), empty = UILabel(), scroll = UIScrollView(), stack = UIStackView(), top = UIStackView()
    /// 쓰고 있는 메모. 있으면 '메모 달기' 자리에 입력 칸이 놓인다.
    private(set) var writer: MemoWriter?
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
        top.axis = .vertical; top.addArrangedSubview(addButton)
        scroll.clipsToBounds = true; scroll.showsVerticalScrollIndicator = false
        scroll.addSubview(stack); stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [title, top, scroll, empty] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24), title.topAnchor.constraint(equalTo: topAnchor, constant: 18), title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            top.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20), top.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40), top.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 10), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 20), stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -60), stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 8), stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -30),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26), empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -40), empty.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 28),
        ])
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    func set(_ l: [MemoThread]) {
        guard l != threads || title.text == nil else { return }
        threads = l
        let left = l.filter { !$0.done }.count
        title.text = l.isEmpty ? "메모" : "메모 \(l.count)" + (left < l.count ? "  (남은 것 \(left))" : "")
        empty.isHidden = !l.isEmpty || writer != nil
        for c in cards { c.removeFromSuperview() }
        cards = l.map { t in
            let c = MemoCard(t)
            c.addAction(UIAction { [weak self] _ in self?.onOpen?(t) }, for: .primaryActionTriggered)
            c.onFocus = { [weak self] c in self?.onFocus?(c.thread) }
            stack.addArrangedSubview(c)
            return c
        }
    }
    func write(_ w: MemoWriter?) {
        writer?.removeFromSuperview()
        writer = w
        if let w { top.addArrangedSubview(w) }
        addButton.isHidden = w != nil
        empty.isHidden = !threads.isEmpty || w != nil
        layoutIfNeeded()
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
    var stops: [UIView] { let first: UIView = writer.map { $0.flow as UIView } ?? addButton; return [first] + (cards as [UIView]) }
    var holdsFocus: Bool { stops.contains { $0.isFocused } }
    func card(_ id: String?) -> MemoCard? { cards.first { $0.thread.id == id } }
    func wheel(_ n: Int) {
        let maxY = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(0, scroll.contentOffset.y - CGFloat(n) * 110), maxY)), animated: false)
    }
}

/// 메모 목록 안의 입력 칸. 문서를 가리지 않고, 문서에서 치던 방식 그대로 쓴다(한글 두벌식·여러 줄·마우스).
final class MemoWriter: UIView {
    let flow: FlowView
    private let model: TextEditorModel
    private let quoteLabel = UILabel(), box = UIView(), hint = UILabel()
    private(set) var buttons: [RowButton] = []
    private static var hangul = true
    /// 남기기를 눌렀을 때(빈 글은 부르지 않는다).
    var onDone: ((String) -> Void)?
    /// 취소를 눌렀을 때.
    var onCancel: (() -> Void)?
    /// 가운데 단추·'리모컨으로 쓰기': 시스템 입력 창을 띄운다.
    var onSystem: ((String) -> Void)?
    /// 포커스를 옮겨 달라는 말.
    var onFocus: ((UIView) -> Void)?

    init(title: String, quote: String, text: String = "") {
        let d = PlainDialect(size: 13)
        model = TextEditorModel(blocks: d.blocks(text), dialect: d)
        flow = FlowView(model: model, geometry: .init(width: 220, height: nil, insets: UIEdgeInsets(top: 7, left: 8, bottom: 7, right: 8)), style: .box, labels: nil)
        super.init(frame: .zero)
        model.hangulMode = Self.hangul
        model.moveToDocumentEdge(end: true, extend: false)
        let t = UILabel()
        t.text = title; t.font = Theme.font(26, .heavy); t.textColor = Theme.text
        quoteLabel.font = Theme.font(20, .bold); quoteLabel.textColor = Theme.accent; quoteLabel.numberOfLines = 2; self.quote = quote; quoteLabel.text = quote
        hint.font = Theme.font(18, .semibold); hint.textColor = Theme.dim; hint.numberOfLines = 2
        box.backgroundColor = .white; box.layer.cornerRadius = min(Theme.radius, 10); box.clipsToBounds = true; box.layer.borderColor = Theme.accent.cgColor
        flow.zoom = 2; flow.onMove = { [weak self] in self?.refresh() }
        box.addSubview(flow)
        buttons = [RowButton(icon: "ic.rv.accept", title: "남기기", height: 56) { [weak self] in self?.finish() },
                   RowButton(icon: "ic.fl.close", title: "취소", height: 56) { [weak self] in self?.onCancel?() },
                   RowButton(icon: "ic.tl.keyboard", title: "리모컨으로 쓰기", height: 56) { [weak self] in self?.system() }]
        for b in buttons { b.titleLabel.font = Theme.font(24, .bold) }
        let row = UIStackView(arrangedSubviews: Array(buttons[0...1])); row.spacing = 12; row.distribution = .fillEqually
        let s = UIStackView(arrangedSubviews: [t, quoteLabel, box, hint, row, buttons[2]]); s.axis = .vertical; s.spacing = 9
        addSubview(s)
        for v in [s, flow] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor), s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor),
            box.heightAnchor.constraint(equalToConstant: 230),
            flow.leadingAnchor.constraint(equalTo: box.leadingAnchor), flow.trailingAnchor.constraint(equalTo: box.trailingAnchor), flow.topAnchor.constraint(equalTo: box.topAnchor), flow.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    var quote = "" { didSet { if quote != oldValue { quoteLabel.text = quote } } }
    var text: String { model.commit(); return model.plainText.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 버리면 아까운 글이 있는가.
    var hasDraft: Bool { model.commit(); return model.isDirty && !text.isEmpty }
    /// 지금 글을 받는 중인가(테두리).
    var active = false { didSet { box.layer.borderWidth = active ? 5 : 0; if !active { model.commit(); Self.hangul = model.hangulMode }; refresh() } }
    private var onButtons: Bool { buttons.contains { $0.isFocused } }

    private func refresh() {
        guard !buttons.isEmpty else { return }
        hint.text = active ? "\(model.hangulMode ? "가 한글" : "A 영문") · Enter 줄 바꿈 · Tab 단추\n⌘/Ctrl+Enter 남기기 · Esc 문서로" : "쓰던 메모입니다. F4 를 누르거나 여기를 눌러 이어 쓰십시오."
    }
    private func finish() { let t = text; if t.isEmpty { hint.text = "내용을 적어 주십시오" } else { Self.hangul = model.hangulMode; onDone?(t) } }
    private func system() { model.commit(); onSystem?(model.plainText) }
    func replace(_ t: String) { model.selectAll(); if t.isEmpty { model.deleteBackward() } else { model.paste(t) } }

    func handleKey(_ code: Int, _ m: UIKeyModifierFlags) -> Bool {
        let sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift)
        if sc, code == HIDKey.returnKey || code == HIDKey.keypadEnter { finish(); return true }
        if code == HIDKey.tab { onFocus?(onButtons ? flow : buttons[0]); return true }
        if onButtons {
            if [HIDKey.left, HIDKey.right, HIDKey.returnKey, HIDKey.keypadEnter, HIDKey.space].contains(code) { return false }
            if code == HIDKey.down { onFocus?(buttons[2]); return true }
            if code == HIDKey.up { onFocus?(buttons[2].isFocused ? buttons[0] : flow); return true }
            onFocus?(flow)      // 글자를 치면 바로 입력 칸으로
        }
        if sc, let l = LatinKeyMap.latin(code: code, shift: false), !["a", "c", "x", "v", "z", "y"].contains(l) { return true }
        return flow.handleKey(code, shift: sh, alt: m.contains(.alternate), shortcut: sc)
    }
    func inBox(_ w: CGPoint) -> Bool { window != nil && box.bounds.contains(box.convert(w, from: nil)) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if flow.isFocused, presses.contains(where: { $0.type == .select }) { system(); return }
        super.pressesBegan(presses, with: event)
    }
}

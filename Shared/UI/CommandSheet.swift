import UIKit

struct Command {
    let title: String
    var on = false
    var enabled = true
    var hint = ""
    let run: () -> Void
    init(_ title: String, on: Bool = false, enabled: Bool = true, hint: String = "", _ run: @escaping () -> Void) { self.title = title; self.on = on; self.enabled = enabled; self.hint = hint; self.run = run }
}
struct CommandGroup { let title: String, icon: String; let items: [Command] }

/// 모든 기능 — 왼쪽에 묶음, 오른쪽에 그 묶음의 명령. 도구 막대에 다 담지 못하는 것을 여기서 고른다(F8).
final class CommandSheet: UIViewController, KeyCommandTarget, PointerContentTarget {
    private let groups: [CommandGroup]
    private let box = UIView(), left = UIStackView(), scroll = UIScrollView(), grid = UIStackView()
    private var tabs: [RowButton] = [], cells: [RowButton] = []
    private static var last: [String: Int] = [:]
    private var now = 0
    private static let tall: CGFloat = 540

    init(_ g: [CommandGroup]) { groups = g; super.init(nibName: nil, bundle: nil); modalPresentationStyle = .overFullScreen; modalTransitionStyle = .crossDissolve }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        box.backgroundColor = Theme.shell; box.layer.cornerRadius = max(12, Theme.radius); box.layer.borderWidth = 2; box.layer.borderColor = Theme.accent.withAlphaComponent(0.5).cgColor
        left.axis = .vertical; left.spacing = 5
        grid.axis = .vertical; grid.spacing = 9
        scroll.clipsToBounds = true
        for v in [box, left, scroll] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(box); box.addSubview(left); box.addSubview(scroll); scroll.addSubview(grid)
        // 고치던 자리를 가리지 않는 쪽(위나 아래)에 낮게 붙인다.
        let high = (((presentingViewController as? UINavigationController)?.topViewController ?? presentingViewController) as? PopAnchor)?.popAnchor.map { $0.midY > view.bounds.height * 0.5 } ?? false
        box.layer.shadowColor = UIColor.black.cgColor; box.layer.shadowOpacity = 0.55; box.layer.shadowRadius = 18
        NSLayoutConstraint.activate([
            box.centerXAnchor.constraint(equalTo: view.centerXAnchor), high ? box.topAnchor.constraint(equalTo: view.topAnchor, constant: 24) : box.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20), box.widthAnchor.constraint(equalToConstant: 1400), box.heightAnchor.constraint(equalToConstant: Self.tall),
            left.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 20), left.topAnchor.constraint(equalTo: box.topAnchor, constant: 18), left.widthAnchor.constraint(equalToConstant: 290),
            scroll.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: 26), scroll.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -28), scroll.topAnchor.constraint(equalTo: box.topAnchor, constant: 20), scroll.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 12), grid.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -12),
            grid.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8), grid.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            grid.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -24),
        ])
        let h = min(56, ((Self.tall - 36) / CGFloat(max(1, groups.count)) - 5).rounded(.down))
        tabs = groups.enumerated().map { i, g in
            let r = RowButton(icon: g.icon, title: g.title, height: h) { [weak self] in self?.show(i); self?.enter() }
            r.titleLabel.font = Theme.font(23, .heavy); left.addArrangedSubview(r); return r
        }
        show(min(Self.last[AppProfile.current.name] ?? 0, groups.count - 1), force: true)
        DiagLog.info(.ui, "screen enter", detail: "screen=commands groups=\(groups.count) items=\(groups.reduce(0) { $0 + $1.items.count })")
    }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { tabs.indices.contains(now) ? [tabs[now]] : [] }

    private func show(_ i: Int, force: Bool = false) {
        guard force || i != now, groups.indices.contains(i) else { return }
        now = i; Self.last[AppProfile.current.name] = i
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cells = groups[i].items.map { c in
            let r = RowButton(icon: c.on ? "ic.ap.check" : "ic.ap.dot", title: c.title, detail: c.hint, height: 52) { [weak self] in self?.dismiss(animated: false) { c.run() } }
            r.titleLabel.font = Theme.font(23, .bold); r.detailLabel.font = Theme.font(17, .medium)
            r.isEnabled = c.enabled; r.alpha = c.enabled ? 1 : 0.4
            return r
        }
        for k in stride(from: 0, to: cells.count, by: 2) {
            let row = UIStackView(); row.axis = .horizontal; row.spacing = 12; row.distribution = .fillEqually
            row.addArrangedSubview(cells[k]); row.addArrangedSubview(k + 1 < cells.count ? cells[k + 1] : UIView())
            grid.addArrangedSubview(row)
        }
        scroll.setContentOffset(.zero, animated: false)
        for (k, t) in tabs.enumerated() { t.layer.borderWidth = k == i ? 3 : 0; t.layer.borderColor = Theme.accent.cgColor }
    }
    private func enter() { if let c = cells.first(where: { $0.isEnabled }) { FocusDriver.shared.settle(on: { [weak c] in c }, in: self) } }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard let v = context.nextFocusedView as? RowButton else { return }
        if let i = tabs.firstIndex(where: { $0 === v }) { show(i) }
        else if cells.contains(where: { $0 === v }) { scroll.scrollRectToVisible(v.convert(v.bounds, to: scroll).insetBy(dx: 0, dy: -60), animated: true) }
    }
    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        if code == HIDKey.escape || code == HIDKey.f8 { dismiss(animated: false); return true }
        // 오른쪽 맨 왼쪽 칸에서 ← 는 지금 묶음으로 돌아간다(가까운 다른 묶음으로 새지 않게).
        if code == HIDKey.left, let v = FocusDriver.shared.focusedView as? RowButton, let i = cells.firstIndex(where: { $0 === v }), i % 2 == 0 { FocusDriver.shared.requestFocus(on: tabs[now], in: self); return true }
        if code == HIDKey.right, let v = FocusDriver.shared.focusedView as? RowButton, tabs.contains(where: { $0 === v }) { enter(); return true }
        return false
    }
    func pointerContentContains(_ p: CGPoint) -> Bool { presentedViewController == nil && !box.bounds.contains(box.convert(p, from: nil)) }
    func pointerWheelContains(_ p: CGPoint) -> Bool { presentedViewController == nil && scroll.bounds.contains(scroll.convert(p, from: nil)) }
    func pointerDown(at p: CGPoint) { dismiss(animated: false) }
    func pointerDrag(to p: CGPoint) {}
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) {
        let top = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(top, max(0, scroll.contentOffset.y - CGFloat(n) * 90))), animated: false)
    }
    func pointerSecondary(at p: CGPoint) -> Bool { dismiss(animated: false); return true }
    var pointerSecondaryOutsideClicks: Bool { false }
}

/// 색 고르기 — 색 판에서 고르거나 여섯 자리로 적는다.
final class SwatchSheet: UIViewController, KeyCommandTarget, PointerContentTarget {
    private final class Swatch: UIControl {
        let color: UInt32
        init(_ c: UInt32, _ f: @escaping () -> Void) {
            color = c; super.init(frame: .zero)
            backgroundColor = Theme.rgb(c); layer.cornerRadius = 6; layer.borderWidth = 2; layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor
            isAccessibilityElement = true; accessibilityLabel = "색 " + Num.hex(c)
            addAction(UIAction { _ in f() }, for: .primaryActionTriggered)
        }
        required init?(coder: NSCoder) { fatalError("쓰지 않음") }
        override var canBecomeFocused: Bool { true }
        override func pressesEnded(_ p: Set<UIPress>, with e: UIPressesEvent?) { if p.contains(where: { $0.type == .select }) { sendActions(for: .primaryActionTriggered) } else { super.pressesEnded(p, with: e) } }
        override func didUpdateFocus(in c: UIFocusUpdateContext, with k: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: c, with: k)
            layer.borderColor = isFocused ? UIColor.white.cgColor : UIColor(white: 1, alpha: 0.25).cgColor; layer.borderWidth = isFocused ? 6 : 2
            transform = isFocused ? CGAffineTransform(scaleX: 1.15, y: 1.15) : .identity; if isFocused { superview?.bringSubviewToFront(self) }
        }
    }
    private let name: String, none: String?, done: (UInt32?) -> Void, place: PopPlace, box = UIStackView()
    private static var recent: [UInt32] = []
    init(_ name: String, none: String?, place: PopPlace, _ done: @escaping (UInt32?) -> Void) { self.place = place; self.name = name; self.none = none; self.done = done; super.init(nibName: nil, bundle: nil); modalPresentationStyle = .overFullScreen; modalTransitionStyle = .crossDissolve }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    private func pick(_ c: UInt32?) {
        if let c { Self.recent = Array(([c] + Self.recent.filter { $0 != c }).prefix(10)) }
        PopPlace.remember(place); dismiss(animated: false) { self.done(c) }
    }
    // 밖을 누르면 고르지 않고 닫는다.
    func pointerContentContains(_ p: CGPoint) -> Bool { presentedViewController == nil && !box.frame.contains(view.convert(p, from: nil)) }
    func pointerDown(at p: CGPoint) { dismiss(animated: false) }
    func pointerDrag(to p: CGPoint) {}
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) {}
    func pointerSecondary(at p: CGPoint) -> Bool { dismiss(animated: false); return true }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let title = UILabel()
        box.axis = .vertical; box.spacing = 9; box.isLayoutMarginsRelativeArrangement = true; box.layoutMargins = UIEdgeInsets(top: 16, left: 22, bottom: 18, right: 22)
        box.backgroundColor = Theme.shell; box.layer.cornerRadius = max(12, Theme.radius); box.translatesAutoresizingMaskIntoConstraints = false
        title.text = name; title.font = Theme.font(24, .heavy); title.textColor = Theme.text
        box.addArrangedSubview(title)
        view.addSubview(box)
        // 오피스 색 판: 바탕 10색과, 밝게 셋·어둡게 둘.
        let base: [UInt32] = [0xFFFFFF, 0x000000, 0xE7E6E6, 0x44546A, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47]
        func mix(_ c: UInt32, _ to: UInt32, _ k: Double) -> UInt32 { [16, 8, 0].reduce(UInt32(0)) { r, s in let a = Double(c >> UInt32(s) & 255), b = Double(to >> UInt32(s) & 255); return r | UInt32((a + (b - a) * k).rounded()) << UInt32(s) } }
        var rows: [[UInt32]] = [base]
        for (to, k) in [(UInt32(0xFFFFFF), 0.8), (0xFFFFFF, 0.6), (0xFFFFFF, 0.4), (0, 0.25), (0, 0.5)] as [(UInt32, Double)] { rows.append(base.map { c in c == 0xFFFFFF ? mix(c, 0, (1 - k) * 0.5) : c == 0 ? mix(c, 0xFFFFFF, to == 0 ? k * 0.5 : 1 - k * 0.6) : mix(c, to, k) }) }
        rows.append([0xC00000, 0xFF0000, 0xFFC000, 0xFFFF00, 0x92D050, 0x00B050, 0x00B0F0, 0x0070C0, 0x002060, 0x7030A0])
        if !Self.recent.isEmpty { rows.append(Self.recent) }
        for r in rows {
            let s = UIStackView(); s.axis = .horizontal; s.spacing = 9
            for c in r { let w = Swatch(c) { [weak self] in self?.pick(c) }; w.widthAnchor.constraint(equalToConstant: 60).isActive = true; w.heightAnchor.constraint(equalToConstant: 38).isActive = true; s.addArrangedSubview(w) }
            if r.count < 10 { s.addArrangedSubview(UIView()) }
            box.addArrangedSubview(s)
        }
        let foot = UIStackView(); foot.axis = .horizontal; foot.spacing = 10; foot.distribution = .fillEqually
        if let none { foot.addArrangedSubview(RowButton(icon: "ic.fl.close", title: none, height: 50) { [weak self] in self?.pick(nil) }) }
        foot.addArrangedSubview(RowButton(icon: "ic.ch.color", title: "색 번호 적기", height: 50) { [weak self] in
            self?.ask("색 번호", "여섯 자리(RRGGBB). 예: 1F5FBF", fields: [("1F5FBF", "", false)]) { v in
                let t = v[0].trimmingCharacters(in: CharacterSet(charactersIn: "# "))
                if t.count == 6, let c = UInt32(t, radix: 16) { self?.pick(c) } else { self?.message("여섯 자리로 적어 주십시오", "숫자 0~9 와 글자 A~F 만 씁니다.") }
            }
        })
        box.addArrangedSubview(foot)
        for v in foot.arrangedSubviews { if let b = v as? RowButton { b.titleLabel.font = Theme.font(21, .bold) } }
        box.layer.borderWidth = 2; box.layer.borderColor = Theme.accent.withAlphaComponent(0.65).cgColor; box.layer.shadowColor = UIColor.black.cgColor; box.layer.shadowOpacity = 0.55; box.layer.shadowRadius = 18
        let r = place.frame(box.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize), in: view.bounds)
        NSLayoutConstraint.activate([box.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: r.minX), box.topAnchor.constraint(equalTo: view.topAnchor, constant: r.minY)])
    }
    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool { if code == HIDKey.escape { dismiss(animated: false); return true }; return false }
}

extension UIViewController {
    func pickTint(_ title: String, none: String?, _ done: @escaping (UInt32?) -> Void) { FocusDriver.shared.presenter(for: self).present(SwatchSheet(title, none: none, place: PopPlace.now(for: self), done), animated: false) }
    func pickFont(_ now: String, _ done: @escaping (String) -> Void) {
        let l = ["맑은 고딕", "바탕", "돋움", "굴림", "궁서", "나눔고딕", "나눔명조", "함초롬바탕", "함초롬돋움", "Arial", "Calibri", "Times New Roman", "Cambria", "Georgia", "Verdana", "Courier New"]
        choose("글꼴", now.isEmpty ? nil : "지금: \(now)\n애플TV 에 없는 글꼴은 비슷한 글꼴로 보이고, 파일에는 고른 이름이 적힙니다.", l.map { n in ((n == now ? "✓ " : "") + n, { done(n) }) } + [("이름 적기", { self.ask("글꼴 이름", fields: [("글꼴", now, false)]) { v in let t = v[0].trimmingCharacters(in: .whitespaces); if !t.isEmpty { done(t) } } })])
    }
    /// 자주 쓰는 기호.
    func pickSymbol(_ done: @escaping (String) -> Void) {
        let sets: [(String, String)] = [("문장 부호", "· … ‘ ’ “ ” 「 」 『 』 〈 〉 《 》 【 】 ― ～"), ("단위·화폐", "℃ ℉ ㎜ ㎝ ㎞ ㎡ ㎥ ㎏ ㎎ ㎖ ℓ ‰ ₩ € £ ¥ ¢"), ("수학", "± × ÷ ≠ ≤ ≥ ≈ ∞ √ ∑ ∫ ∂ ∆ π θ α β γ μ σ Ω °"), ("화살표", "← ↑ → ↓ ↔ ↕ ⇐ ⇒ ⇔ ↗ ↘ ↙ ↖"), ("도형", "■ □ ▲ △ ▼ ▽ ◆ ◇ ● ○ ◎ ★ ☆ ♠ ♥ ♣ ♦ ☎ ✓ ✗ ※"), ("원문자", "① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨ ⑩ ㉮ ㉯ ㉰ ㉱ ㈜ ™ © ® § ¶ †")]
        choose("기호", nil, sets.map { s in (s.0, { self.choose(s.0, nil, s.1.split(separator: " ").map { c in (String(c), { done(String(c)) }) }) }) })
    }
}

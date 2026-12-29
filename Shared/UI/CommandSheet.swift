import UIKit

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

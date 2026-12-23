import UIKit

/// 도구 하나. 상태는 화면이 바뀔 때마다 물어본다.
struct Tool {
    let id: String
    let icon: String              // Tabler 아이콘 이름, 비면 글자만
    let title: String
    var glyph: String? = nil      // 아이콘 대신 짧은 글자(크기 숫자 등)
    var isOn: () -> Bool = { false }
    var isEnabled: () -> Bool = { true }
    var live: (() -> String)? = nil
    let run: () -> Void
    static let gap = Tool(id: "|", icon: "", title: "", run: {})
}

final class ToolButton: UIControl {
    let tool: Tool
    private let icon = UIImageView(), label = UILabel()
    var onFocus: ((ToolButton) -> Void)?

    init(_ t: Tool) {
        tool = t
        super.init(frame: .zero)
        let wide = t.live != nil || t.glyph != nil
        icon.image = t.icon.isEmpty ? nil : SvgIconLoader.shared.image(for: t.icon, pointSize: 30)
        icon.contentMode = .scaleAspectFit
        label.font = Theme.font(20, .bold); label.textAlignment = .center; label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.6
        layer.cornerRadius = min(Theme.radius, 25)
        for v in [icon, label] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; v.isUserInteractionEnabled = false; addSubview(v) }
        icon.isHidden = wide; label.isHidden = !wide
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: wide ? 68 : 50), heightAnchor.constraint(equalToConstant: 50),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 30), icon.heightAnchor.constraint(equalToConstant: 30),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isAccessibilityElement = true; accessibilityLabel = t.title; accessibilityTraits = .button
        addAction(UIAction { [weak self] _ in guard let s = self, s.isEnabled else { return }; s.tool.run() }, for: .primaryActionTriggered)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override var canBecomeFocused: Bool { isEnabled }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        restyle()
        if isFocused { onFocus?(self) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else { super.pressesEnded(presses, with: event); return }
        sendActions(for: .primaryActionTriggered)
    }
    func refresh() {
        label.text = tool.live?() ?? tool.glyph
        let e = tool.isEnabled()
        if e != isEnabled { isEnabled = e }
        restyle()
    }
    private func restyle() {
        let on = tool.isOn()
        backgroundColor = isFocused ? .white : on ? Theme.accent : .clear
        let c = isFocused || on ? Theme.ink : Theme.text
        icon.tintColor = c; label.textColor = c
        alpha = isEnabled ? 1 : 0.35
        transform = isFocused ? CGAffineTransform(scaleX: 1.08, y: 1.08) : .identity
    }
}

/// 맨 위 한 줄: 문서 이름 · 도구. 세로를 적게 써서 문서를 크게 보여 준다.
final class ToolbarView: UIView {
    static let height: CGFloat = 66
    private let name = UILabel(), dot = UIView(), stack = UIStackView(), tip = UILabel()
    private(set) var buttons: [ToolButton] = []
    /// 마지막으로 포커스됐던 단추 — 다시 막대로 올 때 그 자리로 온다.
    private(set) weak var last: ToolButton?

    init(tools: [Tool]) {
        super.init(frame: .zero)
        backgroundColor = Theme.shell
        dot.backgroundColor = Theme.accent; dot.layer.cornerRadius = 6
        name.font = Theme.font(24, .bold); name.textColor = Theme.text; name.lineBreakMode = .byTruncatingMiddle
        stack.axis = .horizontal; stack.spacing = 4; stack.alignment = .center
        for t in tools {
            if t.id == "|" {
                let v = UIView(); v.backgroundColor = Theme.raised
                v.widthAnchor.constraint(equalToConstant: 2).isActive = true; v.heightAnchor.constraint(equalToConstant: 30).isActive = true
                stack.addArrangedSubview(v); stack.setCustomSpacing(10, after: v)
                if stack.arrangedSubviews.count > 1 { stack.setCustomSpacing(10, after: stack.arrangedSubviews[stack.arrangedSubviews.count - 2]) }
                continue
            }
            let b = ToolButton(t)
            b.onFocus = { [weak self] b in self?.focused(b) }
            buttons.append(b); stack.addArrangedSubview(b)
        }
        tip.font = Theme.font(20, .bold); tip.textColor = Theme.ink; tip.backgroundColor = Theme.accent; tip.textAlignment = .center
        tip.layer.cornerRadius = 8; tip.layer.masksToBounds = true; tip.isHidden = true
        for v in [dot, name, stack] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        addSubview(tip)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40), dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 12), dot.heightAnchor.constraint(equalToConstant: 12),
            name.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 14), name.centerYAnchor.constraint(equalTo: centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: stack.leadingAnchor, constant: -20), name.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -36), stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    func set(name n: String, dirty: Bool) { name.text = n; dot.alpha = dirty ? 1 : 0.18; name.accessibilityLabel = n + (dirty ? " 고침" : "") }
    func refresh() { for b in buttons { b.refresh() } }
    private func focused(_ b: ToolButton) {
        last = b
        tip.text = b.tool.title; tip.sizeToFit()
        let c = convert(CGPoint(x: b.bounds.midX, y: 0), from: b).x, w = tip.bounds.width + 24
        tip.frame = CGRect(x: min(max(20, c - w / 2), bounds.width - w - 20), y: bounds.height + 4, width: w, height: 34)
        tip.isHidden = false
    }
    func hideTip() { tip.isHidden = true }
}

import UIKit

/// 세 앱(docx·xlsx·pptx)이 같이 쓰는 옷과, 앱마다 다른 점.
///
/// 같은 것: 어두운 껍데기, 한 줄 도구 막대, 아이콘(Tabler), 글자 크기, 포커스는 흰 판.
/// 다른 것: 강조색, 책상 색, 모서리(문서 = 둥근 종이, 계산 = 각진 모눈, 발표 = 알약), 첫 화면 무늬.
struct AppProfile {
    let name: String              // "docx4tvOS"
    let title: String             // "문서"
    let tagline: String
    let ext: String               // "docx"
    let accent: UIColor
    let accentSoft: UIColor
    let desk: UIColor             // 문서 뒤 바탕
    let radius: CGFloat
    let blank: String             // 새 문서 본(번들 안 이름)
    let motif: (CGContext, CGRect) -> Void
    let shortcuts: [(String, String)]
    /// 바이트를 받아 편집 화면을 만든다. 백그라운드에서 불린다. 못 열면 던진다.
    let open: (Data, DocumentRef) throws -> (() -> EditorViewController)
    /// 열 수만 있는 다른 형식(csv·txt 등). 열면 이 앱의 형식으로 바뀐다.
    var opens: [String] = []
    /// 그대로 저장하는 형제 형식(xlsm 등).
    var keeps: [String] = []
    /// 새 문서의 본(이름, 만드는 법). 빈 문서는 따로 있다.
    var templates: [(String, () throws -> Data)] = []
    func keeps(_ name: String) -> Bool { let e = (name as NSString).pathExtension.lowercased(); return e == ext || keeps.contains(e) }

    static var current: AppProfile = AppMain.profile
}

enum Theme {
    static let shell = UIColor(red: 0x14/255, green: 0x14/255, blue: 0x18/255, alpha: 1)
    static let panel = UIColor(red: 0x1E/255, green: 0x1E/255, blue: 0x24/255, alpha: 1)
    static let raised = UIColor(red: 0x2B/255, green: 0x2B/255, blue: 0x33/255, alpha: 1)
    static let text = UIColor(red: 0xF2/255, green: 0xF2/255, blue: 0xF5/255, alpha: 1)
    static let dim = UIColor(red: 0xA8/255, green: 0xA8/255, blue: 0xB3/255, alpha: 1)
    static let ink = UIColor(red: 0x14/255, green: 0x14/255, blue: 0x18/255, alpha: 1)
    static let danger = UIColor(red: 0xFF/255, green: 0x5B/255, blue: 0x5B/255, alpha: 1)
    static var accent: UIColor { AppProfile.current.accent }
    static var radius: CGFloat { AppProfile.current.radius }

    static func font(_ size: CGFloat, _ w: UIFont.Weight = .semibold) -> UIFont { .systemFont(ofSize: size, weight: w) }
    static func rgb(_ v: UInt32, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
    }
    /// 글자색·채움색 고르기에 쓰는 색들.
    static let palette: [(String, UInt32)] = [("검정", 0x000000), ("회색", 0x7F7F7F), ("빨강", 0xC00000), ("주황", 0xE36C0A), ("노랑", 0xFFC000),
                                              ("초록", 0x2E7D32), ("파랑", 0x1F5FBF), ("남색", 0x1F3864), ("보라", 0x7030A0), ("흰색", 0xFFFFFF)]
}

/// 첫 화면의 줄·카드. 포커스를 받으면 흰 판이 된다.
class RowButton: UIControl {
    let titleLabel = UILabel(), detailLabel = UILabel(), icon = UIImageView()
    private let bar = UIView()
    var action: (() -> Void)?
    var longAction: (() -> Void)?

    init(icon iconID: String, title: String, detail: String = "", height: CGFloat = 78, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.action = action
        layer.cornerRadius = Theme.radius
        backgroundColor = Theme.panel
        titleLabel.text = title; titleLabel.font = Theme.font(30, .bold); titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.text = detail; detailLabel.font = Theme.font(22, .medium); detailLabel.textAlignment = .right
        detailLabel.lineBreakMode = .byTruncatingHead
        icon.image = SvgIconLoader.shared.image(for: iconID, pointSize: 40); icon.contentMode = .scaleAspectFit
        bar.backgroundColor = Theme.accent; bar.layer.cornerRadius = min(3, Theme.radius)
        for v in [bar, icon, titleLabel, detailLabel] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; v.isUserInteractionEnabled = false; addSubview(v) }
        detailLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.widthAnchor.constraint(equalToConstant: 6),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 14), bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 38), icon.heightAnchor.constraint(equalToConstant: 38),
            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 22), titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            detailLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 20),
            detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -26), detailLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            detailLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.5),
        ])
        isAccessibilityElement = true; accessibilityLabel = title; accessibilityTraits = .button
        addAction(UIAction { [weak self] _ in self?.action?() }, for: .primaryActionTriggered)
        restyle()
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override var canBecomeFocused: Bool { isEnabled }
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        coordinator.addCoordinatedAnimations { self.restyle() }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else { super.pressesEnded(presses, with: event); return }
        sendActions(for: .primaryActionTriggered)
    }
    func restyle() {
        backgroundColor = isFocused ? .white : Theme.panel
        titleLabel.textColor = isFocused ? Theme.ink : Theme.text
        detailLabel.textColor = isFocused ? UIColor(white: 0.3, alpha: 1) : Theme.dim
        icon.tintColor = isFocused ? Theme.ink : Theme.accent
        transform = isFocused ? CGAffineTransform(scaleX: 1.02, y: 1.02) : .identity
    }
}

/// 앱마다 다른 무늬를 그리는 판.
final class MotifView: UIView {
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = AppProfile.current.desk; contentMode = .redraw }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        AppProfile.current.motif(c, bounds)
    }
}

extension UIViewController {
    func message(_ title: String, _ text: String = "", then: (() -> Void)? = nil) {
        popMenu(title, text.isEmpty ? nil : text, [], cancel: "확인").onCancel = then
    }
    /// 고르기. 취소는 늘 마지막에 붙는다.
    func choose(_ title: String, _ text: String? = nil, _ items: [(String, () -> Void)], cancel: String = "취소") {
        // 설명이 붙은 것은 묻는 창이라 취소를 보이고, 그냥 메뉴는 밖을 누르거나 Esc 로 닫는다.
        popMenu(title, text, items.map { MenuItem($0.0, $0.1) }, cancel: text == nil ? nil : cancel)
    }
    /// 글 받기. 비밀번호가 끼어 있으면(가려야 하므로) 시스템 창으로 받는다.
    func ask(_ title: String, _ text: String? = nil, fields: [(String, String, Bool)], ok: String = "확인", _ done: @escaping ([String]) -> Void) {
        if fields.contains(where: \.2) { return askSystem(title, text, fields: fields, ok: ok, done) }
        FocusDriver.shared.presenter(for: self).present(AskBox(title, text, fields, ok: ok, place: PopPlace.now(for: self), done), animated: false)
    }
    /// 시스템 입력 창(화면을 다 쓴다). 키보드 없이 리모컨만으로 쓸 때.
    func askSystem(_ title: String, _ text: String? = nil, fields: [(String, String, Bool)], ok: String = "확인", _ done: @escaping ([String]) -> Void) {
        let ac = UIAlertController(title: title, message: text, preferredStyle: .alert)
        for (hint, value, secret) in fields {
            ac.addTextField { $0.placeholder = hint; $0.text = value; $0.isSecureTextEntry = secret; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        }
        ac.addAction(UIAlertAction(title: ok, style: .default) { _ in done(ac.textFields?.map { $0.text ?? "" } ?? []) })
        ac.addAction(UIAlertAction(title: "취소", style: .cancel))
        FocusDriver.shared.presenter(for: self).present(ac, animated: true)
    }
}
extension FocusDriver {
    func presenter(for vc: UIViewController) -> UIViewController {
        var p = vc
        while let q = p.presentedViewController, !q.isBeingDismissed { p = q }
        return p
    }
}

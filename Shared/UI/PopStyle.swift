import UIKit

/// 작은 창의 색과 글꼴. PopMenu 는 HWP4tvOS 와 같은 파일을 쓰므로 앱마다 다른 것은 여기에만 둔다.
enum PopStyle {
    static var shell: UIColor { Theme.shell }
    static var text: UIColor { Theme.text }
    static var dim: UIColor { Theme.dim }
    static var ink: UIColor { Theme.ink }
    static var accent: UIColor { Theme.accent }
    static var radius: CGFloat { Theme.radius }
    static func font(_ s: CGFloat, _ w: UIFont.Weight) -> UIFont { Theme.font(s, w) }
}

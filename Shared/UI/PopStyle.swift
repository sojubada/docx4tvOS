import UIKit

/// 작은 창의 색과 글꼴. PopMenu 는 HWP4tvOS 와 같은 파일을 쓰므로 앱마다 다른 것은 여기에만 둔다.
enum PopStyle {
    static var shell: UIColor { Theme.shell }
    static var text: UIColor { Theme.text }
    static var dim: UIColor { Theme.dim }
    static var ink: UIColor { Theme.ink }
    static var accent: UIColor { Theme.accent }
    static var radius: CGFloat { Theme.radius }
    /// 한자 변환이 있는 앱인가(키보드 맞추기에 한자 키를 보인다).
    static let hasHanja = false
    static func font(_ s: CGFloat, _ w: UIFont.Weight) -> UIFont { Theme.font(s, w) }
}

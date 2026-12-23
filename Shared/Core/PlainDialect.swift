import Foundation

/// 서식 없는 글(셀 입력줄)의 말씨.
final class PlainDialect: TextDialect {
    let base: CharStyle
    init(size: Double) { var s = CharStyle(); s.size = size; base = s }
    func patched(rPr: XNode?, _ p: StylePatch) -> XNode? { rPr }
    func charStyle(rPr: XNode?, in para: ParaStyle) -> CharStyle { base }
    func patched(pPr: XNode?, _ p: ParaPatch, current: ParaStyle) -> XNode? { pPr }
    func paraStyle(pPr: XNode?) -> ParaStyle { var s = ParaStyle(); s.base = base; return s }
    func build(_ p: Para) -> XNode { XNode("p") }
    func makeBreak(_ k: Obj.Kind) -> Obj { Obj(k == .tab ? .tab : .lineBreak, XNode("br"), inRun: false) }
    func propsAfterSplit(_ p: Para, atEnd: Bool) -> XNode? { nil }
    func blocks(_ s: String) -> [Block] {
        s.components(separatedBy: "\n").map { .para(Para(shell: XNode("p"), pPr: nil, pieces: [Piece(content: .text($0), props: nil, style: base)], style: paraStyle(pPr: nil))) }
    }
}
extension TextEditorModel {
    var plainText: String { paths.compactMap { para($0)?.string.replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{FFFC}", with: "") }.joined(separator: "\n") }
}

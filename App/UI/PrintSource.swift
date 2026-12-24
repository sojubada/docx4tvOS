import UIKit

/// 워드 문서의 인쇄. 화면에 보이는 쪽 배치를 그대로 쓴다.
final class DocumentPrint: PrintSource {
    var choices: [PrintChoice] = []
    let wanted: CGSize?
    private let layout: FlowLayout, painter = FlowPainter()

    init(layout: FlowLayout, size: CGSize, image: @escaping (String) -> Data?) { self.layout = layout; wanted = size; painter.image = image }

    func plan(_ paper: PrintPaper) -> () throws -> [PrintPage] {
        let l = layout, p = painter
        return {
            l.pages.map { pg in
                PrintPage(size: pg.rect.size) { c in
                    c.translateBy(x: -pg.rect.minX, y: -pg.rect.minY)
                    p.back(c, l, pg.rect); p.text(c, l, pg.rect)
                }
            }
        }
    }
}

import UIKit

/// 워드 문서의 인쇄. 화면에 보이는 쪽 배치를 그대로 쓴다.
final class DocumentPrint: PrintSource {
    var choices: [PrintChoice] = []
    let wanted: CGSize?
    private let layout: FlowLayout, painter = FlowPainter(), furniture: PageFurniture

    init(layout: FlowLayout, size: CGSize, furniture: PageFurniture, image: @escaping (String) -> Data?, chart: @escaping (String) -> ChartSpec?) { self.layout = layout; wanted = size; self.furniture = furniture; painter.image = image; painter.chart = chart }

    func plan(_ paper: PrintPaper) -> () throws -> [PrintPage] {
        let l = layout, p = painter, f = furniture, n = l.pages.count
        return {
            l.pages.enumerated().map { i, pg in
                PrintPage(size: pg.rect.size) { c in
                    c.translateBy(x: -pg.rect.minX, y: -pg.rect.minY)
                    f.draw(c, pg.rect, i, n); p.back(c, l, pg.rect); p.text(c, l, pg.rect)
                }
            }
        }
    }
}

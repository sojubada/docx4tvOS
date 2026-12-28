import UIKit

enum AppMain {
    /// 문서 — 줄 친 종이와 잉크 파랑. 모서리는 종이처럼 살짝 둥글다.
    static let profile = AppProfile(
        name: "docx4tvOS", title: "문서", tagline: "종이처럼 크게 보고\n바로 고쳐 쓰는 워드(docx) 편집기", ext: "docx",
        accent: Theme.rgb(0x6FA8FF), accentSoft: Theme.rgb(0x24344F), desk: Theme.rgb(0x1A2130), radius: 10, blank: "blank",
        motif: { c, r in
            // 줄 친 공책: 가로줄, 왼쪽 여백선, 위에 구멍 두 개
            c.setStrokeColor(Theme.rgb(0x6FA8FF, 0.20).cgColor); c.setLineWidth(2)
            var y: CGFloat = 150
            while y < r.maxY { c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: r.maxX, y: y)); y += 54 }
            c.strokePath()
            c.setStrokeColor(Theme.rgb(0xFF8A7A, 0.55).cgColor); c.setLineWidth(3)
            c.move(to: CGPoint(x: 62, y: 0)); c.addLine(to: CGPoint(x: 62, y: r.maxY)); c.strokePath()
            // 써 내려간 글줄
            c.setFillColor(Theme.rgb(0xDCE8FF, 0.85).cgColor)
            for (i, w) in [420, 500, 360, 470, 250].enumerated() {
                c.addPath(UIBezierPath(roundedRect: CGRect(x: 90, y: 164 + CGFloat(i) * 54, width: CGFloat(w), height: 14), cornerRadius: 7).cgPath)
            }
            c.fillPath()
            c.setFillColor(Theme.rgb(0x6FA8FF).cgColor); c.fill(CGRect(x: 352, y: 372, width: 5, height: 36))
        },
        shortcuts: [("F8", "모든 기능"), ("⌘/Ctrl + K", "링크"), ("글자", "커서 자리에 바로 입력"), ("Shift + 방향키", "글 고르기"), ("Alt/Ctrl + ◀ ▶", "낱말 단위로 옮기기"), ("Home · End", "줄 처음 · 끝"), ("PageUp · PageDown", "한 화면씩"),
                    ("Tab · Shift+Tab", "표: 다음·이전 칸, 목록: 단계"), ("⌘/Ctrl + Enter", "쪽 나누기"), ("Shift + Enter", "문단 안 줄바꿈"), ("⌘/Ctrl + L · E · R · J", "왼쪽·가운데·오른쪽·양쪽 정렬"),
                    ("⌘/Ctrl + [ · ]", "글자 작게 · 크게"), ("F3 · Shift+F3", "다음 · 이전 찾기"), ("마우스 두 번·세 번", "낱말 · 문단 고르기")],
        open: { raw, ref in
            let e = (ref.name as NSString).pathExtension.lowercased(), f = try WordDocument(data: ["txt", "md"].contains(e) ? WordExport.document(fromText: raw, blank: blankData()) : raw)
            return { DocumentViewController(file: f, ref: ref) }
        },
        opens: ["txt", "md"], keeps: ["docm"], templates: WordTemplates.list.map { t in (t.0, { try t.1(blankData()) }) })
    static func blankData() throws -> Data {
        guard let u = Bundle.main.url(forResource: "blank", withExtension: "docx") else { throw ZipError("새 문서 본이 없습니다") }
        return try Data(contentsOf: u)
    }
}

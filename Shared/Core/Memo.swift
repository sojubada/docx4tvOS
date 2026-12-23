import Foundation

/// 메모 한 마디(처음 메모 또는 답글). 세 앱이 같은 화면을 쓰도록 형식의 차이를 걷어 낸 모습이다.
struct MemoItem: Equatable {
    var id: String
    var author: String
    var date: Date?
    var text: String
}
/// 메모 한 줄기: 첫 마디와 그 아래 답글들.
struct MemoThread: Equatable {
    var id: String
    /// 어디에 달렸는가("3번 슬라이드", "B2").
    var place: String
    /// 메모가 가리키는 글·값.
    var quote: String
    var items: [MemoItem]
    var done = false
    var canResolve = true
}

/// 오피스 파일이 쓰는 여러 날짜 표기.
enum MemoDate {
    private static func f(_ p: String, _ z: TimeZone) -> DateFormatter {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.calendar = Calendar(identifier: .gregorian); d.timeZone = z; d.dateFormat = p; return d
    }
    private static let utc = TimeZone(identifier: "UTC")!
    /// 워드는 현지 시각에 Z 를 붙여 적는다. 엑셀·새 파워포인트는 UTC, 옛 파워포인트 메모는 현지 시각이다.
    static func parse(_ s: String?, local: Bool) -> Date? {
        guard let s, s.count >= 19 else { return nil }
        return f("yyyy-MM-dd'T'HH:mm:ss", local ? .current : utc).date(from: String(s.prefix(19)))
    }
    static func text(_ d: Date, local: Bool, suffix: String = "") -> String { f("yyyy-MM-dd'T'HH:mm:ss", local ? .current : utc).string(from: d) + suffix }
    static func shown(_ d: Date?) -> String { d.map { f("yyyy-MM-dd HH:mm", .current).string(from: $0) } ?? "" }
}

enum MemoText {
    static func initials(_ name: String) -> String {
        let w = name.split(separator: " ")
        if w.count > 1 { return w.prefix(3).compactMap { $0.first.map(String.init) }.joined().uppercased() }
        return String(name.prefix(name.unicodeScalars.contains { $0.value > 0x1100 } ? 3 : 2))
    }
    static func guid() -> String { "{" + UUID().uuidString + "}" }
    /// 저장 검증용 지문.
    static func digest(_ l: [MemoThread]) -> String {
        var h: UInt64 = 1469598103934665603
        for t in l { for (k, m) in t.items.enumerated() { for u in "\(k)\u{1}\(m.author)\u{1}\(m.text)\u{1}\(t.done)".utf8 { h = (h ^ UInt64(u)) &* 1099511628211 } } }
        return "메모 \(l.reduce(0) { $0 + $1.items.count }):\(String(h, radix: 16))"
    }
}

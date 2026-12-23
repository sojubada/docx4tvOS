import Foundation

/// 워드·파워포인트가 같이 쓰는 잔일: 자식 순서 지키기, 글머리 기호, 번호 모양.
enum OOXMLText {
    /// 스키마가 정한 순서에 맞춰 넣는다. 순서가 틀리면 워드가 "내용에 문제가 있다"고 한다.
    static func put(_ parent: XNode, _ name: String, _ node: XNode?, order: [String]) -> XNode {
        var kids = parent.children.filter { $0.local != name }
        if let node {
            let rank = order.firstIndex(of: name) ?? order.count
            let at = kids.firstIndex { (order.firstIndex(of: $0.local) ?? order.count) > rank && $0.kind == .element } ?? kids.count
            kids.insert(node, at: at)
        }
        return parent.with(children: kids)
    }

    /// 기호 글꼴(Symbol·Wingdings)의 사설 영역 글자를 보통 글자로.
    static func bullet(_ s: String) -> String {
        guard let u = s.unicodeScalars.first else { return "•" }
        let v = u.value >= 0xF000 && u.value <= 0xF0FF ? u.value - 0xF000 : u.value
        if u.value < 0xE000 || u.value > 0xF8FF { return s == "o" ? "○" : s }
        switch v {
        case 0xA7: return "▪"
        case 0x6E: return "■"
        case 0x75: return "◆"
        case 0xD8: return "➢"
        case 0xFC: return "✓"
        case 0x71: return "❑"
        case 0xE0, 0xE8: return "→"
        default: return "•"
        }
    }
    static func number(_ n: Int, _ f: String) -> String {
        func letters(_ base: Int, _ count: Int) -> String {
            let k = (n - 1) % count
            return String(repeating: String(UnicodeScalar(UInt32(base + k)) ?? " "), count: (n - 1) / count + 1)
        }
        func roman() -> String {
            var v = n, s = ""
            for (x, r) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] {
                while v >= x { s += r; v -= x }
            }
            return s
        }
        guard n > 0 else { return String(n) }
        switch f {
        case "lowerLetter": return letters(97, 26)
        case "upperLetter": return letters(65, 26)
        case "lowerRoman": return roman()
        case "upperRoman": return roman().uppercased()
        case "decimalZero": return n < 10 ? "0\(n)" : "\(n)"
        case "ganada": let a = Array("가나다라마바사아자차카타파하"); return String(a[(n - 1) % a.count])
        case "chosung": let a = Array("ㄱㄴㄷㄹㅁㅂㅅㅇㅈㅊㅋㅌㅍㅎ"); return String(a[(n - 1) % a.count])
        case "decimalEnclosedCircle", "decimalEnclosedCircleChinese":
            return n <= 20 ? String(UnicodeScalar(UInt32(0x2460 + n - 1)) ?? " ") : "\(n)"
        default: return "\(n)"
        }
    }
}

import Foundation

// 글 모델 — 문단은 조각(글·개체)의 줄이고, 한 번 만들면 바꾸지 않는다.
// 고칠 때마다 새 문단을 만들므로 되돌리기는 옛 문서 값을 들고 있기만 하면 된다.

struct CharStyle: Equatable {
    var bold = false, italic = false, underline = false, strike = false
    var size = 10.0
    var color: UInt32?            // RGB, nil = 자동
    var highlight: UInt32?
    var font: String?
    var vert = 0                  // 1 위첨자, -1 아래첨자
    var hidden = false
    var underlineKind = "single"  // single·double·thick·dotted·dash·wave
    var underlineColor: UInt32?
    var spacing = 0.0             // 자간(pt)
    var scale = 1.0               // 장평
    var caps = 0                  // 1 모두 대문자, 2 작은 대문자
    var outline = false, shadow = false, boxed = false
    var link = false
    /// 변경 추적: 1 넣은 글.
    var tracked = 0
}

struct StylePatch {
    var bold: Bool?, italic: Bool?, underline: Bool?, strike: Bool?
    var size: Double?
    var color: UInt32??
    var highlight: UInt32??
    var font: String?
    var underlineKind: String?, underlineColor: UInt32??
    var vert: Int?, caps: Int?
    var spacing: Double?, scale: Double?
    var shade: UInt32??           // 글자 음영(형광펜과 다른 칸에 적힌다)
    var outline: Bool?, shadow: Bool?, boxed: Bool?, hidden: Bool?
    /// 글자 스타일 이름. 안쪽 nil = 없앤다.
    var charStyle: String??
    /// 직접 준 서식을 모두 지운다(다른 것보다 먼저).
    var clear = false
    var isEmpty: Bool {
        !clear && bold == nil && italic == nil && underline == nil && strike == nil && size == nil && color == nil && highlight == nil && font == nil && underlineKind == nil && underlineColor == nil
            && vert == nil && caps == nil && spacing == nil && scale == nil && shade == nil && outline == nil && shadow == nil && boxed == nil && hidden == nil && charStyle == nil
    }
    func merged(_ o: StylePatch) -> StylePatch {
        var r = self
        if let v = o.bold { r.bold = v }
        if let v = o.italic { r.italic = v }
        if let v = o.underline { r.underline = v }
        if let v = o.strike { r.strike = v }
        if let v = o.size { r.size = v }
        if let v = o.color { r.color = .some(v) }
        if let v = o.highlight { r.highlight = .some(v) }
        if let v = o.font { r.font = v }
        if let v = o.underlineKind { r.underlineKind = v }
        if let v = o.underlineColor { r.underlineColor = .some(v) }
        if let v = o.vert { r.vert = v }
        if let v = o.caps { r.caps = v }
        if let v = o.spacing { r.spacing = v }
        if let v = o.scale { r.scale = v }
        if let v = o.shade { r.shade = .some(v) }
        if let v = o.outline { r.outline = v }
        if let v = o.shadow { r.shadow = v }
        if let v = o.boxed { r.boxed = v }
        if let v = o.hidden { r.hidden = v }
        if let v = o.charStyle { r.charStyle = .some(v) }
        if o.clear { r.clear = true }
        return r
    }
}

enum Align: String { case left, center, right, justify, distribute }

enum LineRule: Equatable { case multiple(Double), exact(Double), atLeast(Double) }

struct ListRef: Equatable { var num: String; var level: Int }

struct ParaStyle: Equatable {
    var align = Align.left
    var left = 0.0, right = 0.0, first = 0.0
    var before = 0.0, after = 0.0
    var line = LineRule.multiple(1)
    var list: ListRef?
    var bullet: String?           // 발표 문서: 문단 자신이 가진 글머리
    var pageBreakBefore = false
    var fill: UInt32?
    var styleID: String?
    var borders: CellBorders?
    var tabs: [TabStop] = []
    var keepNext = false, keepLines = false
    var columns = 1               // 발표 문서의 글상자 단
    /// 이 문단의 글자 기본값(빈 문단·새 글).
    var base = CharStyle()
}

struct TabStop: Equatable { var at: Double; var align = Align.left; var leader = "" }

/// custom: 글머리 기호나 번호 모양을 정해서. bullet 이면 text 가 기호, 아니면 format("decimal")·text("%1.").
enum ListKind: Equatable { case none, bullet, number, custom(bullet: Bool, format: String, text: String), outline }

struct ParaPatch {
    var align: Align?
    var list: ListKind?
    var indentBy: Int?            // 단계 ±1
    var styleID: String??
    var line: LineRule?
    var before: Double?, after: Double?
    var left: Double?, right: Double?, first: Double?
    var fill: UInt32??
    /// 테두리: 어느 변에(빈 목록 = 모두 지움).
    var border: (sides: Set<String>, style: String, color: UInt32)?
    var tabs: [TabStop]?
    var keepNext: Bool?, keepLines: Bool?, pageBreakBefore: Bool?
    /// 번호를 여기서 이 수부터 다시 센다.
    var restart: Int?
    var clear = false
}

final class Obj {
    enum Kind: Equatable {
        case zero                                         // 보이지 않지만 남겨야 하는 것(책갈피·필드 부호)
        case tab, lineBreak, pageBreak
        case image(part: String, w: Double, h: Double)
        case label(String, w: Double, h: Double)          // 그리지 못하는 개체의 자리
        case chart(part: String, w: Double, h: Double)
        case shape(Shape, w: Double, h: Double)
        case deleted(String)                              // 변경 추적: 지운 글
    }
    struct Shape: Equatable { var preset = "rect"; var fill: UInt32?; var line: UInt32?; var lineWidth = 1.0; var text = ""; var textColor: UInt32 = 0; var size = 10.0 }
    /// 그림을 보일 때의 돌림(도)과 자름(왼·위·오른·아래, 0~1).
    var turn = 0.0, crop = [0.0, 0, 0, 0]
    let kind: Kind
    /// 이 개체를 담은 원문. 글줄(run) 안의 것이면 run 의 자식, 아니면 문단의 자식이다.
    let node: XNode
    let inRun: Bool
    init(_ k: Kind, _ n: XNode, inRun: Bool) { kind = k; node = n; self.inRun = inRun }
    var length: Int { kind == .zero ? 0 : 1 }
}

struct Piece {
    enum Content { case text(String), object(Obj) }
    var content: Content
    var props: XNode?
    var wraps: [XNode] = []       // 하이퍼링크·변경 추적처럼 글을 감싼 껍데기
    var style: CharStyle
    var length: Int {
        switch content {
        case .text(let s): return s.utf16.count
        case .object(let o): return o.length
        }
    }
    func sameLook(_ o: Piece) -> Bool {
        props === o.props && style == o.style && wraps.count == o.wraps.count && zip(wraps, o.wraps).allSatisfy { $0 === $1 }
    }
}

protocol TextDialect: AnyObject {
    func patched(rPr: XNode?, _ p: StylePatch) -> XNode?
    func charStyle(rPr: XNode?, in para: ParaStyle) -> CharStyle
    func patched(pPr: XNode?, _ p: ParaPatch, current: ParaStyle) -> XNode?
    func paraStyle(pPr: XNode?) -> ParaStyle
    func build(_ p: Para) -> XNode
    /// 줄바꿈·탭 개체.
    func makeBreak(_ k: Obj.Kind) -> Obj
    /// 나눈 뒤 뒤 문단이 이어받을 문단 속성(제목 뒤는 본문으로 돌아간다 등).
    func propsAfterSplit(_ p: Para, atEnd: Bool) -> XNode?
}

final class Para {
    let shell: XNode              // 자식 없는 문단 겉
    let pPr: XNode?
    let pieces: [Piece]
    let tail: [XNode]
    let style: ParaStyle
    /// 고치지 않은 문단은 원문을 그대로 쓴다.
    let source: XNode?
    let length: Int
    private(set) lazy var string: String = pieces.map {
        switch $0.content {
        case .text(let s): return s
        case .object(let o): return o.length == 0 ? "" : (o.kind == .tab ? "\t" : (o.kind == .lineBreak ? "\u{2028}" : "\u{FFFC}"))
        }
    }.joined()
    var ns: NSString { string as NSString }
    /// 화면 쪽이 줄 배치를 얹어 두는 자리.
    var layout: AnyObject?

    init(shell: XNode, pPr: XNode?, pieces: [Piece], tail: [XNode] = [], style: ParaStyle, source: XNode? = nil) {
        self.shell = shell; self.pPr = pPr; self.tail = tail; self.style = style; self.source = source
        var out: [Piece] = []
        for p in pieces {
            if case .text(let t) = p.content {
                if t.isEmpty { continue }
                if let l = out.last, case .text(let lt) = l.content, l.sameLook(p) {
                    out[out.count - 1].content = .text(lt + t); continue
                }
            }
            out.append(p)
        }
        self.pieces = source == nil ? out : pieces
        length = pieces.reduce(0) { $0 + $1.length }
    }

    func with(pieces p: [Piece]) -> Para { Para(shell: shell, pPr: pPr, pieces: p, tail: tail, style: style) }

    func split(_ at: Int) -> ([Piece], [Piece]) {
        var l: [Piece] = [], r: [Piece] = []
        var pos = 0
        for p in pieces {
            let n = p.length
            if pos + n <= at { l.append(p) }
            else if pos >= at { r.append(p) }
            else if case .text(let t) = p.content {
                let ns = t as NSString
                var a = p, b = p
                a.content = .text(ns.substring(to: at - pos)); b.content = .text(ns.substring(from: at - pos))
                l.append(a); r.append(b)
            }
            pos += n
        }
        return (l, r)
    }

    /// 범위의 글과 개체를 바꾼다. 보이지 않는 개체(책갈피 등)는 남긴다.
    func replacing(_ range: Range<Int>, with new: [Piece]) -> Para {
        let (left, _) = split(range.lowerBound)
        let (upTo, right) = split(range.upperBound)
        var kept: [Piece] = []
        var pos = 0
        for p in upTo {
            if case .object(let o) = p.content, o.length == 0, pos > range.lowerBound || (pos == range.lowerBound && !range.isEmpty && !left.contains { $0.isSame(p) }) {
                kept.append(p)
            }
            pos += p.length
        }
        return with(pieces: left + new + kept + right)
    }

    func slice(_ range: Range<Int>) -> [Piece] {
        let (upTo, _) = split(range.upperBound)
        let (_, r) = with(pieces: upTo).split(range.lowerBound)
        return r.filter { $0.length > 0 }
    }

    /// 그 자리에 새로 칠 글이 물려받을 조각(왼쪽 글 우선).
    func template(at offset: Int) -> Piece {
        var pos = 0
        var left: Piece?
        for p in pieces {
            let n = p.length
            if case .text = p.content {
                if pos < offset { left = p }
                else if pos >= offset, left == nil { left = p; break }
            }
            pos += n
            if pos >= offset, left != nil { break }
        }
        if var l = left { l.content = .text(""); return l }
        return Piece(content: .text(""), props: tail.first(where: { $0.local == "endParaRPr" }).map(Self.asRunProps) ?? pPr?.child("rPr").flatMap(Self.plainMark), style: style.base)
    }
    private static func asRunProps(_ n: XNode) -> XNode {
        XNode(n.prefix + "rPr", n.attrs.map { ($0.name, $0.value) }, n.children)
    }
    private static func plainMark(_ n: XNode) -> XNode? {
        let keep = n.children.filter { !["ins", "del", "moveFrom", "moveTo", "rPrChange"].contains($0.local) }
        return keep.isEmpty ? nil : n.with(children: keep)
    }

    func style(at offset: Int) -> CharStyle { template(at: offset).style }

    // MARK: 글자 경계

    func next(_ o: Int) -> Int {
        guard o < length else { return length }
        return NSMaxRange(ns.rangeOfComposedCharacterSequence(at: max(0, o)))
    }
    func previous(_ o: Int) -> Int {
        guard o > 0 else { return 0 }
        return ns.rangeOfComposedCharacterSequence(at: min(o, length) - 1).location
    }
    func wordStep(_ o: Int, forward: Bool) -> Int {
        let s = Array(string.utf16)
        func kind(_ c: UInt16) -> Int {
            guard let u = UnicodeScalar(UInt32(c)) else { return 1 }
            if CharacterSet.whitespacesAndNewlines.contains(u) { return 0 }
            return CharacterSet.alphanumerics.contains(u) ? 1 : 2
        }
        var i = min(max(o, 0), s.count)
        if forward {
            if i < s.count { let k = kind(s[i]); while i < s.count, kind(s[i]) == k { i += 1 } }
            while i < s.count, kind(s[i]) == 0 { i += 1 }
        } else {
            while i > 0, kind(s[i - 1]) == 0 { i -= 1 }
            if i > 0 { let k = kind(s[i - 1]); while i > 0, kind(s[i - 1]) == k { i -= 1 } }
        }
        return i
    }
    func word(at o: Int) -> Range<Int> {
        guard length > 0 else { return 0..<0 }
        let at = min(o, length - 1)
        let end = wordStep(at, forward: true), start = wordStep(min(at + 1, length), forward: false)
        var e = end
        let u = ns
        while e > start, let c = UnicodeScalar(UInt32(u.character(at: e - 1))), CharacterSet.whitespaces.contains(c) { e -= 1 }
        return start..<max(e, min(start + 1, length))
    }
}

private extension Piece {
    func isSame(_ o: Piece) -> Bool {
        if case .object(let a) = content, case .object(let b) = o.content { return a === b }
        return false
    }
}

// MARK: - 덩이(문단·표)

enum Block {
    case para(Para)
    case table(Table)
    /// 그대로 두는 것. 글자는 화면에 보일 설명(없으면 안 보인다).
    case other(XNode, String)

    var para: Para? { if case .para(let p) = self { return p }; return nil }
}

struct CellEdge: Equatable { var width = 0.0; var color: UInt32 = 0 }

struct CellBorders: Equatable { var top = CellEdge(), left = CellEdge(), bottom = CellEdge(), right = CellEdge() }

struct TableCell {
    enum Merge { case none, start, cont }
    var shell: XNode
    var tcPr: XNode?
    var blocks: [Block]
    var span = 1
    var merge = Merge.none
    var fill: UInt32?
    var borders = CellBorders()
    var valign = 0                // 0 위, 1 가운데, 2 아래
}

struct TableRow {
    var shell: XNode
    var lead: [XNode]             // trPr 등
    var cells: [TableCell]
    var minHeight = 0.0
    var skipBefore = 0
}

final class Table {
    let shell: XNode              // tbl 또는 sdt 겉(자식 없음)
    let lead: [XNode]             // tblPr·tblGrid, sdt 는 sdtPr 등
    let grid: [Double]
    let rows: [TableRow]
    let source: XNode?
    let align: Align
    let indent: Double
    let padX: Double
    /// 구조화 문서 태그(목차 등) — 표처럼 겹친 상자지만 테두리도 여백도 없다.
    let isContainer: Bool

    init(shell: XNode, lead: [XNode], grid: [Double], rows: [TableRow], source: XNode? = nil,
         align: Align = .left, indent: Double = 0, padX: Double = 5.4, isContainer: Bool = false) {
        self.shell = shell; self.lead = lead; self.grid = grid; self.rows = rows; self.source = source
        self.align = align; self.indent = indent; self.padX = padX; self.isContainer = isContainer
    }
    func with(rows r: [TableRow]) -> Table {
        Table(shell: shell, lead: lead, grid: grid, rows: r, align: align, indent: indent, padX: padX, isContainer: isContainer)
    }
}

// MARK: - 자리

/// 문단 자리. 맨 위 문단은 [i], 표 안은 [표, 행, 칸, 그 칸의 몇 번째 덩이, …].
typealias Path = [Int]

struct Pos: Equatable {
    var path: Path
    var offset: Int
    static func less(_ a: Pos, _ b: Pos) -> Bool {
        for (x, y) in zip(a.path, b.path) where x != y { return x < y }
        if a.path.count != b.path.count { return a.path.count < b.path.count }
        return a.offset < b.offset
    }
}

extension Array where Element == Block {
    func block(at path: Path) -> Block? {
        guard let i = path.first, indices.contains(i) else { return nil }
        if path.count == 1 { return self[i] }
        guard path.count >= 4, case .table(let t) = self[i], t.rows.indices.contains(path[1]),
              t.rows[path[1]].cells.indices.contains(path[2]) else { return nil }
        return t.rows[path[1]].cells[path[2]].blocks.block(at: Array<Int>(path[3...]))
    }
    func para(at path: Path) -> Para? { block(at: path)?.para }

    /// path 가 가리키는 덩이가 든 목록을 고친다. f 는 (목록, 그 안의 번호).
    mutating func edit(_ path: Path, _ f: (inout [Block], Int) -> Void) {
        guard let i = path.first, indices.contains(i) else { return }
        if path.count == 1 { f(&self, i); return }
        guard path.count >= 4, case .table(let t) = self[i], t.rows.indices.contains(path[1]),
              t.rows[path[1]].cells.indices.contains(path[2]) else { return }
        var rows = t.rows
        rows[path[1]].cells[path[2]].blocks.edit(Array<Int>(path[3...]), f)
        self[i] = .table(t.with(rows: rows))
    }

    /// 글을 칠 수 있는 문단의 자리를 읽는 순서대로.
    func paragraphPaths(_ prefix: Path = []) -> [Path] {
        var out: [Path] = []
        for (i, b) in enumerated() {
            switch b {
            case .para: out.append(prefix + [i])
            case .table(let t):
                for (r, row) in t.rows.enumerated() {
                    for (c, cell) in row.cells.enumerated() where cell.merge != .cont {
                        out += cell.blocks.paragraphPaths(prefix + [i, r, c])
                    }
                }
            case .other: break
            }
        }
        return out
    }
}

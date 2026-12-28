import Foundation

/// 워드 메모. 글은 word/comments.xml, 답글·해결 표시는 commentsExtended.xml, 자리는 본문의 commentRangeStart/End·commentReference.
///
/// 값 형식이라 편집기의 되돌리기 저장분에 그대로 실린다. 본문에 자리(commentReference)가 없는 메모는 지워진 것으로 본다.
struct WordMemos {
    struct Memo {
        var id: String
        var author = "", initials = "", date = ""
        var text = ""
        var para: String?            // w14:paraId (마지막 문단)
        var parent: String?          // 답글이면 부모 메모의 번호
        var done = false
        var node: XNode?             // 고치지 않았으면 원문 그대로 쓴다
    }
    var list: [String: Memo] = [:]
    /// 처음부터 본문에 자리가 없던 메모 — 손대지 않고 남긴다.
    var loose = Set<String>()
    var changed = false
    fileprivate var root: XNode?
    fileprivate var extended: XNode?

    static let w14 = "http://schemas.microsoft.com/office/word/2010/wordml", w15 = "http://schemas.microsoft.com/office/word/2012/wordml"
    static let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006"

    init() {}
    init(package: OfficePackage, part: String, body: XNode) {
        guard let p = package.related(part, "comments"), let d = package.xmlIfPresent(p) else { return }
        root = d.root
        extended = package.related(part, "commentsExtended").flatMap { package.xmlIfPresent($0) }?.root
        var byPara: [String: String] = [:]
        for c in d.root.all("comment") {
            guard let id = c.attr("id") else { continue }
            var m = Memo(id: id)
            m.author = c.attr("author") ?? ""; m.initials = c.attr("initials") ?? ""; m.date = c.attr("date") ?? ""
            var ps: [XNode] = []
            c.walk { if $0.local == "p" { ps.append($0) } }
            m.text = ps.map(Self.plain).joined(separator: "\n")
            m.para = ps.last?.attr("paraId")
            m.node = c
            if let p = m.para { byPara[p.uppercased()] = id }
            list[id] = m
        }
        for e in extended?.all("commentEx") ?? [] {
            guard let p = e.attr("paraId")?.uppercased(), let id = byPara[p] else { continue }
            list[id]?.done = ["1", "true"].contains(e.attr("done") ?? "")
            if let q = e.attr("paraIdParent")?.uppercased() { list[id]?.parent = byPara[q] }
        }
        var anchored = Set<String>()
        body.walk { if $0.local == "commentReference", let id = $0.attr("id") { anchored.insert(id) } }
        loose = Set(list.keys).subtracting(anchored)
    }
    private static func plain(_ p: XNode) -> String {
        var s = ""
        p.walk { switch $0.local { case "t": s += $0.allText; case "tab": s += "\t"; case "br", "cr": s += "\n"; default: break } }
        return s
    }

    // MARK: 저장

    func write(into out: inout OfficePackage, part: String, w: String, alive: Set<String>) throws {
        guard changed || !list.keys.allSatisfy({ alive.contains($0) || loose.contains($0) }) else { return }
        let W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        let ids = list.keys.filter { alive.contains($0) || loose.contains($0) }.sorted { (Int($0) ?? 0, $0) < (Int($1) ?? 0, $1) }
        let old = root ?? XNode("w:comments", [("xmlns:w", W)])
        let q = old.prefix
        // 답글과 해결 표시는 문단 번호(w14:paraId)로 이어진다. 이름표가 없는 파일이면 더한다.
        let top = XNode(old.name, old.attrs.map { ($0.name, $0.value) })
        let p14 = Self.declare(top, Self.w14, "w14"), _ = Self.declare(top, Self.w14, "w14", ignorable: true)
        var used = Set(list.values.compactMap { $0.para?.uppercased() })
        var paras: [String: String] = [:]
        var kids: [XNode] = []
        for id in ids {
            guard let m = list[id] else { continue }
            var p = m.para
            if p == nil { repeat { p = String(format: "%08X", UInt32.random(in: 0x1000_0000...0x7FFF_FFFE)) } while !used.insert(p!).inserted }
            paras[id] = p
            if let n = m.node, m.para != nil { kids.append(n); continue }
            if let n = m.node {      // 원문은 두고 마지막 문단에 번호만 단다
                var ps: [XNode] = []
                n.walk { if $0.local == "p" { ps.append($0) } }
                if let last = ps.last { kids.append(Self.swap(n, last) { let c = $0.copy(); c.set(p14 + "paraId", p); return c }); continue }
            }
            let lines = m.text.components(separatedBy: "\n")
            let ps = lines.enumerated().map { k, l -> XNode in
                XNode(q + "p", k == lines.count - 1 ? [(p14 + "paraId", p!)] : [], [XNode(q + "r", [], [XNode(q + "t", [("xml:space", "preserve")], [XNode(text: l)])])])
            }
            kids.append(XNode(q + "comment", [(q + "id", id), (q + "author", m.author), (q + "date", m.date), (q + "initials", m.initials)], ps))
        }
        let dir = (part as NSString).deletingLastPathComponent
        let target = out.related(part, "comments") ?? dir + "/comments.xml"
        try out.zip.write(target, XDocument(root: top.with(children: kids)).data())
        if out.related(part, "comments") == nil { try out.addRel(part, type: "comments", target: target) }
        try out.setContentType(target, "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml")

        let oldEx = extended ?? XNode("w15:commentsEx", [("xmlns:w15", Self.w15)])
        let r = oldEx.prefix
        let ex = XDocument(root: oldEx.with(children: ids.compactMap { id in
            guard let m = list[id], let p = paras[id] else { return nil }
            return XNode(r + "commentEx", [(r + "paraId", p)] + (m.parent.flatMap { paras[$0] }.map { [(r + "paraIdParent", $0)] } ?? []) + [(r + "done", m.done ? "1" : "0")])
        }))
        let t2 = out.related(part, "commentsExtended") ?? dir + "/commentsExtended.xml"
        try out.zip.write(t2, ex.data())
        if out.related(part, "commentsExtended") == nil { try out.addRel(part, type: "http://schemas.microsoft.com/office/2011/relationships/commentsExtended", target: t2) }
        try out.setContentType(t2, "application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml")
    }
    /// 이름 공간을 더하고 접두어를 돌려준다. ignorable 이면 모르는 프로그램이 건너뛰게 적는다.
    @discardableResult private static func declare(_ n: XNode, _ uri: String, _ want: String, ignorable: Bool = false) -> String {
        func pre(_ u: String, _ w: String) -> String {
            if let a = n.attrs.first(where: { $0.value == u && $0.name.hasPrefix("xmlns:") }) { return String(a.name.dropFirst(6)) }
            n.set("xmlns:" + w, u); return w
        }
        let p = pre(uri, want)
        if ignorable {
            let m = pre(mc, "mc"), key = m + ":Ignorable", cur = n.attrs.first { $0.name == key }?.value ?? ""
            if !cur.split(separator: " ").contains(Substring(p)) { n.set(key, cur.isEmpty ? p : cur + " " + p) }
        }
        return p + ":"
    }
    private static func swap(_ n: XNode, _ at: XNode, _ f: (XNode) -> XNode) -> XNode {
        n === at ? f(n) : n.with(children: n.children.map { $0.kind == .element ? swap($0, at, f) : $0 })
    }
}

// MARK: - 본문 속의 자리

extension WordDialect {
    static func anchor(_ p: Piece) -> (kind: String, id: String)? {
        guard case .object(let o) = p.content, o.length == 0, ["commentRangeStart", "commentRangeEnd", "commentReference"].contains(o.node.local), let id = o.node.attr("id") else { return nil }
        return (o.node.local, id)
    }
    private func mark(_ kind: String, _ id: String, _ st: CharStyle) -> Piece {
        let n = XNode(w + kind, [(w + "id", id)]), ref = kind == "commentReference"
        return Piece(content: .object(Obj(.zero, n, inRun: ref)), props: ref ? XNode(w + "rPr", [], [XNode(w + "sz", [(w + "val", "16")]), XNode(w + "szCs", [(w + "val", "16")])]) : nil, style: st)
    }
    /// a…b 에 메모 자리를 놓는다.
    func addAnchor(_ blocks: [Block], _ id: String, _ a: Pos, _ b: Pos) -> [Block] {
        var out = blocks
        out.edit(b.path) { l, i in if case .para(let p) = l[i] {
            let (x, y) = p.split(b.offset); l[i] = .para(p.with(pieces: x + [mark("commentRangeEnd", id, p.style.base), mark("commentReference", id, p.style.base)] + y))
        } }
        out.edit(a.path) { l, i in if case .para(let p) = l[i] {
            // 끝 표시가 같은 자리에 있으면(빈 범위) 시작은 그 앞에 놓는다.
            var (x, y) = p.split(a.offset)
            while let q = x.last, let m = Self.anchor(q), m.id == id { y.insert(x.removeLast(), at: 0) }
            l[i] = .para(p.with(pieces: x + [mark("commentRangeStart", id, p.style.base)] + y))
        } }
        return out
    }
    /// 답글은 부모와 같은 범위에 자리를 갖는다(워드가 그렇게 적는다).
    func addReplyAnchor(_ blocks: [Block], _ id: String, after parent: String) -> [Block] {
        Self.map(blocks) { p in
            guard p.pieces.contains(where: { Self.anchor($0)?.id == parent }) else { return p }
            var out: [Piece] = []
            for q in p.pieces {
                out.append(q)
                guard let m = Self.anchor(q), m.id == parent else { continue }
                if m.kind == "commentRangeStart" { out.append(self.mark("commentRangeStart", id, q.style)) }
                if m.kind == "commentReference" { out += [self.mark("commentRangeEnd", id, q.style), self.mark("commentReference", id, q.style)] }
            }
            return p.with(pieces: out)
        }
    }
    func removeAnchors(_ blocks: [Block], _ ids: Set<String>) -> [Block] {
        Self.map(blocks, other: { n in ids.contains(n.attr("id") ?? "") && n.local.hasPrefix("commentRange") ? nil : n }) { p in
            p.pieces.contains { Self.anchor($0).map { ids.contains($0.id) } ?? false } ? p.with(pieces: p.pieces.filter { !(Self.anchor($0).map { ids.contains($0.id) } ?? false) }) : p
        }
    }
    /// 바뀐 문단만 새로 만든다.
    static func map(_ blocks: [Block], other: (XNode) -> XNode? = { $0 }, _ f: (Para) -> Para) -> [Block] {
        blocks.compactMap { b in
            switch b {
            case .para(let p): let q = f(p); return q === p ? b : .para(q)
            case .other(let n, let s): return other(n).map { .other($0, s) }
            case .table(let t):
                var hit = false
                let rows = t.rows.map { r -> TableRow in
                    var r = r
                    r.cells = r.cells.map { c in
                        var c = c
                        let n = map(c.blocks, other: other, f)
                        if n.count != c.blocks.count || zip(n, c.blocks).contains(where: { !same($0, $1) }) { c.blocks = n; hit = true }
                        return c
                    }
                    return r
                }
                return hit ? .table(t.with(rows: rows)) : b
            }
        }
    }
    private static func same(_ a: Block, _ b: Block) -> Bool {
        switch (a, b) {
        case (.para(let x), .para(let y)): return x === y
        case (.table(let x), .table(let y)): return x === y
        case (.other(let x, _), .other(let y, _)): return x === y
        default: return false
        }
    }

    struct Span { var id: String; var from: Pos; var to: Pos }
    /// 본문에 남아 있는 메모의 자리(읽는 순서). 범위가 깨졌으면 점 하나로 본다.
    static func spans(_ blocks: [Block]) -> [Span] {
        var open: [String: Pos] = [:], ended: [String: Pos] = [:], out: [Span] = []
        func walk(_ l: [Block], _ prefix: Path) {
            for (i, b) in l.enumerated() {
                switch b {
                case .para(let p):
                    var at = 0
                    for q in p.pieces {
                        if let m = anchor(q) {
                            let here = Pos(path: prefix + [i], offset: at)
                            switch m.kind {
                            case "commentRangeStart": open[m.id] = here
                            case "commentRangeEnd": ended[m.id] = here
                            default: let e = ended[m.id] ?? here; out.append(Span(id: m.id, from: open[m.id] ?? e, to: e))
                            }
                        }
                        at += q.length
                    }
                case .table(let t):
                    for (r, row) in t.rows.enumerated() { for (c, cell) in row.cells.enumerated() { walk(cell.blocks, prefix + [i, r, c]) } }
                case .other(let n, _):
                    // 문단 밖에 놓인 표시: 다음 문단 처음 / 앞 문단 끝으로 본다.
                    if n.local == "commentRangeStart", let id = n.attr("id") { open[id] = Pos(path: prefix + [min(i + 1, l.count - 1)], offset: 0) }
                    if n.local == "commentRangeEnd", let id = n.attr("id"), i > 0 { ended[id] = Pos(path: prefix + [i - 1], offset: l[i - 1].para?.length ?? 0) }
                }
            }
        }
        walk(blocks, [])
        return out
    }
    /// 글을 지우다 반쪽만 남은 범위 표시를 걷어 낸다(워드가 문서를 고치겠다고 묻지 않게).
    func tidy(_ blocks: [Block], known: Set<String>) -> [Block] {
        var s = Set<String>(), e = Set<String>(), r = Set<String>()
        func note(_ k: String, _ id: String) { if k == "commentRangeStart" { s.insert(id) } else if k == "commentRangeEnd" { e.insert(id) } else { r.insert(id) } }
        _ = Self.map(blocks, other: { n in if n.local.hasPrefix("commentRange"), let id = n.attr("id") { note(n.local, id) }; return n }) { p in
            for q in p.pieces { if let m = Self.anchor(q) { note(m.kind, m.id) } }
            return p
        }
        let whole = s.intersection(e).intersection(r)
        let bad = s.union(e).subtracting(whole).intersection(known)
        guard !bad.isEmpty else { return blocks }
        return Self.map(blocks, other: { n in n.local.hasPrefix("commentRange") && bad.contains(n.attr("id") ?? "") ? nil : n }) { p in
            guard p.pieces.contains(where: { Self.anchor($0).map { bad.contains($0.id) && $0.kind != "commentReference" } ?? false }) else { return p }
            return p.with(pieces: p.pieces.filter { !(Self.anchor($0).map { bad.contains($0.id) && $0.kind != "commentReference" } ?? false) })
        }
    }
}

// MARK: - 편집기에서 쓰는 명령(모두 되돌리기에 실린다)

struct WordMemoEditor {
    let model: TextEditorModel, dialect: WordDialect
    private func pack(_ m: WordMemos) -> Any? { guard var e = model.attachment as? WordDocument.Extras else { return nil }; e.memos = m; return e }
    var memos: WordMemos { (model.attachment as? WordDocument.Extras)?.memos ?? WordMemos() }

    func threads() -> [MemoThread] { Self.threads(model.blocks, memos) }
    static func threads(_ blocks: [Block], _ m: WordMemos) -> [MemoThread] {
        let spans = WordDialect.spans(blocks), alive = Set(spans.map(\.id))
        func item(_ x: WordMemos.Memo) -> MemoItem { MemoItem(id: x.id, author: x.author, date: MemoDate.parse(x.date, local: true), text: x.text) }
        /// 답글의 답글은 없지만, 부모가 지워진 답글은 스스로 줄기가 된다.
        func rootID(_ id: String) -> String { if let p = m.list[id]?.parent, alive.contains(p), p != id { return p }; return id }
        var out: [MemoThread] = []
        for s in spans {
            guard let x = m.list[s.id] else { continue }
            let r = rootID(s.id)
            if r != s.id { continue }
            let kids = spans.filter { $0.id != s.id && m.list[$0.id] != nil && rootID($0.id) == s.id }.compactMap { m.list[$0.id] }.sorted { ($0.date, Int($0.id) ?? 0) < ($1.date, Int($1.id) ?? 0) }
            out.append(MemoThread(id: s.id, place: "", quote: quote(blocks, s), items: [item(x)] + kids.map(item), done: x.done))
        }
        return out
    }
    private static func quote(_ blocks: [Block], _ s: WordDialect.Span) -> String {
        guard let p = blocks.para(at: s.from.path) else { return "" }
        let e = s.from.path == s.to.path ? s.to.offset : p.length
        guard e > s.from.offset else { return "" }
        return p.ns.substring(with: NSRange(location: s.from.offset, length: e - s.from.offset)).replacingOccurrences(of: "\u{FFFC}", with: "□") + (s.from.path == s.to.path ? "" : " …")
    }
    private func fresh(_ m: WordMemos) -> String {
        // 본문 어디에도 쓰지 않은 번호.
        String(max((m.list.keys.compactMap(Int.init).max() ?? -1), WordDialect.spans(model.blocks).compactMap { Int($0.id) }.max() ?? -1) + 1)
    }
    private func made(_ id: String, _ text: String, _ author: String, parent: String?) -> WordMemos.Memo {
        WordMemos.Memo(id: id, author: author, initials: MemoText.initials(author), date: MemoDate.text(Date(), local: true, suffix: "Z"), text: TextEditorModel.cleanMultiline(text), parent: parent)
    }

    @discardableResult func add(_ text: String, author: String) -> String {
        model.commit()
        var (a, b) = model.ordered
        if a == b, let p = model.para(a.path), p.length > 0 {      // 고른 글이 없으면 커서가 놓인 낱말
            let r = p.word(at: a.offset)
            a.offset = r.lowerBound; b.offset = r.upperBound
        }
        var m = memos
        let id = fresh(m)
        m.list[id] = made(id, text, author, parent: nil); m.changed = true
        model.transform(attachment: pack(m)) { dialect.addAnchor($0, id, a, b) }
        return id
    }
    @discardableResult func reply(_ root: String, _ text: String, author: String) -> String {
        var m = memos
        let id = fresh(m)
        m.list[id] = made(id, text, author, parent: root); m.list[root]?.done = false; m.changed = true
        let last = threads().first { $0.id == root }?.items.last?.id ?? root
        model.transform(attachment: pack(m)) { dialect.addReplyAnchor($0, id, after: last) }
        return id
    }
    func edit(_ id: String, _ text: String) {
        var m = memos
        guard m.list[id] != nil else { return }
        m.list[id]!.text = TextEditorModel.cleanMultiline(text); m.list[id]!.node = nil; m.changed = true
        model.transform(attachment: pack(m)) { $0 }
    }
    func resolve(_ root: String, _ on: Bool) {
        var m = memos
        for t in threads() where t.id == root { for i in t.items { m.list[i.id]?.done = on } }
        m.changed = true
        model.transform(attachment: pack(m)) { $0 }
    }
    /// 첫 메모를 지우면 답글도 같이 지운다.
    func delete(_ id: String) {
        let ids = threads().first { $0.id == id }.map { Set($0.items.map(\.id)) } ?? [id]
        var m = memos
        m.changed = true
        model.transform(attachment: pack(m)) { dialect.removeAnchors($0, ids) }
    }
}

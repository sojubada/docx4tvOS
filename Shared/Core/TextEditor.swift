import Foundation

/// 글 편집기의 두뇌 — 화면을 모른다. 문서 앱의 본문, 발표 앱의 글상자, 계산 앱의 셀 입력줄이 같이 쓴다.
final class TextEditorModel {
    struct Snapshot { var blocks: [Block]; var anchor: Pos; var focus: Pos; var attachment: Any? }

    let dialect: TextDialect
    private(set) var blocks: [Block]
    private(set) var paths: [Path]
    private(set) var anchor: Pos
    private(set) var focus: Pos
    private(set) var revision = 0
    /// 저장한 때의 판. 같으면 바꾼 것이 없다.
    private(set) var savedRevision = 0
    /// 구조(표·목록 번호 등)를 바꿀 때 따라 바뀌는 바깥 부분을 되돌리려고 쓴다.
    var onChange: (() -> Void)?

    /// 글 밖의 것(메모 내용 등). 글과 함께 되돌려진다.
    var attachment: Any?
    private var undoStack: [(Snapshot, Int)] = []
    private var redoStack: [(Snapshot, Int)] = []
    private var lastTyping: (time: Date, pos: Pos, count: Int)?
    private var pending: StylePatch?
    /// 조합 중인 한글이 문서 안에 들어가 있는 자리.
    private(set) var composing: Range<Int>?
    private var composer = HangulComposer()
    var hangulMode = false
    static let undoLimit = 200

    init(blocks: [Block], dialect: TextDialect) {
        self.dialect = dialect
        self.blocks = blocks
        paths = blocks.paragraphPaths()
        let p = Pos(path: paths.first ?? [0], offset: 0)
        anchor = p; focus = p
    }

    var isDirty: Bool { revision != savedRevision }
    func markSaved() { savedRevision = revision }
    var hasSelection: Bool { anchor != focus }
    var ordered: (Pos, Pos) { Pos.less(focus, anchor) ? (focus, anchor) : (anchor, focus) }
    func para(_ p: Path) -> Para? { blocks.para(at: p) }
    var focusPara: Para? { para(focus.path) }

    // MARK: 되돌리기

    private var snapshot: Snapshot { Snapshot(blocks: blocks, anchor: anchor, focus: focus, attachment: attachment) }

    private func checkpoint(typing: Bool = false) {
        let now = Date()
        // 이어서 친 글은 1초·20자까지 한 덩이로 되돌린다.
        if typing, let l = lastTyping, now.timeIntervalSince(l.time) < 1, l.pos == focus, l.count < 20, !hasSelection {
            lastTyping = (now, focus, l.count + 1)
        } else {
            undoStack.append((snapshot, revision))
            if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
            lastTyping = typing ? (now, focus, 1) : nil
        }
        redoStack.removeAll()
    }
    private var counter = 0
    private func changed() {
        counter += 1
        revision = counter
        paths = blocks.paragraphPaths()
        if case .some(var t) = lastTyping { t.pos = focus; lastTyping = t }
        onChange?()
    }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    @discardableResult func undo() -> Bool {
        commit()
        guard let (s, r) = undoStack.popLast() else { return false }
        redoStack.append((snapshot, revision))
        restore(s, r); return true
    }
    @discardableResult func redo() -> Bool {
        commit()
        guard let (s, r) = redoStack.popLast() else { return false }
        undoStack.append((snapshot, revision))
        restore(s, r); return true
    }
    private func restore(_ s: Snapshot, _ r: Int) {
        blocks = s.blocks; anchor = clampTo(s.anchor, s.blocks); focus = clampTo(s.focus, s.blocks); attachment = s.attachment; revision = r
        paths = blocks.paragraphPaths()
        lastTyping = nil; pending = nil
        onChange?()
    }

    private func clampTo(_ p: Pos, _ b: [Block]) -> Pos { b.para(at: p.path).map { Pos(path: p.path, offset: min(p.offset, $0.length)) } ?? p }
    /// 글자를 치는 것이 아닌 바꾸기(메모 자리 놓기 등). 한 번에 되돌려진다.
    func transform(attachment a: Any?, _ f: ([Block]) -> [Block]) {
        commit(); checkpoint()
        blocks = f(blocks); attachment = a
        paths = blocks.paragraphPaths()
        anchor = clamp(anchor); focus = clamp(focus)
        changed()
    }

    // MARK: 자리 옮기기

    func setSelection(anchor a: Pos, focus f: Pos) {
        commit()
        anchor = clamp(a); focus = clamp(f); pending = nil; lastTyping = nil
    }
    func moveTo(_ p: Pos, extend: Bool = false) { setSelection(anchor: extend ? anchor : p, focus: p) }

    private func clamp(_ p: Pos) -> Pos {
        guard let para = para(p.path) else { return Pos(path: paths.first ?? [0], offset: 0) }
        return Pos(path: p.path, offset: min(max(0, p.offset), para.length))
    }
    private func index(of path: Path) -> Int { paths.firstIndex(of: path) ?? 0 }

    func step(_ p: Pos, forward: Bool, word: Bool = false) -> Pos {
        guard let para = para(p.path) else { return p }
        if forward ? p.offset < para.length : p.offset > 0 {
            let o = word ? para.wordStep(p.offset, forward: forward) : (forward ? para.next(p.offset) : para.previous(p.offset))
            return Pos(path: p.path, offset: o)
        }
        let i = index(of: p.path) + (forward ? 1 : -1)
        guard paths.indices.contains(i) else { return p }
        return Pos(path: paths[i], offset: forward ? 0 : (self.para(paths[i])?.length ?? 0))
    }
    func moveHorizontal(forward: Bool, extend: Bool, word: Bool = false) {
        commit()
        if hasSelection, !extend {
            let (a, b) = ordered
            moveTo(forward ? b : a)
        } else { moveTo(step(focus, forward: forward, word: word), extend: extend) }
    }
    func moveToDocumentEdge(end: Bool, extend: Bool) {
        guard let p = end ? paths.last : paths.first else { return }
        moveTo(Pos(path: p, offset: end ? (para(p)?.length ?? 0) : 0), extend: extend)
    }
    func selectAll() {
        guard let a = paths.first, let b = paths.last else { return }
        setSelection(anchor: Pos(path: a, offset: 0), focus: Pos(path: b, offset: para(b)?.length ?? 0))
    }
    func selectWord(at p: Pos) {
        guard let para = para(p.path) else { return }
        let r = para.word(at: p.offset)
        setSelection(anchor: Pos(path: p.path, offset: r.lowerBound), focus: Pos(path: p.path, offset: r.upperBound))
    }

    /// 선택 안의 문단과 그 문단에서 덮인 범위.
    func selectedRanges() -> [(Path, Range<Int>)] {
        let (a, b) = ordered
        let i = index(of: a.path), j = index(of: b.path)
        guard i <= j else { return [] }
        return (i...j).map { k in
            let n = para(paths[k])?.length ?? 0
            return (paths[k], (k == i ? min(a.offset, n) : 0)..<max(k == i ? min(a.offset, n) : 0, k == j ? min(b.offset, n) : n))
        }
    }
    var selectedText: String {
        guard hasSelection else { return "" }
        return selectedRanges().map { p, r in
            (para(p)?.ns.substring(with: NSRange(location: r.lowerBound, length: r.count)) ?? "")
                .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{FFFC}", with: "")
        }.joined(separator: "\n")
    }

    // MARK: 고치기(되돌리기 기록 없이)

    /// 변경 추적을 켰을 때: 지운 글은 없애지 않고 지운 표시로 남기고, 넣은 글은 표시로 감싼다.
    var tracker: TextTracking?

    private func rawDeleteSelection() {
        guard hasSelection else { return }
        if let tr = tracker {
            let (a, _) = ordered, forward = Pos.less(focus, anchor)
            for (path, r) in selectedRanges() where !r.isEmpty {
                blocks.edit(path) { l, i in
                    guard case .para(let p) = l[i] else { return }
                    l[i] = .para(p.replacing(r, with: tr.deleted(p.slice(r))))
                }
            }
            // 지운 표시는 한 글자 자리를 차지한다. ← 로 지울 때는 그 앞, Delete 로 지울 때는 그 뒤에 선다.
            focus = a
            if forward, let p = para(a.path), a.offset < p.length, p.ns.character(at: a.offset) == 0xFFFC, a.offset + 1 <= p.length { focus.offset += 1 }
            anchor = focus
            return
        }
        let (a, b) = ordered
        if a.path == b.path {
            blocks.edit(a.path) { l, i in
                if case .para(let p) = l[i] { l[i] = .para(p.replacing(a.offset..<b.offset, with: [])) }
            }
        } else if a.path.dropLast() == b.path.dropLast(), let pa = para(a.path), let pb = para(b.path) {
            let merged = pa.with(pieces: pa.split(a.offset).0 + pb.split(b.offset).1)
            blocks.edit(a.path) { l, i in
                l[i] = .para(merged)
                let last = b.path.last ?? i
                // 사이에 낀 그대로 두는 것(구역 끝 등)은 지우지 않는다.
                var keep: [Block] = []
                for k in (i + 1)...last { if case .other = l[k] { keep.append(l[k]) } }
                l.replaceSubrange((i + 1)...last, with: keep)
            }
        } else {
            // 칸을 넘나드는 선택: 글만 비우고 표 모양은 지킨다.
            for (path, r) in selectedRanges() where !r.isEmpty {
                blocks.edit(path) { l, i in
                    if case .para(let p) = l[i] { l[i] = .para(p.replacing(r, with: [])) }
                }
            }
        }
        focus = a; anchor = a
    }

    private func rawInsert(_ s: String, patch: StylePatch?) {
        guard !s.isEmpty else { return }
        blocks.edit(focus.path) { l, i in
            guard case .para(let p) = l[i] else { return }
            var piece = p.template(at: focus.offset)
            if let patch, !patch.isEmpty {
                piece.props = dialect.patched(rPr: piece.props, patch)
                piece.style = dialect.charStyle(rPr: piece.props, in: p.style)
            }
            piece.content = .text(s)
            if let tr = tracker { piece = tr.inserted(piece) }
            l[i] = .para(p.replacing(focus.offset..<focus.offset, with: [piece]))
        }
        focus.offset += s.utf16.count
        anchor = focus
    }

    static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xFFFC && $0.value != 0xFFFE && $0.value != 0xFFFF }))
    }

    // MARK: 명령

    func insert(_ raw: String) {
        let s = Self.clean(raw)
        guard !s.isEmpty else { return }
        finishComposing()
        checkpoint(typing: true)
        rawDeleteSelection()
        rawInsert(s, patch: pending)
        changed()
    }

    /// 여러 줄을 붙인다.
    func paste(_ text: String) {
        commit()
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        checkpoint()
        rawDeleteSelection()
        for (i, l) in lines.enumerated() {
            if i > 0 { rawSplit() }
            for (j, part) in l.components(separatedBy: "\t").enumerated() {
                if j > 0 { rawInsertObject(.tab) }
                rawInsert(Self.clean(part), patch: nil)
            }
        }
        changed()
    }

    /// 고른 부분을 서식째 떼어 둔다(문단마다 조각 목록).
    func fragment() -> [[Piece]] { selectedRanges().map { p, r in para(p)?.slice(r) ?? [] } }
    func paste(fragment f: [[Piece]]) {
        guard !f.isEmpty else { return }
        commit(); checkpoint(); rawDeleteSelection()
        for (i, ps) in f.enumerated() {
            if i > 0 { rawSplit() }
            let n = ps.reduce(0) { $0 + $1.length }
            blocks.edit(focus.path) { l, k in
                if case .para(let p) = l[k] { l[k] = .para(p.replacing(focus.offset..<focus.offset, with: ps)) }
            }
            focus.offset += n; anchor = focus
        }
        changed()
    }

    private func rawSplit() {
        blocks.edit(focus.path) { l, i in
            guard case .para(let p) = l[i] else { return }
            let (a, b) = p.split(focus.offset)
            let atEnd = focus.offset == p.length
            let nextProps = dialect.propsAfterSplit(p, atEnd: atEnd)
            var style = p.style
            if nextProps !== p.pPr { style = dialect.paraStyle(pPr: nextProps) }
            let shell = p.shell.copy()
            shell.attrs.removeAll { $0.name.hasSuffix(":paraId") || $0.name.hasSuffix(":textId") }
            var tail = p.tail
            if b.isEmpty, tail.isEmpty, let last = a.last(where: { if case .text = $0.content { return true }; return false }),
               let mark = (dialect as? EndMarkMaking)?.endMark(from: last.props) { tail = [mark] }
            l[i] = .para(p.with(pieces: a))
            l.insert(.para(Para(shell: shell, pPr: nextProps, pieces: b, tail: tail, style: style)), at: i + 1)
        }
        focus.path[focus.path.count - 1] += 1
        focus.offset = 0
        anchor = focus
        paths = blocks.paragraphPaths()
    }

    func newline() {
        commit()
        checkpoint()
        rawDeleteSelection()
        // 빈 목록 줄에서 엔터는 목록을 끝낸다.
        if let p = focusPara, p.length == 0, p.style.list != nil || p.style.bullet != nil {
            applyRaw(ParaPatch(list: ListKind.none), to: [focus.path])
        } else { rawSplit() }
        changed()
    }

    private func rawInsertObject(_ k: Obj.Kind) {
        blocks.edit(focus.path) { l, i in
            guard case .para(let p) = l[i] else { return }
            var piece = p.template(at: focus.offset)
            piece.content = .object(dialect.makeBreak(k))
            l[i] = .para(p.replacing(focus.offset..<focus.offset, with: [piece]))
        }
        focus.offset += 1
        anchor = focus
    }
    func insertBreak(_ k: Obj.Kind) {
        commit(); checkpoint(); rawDeleteSelection(); rawInsertObject(k); changed()
    }

    func deleteBackward(word: Bool = false) {
        if composing != nil {
            if composer.deleteBackward() { updateComposing(settled: ""); return }
            finishComposing()
        }
        if hasSelection { checkpoint(); rawDeleteSelection(); changed(); return }
        guard let p = focusPara else { return }
        if focus.offset > 0 {
            checkpoint(typing: !word)
            anchor = Pos(path: focus.path, offset: word ? p.wordStep(focus.offset, forward: false) : p.previous(focus.offset))
            rawDeleteSelection(); changed(); return
        }
        // 문단 첫머리: 목록이면 목록을 풀고, 아니면 앞 문단에 붙인다.
        if p.style.list != nil || p.style.bullet != nil {
            checkpoint(); applyRaw(ParaPatch(list: ListKind.none), to: [focus.path]); changed(); return
        }
        joinWithPrevious(at: focus.path)
    }
    func deleteForward(word: Bool = false) {
        commit()
        if hasSelection { checkpoint(); rawDeleteSelection(); changed(); return }
        guard let p = focusPara else { return }
        if focus.offset < p.length {
            checkpoint()
            anchor = Pos(path: focus.path, offset: word ? p.wordStep(focus.offset, forward: true) : p.next(focus.offset))
            rawDeleteSelection(); changed(); return
        }
        var next = focus.path
        next[next.count - 1] += 1
        if para(next) != nil { joinWithPrevious(at: next) }
    }
    /// 바로 앞 덩이가 같은 칸의 문단일 때만 합친다(표는 지우지 않는다).
    private func joinWithPrevious(at path: Path) {
        guard let k = path.last, k > 0 else { return }
        var prev = path
        prev[prev.count - 1] = k - 1
        guard let a = para(prev), let b = para(path) else {
            // 앞이 표이면 커서만 옮긴다.
            moveTo(step(Pos(path: path, offset: 0), forward: false)); return
        }
        checkpoint()
        blocks.edit(prev) { l, i in
            // 앞이 빈 문단이면 뒤 문단의 모양을 살린다.
            l[i] = .para(a.length == 0 ? b.with(pieces: a.pieces + b.pieces) : a.with(pieces: a.pieces + b.pieces))
            l.remove(at: i + 1)
        }
        focus = Pos(path: prev, offset: a.length); anchor = focus
        changed()
    }

    // MARK: 한글 조합

    /// 자모 하나. 조합 중인 글자는 문서 안에 실제 글로 들어가 있고, 자모마다 갈아 끼운다.
    func jamo(_ j: UInt16) {
        if composing == nil {
            checkpoint(typing: true)
            rawDeleteSelection()
            composing = focus.offset..<focus.offset
        }
        updateComposing(settled: composer.input(j))
    }
    private func updateComposing(settled: String) {
        guard let r = composing else { return }
        let now = composer.composing
        var made: Piece?
        blocks.edit(focus.path) { l, i in
            guard case .para(let p) = l[i] else { return }
            var piece = p.template(at: r.isEmpty ? r.lowerBound : r.upperBound)
            if let patch = pending, !patch.isEmpty {
                piece.props = dialect.patched(rPr: piece.props, patch)
                piece.style = dialect.charStyle(rPr: piece.props, in: p.style)
                made = piece
            }
            piece.content = .text(settled + now)
            if let tr = tracker { piece = tr.inserted(piece) }
            l[i] = .para(p.replacing(r, with: (settled + now).isEmpty ? [] : [piece]))
        }
        if made != nil { pending = nil }
        let start = r.lowerBound + settled.utf16.count
        composing = now.isEmpty ? nil : start..<(start + now.utf16.count)
        focus.offset = start + now.utf16.count
        anchor = focus
        changed()
    }
    private func finishComposing() {
        guard composing != nil else { return }
        composer.reset(); composing = nil
    }
    /// 조합을 끝내고 글자를 굳힌다.
    func commit() { finishComposing() }

    // MARK: 서식

    var currentStyle: CharStyle {
        let (a, _) = ordered
        guard let p = para(a.path) else { return CharStyle() }
        var s = hasSelection ? p.style(at: min(a.offset + 1, p.length)) : p.style(at: a.offset)
        if let q = pending {
            if let v = q.bold { s.bold = v }
            if let v = q.italic { s.italic = v }
            if let v = q.underline { s.underline = v }
            if let v = q.strike { s.strike = v }
            if let v = q.size { s.size = v }
            if let v = q.color { s.color = v }
            if let v = q.highlight { s.highlight = v }
            if let v = q.font { s.font = v }
            if let v = q.vert { s.vert = v }
            if let v = q.underlineKind { s.underlineKind = v; s.underline = true }
            if let v = q.spacing { s.spacing = v }
            if let v = q.scale { s.scale = v }
            if let v = q.hidden { s.hidden = v }
        }
        return s
    }
    var currentParaStyle: ParaStyle { focusPara?.style ?? ParaStyle() }

    func apply(_ patch: StylePatch) {
        commit()
        guard hasSelection else { pending = (pending ?? StylePatch()).merged(patch); onChange?(); return }
        checkpoint()
        for (path, r) in selectedRanges() where !r.isEmpty { applyRaw(patch, path, r) }
        changed()
    }
    private func applyRaw(_ patch: StylePatch, _ path: Path, _ r: Range<Int>) {
        blocks.edit(path) { l, i in
            guard case .para(let p) = l[i] else { return }
            // 같은 속성을 나눠 쓰던 조각은 바꾼 뒤에도 나눠 쓰게 한다(글줄이 잘게 쪼개지지 않게).
            var made: [ObjectIdentifier?: XNode?] = [:]
            let (upTo, right) = p.split(r.upperBound)
            let (left, mid) = p.with(pieces: upTo).split(r.lowerBound)
            let changed = mid.map { piece -> Piece in
                if case .object(let o) = piece.content, o.length == 0 { return piece }
                var q = piece
                let key = piece.props.map(ObjectIdentifier.init)
                if let m = made[key] { q.props = m } else { q.props = dialect.patched(rPr: piece.props, patch); made[key] = q.props }
                q.style = dialect.charStyle(rPr: q.props, in: p.style)
                return q
            }
            l[i] = .para(p.with(pieces: left + changed + right))
        }
    }
    func apply(_ patch: ParaPatch) {
        commit(); checkpoint()
        applyRaw(patch, to: hasSelection ? selectedRanges().map(\.0) : [focus.path])
        changed()
    }
    private func applyRaw(_ patch: ParaPatch, to list: [Path]) {
        for path in list {
            blocks.edit(path) { l, i in
                guard case .para(let p) = l[i] else { return }
                let pPr = dialect.patched(pPr: p.pPr, patch, current: p.style)
                let st = dialect.paraStyle(pPr: pPr)
                let pieces = p.pieces.map { x -> Piece in var q = x; q.style = dialect.charStyle(rPr: x.props, in: st); return q }
                l[i] = .para(Para(shell: p.shell, pPr: pPr, pieces: pieces, tail: p.tail, style: st))
            }
        }
    }

    // MARK: 표

    var tableSpot: (table: Path, row: Int, cell: Int)? {
        let p = focus.path
        guard p.count >= 4 else { return nil }
        let t = Path(p.dropLast(3))
        guard case .table(let tb)? = blocks.block(at: t), !tb.isContainer else { return nil }
        return (t, p[p.count - 3], p[p.count - 2])
    }
    var inTable: Bool { tableSpot != nil }

    func insertRowBelow() {
        guard let s = tableSpot else { return }
        commit(); checkpoint()
        blocks.edit(s.table) { l, i in
            guard case .table(let t) = l[i] else { return }
            var rows = t.rows
            var row = rows[s.row]
            row.shell = row.shell.copy()
            row.shell.attrs.removeAll { $0.name.hasSuffix(":paraId") || $0.name.hasSuffix(":textId") }
            row.lead = row.lead.map { n in n.local == "trPr" ? n.with(children: n.children.filter { $0.local != "tblHeader" }) : n }
            let below = s.row + 1 < rows.count ? rows[s.row + 1].cells : []
            row.cells = row.cells.enumerated().map { k, c in
                var c = c
                if c.merge != .none {
                    if below.indices.contains(k), below[k].merge == .cont { return below[k] }   // 세로 합침 한가운데
                    c.merge = .none
                    c.tcPr = c.tcPr.map { n in n.with(children: n.children.filter { $0.local != "vMerge" }) }
                }
                let first = c.blocks.first(where: { $0.para != nil })?.para
                c.blocks = first.map { [.para($0.with(pieces: []))] } ?? c.blocks
                return c
            }
            rows.insert(row, at: s.row + 1)
            l[i] = .table(t.with(rows: rows))
        }
        changed()
        if let p = paths.first(where: { $0.starts(with: s.table + [s.row + 1, s.cell]) }) { focus = Pos(path: p, offset: 0); anchor = focus }
        onChange?()
    }
    func deleteRow() {
        guard let s = tableSpot, case .table(let t)? = blocks.block(at: s.table) else { return }
        commit(); checkpoint()
        blocks.edit(s.table) { l, i in
            if t.rows.count == 1 { l.remove(at: i); return }
            var rows = t.rows
            // 지우는 줄에서 시작한 세로 합침은 다음 줄로 넘긴다.
            if s.row + 1 < rows.count {
                for (c, cell) in rows[s.row].cells.enumerated() where cell.merge == .start {
                    if c < rows[s.row + 1].cells.count, rows[s.row + 1].cells[c].merge == .cont {
                        rows[s.row + 1].cells[c] = cell
                    }
                }
            }
            rows.remove(at: s.row)
            l[i] = .table(t.with(rows: rows))
        }
        paths = blocks.paragraphPaths()
        let near = paths.last { !Pos.less(Pos(path: s.table + [max(0, s.row - 1), s.cell, 9999], offset: 0), Pos(path: $0, offset: 0)) } ?? paths.first ?? [0]
        focus = Pos(path: near, offset: 0); anchor = focus
        changed()
    }
    /// 다음·이전 칸. 표 밖이면 false.
    func moveCell(forward: Bool) -> Bool {
        guard let s = tableSpot else { return false }
        commit()
        let here = s.table + [s.row, s.cell]
        let i = index(of: focus.path)
        let order = forward ? Array(paths[(i + 1)...]) : Array(paths[..<i].reversed())
        guard let p = order.first(where: { !$0.starts(with: here) && $0.starts(with: s.table) }) else {
            if forward { insertRowBelow(); if let q = paths.first(where: { $0.starts(with: s.table + [s.row + 1, 0]) }) { moveTo(Pos(path: q, offset: 0)) } }
            return true
        }
        let start = forward ? p : (paths.first { $0.starts(with: p.dropLast()) } ?? p)
        moveTo(Pos(path: start, offset: 0))
        return true
    }
    /// 커서 뒤에 새 덩이(표)를 넣는다.
    func insertBlocks(_ new: [Block]) {
        commit(); checkpoint(); rawDeleteSelection()
        blocks.edit(focus.path) { l, i in l.insert(contentsOf: new, at: i + 1) }
        paths = blocks.paragraphPaths()
        var at = focus.path
        at[at.count - 1] += 1
        if let p = paths.first(where: { $0.starts(with: at) }) { focus = Pos(path: p, offset: 0); anchor = focus }
        changed()
    }

    /// 구조를 직접 고친다(되돌리기 한 번). f 가 새 커서 자리를 주면 거기로 간다.
    func change(attachment a: Any? = nil, _ f: (inout [Block]) -> Pos?) {
        commit(); checkpoint()
        var b = blocks
        let to = f(&b)
        blocks = b; if let a { attachment = a }
        paths = blocks.paragraphPaths()
        if paths.isEmpty { paths = [[0]] }
        focus = clamp(to ?? focus); anchor = to == nil ? clamp(anchor) : focus
        changed()
    }
    /// 고른 문단(없으면 커서 문단)을 하나씩 바꾼다.
    func mapParas(_ f: (Para) -> Para) {
        let l = hasSelection ? selectedRanges().map(\.0) : [focus.path], (a, z) = (anchor, focus)
        change { b in for p in l { b.edit(p) { k, i in if case .para(let x) = k[i] { k[i] = .para(f(x)) } } }; return nil }
        setSelection(anchor: a, focus: z)
    }
    /// 커서 자리에 조각을 넣는다(고른 것은 지운다).
    func insert(pieces: [Piece], attachment a: Any? = nil) {
        commit(); checkpoint(); rawDeleteSelection()
        if let a { attachment = a }
        blocks.edit(focus.path) { l, i in if case .para(let p) = l[i] { l[i] = .para(p.replacing(focus.offset..<focus.offset, with: pieces)) } }
        focus.offset += pieces.reduce(0) { $0 + $1.length }; anchor = focus
        changed()
    }
    /// 고른 글의 글자를 바꾼다(대소문자 등). 서식은 그대로.
    func mapText(_ f: (String) -> String) {
        guard hasSelection else { return }
        let (a, z) = (anchor, focus)
        commit(); checkpoint()
        for (path, r) in selectedRanges() where !r.isEmpty {
            blocks.edit(path) { l, i in
                guard case .para(let p) = l[i] else { return }
                let (up, right) = p.split(r.upperBound), (left, mid) = p.with(pieces: up).split(r.lowerBound)
                l[i] = .para(p.with(pieces: left + mid.map { x in guard case .text(let t) = x.content else { return x }; let n = f(t); var q = x; if n.utf16.count == t.utf16.count { q.content = .text(n) }; return q } + right))
            }
        }
        changed(); setSelection(anchor: a, focus: z)
    }
    /// 커서 바로 앞이나 뒤(또는 고른 한 글자)에 있는 개체.
    var objectHere: (path: Path, at: Int, obj: Obj)? {
        let (a, b) = ordered
        guard let p = para(a.path) else { return nil }
        let want = hasSelection && a.path == b.path && b.offset - a.offset == 1 ? [a.offset] : [a.offset, a.offset - 1]
        for o in want where o >= 0 {
            var pos = 0
            for x in p.pieces { if case .object(let ob) = x.content, ob.length == 1, pos == o { switch ob.kind { case .tab, .lineBreak, .pageBreak, .deleted: break; default: return (a.path, o, ob) } }; pos += x.length }
        }
        return nil
    }
    func replaceObject(_ path: Path, _ at: Int, with o: Obj?, attachment a: Any? = nil) {
        change(attachment: a) { b in
            b.edit(path) { l, i in
                guard case .para(let p) = l[i], var x = p.slice(at..<(at + 1)).first else { return }
                if let o { x.content = .object(o) }
                l[i] = .para(p.replacing(at..<(at + 1), with: o == nil ? [] : [x]))
            }
            return nil
        }
    }

    // MARK: 찾기

    /// 지금 자리 다음(또는 앞)에서 찾아 고른다. 끝까지 가면 처음부터.
    func find(_ q: String, forward: Bool = true, exact: Bool = false, word: Bool = false) -> Bool {
        guard !q.isEmpty, !paths.isEmpty else { return false }
        commit()
        let from = forward ? ordered.1 : ordered.0
        let start = index(of: from.path), n = paths.count
        for k in 0...n {
            let i = forward ? (start + k) % n : ((start - k) % n + n) % n
            guard let p = para(paths[i]) else { continue }
            let len = p.length
            let range: NSRange
            if forward {
                let lo = k == 0 ? min(from.offset, len) : 0
                range = NSRange(location: lo, length: (k == n ? min(from.offset, len) : len) - lo)
            } else {
                let hi = k == 0 ? min(from.offset, len) : len
                range = NSRange(location: 0, length: hi)
            }
            guard range.length > 0 else { continue }
            var o: NSString.CompareOptions = exact ? [] : [.caseInsensitive]; if !forward { o.insert(.backwards) }
            var hit = p.ns.range(of: q, options: o, range: range)
            // 낱말 전체만: 양옆이 글자면 다음 것을 본다.
            while word, hit.location != NSNotFound {
                func letter(_ i: Int) -> Bool { i >= 0 && i < len && UnicodeScalar(UInt32(p.ns.character(at: i))).map(CharacterSet.alphanumerics.contains) == true }
                if !letter(hit.location - 1), !letter(NSMaxRange(hit)) { break }
                let r = forward ? NSRange(location: hit.location + 1, length: NSMaxRange(range) - hit.location - 1) : NSRange(location: range.location, length: NSMaxRange(hit) - 1 - range.location)
                hit = r.length > 0 ? p.ns.range(of: q, options: o, range: r) : NSRange(location: NSNotFound, length: 0)
            }
            if hit.location != NSNotFound {
                setSelection(anchor: Pos(path: paths[i], offset: hit.location), focus: Pos(path: paths[i], offset: NSMaxRange(hit)))
                return true
            }
        }
        return false
    }
    func replaceAll(_ q: String, with r: String) -> Int {
        guard !q.isEmpty else { return 0 }
        commit()
        let text = Self.clean(r)
        var count = 0
        var next = blocks
        for path in paths {
            guard let p = next.para(at: path) else { continue }
            var out = p
            var from = 0
            while from < out.length {
                let hit = out.ns.range(of: q, options: [.caseInsensitive], range: NSRange(location: from, length: out.length - from))
                if hit.location == NSNotFound || hit.length == 0 { break }
                var piece = out.template(at: hit.location + 1)
                piece.content = .text(text)
                out = out.replacing(hit.location..<NSMaxRange(hit), with: text.isEmpty ? [] : [piece])
                from = hit.location + text.utf16.count
                count += 1
            }
            if out !== p { next.edit(path) { l, i in l[i] = .para(out) } }
        }
        guard count > 0 else { return 0 }
        checkpoint()
        blocks = next
        focus = clamp(focus); anchor = focus
        changed()
        return count
    }
}

protocol TextTracking: AnyObject {
    /// 지울 조각들 → 남길 것(지운 표시).
    func deleted(_ p: [Piece]) -> [Piece]
    func inserted(_ p: Piece) -> Piece
}

/// 문단 끝 표시에 글자 속성을 적는 형식(발표 문서)이 따른다.
protocol EndMarkMaking { func endMark(from rPr: XNode?) -> XNode? }

extension TextEditorModel {
    /// 줄바꿈은 남기고 나머지 조정 문자를 버린다.
    static func cleanMultiline(_ s: String) -> String {
        s.components(separatedBy: "\n").map(clean).joined(separator: "\n")
    }
}

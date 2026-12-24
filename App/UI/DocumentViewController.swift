import UIKit

/// 문서 편집 화면 — 종이 한 장이 화면 가운데 크게 놓이고, 그 위에 바로 쓴다.
final class DocumentViewController: EditorViewController {
    private let file: WordDocument
    private let model: TextEditorModel
    private let flow: FlowView
    private var fittedWidth: CGFloat = 0
    private var zoomStep = 0
    private var lastFind = ""

    init(file: WordDocument, ref: DocumentRef) {
        self.file = file
        model = TextEditorModel(blocks: file.blocks, dialect: file.dialect)
        model.attachment = file.memos
        let p = file.page, d = file.dialect
        flow = FlowView(model: model, geometry: .init(width: CGFloat(p.w), height: CGFloat(p.h), insets: UIEdgeInsets(top: CGFloat(p.top), left: CGFloat(p.left), bottom: CGFloat(p.bottom), right: CGFloat(p.right))),
                        style: .pages, labels: { d.labels($0) })
        super.init(ref: ref)
        flow.image = { [file] in file.image($0) }
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        flow.frame = stage.bounds; flow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stage.addSubview(flow)
        flow.onMove = { [weak self] in self?.refresh() }
        DiagLog.info(.parse, "document", detail: "paras=\(model.paths.count) pages=\(flow.layout.pages.count) \(WordDocument.digest(model.blocks))")
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard stage.bounds.width > 0, stage.bounds.width != fittedWidth else { return }
        fittedWidth = stage.bounds.width
        fit(); refresh()
    }
    private func fit() { flow.zoom = stage.bounds.width * (stage.bounds.width < 1600 ? 0.95 : 0.8) / CGFloat(file.page.w) * pow(1.12, CGFloat(zoomStep)) }
    override func zoom(_ d: Int) { zoomStep = d == 0 ? 0 : min(8, max(-8, zoomStep + d)); fit(); flow.reveal(); refresh() }

    // MARK: 저장

    override var isDirty: Bool { model.isDirty }
    override var revision: Int { model.revision }
    override func saveJob() -> () throws -> (data: Data, digest: String) {
        let blocks = model.blocks, notes = memo.memos, make = Result { try file.saver(blocks, notes) }
        return { (try make.get()(), WordDocument.digest(blocks) + " " + MemoText.digest(WordMemoEditor.threads(blocks, notes))) }
    }
    override func digest(of data: Data) throws -> String {
        let d = try WordDocument(data: data)
        return WordDocument.digest(d.blocks) + " " + MemoText.digest(WordMemoEditor.threads(d.blocks, d.memos))
    }
    override func saved(revision r: Int) { if r == model.revision { model.markSaved() } }
    override func commitEditing() { model.commit() }

    // MARK: 메모

    private var memo: WordMemoEditor { WordMemoEditor(model: model, dialect: file.dialect) }
    /// 글을 고칠 때마다 자리도 새로 잰다(메모 내용이 그대로여도 앞의 글이 밀면 자리가 옮는다).
    override func loadMemos() -> [MemoThread] { let l = memo.memos.list.isEmpty ? [] : memo.threads(); placeMarks(l); return l }
    private func placeMarks(_ l: [MemoThread]) {
        let done = Dictionary(l.map { ($0.id, $0.done) }, uniquingKeysWith: { a, _ in a })
        flow.marks = l.isEmpty ? [] : WordDialect.spans(model.blocks).compactMap { s in done[s.id].map { FlowView.Mark(id: s.id, from: s.from, to: s.to, done: $0) } }
    }
    override var memoHere: String? {
        let f = model.focus
        return flow.marks.last { !Pos.less(f, $0.from) && !Pos.less($0.to, f) }?.id
    }
    override var memoTarget: String? {
        let t = model.selectedText
        if !t.isEmpty { return "‘" + t.replacingOccurrences(of: "\n", with: " ").prefix(90) + "’" }
        guard let p = model.focusPara else { return nil }
        let r = p.word(at: model.focus.offset), w = r.isEmpty ? "" : p.ns.substring(with: NSRange(location: r.lowerBound, length: r.count))
        return w.isEmpty ? "커서가 있는 문단" : "‘\(w)’"
    }
    override func memoPin() -> () -> Void { let a = model.anchor, f = model.focus; return { self.model.setSelection(anchor: a, focus: f) } }
    override func memoGo(_ id: String) {
        guard let m = flow.marks.first(where: { $0.id == id }) else { return }
        model.setSelection(anchor: m.from, focus: m.from); flow.reveal()      // 고르지 않는다: 이어서 친 글자가 본문을 지우지 않게
    }
    override func memoAdd(_ text: String, author: String) throws { memo.add(text, author: author) }
    override func memoReply(_ thread: String, _ text: String, author: String) throws { memo.reply(thread, text, author: author) }
    override func memoEdit(_ thread: String, _ item: String, _ text: String) throws { memo.edit(item, text) }
    override func memoDelete(_ thread: String, _ item: String) throws { memo.delete(item) }
    override func memoResolve(_ thread: String, _ on: Bool) throws { memo.resolve(thread, on) }

    // MARK: 도구

    override var statusText: String {
        let n = model.paths.reduce(0) { $0 + (model.para($1)?.length ?? 0) }
        return "\(flow.pageText)   ·   글자 \(n)" + (model.hasSelection ? "   ·   고른 글 \(model.selectedText.count)" : "")
    }
    override var statusRightText: String { "\(model.hangulMode ? "가 한글" : "A 영문")   ·   \(Int((pow(1.12, Double(zoomStep)) * 100).rounded()))%" }

    private func act(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in f(); self?.flow.reveal(); self?.refresh() } }
    override var tools: [Tool] {
        let m = model, d = file.dialect
        func style(_ p: @escaping () -> StylePatch) -> () -> Void { act { m.apply(p()) } }
        func align(_ a: Align) -> Tool {
            let (i, t) = [.left: ("ic.pa.alignl", "왼쪽 정렬"), .center: ("ic.pa.alignc", "가운데 정렬"), .right: ("ic.pa.alignr", "오른쪽 정렬"), .justify: ("ic.pa.alignj", "양쪽 정렬")][a]!
            return Tool(id: "align." + a.rawValue, icon: i, title: t, isOn: { m.currentParaStyle.align == a }, run: act { m.apply(ParaPatch(align: a)) })
        }
        func list(_ bullet: Bool) -> Tool {
            let on = { () -> Bool in guard let l = m.currentParaStyle.list else { return false }; return d.isBullet(l) == bullet }
            return Tool(id: bullet ? "bullet" : "number", icon: bullet ? "ic.pa.bullet" : "ic.pa.number", title: bullet ? "글머리표" : "번호 매기기", isOn: on,
                        run: act { m.apply(ParaPatch(list: on() ? ListKind.none : bullet ? .bullet : .number)) })
        }
        return [
            Tool(id: "save", icon: "ic.fl.save", title: "저장", run: { [weak self] in self?.save() }),
            Tool(id: "undo", icon: "ic.ed.undo", title: "되돌리기", isEnabled: { m.canUndo }, run: act { m.undo() }),
            Tool(id: "redo", icon: "ic.ed.redo", title: "다시 하기", isEnabled: { m.canRedo }, run: act { m.redo() }), .gap,
            Tool(id: "style", icon: "ic.st.list", title: "문단 모양(본문·제목)", run: { [weak self] in self?.pickStyle() }),
            Tool(id: "smaller", icon: "", title: "글자 작게", glyph: "가−", run: style { StylePatch(size: TextSizes.step(m.currentStyle.size, -1)) }),
            Tool(id: "size", icon: "", title: "글자 크기", live: { Self.trim(m.currentStyle.size) }, run: { [weak self] in self?.pickSize() }),
            Tool(id: "bigger", icon: "", title: "글자 크게", glyph: "가+", run: style { StylePatch(size: TextSizes.step(m.currentStyle.size, 1)) }),
            Tool(id: "bold", icon: "ic.ch.bold", title: "굵게", isOn: { m.currentStyle.bold }, run: style { StylePatch(bold: !m.currentStyle.bold) }),
            Tool(id: "italic", icon: "ic.ch.italic", title: "기울임", isOn: { m.currentStyle.italic }, run: style { StylePatch(italic: !m.currentStyle.italic) }),
            Tool(id: "underline", icon: "ic.ch.underline", title: "밑줄", isOn: { m.currentStyle.underline }, run: style { StylePatch(underline: !m.currentStyle.underline) }),
            Tool(id: "color", icon: "ic.ch.color", title: "글자 색", run: { [weak self] in self?.pickColor() }),
            Tool(id: "highlight", icon: "ic.ch.highlight", title: "형광펜", isOn: { m.currentStyle.highlight != nil }, run: style { StylePatch(highlight: .some(m.currentStyle.highlight == nil ? 0xFFFF00 : nil)) }), .gap,
            align(.left), align(.center), align(.right), list(true), list(false),
            Tool(id: "indent-", icon: "ic.pa.levelup", title: "들여쓰기 줄이기", run: act { m.apply(ParaPatch(indentBy: -1)) }),
            Tool(id: "indent+", icon: "ic.pa.leveldown", title: "들여쓰기 늘리기", run: act { m.apply(ParaPatch(indentBy: 1)) }), .gap,
        ] + memoTools + [.gap,
            Tool(id: "table", icon: "ic.tb.insert", title: "표", isOn: { m.inTable }, run: { [weak self] in self?.tableMenu() }),
            Tool(id: "find", icon: "ic.ed.find", title: "찾기·바꾸기", run: { [weak self] in self?.findMenu() }),
            printTool,
            Tool(id: "close", icon: "ic.fl.close", title: "닫기", run: { [weak self] in self?.askClose() }),
        ]
    }
    static func trim(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }

    private func pickStyle() {
        choose("문단 모양", nil, file.dialect.paragraphStyles.map { s in (s.name, { self.act { self.model.apply(ParaPatch(styleID: .some(s.id))) }() }) })
    }
    private func pickSize() {
        ask("글자 크기", fields: [("크기", Self.trim(model.currentStyle.size), false)]) { v in
            if let d = Double(v[0]), (1...400).contains(d) { self.act { self.model.apply(StylePatch(size: (d * 2).rounded() / 2)) }() }
        }
    }
    private func pickColor() {
        choose("글자 색", nil, [("자동", { self.act { self.model.apply(StylePatch(color: .some(nil))) }() })] + Theme.palette.map { c in (c.0, { self.act { self.model.apply(StylePatch(color: .some(c.1))) }() }) })
    }
    private func tableMenu() {
        if model.inTable {
            choose("표", nil, [("아래에 줄 추가", act { self.model.insertRowBelow() }), ("이 줄 지우기", act { self.model.deleteRow() })])
        } else {
            let w = file.page.w - file.page.left - file.page.right
            choose("표 넣기", nil, [(2, 2), (3, 3), (4, 4), (5, 3), (8, 5)].map { r, c in ("\(r)줄 × \(c)칸", self.act { self.model.insertBlocks([self.file.dialect.makeTable(rows: r, cols: c, width: w)]) }) })
        }
    }
    private func findMenu() {
        ask("찾기 · 바꾸기", "바꿀 글을 비워 두면 찾기만 합니다.", fields: [("찾을 글", lastFind, false), ("바꿀 글", "", false)], ok: "하기") { v in
            self.lastFind = v[0]
            if v[1].isEmpty { self.findNext(true) } else {
                let n = self.model.replaceAll(v[0], with: v[1])
                self.toast("\(n)곳을 바꿨습니다"); self.flow.reveal(); self.refresh()
            }
        }
    }
    private func findNext(_ f: Bool) {
        guard !lastFind.isEmpty else { return findMenu() }
        if model.find(lastFind, forward: f) { flow.reveal() } else { toast("‘\(lastFind)’ 없음") }
        refresh()
    }

    override func printSource() -> PrintSource? { DocumentPrint(layout: flow.layout, size: CGSize(width: file.page.w, height: file.page.h), image: { [file] in file.image($0) }) }

    // MARK: 입력

    override func documentKey(_ code: Int, _ m: UIKeyModifierFlags) -> Bool {
        let sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift)
        if sc, LatinKeyMap.latin(code: code, shift: false) == "f" { findMenu(); return true }
        if code == HIDKey.f3 { findNext(!sh); return true }
        return flow.handleKey(code, shift: sh, alt: m.contains(.alternate), shortcut: sc)
    }
    override func documentEscape() -> Bool {
        guard model.hasSelection else { return false }
        model.moveTo(model.focus); flow.setNeedsDisplay(); refresh(); return true
    }
    /// 리모컨: 위아래는 읽기(크게 넘기기), 좌우는 낱말, 가운데는 고치기 메뉴.
    override func remote(_ t: UIPress.PressType) {
        switch t {
        case .upArrow: flow.movePage(down: false, extend: false, part: 0.4)
        case .downArrow: flow.movePage(down: true, extend: false, part: 0.4)
        case .leftArrow: model.moveHorizontal(forward: false, extend: false, word: true); flow.reveal()
        case .rightArrow: model.moveHorizontal(forward: true, extend: false, word: true); flow.reveal()
        case .select: editMenu()
        default: break
        }
    }
    private func editMenu() {
        var l: [(String, () -> Void)] = [("여기에 글 넣기", { self.typeWithSystemKeyboard("글 넣기") { s in self.act { self.model.insert(s) }() } })]
        if let p = model.focusPara, !p.string.contains("\u{FFFC}") {
            l.append(("이 문단 고치기", { self.typeWithSystemKeyboard("문단 고치기", initial: p.string.replacingOccurrences(of: "\u{2028}", with: " ")) { s in
                self.act {
                    let path = self.model.focus.path
                    self.model.setSelection(anchor: Pos(path: path, offset: 0), focus: Pos(path: path, offset: p.length))
                    s.isEmpty ? self.model.deleteBackward() : self.model.insert(s)
                }()
            } }))
        }
        l.append(("새 문단", act { self.model.moveTo(Pos(path: self.model.focus.path, offset: self.model.focusPara?.length ?? 0)); self.model.newline() }))
        if AppClipboard.text != nil { l.append(("붙이기", act { self.flow.pasteRich() })) }
        l += memoMenuItems
        l.append(("도구 막대", { self.setTools(true) }))
        choose("편집", nil, l)
    }
    override func contentDown(_ p: CGPoint) {
        if let id = flow.bubble(at: p) { memoGo(id); showMemos(true); return }
        flow.pointerDown(p)
    }
    override func contentDrag(_ p: CGPoint) { flow.pointerDrag(p) }
    override func contentWheel(_ n: Int, _ p: CGPoint) { flow.scroll(by: CGFloat(-n) * 110) }
    override func contentSecondary(_ p: CGPoint) {
        if !model.hasSelection { flow.pointerDown(p) }
        var l: [(String, () -> Void)] = []
        if model.hasSelection { l += [("복사", { self.flow.copySelection() }), ("오려 두기", act { self.flow.copySelection(); self.model.deleteBackward() })] }
        if AppClipboard.text != nil { l.append(("붙이기", act { self.flow.pasteRich() })) }
        l += memoMenuItems
        if model.inTable { l += [("아래에 줄 추가", act { self.model.insertRowBelow() }), ("이 줄 지우기", act { self.model.deleteRow() })] }
        l += [("모두 고르기", act { self.model.selectAll() }), ("문단 모양", { self.pickStyle() }), ("글자 색", { self.pickColor() }), ("찾기·바꾸기", { self.findMenu() })]
        choose("메뉴", nil, l)
    }
}

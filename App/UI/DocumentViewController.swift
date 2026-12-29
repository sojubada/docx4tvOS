import UIKit

/// 문서 편집 화면 — 종이 한 장이 화면 가운데 크게 놓이고, 그 위에 바로 쓴다.
final class DocumentViewController: EditorViewController {
    let file: WordDocument
    let model: TextEditorModel
    let flow: FlowView
    var fittedWidth: CGFloat = 0
    var zoomStep = 0
    var lastFind = ""
    var brush: (rPr: XNode?, pPr: XNode?)?
    /// 글이 고쳐지지 않게(읽기 모드, 또는 편집이 제한된 문서).
    private(set) var reading = false
    private var page: WordDocument.Page
    private var stuff: PageFurniture?
    var ed: WordEditor { WordEditor(model: model, d: file.dialect) }

    init(file: WordDocument, ref: DocumentRef) {
        self.file = file
        model = TextEditorModel(blocks: file.blocks, dialect: file.dialect)
        model.attachment = file.extras; page = file.page
        let p = file.page, d = file.dialect
        flow = FlowView(model: model, geometry: .init(width: CGFloat(p.w), height: CGFloat(p.h), insets: UIEdgeInsets(top: CGFloat(p.top), left: CGFloat(p.left), bottom: CGFloat(p.bottom), right: CGFloat(p.right))),
                        style: .pages, labels: { d.labels($0) })
        super.init(ref: ref)
        flow.image = { [model] p in try? (model.attachment as? WordDocument.Extras)?.package.zip.read(p) }
        flow.chart = { [weak self] in self?.ed.chart($0) }
        flow.furniture = { [weak self] c, r, i, n in self?.furniture.draw(c, r, i, n) }
        model.onChange = { [weak self] in self?.synced() }
    }
    var furniture: PageFurniture { if let s = stuff { return s }; let s = PageFurniture(blocks: model.blocks, extras: ed.extras, part: file.part); stuff = s; return s }
    /// 글·쪽 설정·스타일이 바뀐 뒤(되돌리기 포함) 화면을 맞춘다.
    private var last: (sect: XNode?, package: OfficePackage)?
    private func synced() {
        let e = ed.extras, s = WordEditor.sect(model.blocks)
        if last == nil || last!.sect !== s || !last!.package.zip.same(e.package.zip) {
            file.dialect.sync(e.package); stuff = nil; last = (s, e.package)
            flow.paper = e.background.map { Theme.rgb($0) } ?? .white
        }
        let p = WordDocument.page(s)
        if p != page {
            page = p
            flow.geometry = .init(width: CGFloat(p.w), height: CGFloat(p.h), insets: UIEdgeInsets(top: CGFloat(p.top), left: CGFloat(p.left), bottom: CGFloat(p.bottom), right: CGFloat(p.right)))
            fit()
        } else { flow.relayout() }
        flow.reveal()
    }
    override var commands: [CommandGroup] { docCommands }
    override var reviewCommands: [Command] { docReview }
    override var exports: [(title: String, ext: String, make: () throws -> Data)] { docExports }
    override var docInfo: DocInfo? {
        get { DocInfo.read(ed.extras.package) }
        set { guard let i = newValue else { return }; do { var e = ed.extras; try i.write(&e.package); model.change(attachment: e) { _ in nil } } catch { message("문서 정보", error.localizedDescription) } }
    }
    override var inspections: [(title: String, count: Int, clear: () -> Void)] {
        [("메모", memo.memos.list.count, { for t in self.memo.threads() { t.items.first.map { self.memo.delete($0.id) } } }), ("바뀐 곳 표시", ed.changes, { self.ed.settle(accept: true, all: true) }), ("책갈피", ed.bookmarks.count, { self.ed.bookmarks.forEach { self.ed.removeBookmark($0.name) } })]
    }
    func setReading(_ on: Bool) { reading = on; flow.editable = !on; toast(on ? "읽기 모드입니다. 다시 고치려면 F8 → 보기 → 읽기 모드" : "고칠 수 있습니다"); refresh() }
    func setTracking(_ on: Bool) {
        guard on else { model.tracker = nil; saveTracking(false); toast("변경 내용 추적을 껐습니다"); return refresh() }
        MemoAuthor.ensure(self) { n in self.model.tracker = WordTracker(w: self.file.dialect.w, author: n); self.saveTracking(true); self.toast("이제부터 넣고 지우는 글에 표시가 남습니다"); self.refresh() }
    }
    private func saveTracking(_ on: Bool) { if ed.tracksInFile != on { try? ed.setSetting("trackRevisions", on ? [] : nil) } }
    func wholePage() { zoomStep = 0; flow.zoom = (stage.bounds.height - 40) / CGFloat(page.h); flow.reveal(); refresh() }

    // MARK: 시험 연결

    /// "3" = 셋째 문단 처음, "3:2-5" = 그 문단의 글자 범위, "3-5" = 문단들, "글:낱말" = 찾아서 고르기, "표:2,3" = 첫 표의 칸.
    override func testGo(_ p: String) -> Bool {
        if p.hasPrefix("글:") { model.moveTo(Pos(path: model.paths.first ?? [0], offset: 0)); let ok = model.find(String(p.dropFirst(2))); flow.reveal(); refresh(); return ok }
        let n = p.components(separatedBy: CharacterSet(charactersIn: ":-,")).compactMap { Int($0.replacingOccurrences(of: "표", with: "")) }
        if p.hasPrefix("표") {
            guard let t = model.blocks.firstIndex(where: { if case .table(let t) = $0 { return !t.isContainer }; return false }), n.count >= 2, let a = model.paths.first(where: { $0.starts(with: [t, n[0] - 1, n[1] - 1]) }) else { return false }
            let b = n.count == 4 ? model.paths.last { $0.starts(with: [t, n[2] - 1, n[3] - 1]) } : nil
            model.setSelection(anchor: Pos(path: a, offset: 0), focus: b.map { Pos(path: $0, offset: model.para($0)?.length ?? 0) } ?? Pos(path: a, offset: 0)); flow.reveal(); refresh(); return true
        }
        let l = model.paths.filter { $0.count == 1 }
        guard let i = n.first, l.indices.contains(i - 1) else { return false }
        let a = l[i - 1]
        if p.contains(":"), n.count == 3 { model.setSelection(anchor: Pos(path: a, offset: n[1]), focus: Pos(path: a, offset: n[2])) }
        else if n.count == 2, l.indices.contains(n[1] - 1) { let b = l[n[1] - 1]; model.setSelection(anchor: Pos(path: a, offset: 0), focus: Pos(path: b, offset: model.para(b)?.length ?? 0)) }
        else { model.moveTo(Pos(path: a, offset: 0)) }
        flow.reveal(); refresh(); return true
    }
    override func testValue(_ p: String) -> String? {
        if p.hasPrefix("표") { let n = p.dropFirst(2).split(separator: ",").compactMap { Int($0) }; for b in model.blocks { if case .table(let t) = b, !t.isContainer, n.count == 2, t.rows.indices.contains(n[0] - 1), t.rows[n[0] - 1].cells.indices.contains(n[1] - 1) { return t.rows[n[0] - 1].cells[n[1] - 1].blocks.compactMap { $0.para?.string }.joined(separator: " ") } }; return nil }
        if p == "쪽" { return "\(flow.layout.pages.count)" }
        if p == "문단" { return "\(model.paths.count)" }
        let l = model.paths.filter { $0.count == 1 }; return Int(p).flatMap { l.indices.contains($0 - 1) ? model.para(l[$0 - 1])?.string.replacingOccurrences(of: "\u{FFFC}", with: "▫") : nil }
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        flow.frame = stage.bounds; flow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stage.addSubview(flow)
        flow.onMove = { [weak self] in self?.refresh() }
        if ed.isProtected { setReading(true) }
        if ed.tracksInFile, let n = MemoAuthor.name { model.tracker = WordTracker(w: file.dialect.w, author: n) }
        flow.paper = ed.extras.background.map { Theme.rgb($0) } ?? .white
        DiagLog.info(.parse, "document", detail: "paras=\(model.paths.count) pages=\(flow.layout.pages.count) \(WordDocument.digest(model.blocks))")
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard stage.bounds.width > 0, stage.bounds.width != fittedWidth else { return }
        fittedWidth = stage.bounds.width
        fit(); refresh()
    }
    func fit() { flow.zoom = stage.bounds.width * (stage.bounds.width < 1600 ? 0.95 : 0.8) / CGFloat(page.w) * pow(1.12, CGFloat(zoomStep)) }
    override func zoom(_ d: Int) { zoomStep = d == 0 ? 0 : min(8, max(-8, zoomStep + d)); fit(); flow.reveal(); refresh() }

    // MARK: 저장

    override var isDirty: Bool { model.isDirty }
    override var revision: Int { model.revision }
    override func saveJob() -> () throws -> (data: Data, digest: String) {
        let blocks = model.blocks, notes = memo.memos, extras = ed.extras, make = Result { try file.saver(blocks, extras) }
        return { (try make.get()(), WordDocument.digest(blocks) + " " + MemoText.digest(WordMemoEditor.threads(blocks, notes))) }
    }
    override func digest(of data: Data) throws -> String {
        let d = try WordDocument(data: data)
        return WordDocument.digest(d.blocks) + " " + MemoText.digest(WordMemoEditor.threads(d.blocks, d.memos))
    }
    override func saved(revision r: Int) { if r == model.revision { model.markSaved() } }
    override func commitEditing() { model.commit() }

    // MARK: 메모

    var memo: WordMemoEditor { WordMemoEditor(model: model, dialect: file.dialect) }
    /// 글을 고칠 때마다 자리도 새로 잰다(메모 내용이 그대로여도 앞의 글이 밀면 자리가 옮는다).
    override func loadMemos() -> [MemoThread] { let l = memo.memos.list.isEmpty ? [] : memo.threads(); placeMarks(l); return l }
    func placeMarks(_ l: [MemoThread]) {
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
        return "\(flow.pageText)   ·   글자 \(n)" + (reading ? "   ·   읽기 모드" : "") + (model.tracker != nil ? "   ·   변경 추적 중" : "") + (model.hasSelection ? "   ·   고른 글 \(model.selectedText.count)" : "")
    }
    override var statusRightText: String { "\(model.hangulMode ? "가 한글" : "A 영문")   ·   \(Int((pow(1.12, Double(zoomStep)) * 100).rounded()))%" }

    func act(_ f: @escaping () -> Void) -> () -> Void { { [weak self] in f(); self?.flow.reveal(); self?.refresh() } }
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
            allTool,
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
            Tool(id: "highlight", icon: "ic.ch.highlight", title: "형광펜", isOn: { m.currentStyle.highlight != nil }, run: style { StylePatch(highlight: .some(m.currentStyle.highlight == nil ? 0xFFFF00 : nil)) }),
            Tool(id: "strike", icon: "ic.ch.strike", title: "취소선", isOn: { m.currentStyle.strike }, run: style { StylePatch(strike: !m.currentStyle.strike) }), .gap,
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

    func pickStyle() {
        choose("문단 모양", nil, file.dialect.paragraphStyles.map { s in (s.name, { self.act { self.model.apply(ParaPatch(styleID: .some(s.id))) }() }) })
    }
    func pickSize() {
        ask("글자 크기", fields: [("크기", Self.trim(model.currentStyle.size), false)]) { v in
            if let d = Double(v[0]), (1...400).contains(d) { self.act { self.model.apply(StylePatch(size: (d * 2).rounded() / 2)) }() }
        }
    }
    func tableMenu() {
        guard model.inTable else { return askTable() }
        choose("표", nil, [("위에 줄 추가", { self.run("줄 추가") { try self.ed.insertRows(above: true) } }), ("아래에 줄 추가", { self.run("줄 추가") { try self.ed.insertRows(above: false) } }), ("왼쪽에 열 추가", { self.run("열 추가") { try self.ed.insertCols(left: true) } }), ("오른쪽에 열 추가", { self.run("열 추가") { try self.ed.insertCols(left: false) } }),
                           ("이 줄 지우기", { self.run("줄 지우기") { try self.ed.deleteRows() } }), ("이 열 지우기", { self.run("열 지우기") { try self.ed.deleteCols() } }), ("칸 합치기", { self.run("칸 합치기") { try self.ed.merge() } }), ("표 기능 모두", { self.submenu("표") })])
    }
    func findMenu() {
        ask("찾기 · 바꾸기", "바꿀 글을 비워 두면 찾기만 합니다.", fields: [("찾을 글", lastFind, false), ("바꿀 글", "", false)], ok: "하기") { v in
            self.lastFind = v[0]
            if v[1].isEmpty { self.findNext(true) } else {
                let n = self.model.replaceAll(v[0], with: v[1])
                self.toast("\(n)곳을 바꿨습니다"); self.flow.reveal(); self.refresh()
            }
        }
    }
    func findNext(_ f: Bool) {
        guard !lastFind.isEmpty else { return findMenu() }
        if model.find(lastFind, forward: f) { flow.reveal() } else { toast("‘\(lastFind)’ 없음") }
        refresh()
    }

    override func printSource() -> PrintSource? { { let e = ed.extras; return DocumentPrint(layout: flow.layout, size: CGSize(width: page.w, height: page.h), furniture: furniture, image: { try? e.package.zip.read($0) }, chart: { (try? e.package.zip.read($0)).flatMap(ChartSpec.init(xml:)) }) }() }

    // MARK: 입력

    override func documentKey(_ code: Int, _ m: UIKeyModifierFlags) -> Bool {
        let sc = KeyboardProfileStore.shared.isShortcut(m), sh = m.contains(.shift)
        if sc, LatinKeyMap.latin(code: code, shift: false) == "f" { findMenu(); return true }
        if code == HIDKey.f3 { findNext(!sh); return true }
        if sc, LatinKeyMap.latin(code: code, shift: false) == "k" { askLink(); return true }
        if reading { return readingKey(code, sc, sh) }
        return flow.handleKey(code, shift: sh, alt: m.contains(.alternate), shortcut: sc)
    }
    /// 읽기 모드에서는 옮기기와 복사만.
    private func readingKey(_ code: Int, _ sc: Bool, _ sh: Bool) -> Bool {
        let k = HIDKey.self
        if [k.left, k.right, k.up, k.down, k.home, k.end, k.pageUp, k.pageDown].contains(code) { return flow.handleKey(code, shift: sh, alt: false, shortcut: sc) }
        if code == k.space { flow.movePage(down: !sh, extend: false); return true }
        if sc, ["a", "c"].contains(LatinKeyMap.latin(code: code, shift: false) ?? "") { return flow.handleKey(code, shift: sh, alt: false, shortcut: true) }
        return true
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
    func editMenu() {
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
    /// 고른 글 위에서 누르면 선택을 지키고, 밖이면 커서를 그 자리로 옮긴다.
    override func contentSecondary(_ p: CGPoint) {
        if let id = flow.bubble(at: p) { memoGo(id); showMemos(true) } else if !flow.selectionContains(p) { flow.pointerDown(p) }
        refresh(); contextMenu()
    }
    func contextMenu() {
        let has = model.hasSelection, can = !reading
        var l: [MenuItem] = [
            MenuItem("오려 두기", icon: "ic.ed.cut", hint: "Ctrl+X", enabled: has && can, act { self.flow.copySelection(); self.model.deleteBackward() }),
            MenuItem("복사", icon: "ic.ed.copy", hint: "Ctrl+C", enabled: has) { self.flow.copySelection(); self.toast("복사했습니다") },
            MenuItem("붙이기", icon: "ic.ed.paste", hint: "Ctrl+V", enabled: AppClipboard.text != nil && can, act { self.flow.pasteRich() }),
            MenuItem("글만 붙이기", icon: "ic.ed.pastetext", enabled: AppClipboard.text != nil && can, act { if let t = AppClipboard.text { self.model.paste(t) } }), .line]
        if can {
            // 개체 옆이나 표 안이면 그 일을 먼저.
            if model.objectHere != nil { l.append(MenuItem("개체", icon: "ic.ob.shapes", hint: "▸") { self.submenu("개체") }) }
            if model.inTable { l.append(MenuItem("표", icon: "ic.tb.insert", hint: "▸") { self.tableMenu() }) }
            l += [MenuItem("글꼴", icon: "ic.ch.font", hint: model.currentStyle.font ?? "") { self.runCommand("글자", "글꼴") }, MenuItem("글자 크기", icon: "ic.ch.size", hint: Self.trim(model.currentStyle.size)) { self.pickSize() },
                  MenuItem("글자 색", icon: "ic.ch.color") { self.pickColor() }, MenuItem("문단 모양", icon: "ic.pa.alignl", hint: "▸") { self.pickStyle() }, .line,
                  MenuItem("링크", icon: "ic.ob.link", hint: "Ctrl+K") { self.askLink() }]
            l += memoRows
            l.append(.line)
        }
        l += [MenuItem("찾기·바꾸기", icon: "ic.ed.find", hint: "Ctrl+F") { self.findMenu() }, MenuItem("모두 고르기", icon: "ic.ed.select", hint: "Ctrl+A", act { self.model.selectAll() }), MenuItem("모든 기능", icon: "ic.ap.menu", hint: "F8") { self.showCommands() }]
        popMenu("", nil, l)
    }
    override var popAnchor: CGRect? { flow.caretInWindow }
}

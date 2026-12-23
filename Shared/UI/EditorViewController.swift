import UIKit

/// 세 편집 화면의 바탕 — 도구 막대·상태줄, 저장, 키·마우스·리모컨을 나눠 주는 일.
///
/// 두 상태가 있다. **문서**: 방향키·리모컨·글쇠가 모두 문서로 간다. **도구**: 위 막대에서 단추를 고른다.
/// 리모컨은 재생/멈춤, 키보드는 F10(또는 Esc)으로 오간다. 마우스는 어느 상태에서든 바로 누른다.
class EditorViewController: UIViewController, KeyCommandTarget, RemotePressTarget, PointerContentTarget {
    var ref: DocumentRef
    private(set) var bar: ToolbarView!
    private let status = UILabel(), statusRight = UILabel(), busy = UILabel()
    /// 문서가 그려지는 곳(하위 화면이 넣는다).
    private(set) var stage = UIView()
    private(set) var inTools = false
    /// 메모 목록에서 고르는 중인가.
    private(set) var inMemos = false
    private var panel: MemoPanel!
    private var stageEdge: NSLayoutConstraint!
    private var memos: (rev: Int, list: [MemoThread])?
    private var saveTarget: FileLocation?
    private var saveReplaces = false
    private var autosave: Timer?
    private var autosavedRevision = 0
    private var saving = false
    private let recoverID = UUID().uuidString.prefix(8)

    init(ref: DocumentRef) { self.ref = ref; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    // MARK: 하위 화면이 채울 것

    var tools: [Tool] { [] }
    var isDirty: Bool { false }
    var revision: Int { 0 }
    /// 저장할 바이트와, 다시 열어 견줄 요약. 백그라운드에서 부를 일을 돌려준다.
    func saveJob() -> () throws -> (data: Data, digest: String) { { throw ZipError("저장을 지원하지 않습니다") } }
    /// 바이트를 다시 읽어 요약을 낸다(저장 검증).
    func digest(of data: Data) throws -> String { "" }
    func saved(revision: Int) {}
    var statusText: String { "" }
    var statusRightText: String { "" }
    func documentKey(_ code: Int, _ m: UIKeyModifierFlags) -> Bool { false }
    func remote(_ t: UIPress.PressType) {}
    func contentDown(_ p: CGPoint) {}
    func contentDrag(_ p: CGPoint) {}
    func contentUp(_ p: CGPoint) {}
    func contentWheel(_ n: Int, _ p: CGPoint) {}
    func contentSecondary(_ p: CGPoint) {}
    /// Esc 를 문서가 먼저 쓴다(고르기 풀기 등). 쓸 일이 없으면 false.
    func documentEscape() -> Bool { false }
    /// 저장하기 전에 치던 글을 굳힌다.
    func commitEditing() {}

    // 메모: 형식마다 다른 것만 하위 화면이 한다.
    func loadMemos() -> [MemoThread] { [] }
    /// 메모 목록이 바뀐 뒤(문서 위의 표시를 다시 그린다).
    func memosChanged(_ l: [MemoThread]) {}
    /// 커서가 놓인 메모.
    var memoHere: String? { nil }
    /// 새 메모가 달릴 곳을 보여 주는 말. 달 수 없으면 nil.
    var memoTarget: String? { nil }
    func memoGo(_ id: String) {}
    func memoAdd(_ text: String, author: String) throws {}
    func memoReply(_ thread: String, _ text: String, author: String) throws {}
    func memoEdit(_ thread: String, _ item: String, _ text: String) throws {}
    func memoDelete(_ thread: String, _ item: String) throws {}
    func memoResolve(_ thread: String, _ on: Bool) throws {}

    // MARK: 화면

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AppProfile.current.desk
        bar = ToolbarView(tools: tools)
        stage.clipsToBounds = true
        let foot = UIView(); foot.backgroundColor = Theme.shell
        for l in [status, statusRight] { l.font = Theme.font(20, .semibold); l.textColor = Theme.dim; l.lineBreakMode = .byTruncatingTail }
        busy.font = Theme.font(30, .bold); busy.textColor = Theme.ink; busy.backgroundColor = .white; busy.textAlignment = .center
        busy.layer.cornerRadius = 12; busy.layer.masksToBounds = true; busy.isHidden = true
        panel = MemoPanel { [weak self] in self?.composeMemo() }
        panel.isHidden = true
        panel.onOpen = { [weak self] t in self?.memoMenu(t) }
        panel.onFocus = { [weak self] t in guard let self, self.inMemos else { return }; self.memoGo(t.id) }
        for v in [stage, panel!, bar!, foot, busy] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        for v in [status, statusRight] { v.translatesAutoresizingMaskIntoConstraints = false; foot.addSubview(v) }
        stageEdge = stage.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: bar.bottomAnchor), panel.bottomAnchor.constraint(equalTo: foot.topAnchor), panel.trailingAnchor.constraint(equalTo: view.trailingAnchor), panel.widthAnchor.constraint(equalToConstant: MemoPanel.width),
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor), bar.heightAnchor.constraint(equalToConstant: ToolbarView.height),
            stage.topAnchor.constraint(equalTo: bar.bottomAnchor), stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageEdge, stage.bottomAnchor.constraint(equalTo: foot.topAnchor),
            foot.leadingAnchor.constraint(equalTo: view.leadingAnchor), foot.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: view.bottomAnchor), foot.heightAnchor.constraint(equalToConstant: 38),
            status.leadingAnchor.constraint(equalTo: foot.leadingAnchor, constant: 40), status.centerYAnchor.constraint(equalTo: foot.centerYAnchor),
            statusRight.trailingAnchor.constraint(equalTo: foot.trailingAnchor, constant: -40), statusRight.centerYAnchor.constraint(equalTo: foot.centerYAnchor),
            status.trailingAnchor.constraint(lessThanOrEqualTo: statusRight.leadingAnchor, constant: -30),
            busy.centerXAnchor.constraint(equalTo: view.centerXAnchor), busy.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -30),
            busy.heightAnchor.constraint(equalToConstant: 64), busy.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
        ])
        autosave = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in self?.writeRecovery() }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.writeRecovery() }
        DiagLog.info(.ui, "screen enter", detail: "screen=editor name=\(ref.name)")
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); navigationController?.setNavigationBarHidden(true, animated: false); refresh() }
    deinit { autosave?.invalidate() }

    func refresh() {
        guard bar != nil else { return }
        bar.set(name: ref.name, dirty: isDirty)
        bar.refresh()
        status.text = statusText
        syncMemos()
        statusRight.text = statusRightText + (inMemos ? "   [메모] ▲▼ 고르기 · 가운데 = 답글·고치기 · ◀ 또는 Esc = 문서로" : inTools ? "   [도구] ◀▶ 고르기 · 재생/멈춤 또는 Esc = 문서로" : "   재생/멈춤·F10 = 도구")
    }
    private var toastWork: DispatchWorkItem?
    func toast(_ s: String, hold: Bool = false) {
        busy.text = "  \(s)  "; busy.isHidden = false
        toastWork?.cancel()
        guard !hold else { return }
        let w = DispatchWorkItem { [weak self] in self?.busy.isHidden = true }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: w)
    }

    // MARK: 문서 ↔ 도구

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if inMemos { return [panel.card(memoHere) ?? panel.cards.first ?? panel.addButton] }
        if inTools, let b = bar.last ?? bar.buttons.first(where: { $0.isEnabled }) { return [b] }
        return stage.subviews.first.map { [$0] } ?? [stage]
    }
    func setTools(_ on: Bool) {
        guard inTools != on else { return }
        if on { commitEditing(); inMemos = false }
        inTools = on
        if !on { bar.hideTip() }
        setNeedsFocusUpdate(); updateFocusIfNeeded()
        FocusDriver.shared.settle(on: { [weak self] in
            guard let self, self.inTools == on else { return nil }
            return self.preferredFocusEnvironments.first as? UIView
        }, in: self)
        refresh()
        DiagLog.info(.ui, "mode", detail: "tools=\(on ? 1 : 0)")
    }
    func intercepts(_ t: UIPress.PressType) -> Bool { presentedViewController == nil && (!(inTools || inMemos) || t == .menu || t == .playPause || (inMemos && t == .leftArrow)) }
    func remotePressBegan(_ t: UIPress.PressType) {
        if inMemos { t == .playPause ? setTools(true) : focusMemos(false); return }
        if inTools { setTools(false); return }
        switch t {
        case .playPause: setTools(true)
        case .menu: if !documentEscape() { askClose() }
        default: remote(t)
        }
    }
    // MARK: 키

    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        if KeyboardProfile.isModifierCode(code) { return true }
        let shortcut = KeyboardProfileStore.shared.isShortcut(m), shift = m.contains(.shift)
        if shortcut, let l = LatinKeyMap.latin(code: code, shift: false) {
            if l == "m", m.contains(.alternate) { composeMemo(); return true }
            switch l {
            case "s": shift ? chooseSave() : save(); return true
            case "w": askClose(); return true
            case "=": zoom(1); return true
            case "-": zoom(-1); return true
            case "0": zoom(0); return true
            default: break
            }
        }
        switch code {
        case HIDKey.f1: showHelp(); return true
        case HIDKey.f10: setTools(!inTools); return true
        case HIDKey.f4: inMemos ? showMemos(false) : focusMemos(true); return true
        case HIDKey.f2 where shift: composeMemo(); return true
        case HIDKey.escape where inMemos: focusMemos(false); return true
        case HIDKey.escape:
            if inTools { setTools(false) } else if !documentEscape() { setTools(true) }
            return true
        default: break
        }
        if inMemos {
            switch code {
            case HIDKey.up, HIDKey.down, HIDKey.tab: stepMemo(code == HIDKey.up || (code == HIDKey.tab && shift) ? -1 : 1); return true
            case HIDKey.returnKey, HIDKey.keypadEnter, HIDKey.space: return false
            case HIDKey.deleteForward, HIDKey.backspace:
                if let c = panel.cards.first(where: { $0.isFocused }) { askDelete(c.thread) }
                return true
            case HIDKey.left: focusMemos(false); return true
            default: if shortcut { break }; focusMemos(false)
            }
        }
        if inTools {
            // 글자를 치면 바로 문서로 돌아가 입력한다. 방향키·Return 은 단추 고르기.
            if [HIDKey.left, HIDKey.right, HIDKey.returnKey, HIDKey.keypadEnter, HIDKey.tab, HIDKey.space].contains(code) { return false }
            if code == HIDKey.up { return true }
            setTools(false)
            if code == HIDKey.down { return true }
        }
        return documentKey(code, m)
    }
    func zoom(_ d: Int) {}
    func showHelp() { present(HelpViewController(), animated: true) }

    // MARK: 마우스

    func pointerContentContains(_ w: CGPoint) -> Bool { stage.window != nil && presentedViewController == nil && stage.bounds.contains(stage.convert(w, from: nil)) }
    private func local(_ w: CGPoint) -> CGPoint { stage.convert(w, from: nil) }
    func pointerDown(at p: CGPoint) { leaveSide(); contentDown(local(p)) }
    func pointerDrag(to p: CGPoint) { contentDrag(local(p)) }
    func pointerUp(at p: CGPoint) { contentUp(local(p)) }
    func pointerWheel(_ n: Int, at p: CGPoint) { contentWheel(n, local(p)) }
    func pointerSecondary(at p: CGPoint) -> Bool { leaveSide(); contentSecondary(local(p)); return true }
    var pointerSecondaryOutsideClicks: Bool { true }

    private func leaveSide() { if inTools { setTools(false) }; if inMemos { focusMemos(false) } }

    // MARK: 메모

    var memoTools: [Tool] {
        [Tool(id: "memoadd", icon: "ic.rv.memoadd", title: "메모 달기 (Shift+F2)", run: { [weak self] in self?.composeMemo() }),
         Tool(id: "memos", icon: "ic.rv.memos", title: "메모 보기 (F4)", isOn: { [weak self] in self?.memosShown ?? false }, run: { [weak self] in guard let self else { return }; self.memosShown ? self.showMemos(false) : self.focusMemos(true) })]
    }
    var memoMenuItems: [(String, () -> Void)] {
        [("메모 달기", { self.composeMemo() })] + (threads.first { $0.id == memoHere }.map { t in [("이 메모에 답글", { self.reply(t) })] } ?? [])
    }
    private(set) var memosShown = false
    private var threads: [MemoThread] {
        if let m = memos, m.rev == revision { return m.list }
        let l = loadMemos()
        let was = memos?.list
        memos = (revision, l)
        if was != l { memosChanged(l) }
        return l
    }
    private func syncMemos() {
        guard panel != nil else { return }
        let l = threads
        if memosShown {
            let had = panel.cards.first { $0.isFocused }?.thread.id
            panel.set(l)
            panel.mark(memoHere)
            if inMemos, let had, panel.card(had)?.isFocused != true, presentedViewController == nil { FocusDriver.shared.settle(on: { [weak self] in self.flatMap { $0.inMemos ? $0.panel.card(had) ?? $0.panel.cards.first ?? $0.panel.addButton : nil } }, in: self) }
        } else if let t = l.first(where: { $0.id == memoHere }), let m = t.items.first {
            status.text = "메모 — \(m.author): \(m.text.replacingOccurrences(of: "\n", with: " "))" + (t.items.count > 1 ? "  (답글 \(t.items.count - 1))" : "") + "   ·   " + (status.text ?? "")
        }
    }
    func showMemos(_ on: Bool) {
        guard memosShown != on else { return }
        memosShown = on
        panel.isHidden = !on
        stageEdge.constant = on ? -MemoPanel.width : 0
        view.layoutIfNeeded()
        DiagLog.info(.ui, "memos", detail: "shown=\(on ? 1 : 0) n=\(threads.count)")
        if !on, inMemos { focusMemos(false) } else { refresh() }
    }
    func focusMemos(_ on: Bool) {
        if on { commitEditing(); showMemos(true); inTools = false; bar.hideTip() }
        guard inMemos != on else { return }
        let want = panel.card(memoHere)
        inMemos = on
        setNeedsFocusUpdate(); updateFocusIfNeeded()
        FocusDriver.shared.settle(on: { [weak self] in
            guard let self, self.inMemos == on else { return nil }
            return on ? want ?? self.panel.cards.first ?? self.panel.addButton : self.preferredFocusEnvironments.first as? UIView
        }, in: self)
        refresh()
    }
    /// 메모 목록에 있는 동안 포커스가 옆으로 새지 않게 한다(나가는 길은 메뉴·왼쪽·Esc).
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        if inMemos, !FocusDriver.shared.isRequesting, let v = context.nextFocusedView, v.isDescendant(of: view), !v.isDescendant(of: panel) { return false }
        return super.shouldUpdateFocus(in: context)
    }
    /// 마우스로 카드나 도구를 바로 누르면 상태도 따라간다.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard panel != nil, let v = context.nextFocusedView else { return }
        if v.isDescendant(of: panel), !inMemos { commitEditing(); inMemos = true; inTools = false; bar.hideTip(); refresh() }
        else if v.isDescendant(of: bar), inMemos { inMemos = false; refresh() }
    }
    private func stepMemo(_ d: Int) {
        let l = panel.stops
        let at = l.firstIndex { $0.isFocused } ?? 0, to = min(max(0, at + d), l.count - 1)
        FocusDriver.shared.settle(on: { l[to].window == nil ? nil : l[to] }, in: self)
    }
    private func attemptMemo(_ what: String, _ f: () throws -> Void) {
        do { try f(); refresh(); DiagLog.info(.edit, "memo", detail: "\(what) n=\(threads.count) rev=\(revision)") }
        catch { DiagLog.error(.edit, "memo failed", error: error, detail: what); message("메모를 남기지 못했습니다", error.localizedDescription) }
    }
    func composeMemo() {
        commitEditing()
        guard let at = memoTarget else { return toast("여기에는 메모를 달 수 없습니다") }
        // 이미 메모가 있는 칸이면 답글로 잇는다(엑셀은 한 칸에 메모 하나).
        MemoAuthor.ensure(self) { name in
            self.present(MemoComposer(title: "메모 달기", quote: at) { t in
                self.attemptMemo("add") { try self.memoAdd(t, author: name) }
                self.showMemos(true); self.toast("메모를 달았습니다")
            }, animated: true)
        }
    }
    private func line(_ m: MemoItem) -> String { "\(m.author): \(m.text.replacingOccurrences(of: "\n", with: " ").prefix(70))" }
    private func reply(_ t: MemoThread) {
        MemoAuthor.ensure(self) { name in
            self.present(MemoComposer(title: "답글", quote: t.items.last.map(self.line) ?? "") { x in
                self.attemptMemo("reply") { try self.memoReply(t.id, x, author: name) }; self.toast("답글을 달았습니다")
            }, animated: true)
        }
    }
    private func editItem(_ t: MemoThread, _ m: MemoItem) {
        present(MemoComposer(title: "메모 고치기", quote: m.author, text: m.text) { x in self.attemptMemo("edit") { try self.memoEdit(t.id, m.id, x) } }, animated: true)
    }
    private func askDelete(_ t: MemoThread) {
        choose("메모를 지울까요?", t.items.first.map(line), [(t.items.count > 1 ? "답글까지 모두 지우기" : "지우기", { self.attemptMemo("delete") { try self.memoDelete(t.id, t.items[0].id) }; self.toast("지웠습니다 · 되돌리기 ⌘/Ctrl+Z") })])
    }
    /// 카드를 눌렀을 때.
    func memoMenu(_ t: MemoThread) {
        memoGo(t.id)
        var l: [(String, () -> Void)] = [("답글 달기", { self.reply(t) })]
        if t.canResolve { l.append((t.done ? "다시 열기" : "해결로 표시", { self.attemptMemo("resolve") { try self.memoResolve(t.id, !t.done) } })) }
        l.append(("이 자리로 가기", { self.focusMemos(false); self.memoGo(t.id) }))
        func pick(_ title: String, _ f: @escaping (MemoItem) -> Void) -> () -> Void {
            t.items.count == 1 ? { f(t.items[0]) } : { self.choose(title, nil, t.items.map { m in (self.line(m), { f(m) }) }) }
        }
        l.append(("고치기", pick("어느 것을 고칠까요?") { self.editItem(t, $0) }))
        l.append(("지우기", t.items.count == 1 ? { self.askDelete(t) } : pick("어느 것을 지울까요?") { m in
            m.id == t.items[0].id ? self.askDelete(t) : self.attemptMemo("delete") { try self.memoDelete(t.id, m.id) }
        }))
        choose("메모", t.items.last.map(line), l)
    }
    private var greeted = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !greeted else { return }
        greeted = true
        // 의견이 달린 문서는 열자마자 보여 준다.
        if !threads.isEmpty { showMemos(true) }
    }

    // MARK: 저장

    private var copyName: String {
        let ext = AppProfile.current.ext, base = (ref.name as NSString).deletingPathExtension
        return base.hasSuffix("(편집)") ? "\(base).\(ext)" : "\(base) (편집).\(ext)"
    }
    func save() {
        guard let t = saveTarget else { return chooseSave() }
        write(to: t, replacing: saveReplaces)
    }
    func chooseSave(then: (() -> Void)? = nil) {
        commitEditing()
        let store = FileStore.shared
        var items: [(String, () -> Void)] = []
        if let l = ref.location {
            if (l.name as NSString).pathExtension.lowercased() == AppProfile.current.ext {
                items.append(("사본으로 저장", { self.write(to: l.sibling(self.copyName), replacing: self.copyName == l.name, askIfExists: true, then: then) }))
                items.append(("원본에 덮어쓰기", { self.write(to: l, replacing: true, then: then) }))
            }
            if l.isRemote { items.append(("이 기기에 저장", { self.askName(folder: .local(path: store.folder + "/x"), then: then) })) }
        }
        items.append((ref.location == nil ? "이 기기에 저장" : "다른 이름으로 저장", { self.askName(folder: self.ref.location ?? .local(path: store.folder + "/x"), then: then) }))
        for s in store.servers where ref.location?.serverID != s.id {
            items.append(("\(s.displayName) 에 저장 (\(s.kind.label))", { self.askName(folder: .remote(server: s.id, path: WebDAVClient.child(s.rootPath, "x")), then: then) }))
        }
        choose("저장", ref.location == nil ? nil : "사본 이름: \(copyName)\n덮어쓰면 이전 것은 .bak 으로 남습니다.", items)
    }
    private func askName(folder: FileLocation, then: (() -> Void)?) {
        ask("저장할 이름", fields: [("이름", ref.name, false)], ok: "저장") { v in
            var n = (v.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "_")
            guard !n.isEmpty else { return }
            if (n as NSString).pathExtension.lowercased() != AppProfile.current.ext { n += "." + AppProfile.current.ext }
            self.write(to: folder.sibling(n), replacing: false, askIfExists: true, then: then)
        }
    }

    private func write(to l: FileLocation, replacing: Bool, askIfExists: Bool = false, then: (() -> Void)? = nil) {
        guard !saving else { return }
        commitEditing()
        saving = true
        toast("저장하는 중…", hold: true)
        let job = saveJob(), rev = revision, trace = DiagLog.newTrace(), t0 = CACurrentMediaTime()
        DispatchQueue.global(qos: .userInitiated).async {
            let made = Result { () -> Data in
                let (data, want) = try job()
                // 저장 검증은 끌 수 없다: 쓴 바이트를 다시 열어 내용이 같은지 본다.
                let got = try self.digest(of: data)
                guard got == want else { throw ZipError("저장 검증 실패 — \(want) → \(got). 원본은 그대로입니다.") }
                return data
            }
            DispatchQueue.main.async {
                switch made {
                case .failure(let e):
                    self.saving = false; self.toast("저장하지 못했습니다")
                    DiagLog.error(.save, "save failed", traceId: trace, error: e, detail: "rev=\(rev)")
                    self.message("저장하지 못했습니다", e.localizedDescription)
                case .success(let data):
                    FileStore.shared.write(data, to: l, replacing: replacing) { r in
                        self.saving = false
                        switch r {
                        case .failure(let e):
                            if askIfExists, !replacing, e.localizedDescription.contains("같은 이름") {
                                self.toast("같은 이름이 있습니다")
                                self.choose("\(l.name) 이(가) 이미 있습니다", nil, [("덮어쓰기 (.bak 남김)", { self.write(to: l, replacing: true, then: then) })])
                                return
                            }
                            self.toast("저장하지 못했습니다"); self.message("저장하지 못했습니다", e.localizedDescription)
                        case .success:
                            DiagLog.info(.save, "saved", traceId: trace, detail: "bytes=\(data.count) ms=\(Int((CACurrentMediaTime() - t0) * 1000)) rev=\(rev) name=\(l.name)")
                            self.ref = DocumentRef(location: l, name: l.name)
                            self.saveTarget = l; self.saveReplaces = true
                            self.saved(revision: rev)
                            FileStore.shared.touch(self.ref)
                            self.clearRecovery()
                            self.toast("저장했습니다 — \(l.name)"); self.refresh()
                            then?()
                        }
                    }
                }
            }
        }
    }

    // MARK: 복구본

    private var recoveryFile: String { Recovery.folder + "/\(recoverID)-" + ref.name.replacingOccurrences(of: "/", with: "_") }
    private var lastRecovery: String?
    private func writeRecovery() {
        guard isDirty, revision != autosavedRevision, !saving else { return }
        let job = saveJob(), rev = revision, path = recoveryFile
        autosavedRevision = rev
        lastRecovery = path
        DispatchQueue.global(qos: .utility).async {
            do { try job().data.write(to: URL(fileURLWithPath: path), options: .atomic); DiagLog.info(.save, "recovery written", detail: "rev=\(rev)") }
            catch { DiagLog.error(.save, "recovery failed", error: error, detail: "rev=\(rev)") }
        }
    }
    private func clearRecovery() { if let p = lastRecovery { try? FileManager.default.removeItem(atPath: p); lastRecovery = nil } }

    func askClose() {
        commitEditing()
        let leave = { self.clearRecovery(); DiagLog.info(.ui, "screen leave", detail: "screen=editor dirty=\(self.isDirty ? 1 : 0)"); _ = self.navigationController?.popToRootViewController(animated: true) }
        guard isDirty else { return leave() }
        choose("저장하지 않은 내용이 있습니다", ref.name, [("저장하고 닫기", { self.saveTarget == nil ? self.chooseSave(then: leave) : self.write(to: self.saveTarget!, replacing: self.saveReplaces, then: leave) }),
                                                   ("저장하지 않고 닫기", leave)], cancel: "계속 편집")
    }

    /// 리모컨만 있을 때 글 넣기: 시스템 입력 창.
    func typeWithSystemKeyboard(_ title: String, initial: String = "", _ done: @escaping (String) -> Void) {
        ask(title, "블루투스 키보드가 있으면 문서에 바로 칠 수 있습니다.", fields: [("내용", initial, false)]) { done($0.first ?? "") }
    }
}

extension FileLocation { var serverID: UUID? { if case .remote(let s, _) = self { return s }; return nil } }

/// 앱이 갑자기 꺼졌을 때를 위한 자동 저장본. 정상으로 닫으면 지운다.
enum Recovery {
    static var folder: String {
        let c = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let p = c.appendingPathComponent("Recovery").path
        try? FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }
    static var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.count > 9 }.sorted() }
}

import UIKit

/// 세 편집 화면의 바탕 — 도구 막대·상태줄, 저장, 키·마우스·리모컨을 나눠 주는 일.
///
/// 두 상태가 있다. **문서**: 방향키·리모컨·글쇠가 모두 문서로 간다. **도구**: 위 막대에서 단추를 고른다.
/// 리모컨은 재생/멈춤, 키보드는 F10(또는 Esc)으로 오간다. 마우스는 어느 상태에서든 바로 누른다.
class EditorViewController: UIViewController, KeyCommandTarget, RemotePressTarget, PointerContentTarget, PopAnchor {
    /// 고치던 자리(창 좌표).
    var popAnchor: CGRect? { nil }
    /// 시험 운전이 마우스를 놓을 자리(창 좌표).
    func testPoint(_ p: String) -> CGPoint? { nil }
    var ref: DocumentRef
    private(set) var bar: ToolbarView!
    private let status = UILabel(), statusRight = UILabel(), busy = UILabel()
    /// 문서가 그려지는 곳(하위 화면이 넣는다).
    private(set) var stage = UIView()
    private(set) var inTools = false
    /// 메모 목록에서 고르는 중인가.
    private(set) var inMemos = false { didSet { if !inMemos { inWriter = false } } }
    /// 메모 입력 칸에서 치는 중인가.
    private var inWriter = false { didSet { panel?.writer?.active = inWriter } }
    private enum Draft { case add(pin: () -> Void, rev: Int, quote: String), reply(String), edit(String, String) }
    private var draft: (what: Draft, fromList: Bool)?
    private var pressInWriter = false
    /// 입력 칸을 막 열었을 때는 메뉴가 닫히며 되돌아오는 포커스에 밀리지 않는다.
    private var writerHeldUntil: CFTimeInterval = 0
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
    /// 리모컨 포인터로 왼쪽·오른쪽 끝을 밀 때.
    func contentPan(_ dx: CGFloat) {}
    /// 리모컨 포인터로 위·아래 끝을 이만큼 밀면 휠 한 칸.
    var contentPushStep: CGFloat { 110 }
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
    /// 지금 고른 자리를 기억해 두었다가 되돌리는 일. 메모를 쓰는 동안 문서를 둘러봐도 처음 고른 곳에 달린다.
    func memoPin() -> () -> Void { {} }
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
        busy.font = Theme.font(27, .bold); busy.textColor = Theme.text; busy.backgroundColor = Theme.shell; busy.layer.borderWidth = 2; busy.layer.borderColor = Theme.accent.cgColor; busy.textAlignment = .center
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
        statusRight.text = statusRightText + (inWriter ? "   [메모 쓰기]" : inMemos ? "   [메모] ▲▼ 고르기 · 가운데 = 답글·고치기 · ◀ 또는 Esc = 문서로" : inTools ? "   [도구] ◀▶ 고르기 · 재생/멈춤 또는 Esc = 문서로" : "   재생/멈춤·F10 = 도구")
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
        if inWriter, let w = panel.writer { return [w.flow] }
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
    func intercepts(_ t: UIPress.PressType) -> Bool { presentedViewController == nil && (!(inTools || inMemos) || t == .menu || t == .playPause || (inMemos && !inWriter && t == .leftArrow)) }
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
        // 단축키로 정하지 않은 ⌘·Ctrl 과 같이 누른 글자는 글로 넣지 않는다(Ctrl 로 정한 뒤 ⌘S 가 s 로 들어가던 것).
        if KeyboardProfileStore.shared.isStray(m), KeyInput.latin(code, shift: false) != nil { return true }
        let shortcut = KeyboardProfileStore.shared.isShortcut(m), shift = m.contains(.shift)
        if inWriter, let w = panel.writer {
            // 저장·닫기·확대와 기능 키는 문서의 것 그대로, 나머지는 입력 칸이 받는다.
            let l = shortcut ? LatinKeyMap.latin(code: code, shift: false) : nil
            let ours = [HIDKey.f1, HIDKey.f4, HIDKey.f8, HIDKey.f10, HIDKey.escape].contains(code) || l.map { ["s", "w", "=", "-", "0"].contains($0) } ?? false
            if !ours { return w.handleKey(code, m) }
        }
        if shortcut, let l = LatinKeyMap.latin(code: code, shift: false) {
            if l == "m", m.contains(.alternate) { composeMemo(); return true }
            switch l {
            case "s": shift ? chooseSave() : save(); return true
            case "w": askClose(); return true
            case "=": zoom(1); return true
            case "-": zoom(-1); return true
            case "0": zoom(0); return true
            case "p": printDocument(); return true
            default: break
            }
        }
        switch code {
        case HIDKey.f1: showHelp(); return true
        case HIDKey.f10: setTools(!inTools); return true
        case HIDKey.f8: showCommands(); return true
        case HIDKey.f4 where !inMemos && wantsF4: return documentKey(code, m)
        case HIDKey.f4: !inMemos ? focusMemos(true) : panel.writer == nil ? showMemos(false) : focusMemos(false); return true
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
            // 목록에서 친 글자가 문서로 들어가 본문을 덮어쓰지 않게 한다.
            default: if shortcut { break }; return true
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

    private func inStage(_ w: CGPoint) -> Bool { stage.window != nil && stage.bounds.contains(stage.convert(w, from: nil)) }
    func pointerContentContains(_ w: CGPoint) -> Bool { presentedViewController == nil && (inStage(w) || writerHas(w)) }
    func pointerWheelContains(_ w: CGPoint) -> Bool { pointerContentContains(w) || (presentedViewController == nil && panelHas(w)) }
    private func panelHas(_ w: CGPoint) -> Bool { memosShown && panel.bounds.contains(panel.convert(w, from: nil)) }
    private func writerHas(_ w: CGPoint) -> Bool { memosShown && panel.writer?.inBox(w) ?? false }
    private func local(_ w: CGPoint) -> CGPoint { stage.convert(w, from: nil) }
    func pointerDown(at p: CGPoint) {
        pressInWriter = writerHas(p)
        if pressInWriter, let w = panel.writer { if !inWriter || !w.flow.isFocused { focusWriter() }; w.flow.pointerDown(w.flow.convert(p, from: nil)); return }
        leaveSide(); contentDown(local(p))
    }
    func pointerDrag(to p: CGPoint) { if pressInWriter { if let f = panel.writer?.flow { f.pointerDrag(f.convert(p, from: nil)) } } else { contentDrag(local(p)) } }
    func pointerUp(at p: CGPoint) { if pressInWriter { pressInWriter = false } else { contentUp(local(p)) } }
    func pointerWheel(_ n: Int, at p: CGPoint) {
        if writerHas(p) { panel.writer?.flow.scroll(by: CGFloat(-n) * 60) } else if panelHas(p) { panel.wheel(n) } else { contentWheel(n, local(p)) }
    }
    func pointerSecondary(at p: CGPoint) -> Bool { PopPlace.click(at: p)
        if writerHas(p), let w = panel.writer { if !inWriter || !w.flow.isFocused { focusWriter() }; popMenu("", nil, w.flow.editItems); return true }
        leaveSide(); contentSecondary(local(p)); return true
    }
    var pointerSecondaryOutsideClicks: Bool { true }
    var pointerPushStep: CGFloat { contentPushStep }
    func pointerPan(_ dx: CGFloat) { contentPan(dx) }

    private func leaveSide() { if inTools { setTools(false) }; if inMemos { focusMemos(false) } }

    // MARK: 메모

    var memoTools: [Tool] {
        [Tool(id: "memoadd", icon: "ic.rv.memoadd", title: "메모 달기 (Shift+F2)", run: { [weak self] in self?.composeMemo() }),
         Tool(id: "memos", icon: "ic.rv.memos", title: "메모 보기 (F4)", isOn: { [weak self] in self?.memosShown ?? false }, run: { [weak self] in guard let self else { return }; self.memosShown ? self.showMemos(false) : self.focusMemos(true) })]
    }
    /// 오른쪽 단추 메뉴에 넣는 메모 줄.
    var memoRows: [MenuItem] { memoMenuItems.enumerated().map { i, m in MenuItem(m.0, icon: i == 0 ? "ic.rv.memoadd" : nil, hint: i == 0 ? "Shift+F2" : "", m.1) } }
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
        // 쓰는 동안 문서를 고쳤으면 기억한 자리가 어긋날 수 있으므로, 지금 고른 곳으로 바꾸고 그대로 보여 준다.
        if case .add(_, let rev, let q)? = draft?.what { panel.writer?.quote = rev == revision ? q : memoTarget ?? q }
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
        else if let w = panel.writer, w.text.isEmpty { closeWriter() }
        guard inMemos != on else { return }
        var want: UIView? = panel.card(memoHere)
        if let w = panel.writer { want = w.flow }
        inMemos = on
        if on, panel.writer != nil { inWriter = true }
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
        if v.isDescendant(of: panel) {
            if !inMemos { commitEditing(); inMemos = true; inTools = false; bar.hideTip(); refresh() }
            let w = panel.writer.map { v.isDescendant(of: $0) } ?? false
            if inWriter, !w, CACurrentMediaTime() < writerHeldUntil { settleWriter() }
            else if w != inWriter { inWriter = w; refresh() }
        }
        else if v.isDescendant(of: bar), inMemos { inMemos = false; refresh() }
    }
    private func stepMemo(_ d: Int) {
        let l = panel.stops
        let at = l.firstIndex { $0.isFocused } ?? 0, to = min(max(0, at + d), l.count - 1)
        FocusDriver.shared.settle(on: { l[to].window == nil ? nil : l[to] }, in: self)
    }
    @discardableResult private func attemptMemo(_ what: String, _ f: () throws -> Void) -> Bool {
        do { try f(); refresh(); DiagLog.info(.edit, "memo", detail: "\(what) n=\(threads.count) rev=\(revision)"); return true }
        catch { DiagLog.error(.edit, "memo failed", error: error, detail: what); message("메모를 남기지 못했습니다", error.localizedDescription); return false }
    }
    func composeMemo() {
        // 새 메모를 쓰던 중이면 그 칸으로 돌아간다.
        if panel.writer?.hasDraft == true { return focusWriter() }
        commitEditing()
        guard let at = memoTarget else { return toast("여기에는 메모를 달 수 없습니다") }
        // 이미 메모가 있는 칸이면 답글로 잇는다(엑셀은 한 칸에 메모 하나).
        write(.add(pin: memoPin(), rev: revision, quote: at), MemoWriter(title: "메모 달기", quote: at))
    }
    /// 오른쪽 목록 맨 위에 입력 칸을 연다.
    private func write(_ what: Draft, _ w: MemoWriter) {
        if panel.writer?.hasDraft == true { focusWriter(); return toast("쓰던 메모를 먼저 남기거나 취소해 주십시오") }
        draft = (what, inMemos && !inWriter)
        w.onDone = { [weak self] t in self?.finishMemo(t) }
        w.onCancel = { [weak self] in self?.cancelMemo() }
        w.onFocus = { [weak self] v in guard let self else { return }; FocusDriver.shared.settle(on: { v.window == nil ? nil : v }, in: self) }
        w.onSystem = { [weak self, weak w] old in
            self?.askSystem("메모", "블루투스 키보드가 있으면 입력 칸에 바로 칠 수 있습니다.", fields: [("내용", old.replacingOccurrences(of: "\n", with: " "), false)]) { v in
                guard let self, let w, w.window != nil else { return }
                w.replace(v[0]); self.focusWriter(button: true)
            }
        }
        panel.write(w)
        showMemos(true)
        focusWriter()
        DiagLog.info(.ui, "memo writer", detail: "open=1 n=\(threads.count)")
    }
    private func focusWriter(button: Bool = false) {
        guard let w = panel.writer else { return }
        commitEditing(); showMemos(true); inTools = false; bar.hideTip()
        inMemos = true; inWriter = true; writerHeldUntil = CACurrentMediaTime() + 1.2
        setNeedsFocusUpdate(); updateFocusIfNeeded()
        settleWriter(button: button)
        refresh()
    }
    private func settleWriter(button: Bool = false) {
        FocusDriver.shared.settle(on: { [weak self] () -> UIView? in
            guard let self, self.inWriter, let w = self.panel.writer else { return nil }
            return button ? w.buttons[0] as UIView : w.flow as UIView
        }, in: self)
    }
    private func finishMemo(_ text: String, then: (() -> Void)? = nil) {
        MemoAuthor.ensure(self) { name in
            guard let d = self.draft else { return }
            let ok: Bool, said: String
            switch d.what {
            case .add(let pin, let rev, _):
                if rev == self.revision { pin() }
                ok = self.attemptMemo("add") { try self.memoAdd(text, author: name) }; said = "메모를 달았습니다"
            case .reply(let t): ok = self.attemptMemo("reply") { try self.memoReply(t, text, author: name) }; said = "답글을 달았습니다"
            case .edit(let t, let i): ok = self.attemptMemo("edit") { try self.memoEdit(t, i, text) }; said = "고쳤습니다"
            }
            guard ok else { return }
            self.toast(said)
            self.endWriting(); then?()
        }
    }
    private func cancelMemo() {
        guard panel.writer?.hasDraft == true else { return endWriting() }
        choose("쓰던 메모를 버릴까요?", nil, [("버리기", { self.endWriting() })], cancel: "계속 쓰기")
    }
    private func closeWriter() { panel.write(nil); draft = nil; inWriter = false }
    /// 입력 칸을 닫고, 목록에서 시작했으면 목록으로, 아니면 문서로 돌아간다.
    private func endWriting() {
        let list = draft?.fromList ?? false
        closeWriter()
        if list {
            FocusDriver.shared.settle(on: { [weak self] in self.flatMap { $0.inMemos ? $0.panel.card($0.memoHere) ?? $0.panel.cards.first ?? $0.panel.addButton : nil } }, in: self)
            refresh()
        } else { focusMemos(false); refresh() }
    }
    private func line(_ m: MemoItem) -> String { "\(m.author): \(m.text.replacingOccurrences(of: "\n", with: " ").prefix(70))" }
    private func reply(_ t: MemoThread) { write(.reply(t.id), MemoWriter(title: "답글", quote: t.items.last.map(line) ?? "")) }
    private func editItem(_ t: MemoThread, _ m: MemoItem) { write(.edit(t.id, m.id), MemoWriter(title: "메모 고치기", quote: m.author, text: m.text)) }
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
            m.id == t.items[0].id ? self.askDelete(t) : { _ = self.attemptMemo("delete") { try self.memoDelete(t.id, m.id) } }()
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

    // MARK: 인쇄

    /// 인쇄할 것을 내놓는다. 지금 인쇄할 수 없으면 까닭을 알리고 nil.
    func printSource() -> PrintSource? { nil }
    func printDocument() {
        guard presentedViewController == nil else { return }
        commitEditing()
        guard let s = printSource() else { return }
        present(PrintViewController(name: (ref.name as NSString).deletingPathExtension, source: s, memos: threads), animated: true)
    }
    var printTool: Tool { Tool(id: "print", icon: "ic.fl.print", title: "인쇄 (⌘/Ctrl+P)", run: { [weak self] in self?.printDocument() }) }

    // MARK: 저장

    private var copyName: String {
        let ext = AppProfile.current.keeps(ref.name) ? (ref.name as NSString).pathExtension : AppProfile.current.ext, base = (ref.name as NSString).deletingPathExtension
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
            items.append(("사본으로 저장", { self.write(to: l.sibling(self.copyName), replacing: self.copyName == l.name, askIfExists: true, then: then) }))
            if AppProfile.current.keeps(l.name) { items.append(("원본에 덮어쓰기", { self.write(to: l, replacing: true, then: then) })) }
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
            let own = AppProfile.current.keeps(self.ref.name) ? (self.ref.name as NSString).pathExtension : AppProfile.current.ext
            if AppProfile.current.opens.contains((n as NSString).pathExtension.lowercased()) { n = (n as NSString).deletingPathExtension }
            if (n as NSString).pathExtension.lowercased() != own.lowercased() { n += "." + own }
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

    // MARK: 모든 기능

    /// 앱마다의 묶음. 파일·검토는 여기서 붙인다.
    var commands: [CommandGroup] { [] }
    /// 파일 묶음에 더할 것(내보내기 형식 등).
    var exports: [(title: String, ext: String, make: () throws -> Data)] { [] }
    var docInfo: DocInfo? { get { nil } set {} }
    /// 개인 정보·메모를 살펴 지운다. 앱마다 할 수 있는 것(이름, 몇 개, 지우기).
    var inspections: [(title: String, count: Int, clear: () -> Void)] { [] }
    var allTool: Tool { Tool(id: "all", icon: "ic.ap.menu", title: "모든 기능 (F8)", run: { [weak self] in self?.showCommands() }) }

    var commandGroups: [CommandGroup] { [fileGroup] + commands + [reviewGroup] }
    /// ‘모든 기능’을 열 때 고치던 글을 끝내지 않을까(고른 글에 바로 적용하려고).
    var keepsEditing: Bool { false }
    /// 지금 F4 를 문서가 쓰나(엑셀 수식의 $ 붙이기).
    var wantsF4: Bool { false }
    // 시험 연결에서 쓰는 것: 앱마다 자리의 뜻이 다르다(칸 주소·문단 번호·쪽/개체).
    var testBusy: Bool { false }
    func testGo(_ place: String) -> Bool { false }
    func testValue(_ place: String) -> String? { nil }

    /// ‘모든 기능’의 한 묶음을 작은 메뉴로.
    /// usable = 지금 쓸 수 있는 것만(표 위에서 차트 기능까지 흐리게 늘어놓지 않는다).
    func submenu(_ group: String, usable: Bool = false) {
        guard let g = commandGroups.first(where: { $0.title == group }) else { return }
        popMenu(group, nil, g.items.filter { !usable || $0.enabled }.map { c in MenuItem(c.title, hint: String(c.hint.prefix(24)), enabled: c.enabled, on: c.on, c.run) })
    }
    func runCommand(_ group: String, _ name: String) { commandGroups.first { $0.title == group }?.items.first { $0.title == name && $0.enabled }?.run() }
    func showCommands() {
        guard presentedViewController == nil else { return }
        if !keepsEditing { commitEditing() }; setTools(false)
        present(AllMenu(commandGroups), animated: false)
    }
    private var fileGroup: CommandGroup {
        var l = [Command("저장", hint: "⌘/Ctrl+S") { self.save() }, Command("다른 이름·다른 곳에 저장", hint: "⇧⌘/Ctrl+S") { self.chooseSave() }, Command("인쇄", hint: "⌘/Ctrl+P") { self.printDocument() },
                 Command("PDF 로 내보내기") { self.exportPDF() }]
        l += exports.map { e in Command(e.title) { self.export(ext: e.ext, e.make) } }
        if docInfo != nil { l.append(Command("문서 정보") { self.editInfo() }) }
        l.append(Command("문서 검사(개인 정보·메모)") { self.inspect() })
        l += [Command("도움말·단축키", hint: "F1") { self.showHelp() }, Command("닫기", hint: "⌘/Ctrl+W") { self.askClose() }]
        return CommandGroup(title: "파일", icon: "ic.fl.save", items: l)
    }
    private var reviewGroup: CommandGroup {
        CommandGroup(title: "검토", icon: "ic.rv.memos", items: [Command("메모 달기", hint: "Shift+F2") { self.composeMemo() }, Command(memosShown ? "메모 목록 감추기" : "메모 목록 보기", on: memosShown, hint: "F4") { self.showMemos(!self.memosShown) }] + reviewCommands)
    }
    var reviewCommands: [Command] { [] }

    private func exportPDF() {
        commitEditing()
        guard let s = printSource() else { return }
        let paper = s.wanted.flatMap { w in PrintPaper.common.compactMap { PrintPaper(id: $0) }.first { $0.matches(Double(w.width), Double(w.height)) } } ?? .a4
        let plan = s.plan(paper), name = (ref.name as NSString).deletingPathExtension
        export(ext: "pdf") { try PrintRenderer.pdfData(plan(), name: name) }
    }
    /// 만들어서 고른 곳에 쓴다. 편집 중인 문서의 저장 자리는 바뀌지 않는다.
    func export(ext: String, _ make: @escaping () throws -> Data) {
        commitEditing()
        let store = FileStore.shared, base = (ref.name as NSString).deletingPathExtension
        func go(_ folder: FileLocation) {
            ask("내보낼 이름", fields: [("이름", "\(base).\(ext)", false)], ok: "내보내기") { v in
                var n = v[0].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "_")
                guard !n.isEmpty else { return }
                if (n as NSString).pathExtension.lowercased() != ext { n += "." + ext }
                self.toast("만드는 중…", hold: true)
                PrintRenderer.queue.async {
                    let r = Result { try make() }
                    DispatchQueue.main.async {
                        switch r {
                        case .failure(let e): self.toast("내보내지 못했습니다"); self.message("내보내지 못했습니다", e.localizedDescription); DiagLog.error(.save, "export failed", error: e, detail: "ext=\(ext)")
                        case .success(let d): self.put(d, folder.sibling(n), replacing: false)
                        }
                    }
                }
            }
        }
        var l: [(String, () -> Void)] = [("이 기기", { go(.local(path: store.folder + "/x")) })]
        if let at = ref.location, at.isRemote { l.insert(("이 문서가 있는 폴더", { go(at) }), at: 0) }
        for s in store.servers where ref.location?.serverID != s.id { l.append(("\(s.displayName) (\(s.kind.label))", { go(.remote(server: s.id, path: WebDAVClient.child(s.rootPath, "x"))) })) }
        l.count == 1 ? l[0].1() : choose("어디에 내보낼까요?", nil, l)
    }
    private func put(_ d: Data, _ l: FileLocation, replacing: Bool) {
        toast("내보내는 중…", hold: true)
        FileStore.shared.write(d, to: l, replacing: replacing) { r in
            switch r {
            case .success: self.toast("내보냈습니다 — \(l.name)"); DiagLog.info(.save, "exported", detail: "name=\(l.name) bytes=\(d.count)")
            case .failure(let e):
                if !replacing, e.localizedDescription.contains("같은 이름") { self.toast("같은 이름이 있습니다"); return self.choose("\(l.name) 이(가) 이미 있습니다", nil, [("덮어쓰기 (.bak 남김)", { self.put(d, l, replacing: true) })]) }
                self.toast("내보내지 못했습니다"); self.message("내보내지 못했습니다", e.localizedDescription)
            }
        }
    }
    private func editInfo() {
        guard var i = docInfo else { return }
        ask("문서 정보", "제목 · 주제 · 만든 이 · 열쇳말 · 설명 · 마지막 저장", fields: DocInfo.keys.map { ($0.1, i.values[$0.0] ?? "", false) }) { v in
            for (k, x) in zip(DocInfo.keys, v) { i.values[k.0] = x.trimmingCharacters(in: .whitespaces) }
            if i != self.docInfo { self.docInfo = i; self.refresh(); self.toast("문서 정보를 바꿨습니다") }
        }
    }
    private func inspect() {
        commitEditing()
        var l = inspections
        if var i = docInfo {
            let n = i.values.values.filter { !$0.isEmpty }.count
            l.append(("문서 정보(만든 이 등)", n, { i.values = i.values.mapValues { _ in "" }; self.docInfo = i }))
        }
        let found = l.filter { $0.count > 0 }
        guard !found.isEmpty else { return message("문서 검사", "남에게 보내기 전에 지울 만한 것이 없습니다.") }
        choose("문서 검사", "고르면 지웁니다. 되돌리기로 살릴 수 있습니다.", found.map { f in ("\(f.title) — \(f.count)개 지우기", { f.clear(); self.refresh(); self.toast("지웠습니다") }) })
    }
    /// 이 기기나 연결에서 파일(그림)을 고른다.
    func pickFile(_ exts: [String], _ done: @escaping (Data, String) -> Void) {
        commitEditing()
        func go(_ v: FileBrowserViewController) { v.pick = (exts, done); navigationController?.pushViewController(v, animated: true) }
        let store = FileStore.shared
        let l: [(String, () -> Void)] = [("이 기기", { go(FileBrowserViewController(local: store.folder)) })] + store.servers.map { s in ("\(s.displayName) (\(s.kind.label))", { go(FileBrowserViewController(server: s, path: UserDefaults.standard.string(forKey: "files.last." + s.id.uuidString).flatMap { $0.hasPrefix(s.rootPath) ? $0 : nil } ?? s.rootPath)) }) }
        l.count == 1 ? l[0].1() : choose("어디에서 가져올까요?", nil, l)
    }
    /// 그림을 골라 오피스가 읽는 형식(png·jpeg)과 크기로.
    func pickPicture(_ done: @escaping (_ data: Data, _ ext: String, _ size: CGSize, _ name: String) -> Void) {
        pickFile(["png", "jpg", "jpeg", "heic", "gif", "bmp", "tif", "tiff", "webp"]) { d, n in
            guard let i = UIImage(data: d) else { return self.message("그림을 읽지 못했습니다", n) }
            let e = (n as NSString).pathExtension.lowercased(), big = max(i.size.width, i.size.height) * i.scale > 4000
            var data = d, ext = e == "jpg" ? "jpeg" : e
            if big || !["png", "jpeg"].contains(ext) || (ext == "jpeg" && i.imageOrientation != .up) {
                let k = min(1, 4000 / (max(i.size.width, i.size.height) * i.scale)), f = UIGraphicsImageRendererFormat(); f.scale = 1
                let s = CGSize(width: (i.size.width * i.scale * k).rounded(), height: (i.size.height * i.scale * k).rounded())
                let r = UIGraphicsImageRenderer(size: s, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: s)) }
                let clear = ["png", "gif", "webp"].contains(e)
                guard let x = clear ? r.pngData() : r.jpegData(compressionQuality: 0.9) else { return self.message("그림을 바꾸지 못했습니다") }
                data = x; ext = clear ? "png" : "jpeg"
            }
            // 96dpi 로 본 크기(pt).
            done(data, ext, CGSize(width: i.size.width * i.scale * 0.75, height: i.size.height * i.scale * 0.75), n)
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
        if let w = panel.writer, w.hasDraft {
            choose("쓰던 메모가 있습니다", String(w.text.prefix(80)), [("메모를 남기고 닫기", { self.finishMemo(w.text) { self.askClose() } }), ("메모를 버리고 닫기", { self.closeWriter(); self.askClose() })], cancel: "계속 쓰기")
            return
        }
        let leave = { self.clearRecovery(); DiagLog.info(.ui, "screen leave", detail: "screen=editor dirty=\(self.isDirty ? 1 : 0)"); _ = self.navigationController?.popToRootViewController(animated: true) }
        guard isDirty else { return leave() }
        choose("저장하지 않은 내용이 있습니다", ref.name, [("저장하고 닫기", { self.saveTarget == nil ? self.chooseSave(then: leave) : self.write(to: self.saveTarget!, replacing: self.saveReplaces, then: leave) }),
                                                   ("저장하지 않고 닫기", leave)], cancel: "계속 편집")
    }

    /// 리모컨만 있을 때 글 넣기: 시스템 입력 창.
    func typeWithSystemKeyboard(_ title: String, initial: String = "", _ done: @escaping (String) -> Void) {
        askSystem(title, "블루투스 키보드가 있으면 문서에 바로 칠 수 있습니다.", fields: [("내용", initial, false)]) { done($0.first ?? "") }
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

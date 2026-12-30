import UIKit

/// 시험 운전. 실행 인자 `-autopilot "명령;명령;…"` 이 있을 때만 돈다(평소에는 아무 일도 하지 않는다).
///
/// 시뮬레이터에는 블루투스 키보드·마우스가 없다. 그래서 진짜 입력이 들어오는 바로 그 문(KeyRouter·PointerController)에
/// 같은 신호를 넣어, 키보드·마우스 경로 전체를 시험한다.
enum Autopilot {
    private static var steps: [String] = [], results: [String] = []
    private static let dir: URL = {
        let u = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory).appendingPathComponent("autopilot")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func startIfAsked() {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-autopilot"), a.indices.contains(i + 1) else { return }
        steps = a[i + 1].components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        DiagLog.info(.lifecycle, "autopilot", detail: "steps=\(steps.count)")
        after(2) { next(0) }
    }
    // MARK: 시험 연결(TestPort)에서 부르는 것

    private static var done: (([String]) -> Void)?
    static var running: Bool { done != nil }
    static var editor: EditorViewController? {
        ((FocusDriver.shared.keyWindow?.rootViewController as? UINavigationController)?.viewControllers.last { $0 is EditorViewController }) as? EditorViewController
    }
    /// 명령들을 차례로 하고 결과를 준다. 하나라도 틀리면 거기서 멈춘다.
    static func run(_ s: [String], _ f: @escaping ([String]) -> Void) { steps = s; results = []; done = f; next(0) }
    /// 시뮬레이터 시험이면 그때의 화면을 남긴다(기기에서는 남기지 않는다).
    private static func keep(_ n: String) {
        guard ProcessInfo.processInfo.arguments.contains("-testport") else { return }
        try? picture()?.write(to: dir.appendingPathComponent(n.replacingOccurrences(of: "/", with: "·") + ".jpg"))
    }
    private static var fails = 0
    private static func finish() { if results.last?.hasPrefix("FAIL") == true { fails += 1; keep("FAIL-\(fails)") }; let f = done; done = nil; f?(results) }
    /// 떠 있는 것을 모두 닫고 새 문서를 연다. 앞 문서는 저장하지 않는다.
    static func open(_ d: Data, name: String, _ f: @escaping (Bool, String) -> Void) {
        guard !running, let nav = FocusDriver.shared.keyWindow?.rootViewController as? UINavigationController else { return f(false, "시험이 돌고 있습니다") }
        nav.dismiss(animated: false); nav.popToRootViewController(animated: false)
        let end = Date().addingTimeInterval(40)
        func look() {
            if let e = editor, e.viewIfLoaded?.window != nil, !e.testBusy, nav.transitionCoordinator == nil { return after(0.4) { f(true, name) } }
            if let a = FocusDriver.shared.topController as? UIAlertController { return f(false, a.message ?? a.title ?? "") }
            if FocusDriver.shared.topController is PopMenu { return f(false, texts().suffix(3).joined(separator: " ")) }
            Date() > end ? f(false, "40초 안에 열리지 않음") : after(0.2) { look() }
        }
        after(0.3) { DocumentOpener.show(d, DocumentRef(location: nil, name: name), from: nav.topViewController ?? nav); after(0.3) { look() } }
    }
    static func picture() -> Data? {
        guard let w = FocusDriver.shared.keyWindow else { return nil }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: w.bounds.size, format: f).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }.jpegData(compressionQuality: 0.75)
    }
    /// 문서가 바뀐 뒤의 계산·그리기가 끝날 때까지.
    private static func settle(_ d: Double, _ i: Int) {
        let end = Date().addingTimeInterval(30)
        func look() { editor?.testBusy == true && Date() < end ? after(0.15) { look() } : after(0.1) { next(i + 1) } }
        after(d) { look() }
    }
    /// 저장될 파일의 부분들에서 글을 찾는다.
    private static func parts(_ name: String) -> String? {
        guard let e = editor else { return nil }
        e.commitEditing()
        guard let d = try? e.saveJob()().data, let z = try? ZipArchive(data: d) else { return nil }
        let l = z.names.filter { $0.contains(name) }
        return l.isEmpty ? nil : l.compactMap { try? z.read($0) }.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
    }

    private static func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
    private static func note(_ ok: Bool, _ s: String) {
        results.append((ok ? "PASS " : "FAIL ") + s)
        DiagLog.info(.lifecycle, "autopilot step", detail: "n=\(results.count) \(ok ? "PASS" : "FAIL") \(s)")
        try? results.joined(separator: "\n").write(to: dir.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
    }
    private static func next(_ i: Int) {
        if done != nil, i >= steps.count || results.last?.hasPrefix("FAIL") == true { return finish() }
        guard i < steps.count else { note(true, "끝까지 옴 \(i)단계"); try? Data().write(to: dir.appendingPathComponent("done")); return }
        let s = steps[i], cut = s.firstIndex(of: " ")
        let cmd = cut.map { String(s[..<$0]) } ?? s, arg = cut.map { String(s[s.index(after: $0)...]) } ?? ""
        let go = { (d: Double) in settle(d, i) }
        let nums = arg.split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        switch cmd {
        case "wait": go(Double(arg) ?? 1)
        case "key": for k in arg.split(separator: " ") { press(String(k)) }; go(0.25)
        case "type": for c in arg { type(c) }; go(0.3)
        case "click" where nums.count >= 2: click(nums, .left); go(0.6)
        case "rclick" where nums.count >= 2: click(nums, .right); go(0.6)
        // rmenu [자리] — 고치던 자리(또는 앱이 아는 자리: 행:3, 탭:2, 빈곳 …)에서 마우스 오른쪽 단추를 누른다.
        case "rmenu":
            poll({ FocusDriver.shared.keyWindow?.rootViewController?.presentedViewController == nil }) { _ in
                guard let e = editor, let p = arg.isEmpty ? e.popAnchor.map({ CGPoint(x: $0.midX, y: $0.midY) }) : e.testPoint(arg) else { note(false, s + " — 자리를 모름"); return go(0.1) }
                click([p.x, p.y], .right); note(FocusDriver.shared.topController is PopMenu, s + " → \(Int(p.x)),\(Int(p.y))"); go(0.3)
            }
        // menu 이름/이름/-이름 — 떠 있는 작은 메뉴의 줄이 꼭 이것뿐이다(- = 흐림). 화면의 절반을 넘게 가려도 실패.
        case "menu":
            guard let m = FocusDriver.shared.topController as? PopMenu else { note(false, s + " — 메뉴 없음"); go(0.1); break }
            let have = m.rows.map { ($0.isEnabled ? "" : "-") + $0.item.title }, want = arg.isEmpty ? have : arg.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            note(have == want && m.cover < 0.5, "\(cmd) \(have.count)줄, 화면의 \(Int(m.cover * 100))%" + (have == want ? "" : " — 실제 " + have.joined(separator: "/"))); go(0.1)
        // rfield 번호 — 떠 있는 입력 창의 칸에서 오른쪽 단추.
        case "rfield":
            guard let b = FocusDriver.shared.topController as? AskBox, let p = b.point(Int(arg) ?? 0) else { note(false, s + " — 입력 칸 없음"); go(0.1); break }
            click([p.x, p.y], .right); go(0.4)
        case "dclick" where nums.count >= 2: click(nums, .left); click(nums, .left); go(0.6)
        case "drag" where nums.count >= 4:
            PointerController.shared.simulate(move: CGPoint(x: nums[0], y: nums[1])); PointerController.shared.simulate(buttons: .left)
            for k in 1...12 { PointerController.shared.simulate(move: CGPoint(x: nums[0] + (nums[2] - nums[0]) * CGFloat(k) / 12, y: nums[1] + (nums[3] - nums[1]) * CGFloat(k) / 12)) }
            PointerController.shared.simulate(buttons: []); go(0.6)
        case "wheel" where nums.count >= 3: PointerController.shared.simulate(move: CGPoint(x: nums[1], y: nums[2])); PointerController.shared.simulate(wheel: Int(nums[0])); go(0.5)
        // 리모컨 포인터: 가짜 터치·누름을 AppApplication.sendEvent(진짜가 들어오는 문)에 넣는다.
        case "swipe" where nums.count >= 2: FakeRemote.swipe(nums[0], nums[1]); go(0.4)
        case "point" where nums.count >= 2: point(CGPoint(x: nums[0], y: nums[1]), s, go)
        case "pointto":
            var at: CGPoint?
            if let v = named(arg), let w = v.window {
                let r = FocusDriver.shared.visibleFrame(of: v, in: w)
                if !r.isNull, !r.isEmpty { at = CGPoint(x: r.midX, y: r.midY) }
            }
            point(at, s, go)
        case "pclick": FakeRemote.press(.began); FakeRemote.press(.ended); go(0.7)
        case "pdouble": for _ in 0..<2 { FakeRemote.press(.began); FakeRemote.press(.ended) }; go(0.7)
        case "phold": FakeRemote.press(.began); after(0.9) { FakeRemote.press(.ended); go(0.6) }
        case "pdrag" where nums.count >= 2:
            FakeRemote.press(.began); FakeRemote.swipe(nums[0], nums[1]); FakeRemote.press(.ended); go(0.7)
        case "pointer": note(RemotePointer.shared.active == (arg == "on"), s); go(0.1)
        case "field":
            // field 번호 글 — 떠 있는 입력 창의 칸을 채운다.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            func fill(_ left: Int) {
                if let ac = FocusDriver.shared.topController as? UIAlertController, let n = Int(p[0]), let t = ac.textFields, t.indices.contains(n) { t[n].text = p.count > 1 ? p[1] : ""; note(true, s); go(0.2) }
                else if let b = FocusDriver.shared.topController as? AskBox, let n = Int(p[0]) { note(b.fill(n, p.count > 1 ? p[1] : ""), s); go(0.2) }
                else if left > 0 { after(0.3) { fill(left - 1) } } else { note(false, s + " — 입력 칸 없음"); go(0.2) }
            }
            fill(15)
        case "tap":
            // 창이 뜨는 데 걸리는 시간은 기기마다 다르다: 4초까지 기다려 본다.
            let end = Date().addingTimeInterval(4)
            let ac = FocusDriver.shared.topController as? UIAlertController
            // 알림창의 일은 창이 다 닫힌 뒤에 돈다. 그때까지 기다린다.
            func closed(_ n: Int) { if n > 0, ac?.presentingViewController != nil { after(0.2) { closed(n - 1) } } else { go(0.7) } }
            func again() { if tap(arg) { note(true, s); closed(20) } else if Date() < end { after(0.3) { again() } } else { note(false, s + " — 없음. 화면: " + String(texts().joined(separator: " | ").prefix(400))); go(0.1) } }
            again()
        // maybe 이름 — 있으면 누르고 없으면 넘어간다(서버를 등록해 두면 "어디에?"를 먼저 묻는 것처럼 사람마다 다른 창).
        case "maybe":
            let end = Date().addingTimeInterval(1.6)
            func again() { if tap(arg) { go(1) } else if Date() < end { after(0.3) { again() } } else { go(0.1) } }
            again()
        // do 묶음/명령 — ‘모든 기능’의 명령을 바로. 없거나 꺼져 있으면 실패.
        case "do":
            let p = arg.split(separator: "/", maxSplits: 1).map(String.init)
            func find() -> Command? { guard p.count == 2, let g = editor?.commandGroups.filter({ $0.title == p[0] }).flatMap(\.items) else { return nil }; return g.first { $0.title == p[1] } ?? g.first { $0.title.hasPrefix(p[1]) } }
            // 앞의 입력 창이 닫히고 그 일이 끝나기를 기다려 본다.
            poll({ find()?.enabled == true }) { ok in
                let c = find(); note(ok, s + (c == nil ? " — 없는 명령" : ok ? "" : " — 지금 쓸 수 없음")); if ok { c?.run() }; go(0.6)
            }
        // at 자리 — 칸 주소, 문단 번호, 쪽/개체처럼 앱마다 뜻이 다르다.
        case "at": poll({ FocusDriver.shared.keyWindow?.rootViewController?.presentedViewController == nil }) { _ in editor?.commitEditing(); note(editor?.testGo(arg) == true, s); go(0.2) }
        // is 자리 = 값
        case "is":
            let k = arg.range(of: " ="), a = k.map { String(arg[..<$0.lowerBound]) } ?? arg, want = k.map { arg[$0.upperBound...].trimmingCharacters(in: .whitespaces) } ?? ""
            func now() -> String? { editor?.testValue(a)?.trimmingCharacters(in: .whitespaces) }
            poll({ now() == want }) { ok in note(ok, s + " — 실제 " + (now() ?? "없음")); go(0.05) }
        // xml 부분이름 글 — 저장될 파일의 그 부분에 이 글이 들어 있다 / 없다
        case "xml", "noxml":
            let k = arg.firstIndex(of: " ") ?? arg.endIndex, n = String(arg[..<k]), t = String(arg[k...].dropFirst())
            poll({ let x = parts(n); return cmd == "noxml" ? x?.contains(t) != true : x?.contains(t) == true }) { ok in note(ok, s + (parts(n) == nil ? " — 그런 부분 없음" : "")); go(0.05) }
        case "clear": while let p = FocusDriver.shared.keyWindow?.rootViewController?.presentedViewController, !p.isBeingDismissed { p.dismiss(animated: false); break }; go(0.4)
        case "expect", "until":
            waitFor(arg, cmd == "until" ? 25 : 5) { ok in note(ok, s + (ok ? "" : " — 화면: " + String(texts().joined(separator: " | ").prefix(500)))); go(0.1) }
        case "absent": let t = texts(); note(!t.contains { $0.contains(arg) }, s); go(0.1)
        // burst 이름 개수 간격 — 움직이는 도중을 앱이 스스로 잇달아 찍는다(밖에서 찍으면 화면이 멈출 때까지 기다린다).
        case "burst" where done == nil:
            let p = arg.split(separator: " ").map(String.init), n = p.count > 1 ? Int(p[1]) ?? 6 : 6, d = p.count > 2 ? Double(p[2]) ?? 0.2 : 0.2
            func one(_ k: Int) { if k >= n { return go(0.1) }; try? picture()?.write(to: dir.appendingPathComponent("\(p.first ?? "burst")-\(String(format: "%02d", k)).jpg")); after(d) { one(k + 1) } }
            one(0)
        case "burst": go(0.1)
        case "shot" where done != nil: keep(arg); go(0.1)
        case "shot":
            let req = dir.appendingPathComponent(arg + ".req")
            try? Data().write(to: req)
            func seen(_ n: Int) { if !FileManager.default.fileExists(atPath: req.path) || n > 240 { next(i + 1) } else { after(0.25) { seen(n + 1) } } }
            after(0.5) { seen(0) }
        default: note(false, "모르는 명령 \(s)"); go(0)
        }
    }
    /// 3초까지 되풀이해 본다. 창이 닫힌 뒤에야 끝나는 일이 있다.
    private static func poll(_ ok: @escaping () -> Bool, _ done: @escaping (Bool) -> Void) {
        let end = Date().addingTimeInterval(3)
        func look() { if ok() { done(true) } else if Date() > end { done(false) } else { after(0.35) { look() } } }
        look()
    }
    private static func waitFor(_ t: String, _ limit: Double, _ done: @escaping (Bool) -> Void) {
        let end = Date().addingTimeInterval(limit)
        func look() { if texts().contains(where: { $0.contains(t) }) { done(true) } else if Date() > end { done(false) } else { after(0.3) { look() } } }
        look()
    }

    private static let names: [String: Int] = ["up": HIDKey.up, "down": HIDKey.down, "left": HIDKey.left, "right": HIDKey.right, "enter": HIDKey.returnKey, "esc": HIDKey.escape,
        "back": HIDKey.backspace, "del": HIDKey.deleteForward, "tab": HIDKey.tab, "home": HIDKey.home, "end": HIDKey.end, "pgup": HIDKey.pageUp, "pgdn": HIDKey.pageDown,
        "f1": HIDKey.f1, "f2": HIDKey.f2, "f3": HIDKey.f3, "f4": HIDKey.f4, "f5": HIDKey.f5, "f8": HIDKey.f8, "f9": HIDKey.f9, "f10": HIDKey.f10, "han": HIDKey.lang1, "space": HIDKey.space,
        "hanja": HIDKey.lang2, "caps": HIDKey.capsLock, "lctrl": 224, "lshift": 225, "ralt": HIDKey.rightAlt, "rctrl": 228]
    private static func press(_ spec: String) {
        var m: UIKeyModifierFlags = [], parts = spec.components(separatedBy: "+")
        let last = parts.removeLast()
        for p in parts { m.formUnion(p == "ctrl" ? .control : p == "cmd" ? .command : p == "shift" ? .shift : .alternate) }
        guard let code = names[last] ?? (last.count == 1 ? last.first.flatMap({ code(for: $0)?.0 }) : nil) else { return note(false, "모르는 키 \(spec)") }
        send(code, m)
    }
    private static func send(_ code: Int, _ m: UIKeyModifierFlags) {
        _ = KeyRouter.shared.sink?(.gcKeyboard, code, m, true); _ = KeyRouter.shared.sink?(.gcKeyboard, code, m, false)
    }
    private static func code(for c: Character) -> (Int, Bool)? {
        for shift in [false, true] { for k in 0x04...0x38 where LatinKeyMap.latin(code: k, shift: shift) == String(c) { return (k, shift) } }
        return nil
    }
    private static func type(_ c: Character) {
        guard let (k, s) = code(for: c) else { return note(false, "칠 수 없는 글자 \(c)") }
        send(k, s ? .shift : [])
    }
    private static func click(_ n: [CGFloat], _ b: X1Buttons) {
        PointerController.shared.simulate(move: CGPoint(x: n[0], y: n[1])); PointerController.shared.simulate(buttons: b); PointerController.shared.simulate(buttons: [])
    }

    /// 이름이 같은 단추(또는 알림창 항목·표 줄)를 누른다.
    private static func tap(_ name: String) -> Bool {
        guard let top = FocusDriver.shared.topController else { return false }
        if let ac = top as? UIAlertController {
            guard let a = ac.actions.first(where: { ($0.title ?? "").hasPrefix(name) }) else { return false }
            FocusDriver.shared.trigger(a, in: ac); return true
        }
        if let m = top as? PopMenu, name == "취소", named(name) == nil { m.cancel(); return true }
        guard let v = named(name) else { return false }
        if let c = v as? UIControl { c.sendActions(for: .primaryActionTriggered); return true }
        if let c = v as? UITableViewCell, let t = c.enclosing(UITableView.self), let i = t.indexPath(for: c) { t.delegate?.tableView?(t, didSelectRowAt: i); return true }
        return false
    }
    /// 이름(글)이 그렇게 시작하는 보이는 단추·줄·알림창 항목.
    private static func named(_ name: String) -> UIView? {
        guard let top = FocusDriver.shared.topController else { return nil }
        func label(_ v: UIView) -> Bool {
            if (v.accessibilityLabel ?? "").hasPrefix(name) { return true }
            return top is UIAlertController && (((v as? UILabel)?.text ?? "").hasPrefix(name) || v.subviews.contains(where: label))
        }
        func find(_ v: UIView) -> UIView? {
            if v.isHidden || v.alpha < 0.01 { return nil }
            if v.canBecomeFocused, label(v) { return v }
            for s in v.subviews { if let r = find(s) { return r } }
            return nil
        }
        return find(top.view)
    }
    /// 포인터가 그 자리에 갈 때까지 조금씩 쓴다.
    private static func point(_ to: CGPoint?, _ s: String, _ go: @escaping (Double) -> Void) {
        guard let to else { note(false, s + " — 없음"); return go(0.1) }
        FakeRemote.swipe(0, 40)
        for _ in 0..<40 {
            let p = PointerController.shared.position, d = CGPoint(x: to.x - p.x, y: to.y - p.y)
            if hypot(d.x, d.y) < 4 { break }
            FakeRemote.swipe(d.x, d.y)
        }
        let p = PointerController.shared.position
        note(RemotePointer.shared.active && hypot(to.x - p.x, to.y - p.y) < 12, "\(s) → \(Int(p.x)),\(Int(p.y))")
        go(0.5)
    }
    static func texts() -> [String] {
        var out: [String] = []
        func walk(_ v: UIView) {
            if v.isHidden || v.alpha < 0.01 { return }
            if let l = v as? UILabel, let t = l.text { out.append(t) }
            if let p = v as? AutopilotReadable { out.append(p.autopilotText) }
            v.subviews.forEach(walk)
        }
        FocusDriver.shared.keyWindow.map(walk)
        return out
    }
}
/// 시험 운전용 가짜 리모컨. UIKit 이 리모컨 신호로 만드는 것과 같은 모양의 사건을 앱의 입구에 넣는다.
enum FakeRemote {
    private final class Touch: UITouch {
        var at = CGPoint.zero, now = UITouch.Phase.began
        override var type: UITouch.TouchType { .indirect }
        override var phase: UITouch.Phase { now }
        override func location(in view: UIView?) -> CGPoint { at }
    }
    private final class Touches: UIEvent {
        var all: Set<UITouch> = []
        override var type: UIEvent.EventType { .touches }
        override var allTouches: Set<UITouch>? { all }
    }
    private final class Press: UIPress {
        var now = UIPress.Phase.began
        override var type: UIPress.PressType { .select }
        override var phase: UIPress.Phase { now }
        override var key: UIKey? { nil }
    }
    private final class Presses: UIPressesEvent {
        var all: Set<UIPress> = []
        override var type: UIEvent.EventType { .presses }
        override var allPresses: Set<UIPress> { all }
    }
    private static var held: Press?
    /// 터치판 한가운데서 (dx, dy) 만큼 한 번 쓴다.
    static func swipe(_ dx: CGFloat, _ dy: CGFloat) {
        guard RemotePointer.shared.enabled else { return }      // 꺼져 있으면 가짜 사건이 UIKit 으로 들어간다
        let t = Touch(), e = Touches(), n = max(2, Int(hypot(dx, dy) / 12))
        e.all = [t]
        for i in 0...n {
            t.now = i == 0 ? .began : .moved
            t.at = CGPoint(x: 960 + dx * CGFloat(i) / CGFloat(n), y: 540 + dy * CGFloat(i) / CGFloat(n))
            UIApplication.shared.sendEvent(e)
        }
        t.now = .ended
        UIApplication.shared.sendEvent(e)
    }
    static func press(_ phase: UIPress.Phase) {
        if phase == .began {
            guard RemotePointer.shared.active else { return }
            held = Press()
        }
        guard let p = held else { return }
        p.now = phase
        let e = Presses()
        e.all = [p]
        UIApplication.shared.sendEvent(e)
        if phase == .ended { held = nil }
    }
}

/// 글을 직접 그리는 화면이 시험 운전에 내용을 알려 준다.
protocol AutopilotReadable { var autopilotText: String { get } }
extension FlowView: AutopilotReadable {
    var autopilotText: String { layout.frames.prefix(400).map(\.para.string).joined(separator: "\n") }
}

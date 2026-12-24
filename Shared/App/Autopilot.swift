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
    private static func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
    private static func note(_ ok: Bool, _ s: String) {
        results.append((ok ? "PASS " : "FAIL ") + s)
        DiagLog.info(.lifecycle, "autopilot step", detail: "n=\(results.count) \(ok ? "PASS" : "FAIL") \(s)")
        try? results.joined(separator: "\n").write(to: dir.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
    }
    private static func next(_ i: Int) {
        guard i < steps.count else { note(true, "끝까지 옴 \(i)단계"); try? Data().write(to: dir.appendingPathComponent("done")); return }
        let s = steps[i], cut = s.firstIndex(of: " ")
        let cmd = cut.map { String(s[..<$0]) } ?? s, arg = cut.map { String(s[s.index(after: $0)...]) } ?? ""
        let go = { (d: Double) in after(d) { next(i + 1) } }
        let nums = arg.split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        switch cmd {
        case "wait": go(Double(arg) ?? 1)
        case "key": for k in arg.split(separator: " ") { press(String(k)) }; go(0.25)
        case "type": for c in arg { type(c) }; go(0.3)
        case "click" where nums.count >= 2: click(nums, .left); go(0.6)
        case "rclick" where nums.count >= 2: click(nums, .right); go(0.6)
        case "dclick" where nums.count >= 2: click(nums, .left); click(nums, .left); go(0.6)
        case "drag" where nums.count >= 4:
            PointerController.shared.simulate(move: CGPoint(x: nums[0], y: nums[1])); PointerController.shared.simulate(buttons: .left)
            for k in 1...12 { PointerController.shared.simulate(move: CGPoint(x: nums[0] + (nums[2] - nums[0]) * CGFloat(k) / 12, y: nums[1] + (nums[3] - nums[1]) * CGFloat(k) / 12)) }
            PointerController.shared.simulate(buttons: []); go(0.6)
        case "wheel" where nums.count >= 3: PointerController.shared.simulate(move: CGPoint(x: nums[1], y: nums[2])); PointerController.shared.simulate(wheel: Int(nums[0])); go(0.5)
        case "field":
            // field 번호 글 — 떠 있는 입력 창의 칸을 채운다.
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            func fill(_ left: Int) {
                if let ac = FocusDriver.shared.topController as? UIAlertController, let n = Int(p[0]), let t = ac.textFields, t.indices.contains(n) { t[n].text = p.count > 1 ? p[1] : ""; note(true, s); go(0.2) }
                else if left > 0 { after(0.3) { fill(left - 1) } } else { note(false, s + " — 입력 칸 없음"); go(0.2) }
            }
            fill(15)
        case "tap": note(tap(arg), s); go(0.9)
        case "expect", "until":
            waitFor(arg, cmd == "until" ? 25 : 5) { ok in note(ok, s + (ok ? "" : " — 화면: " + String(texts().joined(separator: " | ").prefix(500)))); go(0.1) }
        case "absent": let t = texts(); note(!t.contains { $0.contains(arg) }, s); go(0.1)
        case "shot":
            let req = dir.appendingPathComponent(arg + ".req")
            try? Data().write(to: req)
            func poll(_ n: Int) { if !FileManager.default.fileExists(atPath: req.path) || n > 240 { next(i + 1) } else { after(0.25) { poll(n + 1) } } }
            after(0.5) { poll(0) }
        default: note(false, "모르는 명령 \(s)"); go(0)
        }
    }
    private static func waitFor(_ t: String, _ limit: Double, _ done: @escaping (Bool) -> Void) {
        let end = Date().addingTimeInterval(limit)
        func look() { if texts().contains(where: { $0.contains(t) }) { done(true) } else if Date() > end { done(false) } else { after(0.3) { look() } } }
        look()
    }

    private static let names: [String: Int] = ["up": HIDKey.up, "down": HIDKey.down, "left": HIDKey.left, "right": HIDKey.right, "enter": HIDKey.returnKey, "esc": HIDKey.escape,
        "back": HIDKey.backspace, "del": HIDKey.deleteForward, "tab": HIDKey.tab, "home": HIDKey.home, "end": HIDKey.end, "pgup": HIDKey.pageUp, "pgdn": HIDKey.pageDown,
        "f1": HIDKey.f1, "f2": HIDKey.f2, "f3": HIDKey.f3, "f4": HIDKey.f4, "f5": HIDKey.f5, "f10": HIDKey.f10, "han": HIDKey.lang1, "space": HIDKey.space]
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
        func find(_ v: UIView) -> UIView? {
            if v.isHidden || v.alpha < 0.01 { return nil }
            if v.canBecomeFocused, (v.accessibilityLabel ?? "").hasPrefix(name) { return v }
            for s in v.subviews { if let r = find(s) { return r } }
            return nil
        }
        guard let v = find(top.view) else { return false }
        if let c = v as? UIControl { c.sendActions(for: .primaryActionTriggered); return true }
        if let c = v as? UITableViewCell, let t = c.enclosing(UITableView.self), let i = t.indexPath(for: c) { t.delegate?.tableView?(t, didSelectRowAt: i); return true }
        return false
    }
    private static func texts() -> [String] {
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
/// 글을 직접 그리는 화면이 시험 운전에 내용을 알려 준다.
protocol AutopilotReadable { var autopilotText: String { get } }
extension FlowView: AutopilotReadable {
    var autopilotText: String { layout.frames.prefix(400).map(\.para.string).joined(separator: "\n") }
}

import UIKit

/// 첫 화면. 왼쪽은 앱의 얼굴(무늬), 오른쪽은 할 일 — 새 문서, 여는 곳, 최근 문서.
final class HomeViewController: UIViewController {
    private let list = UIStackView(), scroll = UIScrollView()
    private let store = FileStore.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        let app = AppProfile.current
        view.backgroundColor = Theme.shell
        let motif = MotifView(frame: .zero)
        let title = UILabel(), tag = UILabel(), foot = UILabel(), rule = UIView()
        title.text = app.title; title.font = Theme.font(112, .black); title.textColor = Theme.text
        tag.text = app.tagline; tag.font = Theme.font(28, .semibold); tag.textColor = Theme.text.withAlphaComponent(0.82); tag.numberOfLines = 0
        rule.backgroundColor = app.accent; rule.layer.cornerRadius = min(4, app.radius)
        foot.text = "\(app.name) \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")"
        foot.font = Theme.font(20, .semibold); foot.textColor = Theme.text.withAlphaComponent(0.6)
        list.axis = .vertical; list.spacing = 12
        for v in [motif, scroll] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        for v in [rule, title, tag, foot] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; motif.addSubview(v) }
        list.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(list); scroll.clipsToBounds = false
        NSLayoutConstraint.activate([
            motif.leadingAnchor.constraint(equalTo: view.leadingAnchor), motif.topAnchor.constraint(equalTo: view.topAnchor),
            motif.bottomAnchor.constraint(equalTo: view.bottomAnchor), motif.widthAnchor.constraint(equalToConstant: 720),
            rule.leadingAnchor.constraint(equalTo: motif.leadingAnchor, constant: 90), rule.widthAnchor.constraint(equalToConstant: 72), rule.heightAnchor.constraint(equalToConstant: 10),
            rule.bottomAnchor.constraint(equalTo: title.topAnchor, constant: -18),
            title.leadingAnchor.constraint(equalTo: rule.leadingAnchor), title.bottomAnchor.constraint(equalTo: tag.topAnchor, constant: -8),
            tag.leadingAnchor.constraint(equalTo: rule.leadingAnchor), tag.trailingAnchor.constraint(equalTo: motif.trailingAnchor, constant: -60),
            tag.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -40),
            foot.leadingAnchor.constraint(equalTo: rule.leadingAnchor), foot.bottomAnchor.constraint(equalTo: motif.bottomAnchor, constant: -70),
            scroll.leadingAnchor.constraint(equalTo: motif.trailingAnchor, constant: 70), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -80),
            scroll.topAnchor.constraint(equalTo: view.topAnchor, constant: 60), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50),
            list.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 10), list.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -20),
            list.leadingAnchor.constraint(equalTo: scroll.leadingAnchor), list.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            list.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        rebuild()
    }
    private var offered = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 처음 한 번: 키보드가 붙어 있으면 자판을 눌러 보게 한다.
        guard !offered, KeyRouter.shared.gcAvailable, KeyboardProfileStore.shared.profile == nil, !UserDefaults.standard.bool(forKey: "keyboard.setupOffered") else { return }
        offered = true; UserDefaults.standard.set(true, forKey: "keyboard.setupOffered")
        choose("키보드를 맞춰 둘까요?", "그대로 쓰셔도 됩니다. 단축키나 한/영 키가 다르게 들리면 바꾸고, 저장하기 전에 눌러 볼 수 있습니다. 나중에 '키보드 맞추기'에서도 할 수 있습니다.",
               [("지금 맞추기", { self.go(KeyboardSetupViewController()) })], cancel: "나중에")
    }

    private func section(_ t: String) {
        let l = UILabel(); l.text = t; l.font = Theme.font(24, .bold); l.textColor = Theme.dim
        if let last = list.arrangedSubviews.last { list.setCustomSpacing(28, after: last) }
        list.addArrangedSubview(l)
    }
    private func row(_ icon: String, _ t: String, _ d: String = "", _ f: @escaping () -> Void) { list.addArrangedSubview(RowButton(icon: icon, title: t, detail: d, action: f)) }

    private func rebuild() {
        for v in list.arrangedSubviews { v.removeFromSuperview() }
        for f in Recovery.files {
            row("ic.fl.recover", "복구: \(f.dropFirst(9))", "저장하지 못하고 꺼진 문서") { self.recover(f) }
        }
        row("ic.fl.new", "새 문서", ".\(AppProfile.current.ext)") { self.newDocument() }
        section("열기")
        row("ic.fl.open", "이 기기", store.folderIsShared ? "세 앱이 같이 쓰는 폴더" : "앱 안 폴더") { self.go(FileBrowserViewController(local: self.store.folder)) }
        for s in store.servers {
            row("ic.fl.cloud", s.displayName, s.kind.label) { self.openServer(s) }
        }
        row("ic.fl.import", "연결 추가", "WebDAV · FTP") { self.go(ServerFormViewController(server: nil)) }
        let recent = store.recents
        if !recent.isEmpty {
            section("최근 문서")
            for r in recent.prefix(6) { row("ic.fl.recent", r.ref.name, store.place(r.ref.location)) { DocumentOpener.open(r.ref, from: self) } }
        }
        section("설정")
        row("ic.rv.memos", "메모에 쓸 이름", MemoAuthor.name ?? "아직 없음") { MemoAuthor.ask(self) { _ in self.rebuild() } }
        row("ic.tl.keyboard", "키보드 맞추기", KeyboardProfileStore.shared.current.summary) { self.go(KeyboardSetupViewController()) }
        row("ic.ap.mouse", "마우스·리모컨 포인터", "리모컨 \(RemotePointer.shared.enabled ? "켬" : "끔") · 마우스 \(X1MouseController.shared.stateText)") { self.mouse() }
        row("ic.ap.help", "단축키와 도움말") { self.present(HelpViewController(), animated: true) }
        row("ic.ap.diag", "진단") { self.navigationController?.setNavigationBarHidden(false, animated: false); self.go(DiagScreenViewController()) }
    }
    private func go(_ v: UIViewController) { navigationController?.pushViewController(v, animated: true) }
    private func openServer(_ s: WebDAVServer) {
        let key = "files.last." + s.id.uuidString
        let last = UserDefaults.standard.string(forKey: key)
        go(FileBrowserViewController(server: s, path: last.flatMap { $0.hasPrefix(s.rootPath) ? $0 : nil } ?? s.rootPath))
    }
    private func newDocument() {
        let t = AppProfile.current.templates
        guard !t.isEmpty else { return blankDocument() }
        choose("새 문서", nil, [("빈 문서", { self.blankDocument() })] + t.map { n, make in (n, {
            do { DocumentOpener.show(try make(), DocumentRef(location: nil, name: "\(n).\(AppProfile.current.ext)"), from: self) } catch { self.message("새 문서를 만들지 못했습니다", error.localizedDescription) }
        }) })
    }
    private func blankDocument() {
        guard let u = Bundle.main.url(forResource: AppProfile.current.blank, withExtension: AppProfile.current.ext), let d = try? Data(contentsOf: u) else { return message("새 문서 본이 없습니다") }
        DocumentOpener.show(d, DocumentRef(location: nil, name: "새 \(AppProfile.current.title).\(AppProfile.current.ext)"), from: self)
    }
    private func recover(_ f: String) {
        choose("자동 저장본", String(f.dropFirst(9)), [("열기", {
            guard let d = try? Data(contentsOf: URL(fileURLWithPath: Recovery.folder + "/" + f)) else { return self.message("읽지 못했습니다") }
            DocumentOpener.show(d, DocumentRef(location: nil, name: "복구 " + String(f.dropFirst(9))), from: self) { try? FileManager.default.removeItem(atPath: Recovery.folder + "/" + f) }
        }), ("지우기", { try? FileManager.default.removeItem(atPath: Recovery.folder + "/" + f); self.rebuild() })])
    }
    private func mouse() {
        let m = X1MouseController.shared
        let r = RemotePointer.shared
        var l: [(String, () -> Void)] = [(r.enabled ? "리모컨 포인터 끄기" : "리모컨 포인터 켜기", { r.enabled.toggle(); self.rebuild(); self.mouse() })]
        if r.enabled { l += [("리모컨 포인터 빠르게", { r.speed += 0.2; self.mouse() }), ("리모컨 포인터 느리게", { r.speed -= 0.2; self.mouse() })] }
        l += [("마우스 빠르게", { m.speed += 0.1; self.mouse() }), ("마우스 느리게", { m.speed = max(0.1, m.speed - 0.1); self.mouse() })]
        choose("마우스·리모컨 포인터", "리모컨: \(r.summary)\n터치판을 쓸면 포인터가 나옵니다. 가운데 단추 = 누르기, 길게 = 메뉴, 누른 채 쓸기 = 끌기.\n마우스(중계기): \(m.stateText) · 속도 \(String(format: "%.1f", m.speed))", l, cancel: "닫기")
    }
}

/// 열기 — 받아 오고, 뒤에서 풀고, 편집 화면을 띄운다.
enum DocumentOpener {
    static func open(_ ref: DocumentRef, from vc: UIViewController) {
        guard let l = ref.location else { return }
        let trace = DiagLog.newTrace(), t = CACurrentMediaTime()
        let wait = LoadingViewController(ref.name)
        vc.present(wait, animated: false)
        FileStore.shared.read(l, progress: { wait.progress($0) }) { r in
            guard !wait.cancelled else { return }
            switch r {
            case .failure(let e):
                DiagLog.error(.storage, "open failed", traceId: trace, error: e, detail: "remote=\(l.isRemote ? 1 : 0)")
                wait.dismiss(animated: false) { vc.message("열지 못했습니다", e.localizedDescription) }
            case .success(let d):
                DiagLog.info(.storage, "read", traceId: trace, detail: "bytes=\(d.count) ms=\(Int((CACurrentMediaTime() - t) * 1000)) remote=\(l.isRemote ? 1 : 0)")
                wait.dismiss(animated: false) { show(d, ref, from: vc) { FileStore.shared.touch(ref) } }
            }
        }
    }
    static func show(_ d: Data, _ ref: DocumentRef, from vc: UIViewController, ok: (() -> Void)? = nil) {
        let wait = LoadingViewController(ref.name), t = CACurrentMediaTime()
        vc.present(wait, animated: false)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try AppProfile.current.open(d, ref) }
            DispatchQueue.main.async {
                guard !wait.cancelled else { return }
                wait.dismiss(animated: false) {
                    switch r {
                    case .failure(let e):
                        DiagLog.error(.parse, "parse failed", error: e, detail: "bytes=\(d.count) name=\(ref.name)")
                        vc.message("열지 못했습니다", e.localizedDescription)
                    case .success(let make):
                        let e = make()
                        DiagLog.info(.parse, "opened", detail: "bytes=\(d.count) ms=\(Int((CACurrentMediaTime() - t) * 1000)) name=\(ref.name)")
                        ok?()
                        vc.navigationController?.pushViewController(e, animated: true)
                    }
                }
            }
        }
    }
}

final class LoadingViewController: UIViewController {
    private let label = UILabel(), spin = UIActivityIndicatorView(style: .large)
    private(set) var cancelled = false
    private let name: String
    init(_ n: String) { name = n; super.init(nibName: nil, bundle: nil); modalPresentationStyle = .overFullScreen }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        label.text = "\(name) 여는 중…"; label.font = Theme.font(34, .bold); label.textColor = .white; label.textAlignment = .center
        spin.color = Theme.accent; spin.startAnimating()
        let s = UIStackView(arrangedSubviews: [spin, label]); s.axis = .vertical; s.spacing = 30; s.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(s)
        NSLayoutConstraint.activate([s.centerXAnchor.constraint(equalTo: view.centerXAnchor), s.centerYAnchor.constraint(equalTo: view.centerYAnchor), s.widthAnchor.constraint(lessThanOrEqualToConstant: 1500)])
    }
    func progress(_ p: Double) { label.text = "\(name) 받는 중… \(Int(p * 100))%" }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) { cancelled = true; dismiss(animated: false) } else { super.pressesBegan(presses, with: event) }
    }
}

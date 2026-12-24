import UIKit

/// 인쇄 화면. 왼쪽은 실제로 나올 모습, 오른쪽은 고를 것. tvOS 에는 애플의 인쇄 화면이 없다.
final class PrintViewController: UIViewController, KeyCommandTarget, PointerContentTarget {
    private let name: String, source: PrintSource, memos: [MemoThread]
    private let finder = PrinterFinder()
    private var printer: Printer?, ability: PrinterAbility?, asking = false, trouble: String?
    private var ticket = PrintTicket(), rangeText = "", withMemos = false, format: PrintFormat?
    private var paperPicked = false
    private var all: [PrintPage] = [], picked: [Int] = [], shown = 0, planning = true, planError: String?
    private var planID = 0, viewID = 0
    private var job: PrintJob?

    private let stage = UIView(), sheet = UIImageView(), caption = UILabel(), note = UILabel(), bar = UIProgressView(progressViewStyle: .default)
    private let list = UIStackView()
    private var rows: [String: RowButton] = [:]
    private var go: RowButton!, close: RowButton!

    init(name: String, source: PrintSource, memos: [MemoThread]) {
        self.name = name; self.source = source; self.memos = memos
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError("쓰지 않음") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shell
        stage.backgroundColor = AppProfile.current.desk; stage.layer.cornerRadius = Theme.radius
        sheet.contentMode = .scaleAspectFit
        sheet.layer.shadowColor = UIColor.black.cgColor; sheet.layer.shadowOpacity = 0.35; sheet.layer.shadowRadius = 12; sheet.layer.shadowOffset = CGSize(width: 0, height: 4)
        let title = UILabel(); title.text = "인쇄"; title.font = Theme.font(46, .heavy); title.textColor = Theme.text
        let sub = UILabel(); sub.text = name; sub.font = Theme.font(24, .semibold); sub.textColor = Theme.dim; sub.lineBreakMode = .byTruncatingMiddle
        caption.font = Theme.font(24, .bold); caption.textColor = Theme.text; caption.textAlignment = .center; caption.adjustsFontSizeToFitWidth = true; caption.minimumScaleFactor = 0.6
        note.font = Theme.font(24, .bold); note.textColor = Theme.accent; note.numberOfLines = 3
        bar.progressTintColor = Theme.accent; bar.trackTintColor = Theme.raised; bar.isHidden = true
        list.axis = .vertical
        for v in [stage, title, sub, list, note, bar] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        for v in [sheet, caption] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; stage.addSubview(v) }
        NSLayoutConstraint.activate([
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 60), stage.topAnchor.constraint(equalTo: view.topAnchor, constant: 50), stage.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50), stage.widthAnchor.constraint(equalToConstant: 1010),
            sheet.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 40), sheet.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -40), sheet.topAnchor.constraint(equalTo: stage.topAnchor, constant: 34), sheet.bottomAnchor.constraint(equalTo: caption.topAnchor, constant: -18),
            caption.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 20), caption.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -20), caption.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -16), caption.heightAnchor.constraint(equalToConstant: 34),
            title.leadingAnchor.constraint(equalTo: stage.trailingAnchor, constant: 50), title.topAnchor.constraint(equalTo: view.topAnchor, constant: 44),
            sub.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 20), sub.lastBaselineAnchor.constraint(equalTo: title.lastBaselineAnchor), sub.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -60),
            list.leadingAnchor.constraint(equalTo: title.leadingAnchor), list.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -60), list.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 18),
            note.leadingAnchor.constraint(equalTo: title.leadingAnchor), note.trailingAnchor.constraint(equalTo: list.trailingAnchor), note.topAnchor.constraint(equalTo: list.bottomAnchor, constant: 14),
            bar.leadingAnchor.constraint(equalTo: title.leadingAnchor), bar.trailingAnchor.constraint(equalTo: list.trailingAnchor), bar.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
        ])
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        go = RowButton(icon: "ic.fl.print", title: "인쇄", height: 64) { [weak self] in self?.primary() }
        close = RowButton(icon: "ic.fl.close", title: "닫기", height: 52) { [weak self] in self?.leave() }
        if let w = source.wanted, let p = PrintPaper.common.compactMap({ PrintPaper(id: $0) }).first(where: { $0.matches(Double(w.width), Double(w.height)) }) { ticket.paper = p }
        build()
        finder.onChange = { [weak self] in self?.foundPrinters() }
        finder.start()
        if let l = PrinterStore.last { use(l) }
        plan()
        DiagLog.info(.ui, "screen enter", detail: "screen=print memos=\(memos.count) choices=\(source.choices.count)")
    }
    override func viewDidDisappear(_ a: Bool) { super.viewDidDisappear(a); if isBeingDismissed { finder.stop(); job?.onChange = nil } }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { printer == nil ? [rows["printer"]!] : [go, rows["printer"]!] }

    // MARK: 줄

    private func build() {
        // 줄이 많은 앱에서도 한 화면에 다 들어오게 높이를 맞춘다.
        let n = 8 + source.choices.count + (memos.isEmpty ? 0 : 1), h = min(58, (690 / CGFloat(n) - 6).rounded(.down))
        list.spacing = 6
        func row(_ id: String, _ icon: String, _ title: String, _ f: @escaping () -> Void) {
            let r = RowButton(icon: icon, title: title, height: h, action: f)
            r.titleLabel.font = Theme.font(26, .bold); r.detailLabel.font = Theme.font(23, .semibold)
            rows[id] = r; list.addArrangedSubview(r)
        }
        row("printer", "ic.fl.print", "프린터") { [weak self] in self?.pickPrinter() }
        row("page", "ic.pg.twopage", "미리보기") { [weak self] in self?.turn(1, wrap: true) }
        row("copies", "ic.ed.copy", "매수") { [weak self] in self?.pickCopies() }
        row("range", "ic.pg.pagenum", "인쇄할 쪽") { [weak self] in self?.pickRange() }
        row("color", "ic.ch.color", "색") { [weak self] in guard let self else { return }; self.ticket.color.toggle(); self.changed(look: true) }
        row("flip", "ic.pg.fitpage", "양면") { [weak self] in self?.pickFlip() }
        row("paper", "ic.fl.template", "용지") { [weak self] in self?.pickPaper() }
        for c in source.choices {
            row("x." + c.id, c.icon, c.title) { [weak self] in
                guard let self, let i = self.source.choices.firstIndex(where: { $0.id == c.id }) else { return }
                let now = self.source.choices[i]
                self.choose(now.title, nil, now.items.enumerated().map { k, t in ((k == now.at ? "✓ " : "") + t, { self.source.choices[i].at = k; self.plan(); self.refresh() }) })
            }
        }
        if !memos.isEmpty { row("memos", "ic.rv.memos", "메모") { [weak self] in guard let self else { return }; self.withMemos.toggle(); self.plan(); self.refresh() } }
        row("format", "ic.fl.export", "보내는 형식") { [weak self] in
            guard let self, let l = self.ability?.supported, l.count > 1 else { return }
            self.choose("보내는 형식", "보통은 그대로 두십시오. 글자가 깨지거나 인쇄가 도중에 멈추면 바꿔 봅니다.", [("자동 (PDF)", { self.format = nil; self.refresh() }), ("PDF", { self.format = .pdf; self.refresh() }), ("그림 (AirPrint 래스터)", { self.format = .urf; self.refresh() })])
        }
        if let l = list.arrangedSubviews.last { list.setCustomSpacing(18, after: l) }
        list.addArrangedSubview(go); list.addArrangedSubview(close)
        refresh()
    }
    private var working: Bool { job.map { !$0.phase.over } ?? false }
    private func refresh() {
        guard go != nil else { return }
        func set(_ id: String, _ t: String, on: Bool = true) {
            guard let r = rows[id] else { return }
            r.detailLabel.text = t; r.accessibilityValue = t
            let e = on && !working
            if r.isEnabled != e { r.isEnabled = e }
            r.alpha = e ? 1 : 0.45
        }
        set("printer", printer?.name ?? (finder.found.isEmpty ? "찾는 중…" : "고르기 (\(finder.found.count)대)"))
        set("page", picked.isEmpty ? "–" : "\(shown + 1) / \(picked.count)", on: picked.count > 1)
        set("copies", "\(ticket.copies)매")
        set("range", rangeText.isEmpty ? "모두 (\(all.count)쪽)" : "\(rangeText)  (\(picked.count)쪽)", on: all.count > 1)
        let color = ability?.color ?? true
        set("color", !color ? "흑백 프린터" : ticket.color ? "컬러" : "흑백", on: color)
        let duplex = ability?.duplex ?? false
        set("flip", !duplex ? (ability == nil ? "–" : "이 프린터는 한 면만") : ticket.flip == .none ? "한 면" : ticket.flip == .side ? "양면 · 옆으로 넘김" : "양면 · 위로 넘김", on: duplex)
        set("paper", ticket.paper.title + (ability.map { $0.ready.isEmpty || $0.ready.contains(ticket.paper.id) ? "" : " (용지 확인)" } ?? ""))
        for c in source.choices { set("x." + c.id, c.items.indices.contains(c.at) ? c.items[c.at] : "") }
        set("memos", withMemos ? "맨 뒤에 \(memos.count)개 붙임" : "빼고 인쇄 (\(memos.count)개)")
        let sup = ability?.supported ?? []
        rows["format"]?.isHidden = sup.count < 2
        set("format", format == nil ? "자동" : format == .pdf ? "PDF" : "그림")

        let p = job?.phase
        var text = trouble ?? (printer == nil ? (finder.problem ?? "같은 공유기에 있는 AirPrint 프린터를 찾습니다") : asking ? "프린터에 묻는 중…" : ability?.stateText ?? ""), part: Float?
        switch p {
        case .making(let n, let m)?: text = "문서를 만드는 중 · \(n) / \(m)쪽"; part = Float(n) / Float(max(1, m)) * 0.5
        case .sending(let k)?: text = "프린터로 보내는 중 · \(Int(k * 100))%"; part = 0.5 + Float(k) * 0.4
        case .waiting?: text = "프린터가 다른 문서를 인쇄하고 있어 기다립니다"; part = 0.5
        case .printing(let s)?: text = s; part = 0.95
        case .done(let s)?: text = s
        case .failed(let s)?: text = s
        case .cancelled?: text = "취소했습니다"
        case nil: break
        }
        if let e = planError { text = e }
        note.text = text
        let bad: Bool = { if case .failed? = p { return true }; return p == nil && (trouble != nil || planError != nil) }()
        note.textColor = bad ? Theme.danger : Theme.accent
        bar.isHidden = part == nil; bar.setProgress(part ?? 0, animated: part != nil)
        go.titleLabel.text = working ? "인쇄 취소" : p == nil ? "인쇄" : "다시 인쇄"; go.accessibilityLabel = go.titleLabel.text
        go.detailLabel.text = working ? "" : picked.isEmpty ? "" : "\(picked.count)쪽" + (ticket.copies > 1 ? " × \(ticket.copies)" : "") + "  ⌘/Ctrl+P"
        let can = working || (ability != nil && !picked.isEmpty && !planning)
        if go.isEnabled != can { go.isEnabled = can }
        go.alpha = can ? 1 : 0.45
        close.titleLabel.text = p?.handed == true && working ? "닫기 (인쇄는 계속됩니다)" : "닫기"; close.accessibilityLabel = close.titleLabel.text
        let pg = picked.indices.contains(shown) ? all[picked[shown]] : nil
        caption.text = planning ? "쪽을 나누는 중…" : pg.map { "\(picked[shown] + 1)쪽  ·  \(ticket.paper.title) \($0.landscape ? "가로" : "세로")  ·  PgUp·PgDn 또는 휠로 넘기기" } ?? "인쇄할 쪽이 없습니다"
    }

    // MARK: 쪽

    private func plan() {
        planID += 1; planning = true; planError = nil
        let mine = planID, f = source.plan(ticket.paper), t = CACurrentMediaTime()
        let tail = withMemos ? MemoPages.make(memos, title: name, paper: ticket.paper) : []
        PrintRenderer.queue.async { [weak self] in
            let r = Result { try f() }
            DispatchQueue.main.async {
                guard let self, self.planID == mine else { return }
                self.planning = false
                switch r {
                case .success(let l): self.all = l + tail
                case .failure(let e): self.all = tail; self.planError = e.localizedDescription; DiagLog.error(.print, "plan failed", error: e, detail: "paper=\(self.ticket.paper.id)")
                }
                DiagLog.info(.print, "plan", detail: "pages=\(self.all.count) memoPages=\(tail.count) paper=\(self.ticket.paper.id) ms=\(Int((CACurrentMediaTime() - t) * 1000))")
                self.applyRange()
                self.changed(look: true)
            }
        }
    }
    private func applyRange() {
        if let l = PageRange.parse(rangeText, count: all.count) { picked = l } else { rangeText = ""; picked = Array(all.indices) }
        shown = min(shown, max(0, picked.count - 1))
        ticket.landscape = picked.first.map { all[$0].landscape } ?? false
    }
    private func changed(look: Bool) {
        if job?.phase.over == true { job = nil }
        refresh()
        if look { draw() }
    }
    private func draw() {
        viewID += 1
        guard picked.indices.contains(shown) else { sheet.image = nil; return }
        let mine = viewID, p = all[picked[shown]], paper = ticket.paper, color = ticket.color && (ability?.color ?? true)
        PrintRenderer.queue.async { [weak self] in
            // 넘기는 사이 지나간 쪽은 그리지 않는다.
            guard self?.viewID == mine else { return }
            let i = autoreleasepool { PrintRenderer.preview(p, paper: paper, color: color, side: p.landscape ? 1320 : 1700) }
            DispatchQueue.main.async { if let self, self.viewID == mine { self.sheet.image = i.map { UIImage(cgImage: $0) } } }
        }
    }
    private func turn(_ d: Int, wrap: Bool = false) {
        guard picked.count > 1 else { return }
        let n = shown + d
        shown = wrap ? (n + picked.count) % picked.count : min(max(0, n), picked.count - 1)
        refresh(); draw()
    }

    // MARK: 프린터

    private func foundPrinters() {
        // 지난번에 쓴 프린터의 주소가 바뀌었으면 새 주소로. 처음이고 한 대뿐이면 그것으로.
        if let p = printer, !p.manual, let f = finder.found.first(where: { $0.name == p.name }), f != p || (ability == nil && !asking) { use(f) }
        else if printer == nil, finder.found.count == 1 {
            let f = finder.found[0]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in guard let self, self.printer == nil, self.finder.found == [f], self.presentedViewController == nil else { return }; self.use(f) }
        }
        refresh()
    }
    private func use(_ p: Printer) {
        guard !working else { return }
        job = nil
        printer = p; ability = nil; asking = true; trouble = nil
        refresh()
        let c = PrinterClient(p)
        c.ability { [weak self] r in
            c.finish()
            guard let self, self.printer?.name == p.name, self.printer?.host == p.host else { return }
            self.asking = false
            switch r {
            case .success(let a): self.printer = c.printer; self.got(a)
            case .failure(let e): self.trouble = e.localizedDescription; self.refresh()
            }
        }
    }
    private func got(_ a: PrinterAbility) {
        DiagLog.info(.print, "printer ready", detail: "model=\(a.model) formats=\(a.supported.map(\.rawValue)) urf=\(a.urf.joined(separator: ",").prefix(90)) papers=\(a.papers.count) duplex=\(a.duplex ? 1 : 0) color=\(a.color ? 1 : 0) copies=\(a.maxCopies) state=\(a.stateText)")
        guard !a.supported.isEmpty else { ability = nil; trouble = "이 프린터는 AirPrint·PDF 를 받지 않아 인쇄할 수 없습니다"; return refresh() }
        ability = a; trouble = nil
        PrinterStore.last = printer
        if format.map({ !a.supported.contains($0) }) ?? false { format = nil }
        if !a.duplex { ticket.flip = .none }
        // 문서와 같은 용지가 들어 있으면 그것, 아니면 들어 있는 보통 용지(크기에 맞춰 줄인다). 무엇이 들어 있는지 모르면 문서와 같은 용지.
        // 들어 있지 않은 용지로 보내면 프린터가 용지를 넣으라며 멈춘다.
        let was = ticket.paper
        if !paperPicked || !a.papers.contains(where: { $0.id == was.id }) {
            let same = a.papers.filter { $0.matches(was.width, was.height) }, loaded = a.papers.filter { a.ready.contains($0.id) && PrintPaper.common.contains($0.id) }
            ticket.paper = same.first { a.ready.contains($0.id) } ?? loaded.first { $0.id == a.defaultPaper?.id } ?? loaded.first ?? same.first ?? a.defaultPaper ?? a.papers[0]
        }
        if ticket.paper != was { plan() }
        changed(look: true)
        if presentedViewController == nil { FocusDriver.shared.settle(on: { [weak self] in guard let self, self.rows["printer"]?.isFocused == true, self.go.isEnabled else { return nil }; return self.go }, in: self) }
    }
    private func pickPrinter() {
        let manual = PrinterStore.manual
        func mark(_ p: Printer) -> String { (p.name == printer?.name ? "✓ " : "") + p.name + "   " + p.place }
        var l: [(String, () -> Void)] = (finder.found + manual.filter { m in !finder.found.contains { $0.name == m.name } }).prefix(9).map { p in (mark(p), { self.use(p) }) }
        l.append(("주소를 적어 추가", { self.askAddress() }))
        if !manual.isEmpty { l.append(("추가한 프린터 지우기", { self.choose("지울 프린터", nil, manual.map { p in (p.name, { PrinterStore.manual = manual.filter { $0 != p }; if PrinterStore.last == p { PrinterStore.last = nil }; if self.printer == p { self.printer = nil; self.ability = nil }; self.refresh() }) }) })) }
        choose("프린터", finder.found.isEmpty ? (finder.problem ?? "아직 찾은 프린터가 없습니다. 프린터가 켜져 있고 애플TV와 같은 공유기에 연결되어 있어야 합니다.") : nil, l)
    }
    private func askAddress() {
        ask("프린터 주소", "프린터 화면이나 공유기에서 볼 수 있는 숫자 주소를 적습니다. 예: 192.168.0.20", fields: [("192.168.0.20", "", false)]) { v in
            guard !v[0].trimmingCharacters(in: .whitespaces).isEmpty else { return }
            self.trouble = nil; self.asking = true; self.printer = nil; self.ability = nil
            self.note.text = "프린터에 묻는 중…"
            PrinterClient.probe(v[0]) { [weak self] r in
                guard let self else { return }
                self.asking = false
                switch r {
                case .success(let (p, a)): PrinterStore.manual = PrinterStore.manual.filter { $0.host != p.host } + [p]; self.printer = p; self.got(a)
                case .failure(let e): self.trouble = e.localizedDescription; self.refresh(); self.message("프린터를 쓰지 못합니다", e.localizedDescription)
                }
            }
        }
    }

    // MARK: 고르기

    private func pickCopies() {
        choose("매수", nil, [1, 2, 3, 4, 5, 10].map { n in ((n == ticket.copies ? "✓ " : "") + "\(n)매", { self.ticket.copies = n; self.changed(look: false) }) } + [("직접 적기", {
            self.ask("매수", fields: [("매수", "\(self.ticket.copies)", false)]) { v in if let n = Int(v[0].trimmingCharacters(in: .whitespaces)), (1...99).contains(n) { self.ticket.copies = n; self.changed(look: false) } else { self.message("1에서 99 사이로 적어 주십시오") } }
        })])
    }
    private func pickRange() {
        guard all.count > 0 else { return }
        let here = picked.indices.contains(shown) ? picked[shown] + 1 : 1
        func set(_ s: String) { rangeText = s; shown = 0; applyRange(); changed(look: true) }
        choose("인쇄할 쪽", "모두 \(all.count)쪽", [("모두", { set("") }), ("지금 보이는 \(here)쪽만", { set("\(here)") }), ("범위 적기", {
            self.ask("인쇄할 쪽", "예: 1-3, 5, 8-", fields: [("1-3, 5", self.rangeText, false)]) { v in if PageRange.parse(v[0], count: self.all.count) != nil { set(v[0].trimmingCharacters(in: .whitespaces)) } else { self.message("쪽 번호를 확인해 주십시오", "1에서 \(self.all.count) 사이에서 1-3, 5 처럼 적습니다.") } }
        })])
    }
    private func pickFlip() {
        choose("양면", nil, [("한 면", PrintTicket.Flip.none), ("양면 — 책처럼 옆으로 넘김", .side), ("양면 — 달력처럼 위로 넘김", .top)].map { t, f in ((f == ticket.flip ? "✓ " : "") + t, { self.ticket.flip = f; self.changed(look: false) }) })
    }
    private func pickPaper() {
        let l = ability?.papers ?? PrintPaper.common.prefix(6).compactMap { PrintPaper(id: $0) }, ready = ability?.ready ?? []
        choose("용지", nil, l.prefix(12).map { p in ((p == ticket.paper ? "✓ " : "") + p.title + (ready.contains(p.id) ? "  (들어 있음)" : ""), { self.ticket.paper = p; self.paperPicked = true; self.plan(); self.refresh() }) })
    }

    // MARK: 인쇄

    private func primary() { working ? askCancel() : start() }
    private func start() {
        guard !working, let printer, let a = ability, !picked.isEmpty, !planning else { return }
        let f = format ?? a.supported[0]
        DiagLog.info(.print, "job start", detail: "pages=\(picked.count) copies=\(ticket.copies) paper=\(ticket.paper.id) sides=\(ticket.sides) color=\(ticket.color ? 1 : 0) format=\(f) auto=\(format == nil ? 1 : 0)")
        var t = ticket
        if !a.color { t.color = false }
        let j = PrintJob(client: PrinterClient(printer), ability: a, pages: picked.map { all[$0] }, name: name, ticket: t, format: f)
        job = j
        j.onChange = { [weak self] p in guard let self else { return }; self.refresh(); if p.over { self.keepFocus() } }
        j.start()
        refresh(); keepFocus()
    }
    /// 단추를 끄고 켜는 사이 포커스가 사라지지 않게 한다.
    private func keepFocus() { setNeedsFocusUpdate(); updateFocusIfNeeded(); FocusDriver.shared.settle(on: { [weak self] in self?.go.isEnabled == true ? self?.go : self?.close }, in: self) }
    private func askCancel() { choose("인쇄를 취소할까요?", "이미 나온 종이는 되돌릴 수 없습니다.", [("인쇄 취소", { self.job?.cancel() })], cancel: "계속 인쇄") }
    private func leave() {
        if working, job?.phase.handed == false { return choose("아직 프린터로 보내는 중입니다", "지금 닫으면 인쇄를 취소합니다.", [("취소하고 닫기", { self.job?.cancel(); self.dismiss(animated: true) })], cancel: "계속 보내기") }
        dismiss(animated: true)
    }

    // MARK: 입력

    func handleKey(code: Int, modifiers m: UIKeyModifierFlags) -> Bool {
        if KeyboardProfileStore.shared.isShortcut(m), LatinKeyMap.latin(code: code, shift: false) == "p" { if !working { start() }; return true }
        switch code {
        case HIDKey.escape: leave()
        case HIDKey.pageDown: turn(1)
        case HIDKey.pageUp: turn(-1)
        case HIDKey.home: turn(-picked.count)
        case HIDKey.end: turn(picked.count)
        default: return false
        }
        return true
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) { leave() } else { super.pressesBegan(presses, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { if !presses.contains(where: { $0.type == .menu }) { super.pressesEnded(presses, with: event) } }
    private func inStage(_ p: CGPoint) -> Bool { presentedViewController == nil && stage.bounds.contains(stage.convert(p, from: nil)) }
    func pointerContentContains(_ p: CGPoint) -> Bool { inStage(p) }
    func pointerDown(at p: CGPoint) { turn(1, wrap: true) }
    func pointerDrag(to p: CGPoint) {}
    func pointerUp(at p: CGPoint) {}
    func pointerWheel(_ n: Int, at p: CGPoint) { turn(n > 0 ? -1 : 1) }
    func pointerSecondary(at p: CGPoint) -> Bool { turn(-1, wrap: true); return true }
    var pointerSecondaryOutsideClicks: Bool { false }
}

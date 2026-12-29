import UIKit

/// 모든 기능(F8) — 워드의 리본에 있는 것들을 묶음으로.
extension DocumentViewController {
    /// 한 가지 일을 하고 화면을 맞춘다. 실패하면 까닭을 보여 준다.
    func run(_ what: String, _ f: () throws -> Void) {
        guard !reading else { return toast("읽기 모드입니다. 보기 → 읽기 모드를 끄고 고치십시오") }
        let t = CACurrentMediaTime()
        do { try f(); DiagLog.info(.edit, "command", detail: "\(what) rev=\(model.revision) ms=\(Int((CACurrentMediaTime() - t) * 1000))") }
        catch { DiagLog.warn(.edit, "command refused", detail: "\(what) — \(error.localizedDescription)"); message(what, error.localizedDescription) }
        flow.reveal(); refresh()
    }
    private func ch(_ t: String, _ p: StylePatch) { run(t) { model.apply(p) } }
    private func pa(_ t: String, _ p: ParaPatch) { run(t) { model.apply(p) } }
    private func set(_ f: (inout StylePatch) -> Void) -> StylePatch { var p = StylePatch(); f(&p); return p }
    private func setP(_ f: (inout ParaPatch) -> Void) -> ParaPatch { var p = ParaPatch(); f(&p); return p }

    var docCommands: [CommandGroup] {
        let m = model, s = m.currentStyle, p = m.currentParaStyle, sel = m.hasSelection
        let edit = CommandGroup(title: "편집", icon: "ic.ed.paste", items: [Command]([
            Command("되돌리기", enabled: m.canUndo, hint: "⌘/Ctrl+Z") { m.undo(); self.flow.reveal() }, Command("다시 하기", enabled: m.canRedo, hint: "⌘/Ctrl+Y") { m.redo(); self.flow.reveal() },
            Command("복사", enabled: sel, hint: "⌘/Ctrl+C") { self.flow.copySelection() }, Command("오려 두기", enabled: sel, hint: "⌘/Ctrl+X") { self.run("오려 두기") { self.flow.copySelection(); m.deleteBackward() } },
            Command("붙이기", hint: "⌘/Ctrl+V") { self.run("붙이기") { self.flow.pasteRich() } }, Command("글만 붙이기", hint: "⇧⌘/Ctrl+V") { self.run("붙이기") { AppClipboard.text.map(m.paste) } },
            Command("찾기·바꾸기", hint: "⌘/Ctrl+F") { self.findMenu() }, Command("하나씩 바꾸기") { self.askReplaceEach() },
            Command("대소문자·낱말 가려 찾기") { self.askExact() }, Command("쪽으로 이동") { self.askPage() },
            Command("서식 복사", hint: "그다음 바를 곳에서 ‘서식 바르기’") { self.copyFormat() }, Command("서식 바르기", enabled: self.brush != nil) { self.pasteFormat() },
            Command("모두 고르기", hint: "⌘/Ctrl+A") { m.selectAll(); self.flow.reveal() },
        ]))
        let font = CommandGroup(title: "글자", icon: "ic.ch.font", items: [Command]([
            Command("글꼴", hint: s.font ?? "") { self.pickFont(s.font ?? "") { f in self.ch("글꼴", self.set { $0.font = f }) } }, Command("글자 크기", hint: Self.trim(s.size)) { self.pickSize() },
            Command("굵게", on: s.bold, hint: "⌘/Ctrl+B") { self.ch("굵게", StylePatch(bold: !s.bold)) }, Command("기울임", on: s.italic, hint: "⌘/Ctrl+I") { self.ch("기울임", StylePatch(italic: !s.italic)) },
            Command("밑줄", on: s.underline, hint: "⌘/Ctrl+U") { self.ch("밑줄", StylePatch(underline: !s.underline)) }, Command("밑줄 종류와 색") { self.pickUnderline() },
            Command("취소선", on: s.strike) { self.ch("취소선", StylePatch(strike: !s.strike)) }, Command("글자 색") { self.pickColor() },
            Command("위 첨자", on: s.vert > 0) { self.ch("위 첨자", self.set { $0.vert = s.vert > 0 ? 0 : 1 }) }, Command("아래 첨자", on: s.vert < 0) { self.ch("아래 첨자", self.set { $0.vert = s.vert < 0 ? 0 : -1 }) },
            Command("형광펜 색") { self.pickHighlight() }, Command("글자 음영") { self.pickTint("글자 음영", none: "없음") { c in self.ch("글자 음영", self.set { $0.shade = .some(c) }) } },
            Command("자간·장평") { self.askSpacing() }, Command("글자 테두리", on: s.boxed) { self.ch("글자 테두리", self.set { $0.boxed = !s.boxed }) },
            Command("대소문자 바꾸기", enabled: sel) { self.pickCase() }, Command("작은 대문자", on: s.caps == 2) { self.ch("작은 대문자", self.set { $0.caps = s.caps == 2 ? 0 : 2 }) },
            Command("윤곽선", on: s.outline) { self.ch("윤곽선", self.set { $0.outline = !s.outline }) }, Command("그림자", on: s.shadow) { self.ch("그림자", self.set { $0.shadow = !s.shadow }) },
            Command("숨김 글자", on: s.hidden) { self.ch("숨김", self.set { $0.hidden = !s.hidden }) }, Command("서식 지우기") { self.ch("서식 지우기", self.set { $0.clear = true }) },
        ]))
        let para = CommandGroup(title: "문단", icon: "ic.pa.alignl", items: [Command]([
            Command("왼쪽 정렬", on: p.align == .left, hint: "⌘/Ctrl+L") { self.pa("정렬", ParaPatch(align: .left)) }, Command("가운데 정렬", on: p.align == .center, hint: "⌘/Ctrl+E") { self.pa("정렬", ParaPatch(align: .center)) },
            Command("오른쪽 정렬", on: p.align == .right, hint: "⌘/Ctrl+R") { self.pa("정렬", ParaPatch(align: .right)) }, Command("양쪽 정렬", on: p.align == .justify, hint: "⌘/Ctrl+J") { self.pa("정렬", ParaPatch(align: .justify)) },
            Command("균등 분할", on: p.align == .distribute) { self.pa("정렬", ParaPatch(align: .distribute)) }, Command("줄 간격") { self.pickLine() },
            Command("문단 앞뒤 간격", hint: "\(Self.trim(p.before)) · \(Self.trim(p.after)) pt") { self.askGaps() }, Command("들여쓰기·내어쓰기") { self.askIndent() },
            Command("글머리 모양") { self.pickBullet() }, Command("번호 모양") { self.pickNumber() },
            Command("다단계 번호(1. 1.1. 1.1.1)") { self.pa("번호", ParaPatch(list: .outline)) }, Command("여기서 번호 새로 시작", enabled: p.list != nil) { self.pa("번호 새로 시작", self.setP { $0.restart = 1 }) },
            Command("단계 올리기") { self.pa("단계", ParaPatch(indentBy: -1)) }, Command("단계 내리기") { self.pa("단계", ParaPatch(indentBy: 1)) },
            Command("문단 음영") { self.pickTint("문단 음영", none: "없음") { c in self.pa("문단 음영", self.setP { $0.fill = .some(c) }) } }, Command("문단 테두리") { self.pickBorder() },
            Command("탭 자리", hint: "\(p.tabs.count)개") { self.askTabs() }, Command("줄·쪽 나눔 옵션") { self.pickKeeps() },
            Command("가나다순 정렬") { self.choose("고른 문단을 정렬", nil, [("오름차순", { self.run("정렬") { try self.ed.sortParas(desc: false) } }), ("내림차순", { self.run("정렬") { try self.ed.sortParas(desc: true) } })]) }, Command("편집 기호 보기", on: ParaLayout.showsMarks) { ParaLayout.showsMarks.toggle(); self.flow.relayout() },
            Command("문단 서식 지우기") { self.pa("문단 서식 지우기", self.setP { $0.clear = true }) },
        ]))
        // 워드 문서에는 스타일이 수십 개 들어 있다. 자주 쓰는 앞의 일곱(본문·제목)만 늘어놓고 나머지는 한 줄 뒤에 둔다.
        let styles = file.dialect.paragraphStyles
        let allStyles = Command("스타일 모두 보기", enabled: styles.count > 7, hint: "\(styles.count)개") { self.choose("스타일", nil, styles.map { st in ((st.id == p.styleID ? "✓ " : "") + st.name, { self.pa("스타일", ParaPatch(styleID: .some(st.id))) }) }) }
        let style = CommandGroup(title: "스타일", icon: "ic.st.list", items: styles.prefix(7).map { st in Command(st.name, on: st.id == p.styleID) { self.pa("스타일", ParaPatch(styleID: .some(st.id))) } }
            + [allStyles, Command("이 모양으로 새 스타일") { self.ask("새 스타일", "커서가 있는 문단의 모양을 이름 붙여 둡니다.", fields: [("이름", "", false)]) { v in self.run("새 스타일") { try self.ed.makeStyle(v[0].trimmingCharacters(in: .whitespaces)) } } }, Command("이 스타일을 지금 모양으로 고치기") { self.run("스타일 고치기") { try self.ed.updateStyle() } }])
        let ins = CommandGroup(title: "삽입", icon: "ic.ct.insert", items: [Command]([
            Command("그림") { self.pickPicture { d, e, z, n in self.run("그림 넣기") { try self.ed.addPicture(d, ext: e, name: n, w: Double(z.width), h: Double(z.height)) } } }, Command("표") { self.askTable() },
            Command("도형") { self.pickShape() }, Command("글상자") { self.ask("글상자", fields: [("글", "", false)]) { v in self.run("글상자") { self.ed.addShape("textBox", v[0], w: 200, h: 60) } } },
            Command("차트") { self.choose("차트", "보기 자료로 만들고 ‘개체 → 차트 자료’에서 고칩니다.", ChartSpec.Kind.allCases.map { k in (k.title, { self.run("차트") { try self.ed.addChart(.example(k)) } }) }) }, Command("링크", hint: "⌘/Ctrl+K") { self.askLink() },
            Command("책갈피") { self.bookmarkMenu() }, Command("상호 참조", enabled: !self.ed.bookmarks.isEmpty) { self.choose("책갈피의 글을 넣기", nil, self.ed.bookmarks.map { b in (b.name, { self.run("상호 참조") { self.ed.insertField("REF \(b.name) \\h", self.ed.bookmarkText(b.name)) } }) }) },
            Command("머리글") { self.askBand(footer: false) }, Command("바닥글") { self.askBand(footer: true) },
            Command("쪽 번호") { self.pickPageNumber() }, Command("날짜·시간") { self.pickDate() },
            Command("기호") { self.pickSymbol { c in self.run("기호") { m.insert(c) } } }, Command("표지") { self.askCover() },
            Command("필드(문서 요소)") { self.pickField() }, Command("쪽 나누기", hint: "⌘/Ctrl+Enter") { self.run("쪽 나누기") { m.insertBreak(.pageBreak) } }, Command("줄 바꿈", hint: "Shift+Enter") { self.run("줄 바꿈") { m.insertBreak(.lineBreak) } },
        ]))
        let t = m.inTable
        func tb(_ n: String, _ f: @escaping () throws -> Void) -> Command { Command(n, enabled: t) { self.run(n, f) } }
        let table = CommandGroup(title: "표", icon: "ic.tb.insert", items: [Command]([
            tb("위에 줄 추가") { try self.ed.insertRows(above: true) }, tb("아래에 줄 추가") { try self.ed.insertRows(above: false) }, tb("왼쪽에 열 추가") { try self.ed.insertCols(left: true) }, tb("오른쪽에 열 추가") { try self.ed.insertCols(left: false) },
            tb("줄 지우기") { try self.ed.deleteRows() }, tb("열 지우기") { try self.ed.deleteCols() }, tb("표 지우기") { try self.ed.deleteTable() }, tb("칸 합치기") { try self.ed.merge() },
            Command("칸 나누기", enabled: t) { self.ask("칸 나누기", "합친 칸이면 도로 나눕니다.", fields: [("줄 수", "1", false), ("칸 수", "2", false)]) { v in if let a = Int(v[0]), let b = Int(v[1]), (1...20).contains(a), (1...20).contains(b) { self.run("칸 나누기") { try self.ed.split(rows: a, cols: b) } } } },
            Command("줄 높이·열 너비", enabled: t) { self.askCellSize() }, tb("열 너비 같게") { try self.ed.evenCols() }, tb("내용에 맞추기") { try self.ed.autofit(content: true, page: self.ed.room) }, tb("쪽 너비에 맞추기") { try self.ed.autofit(content: false, page: self.ed.room) },
            Command("칸 세로 맞춤", enabled: t) { self.choose("칸 세로 맞춤", nil, [("위", "top"), ("가운데", "center"), ("아래", "bottom")].map { n, v in (n, { self.run(n) { try self.ed.valign(v) } }) }) },
            Command("칸 글자 방향", enabled: t) { self.choose("칸 글자 방향", "세로쓰기는 파일에 적히고, 이 화면에서는 가로로 보입니다.", [("가로", nil), ("세로(위에서 아래)", "tbRlV"), ("왼쪽으로 돌림", "btLr")].map { n, v in (n, { self.run(n) { try self.ed.direction(v) } }) }) },
            Command("표 스타일", enabled: t) { self.pickTableStyle() }, Command("칸 음영", enabled: t) { self.pickTint("칸 음영", none: "없음") { c in self.run("칸 음영") { try self.ed.shade(c) } } }, Command("표 테두리", enabled: t) { self.pickCellBorder() },
            Command("머리글 행 반복", on: t && self.ed.hasHeaderRow, enabled: t) { self.run("머리글 행") { try self.ed.headerRows(!self.ed.hasHeaderRow) } },
            Command("표 정렬(쪽에서)", enabled: t) { self.choose("표를 어디에 둘까요?", nil, [("왼쪽", "left"), ("가운데", "center"), ("오른쪽", "right")].map { n, v in (n, { self.run(n) { try self.ed.alignTable(v) } }) }) },
            Command("이 열로 줄 정렬", enabled: t) { self.choose("줄 정렬", "첫 줄은 제목으로 둡니다.", [("오름차순", { self.run("줄 정렬") { try self.ed.sortRows(desc: false) } }), ("내림차순", { self.run("줄 정렬") { try self.ed.sortRows(desc: true) } })]) },
            Command("계산식", enabled: t) { self.pickFormula() }, tb("표를 글로 바꾸기") { try self.ed.toText() }, Command("글을 표로 바꾸기", enabled: !t && sel) { self.choose("무엇으로 나눌까요?", nil, [("탭", "\t"), ("쉼표", ","), ("빗금 /", "/")].map { n, v in (n, { self.run("글을 표로") { try self.ed.fromText(v) } }) }) },
        ]))
        return [edit, font, para, style, ins, table, objectGroup, pageGroup, viewGroup]
    }
    private var objectGroup: CommandGroup {
        let o = model.objectHere?.obj, z = ed.objectSize, on = o != nil
        var chart: String?, shape = false, pic = false
        switch o?.kind { case .chart(let p, _, _)?: chart = p; case .shape?: shape = true; case .image?: pic = true; default: break }
        return CommandGroup(title: "개체", icon: "ic.ob.shapes", items: [Command]([
            Command("크기", enabled: z != nil, hint: z.map { "\(Int($0.0)) × \(Int($0.1)) pt" } ?? "그림 옆에 커서를 두십시오") { guard let z else { return }
                self.ask("크기(pt)", "한쪽만 적으면 비율대로 맞춥니다.", fields: [("너비", Self.trim(z.0.rounded()), false), ("높이", Self.trim(z.1.rounded()), false)]) { v in
                    let a = Double(v[0]), b = Double(v[1]); guard a != nil || b != nil else { return }
                    let w = a ?? z.0 * (b ?? z.1) / z.1, h = b == nil || (b! == z.1.rounded() && w != z.0.rounded()) ? z.1 * w / z.0 : b!
                    self.run("크기") { try self.ed.resize(w, h) } } },
            Command("크게", enabled: z != nil) { if let z { self.run("크게") { try self.ed.resize(z.0 * 1.15, z.1 * 1.15) } } }, Command("작게", enabled: z != nil) { if let z { self.run("작게") { try self.ed.resize(z.0 / 1.15, z.1 / 1.15) } } },
            Command("오른쪽으로 90도 돌리기", enabled: pic || shape) { self.run("돌리기") { try self.ed.rotate(by: 90) } }, Command("왼쪽으로 90도 돌리기", enabled: pic || shape) { self.run("돌리기") { try self.ed.rotate(by: -90) } },
            Command("각도로 돌리기", enabled: pic || shape, hint: "\(Int(o?.turn ?? 0))도") { self.ask("각도", fields: [("도", "\(Int(o?.turn ?? 0))", false)]) { v in if let d = Double(v[0]) { self.run("돌리기") { try self.ed.rotate(by: d - (o?.turn ?? 0)) } } } },
            Command("자르기", enabled: pic) { self.ask("자르기(%)", "왼쪽 · 위 · 오른쪽 · 아래에서 잘라 낼 만큼.", fields: ["왼쪽", "위", "오른쪽", "아래"].enumerated().map { ($1, "\(Int((o?.crop[$0] ?? 0) * 100))", false) }) { v in
                let c = v.map { min(90, max(0, Double($0) ?? 0)) / 100 }; guard c[0] + c[2] < 0.95, c[1] + c[3] < 0.95 else { return self.message("너무 많이 잘랐습니다") }; self.run("자르기") { try self.ed.crop(c) } } },
            Command("윤곽선", enabled: pic || shape) { self.pickTint("윤곽선", none: "없음") { c in self.run("윤곽선") { try self.ed.objectLine(c, width: c == nil ? 0 : 1.5) } } }, Command("채우기 색", enabled: shape) { self.pickTint("채우기", none: "없음") { c in self.run("채우기") { try self.ed.objectFill(c) } } },
            Command("대체 텍스트", enabled: on, hint: self.ed.altText) { self.ask("대체 텍스트", "화면을 읽어 주는 도구가 대신 읽는 글입니다.", fields: [("글", self.ed.altText, false)]) { v in self.run("대체 텍스트") { try self.ed.setAlt(v[0]) } } },
            Command("그림 바꾸기", enabled: pic) { self.pickPicture { d, e, _, _ in self.run("그림 바꾸기") { try self.ed.replacePicture(d, ext: e) } } }, Command("도형의 글", enabled: shape) { self.ask("도형의 글", fields: [("글", { if case .shape(let s, _, _)? = o?.kind { return s.text }; return "" }(), false)]) { v in self.run("도형의 글") { try self.ed.shapeText(v[0]) } } },
            Command("차트 자료", enabled: chart != nil) { if let p = chart { self.askChart(p) } }, Command("차트 종류", enabled: chart != nil) { if let p = chart, let c = self.ed.chart(p) { self.choose("차트 종류", nil, ChartSpec.Kind.allCases.map { k in ((k == c.kind ? "✓ " : "") + k.title, { self.run("차트 종류") { var n = c; n.kind = k; try self.ed.setChart(p, n) } }) }) } },
            Command("차트 제목·범례·값", enabled: chart != nil) { if let p = chart, let c = self.ed.chart(p) { self.chartLook(p, c) } }, Command("개체 지우기", enabled: on) { self.run("개체 지우기") { self.ed.deleteObject() } },
        ]))
    }
    private var pageGroup: CommandGroup {
        let p = ed.page, land = p.w > p.h
        return CommandGroup(title: "쪽·참조", icon: "ic.pg.paper", items: [Command]([
            Command("여백") { self.pickMargins() }, Command("용지 방향", hint: land ? "가로" : "세로") { self.choose("용지 방향", nil, [("세로", { self.run("용지 방향") { self.ed.turn(landscape: false) } }), ("가로", { self.run("용지 방향") { self.ed.turn(landscape: true) } })]) },
            Command("용지 크기") { self.choose("용지 크기", nil, [("A4", 595.3, 841.9), ("A3", 841.9, 1190.6), ("A5", 419.5, 595.3), ("B5", 515.9, 728.5), ("B4", 728.5, 1031.8), ("레터", 612, 792), ("리갈", 612, 1008)].map { n, a, b in (n, { self.run("용지 크기") { self.ed.paper(a, b) } }) }) }, Command("쪽 색") { self.pickTint("쪽 색", none: "없음") { c in self.run("쪽 색") { try self.ed.pageColor(c) } } },
            Command("쪽 테두리") { self.choose("쪽 테두리", nil, [("없음", { self.run("쪽 테두리") { self.ed.pageBorder(nil) } })] + [("한 줄", "single"), ("두 줄", "double"), ("점선", "dashed")].map { n, v in (n, { self.run("쪽 테두리") { self.ed.pageBorder(v) } }) }) }, Command("워터마크", hint: self.ed.watermark ?? "") { self.pickWatermark() },
            Command("줄 번호", on: self.ed.hasLineNumbers, hint: "워드에서 보임") { self.run("줄 번호") { self.ed.lineNumbers(!self.ed.hasLineNumbers) } }, Command("하이픈 넣기", on: self.ed.hyphenates, hint: "워드에서 보임") { self.run("하이픈") { try self.ed.setSetting("autoHyphenation", self.ed.hyphenates ? nil : []) } },
            Command(self.ed.hasToc ? "목차 새로 고치기" : "목차 넣기") { self.makeToc() }, Command("각주 넣기") { self.ask("각주", fields: [("내용", "", false)]) { v in if !v[0].isEmpty { self.run("각주") { try self.ed.addNote(v[0], end: false) } } } },
            Command("미주 넣기") { self.ask("미주", fields: [("내용", "", false)]) { v in if !v[0].isEmpty { self.run("미주") { try self.ed.addNote(v[0], end: true) } } } }, Command("각주·미주 목록", enabled: !self.ed.notes.isEmpty, hint: "\(self.ed.notes.count)개") { self.noteMenu() },
            Command("캡션 넣기") { self.choose("캡션", nil, ["그림", "표", "차트", "수식"].map { k in (k, { self.ask("\(k) 캡션", "번호는 저절로 붙습니다.", fields: [("설명", "", false)]) { v in self.run("캡션") { self.ed.caption(k, v[0]) } } }) }) },
        ]))
    }
    private var viewGroup: CommandGroup {
        CommandGroup(title: "보기", icon: "ic.vw.panel", items: [Command]([
            Command("탐색 창(제목 목록)", enabled: !ed.headings.isEmpty, hint: "\(ed.headings.count)개") { self.choose("제목", nil, self.ed.headings.prefix(80).map { h in (String(repeating: "　", count: h.level - 1) + h.text, { self.model.moveTo(Pos(path: h.at, offset: 0)); self.flow.toTop(); self.refresh() }) }) },
            Command("읽기 모드", on: self.reading, hint: "글이 고쳐지지 않음") { self.setReading(!self.reading) }, Command("크게", hint: "⌘/Ctrl+=") { self.zoom(1) }, Command("작게", hint: "⌘/Ctrl+-") { self.zoom(-1) }, Command("보통 크기", hint: "⌘/Ctrl+0") { self.zoom(0) }, Command("한 쪽이 다 보이게") { self.wholePage() },
        ]))
    }
    var docReview: [Command] {
        let n = ed.changes, on = model.tracker != nil
        return [Command("변경 내용 추적", on: on) { self.setTracking(!on) }, Command("모두 받아들이기", enabled: n > 0, hint: "\(n)곳") { self.run("받아들이기") { self.ed.settle(accept: true, all: true) } },
                Command("모두 되돌리기(변경 취소)", enabled: n > 0) { self.run("변경 취소") { self.ed.settle(accept: false, all: true) } }, Command("여기만 받아들이기", enabled: n > 0) { self.run("받아들이기") { self.ed.settle(accept: true, all: false) } },
                Command("여기만 되돌리기", enabled: n > 0) { self.run("변경 취소") { self.ed.settle(accept: false, all: false) } }, Command("변경 표시 보기", on: ParaLayout.showsTracked) { ParaLayout.showsTracked.toggle(); self.flow.relayout() },
                Command("단어 수") { self.count() }, Command("편집 제한(읽기 전용으로 표시)", on: self.ed.isProtected) { let p = self.ed.isProtected; if self.reading { self.setReading(false) }; self.run("편집 제한") { try self.ed.protect(!p) } }]
    }
    var docExports: [(title: String, ext: String, make: () throws -> Data)] {
        let b = model.blocks, d = file.dialect, l = d.labels(b), e = ed.extras, n = (ref.name as NSString).deletingPathExtension
        return [("글 파일(txt)로 내보내기", "txt", { Data(WordExport.text(b, l).utf8) }), ("웹 문서(html)로 내보내기", "html", { WordExport.html(b, d, e.package, title: n) }), ("RTF 로 내보내기", "rtf", { WordExport.rtf(b, l) })]
    }

    // MARK: 고르기 창

    func pickColor() { pickTint("글자 색", none: "자동") { c in self.ch("글자 색", StylePatch(color: .some(c))) } }
    func pickHighlight() {
        let names: [(String, String)] = [("노랑", "yellow"), ("연두", "green"), ("하늘", "cyan"), ("분홍", "magenta"), ("파랑", "blue"), ("빨강", "red"), ("진한 노랑", "darkYellow"), ("회색", "lightGray"), ("진한 회색", "darkGray"), ("검정", "black")]
        choose("형광펜", nil, [("없음", { self.ch("형광펜", StylePatch(highlight: .some(nil))) })] + names.map { t, k in (t, { self.ch("형광펜", StylePatch(highlight: .some(WordDialect.highlights[k]))) }) })
    }
    private func pickUnderline() {
        choose("밑줄 종류", nil, [("한 줄", "single"), ("두 줄", "double"), ("굵은 줄", "thick"), ("점선", "dotted"), ("파선", "dash"), ("물결", "wave")].map { t, k in (t, { self.ch("밑줄", self.set { $0.underlineKind = k }) }) } + [("밑줄 색", { self.pickTint("밑줄 색", none: "글자 색과 같게") { c in self.ch("밑줄 색", self.set { $0.underlineColor = .some(c) }) } })])
    }
    private func askSpacing() {
        let s = model.currentStyle
        ask("자간·장평", "자간은 pt(넓게 +, 좁게 −), 장평은 %.", fields: [("자간", Self.trim(s.spacing), false), ("장평", "\(Int((s.scale * 100).rounded()))", false)]) { v in
            guard let a = Double(v[0]), let b = Double(v[1]), (-20...50).contains(a), (20...400).contains(b) else { return self.message("숫자를 확인해 주십시오") }
            self.ch("자간·장평", self.set { $0.spacing = a; $0.scale = b / 100 })
        }
    }
    private func pickCase() {
        choose("대소문자", nil, [("모두 대문자", { self.run("대문자") { self.model.mapText { $0.uppercased() } } }), ("모두 소문자", { self.run("소문자") { self.model.mapText { $0.lowercased() } } }), ("낱말 첫 글자만 대문자", { self.run("첫 글자") { self.model.mapText { $0.capitalized } } }),
                              ("대소문자 서로 바꾸기", { self.run("서로") { self.model.mapText { String($0.map { c in c.isUppercase ? Character(c.lowercased()) : c.isLowercase && c.uppercased().count == 1 ? Character(c.uppercased()) : c }) } } })])
    }
    private func pickLine() {
        choose("줄 간격", nil, [1.0, 1.15, 1.3, 1.5, 1.6, 2.0, 2.5, 3.0].map { k in ("\(Self.trim2(k))줄", { self.pa("줄 간격", self.setP { $0.line = .multiple(k) }) }) } + [("고정(pt)으로 적기", { self.ask("줄 간격(pt)", fields: [("pt", "18", false)]) { v in if let d = Double(v[0]), (1...1000).contains(d) { self.pa("줄 간격", self.setP { $0.line = .exact(d) }) } } }),
                                                                                               ("배수로 적기", { self.ask("줄 간격(배)", fields: [("배", "1.6", false)]) { v in if let d = Double(v[0]), (0.3...20).contains(d) { self.pa("줄 간격", self.setP { $0.line = .multiple(d) }) } } })])
    }
    static func trim2(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.2f", d).replacingOccurrences(of: "0$", with: "", options: .regularExpression) }
    private func askGaps() {
        let p = model.currentParaStyle
        ask("문단 앞뒤 간격(pt)", fields: [("앞", Self.trim(p.before), false), ("뒤", Self.trim(p.after), false)]) { v in if let a = Double(v[0]), let b = Double(v[1]), (0...1500).contains(a), (0...1500).contains(b) { self.pa("문단 간격", self.setP { $0.before = a; $0.after = b }) } }
    }
    private func askIndent() {
        let p = model.currentParaStyle; func mm(_ d: Double) -> String { Self.trim((d / 72 * 254).rounded() / 10) }
        ask("들여쓰기(mm)", "첫 줄은 +면 들여쓰기, −면 내어쓰기입니다.", fields: [("왼쪽", mm(p.left), false), ("오른쪽", mm(p.right), false), ("첫 줄", mm(p.first), false)]) { v in
            let n = v.compactMap(Double.init); guard n.count == 3, n[0] >= 0, n[1] >= 0 else { return self.message("숫자를 확인해 주십시오") }
            self.pa("들여쓰기", self.setP { $0.left = n[0] * 72 / 25.4; $0.right = n[1] * 72 / 25.4; $0.first = n[2] * 72 / 25.4 })
        }
    }
    private func pickBullet() { choose("글머리 모양", nil, ["•", "○", "■", "□", "◆", "▶", "✓", "※", "–", "→", "★"].map { c in (c, { self.pa("글머리", ParaPatch(list: .custom(bullet: true, format: "bullet", text: c))) }) } + [("없애기", { self.pa("글머리", ParaPatch(list: ListKind.none)) })]) }
    private func pickNumber() {
        let l: [(String, String, String)] = [("1. 2. 3.", "decimal", "%1."), ("1) 2) 3)", "decimal", "%1)"), ("(1) (2) (3)", "decimal", "(%1)"), ("① ② ③", "decimalEnclosedCircle", "%1"), ("가. 나. 다.", "ganada", "%1."), ("가) 나) 다)", "ganada", "%1)"), ("ㄱ. ㄴ. ㄷ.", "chosung", "%1."), ("A. B. C.", "upperLetter", "%1."), ("a. b. c.", "lowerLetter", "%1."), ("I. II. III.", "upperRoman", "%1."), ("i. ii. iii.", "lowerRoman", "%1."), ("제1조 제2조", "decimal", "제%1조")]
        choose("번호 모양", nil, l.map { t, f, x in (t, { self.pa("번호", ParaPatch(list: .custom(bullet: false, format: f, text: x))) }) } + [("없애기", { self.pa("번호", ParaPatch(list: ListKind.none)) })])
    }
    private func pickBorder() {
        func go(_ s: Set<String>, _ k: String = "single") { pa("문단 테두리", setP { $0.border = (s, k, 0) }) }
        choose("문단 테두리", nil, [("네 변", { go(["top", "left", "bottom", "right"]) }), ("위아래", { go(["top", "bottom"]) }), ("아래만", { go(["bottom"]) }), ("위만", { go(["top"]) }), ("왼쪽 굵은 선", { go(["left"], "thick") }), ("없애기", { go([]) })])
    }
    private func askTabs() {
        let p = model.currentParaStyle
        choose("탭 자리", p.tabs.isEmpty ? "정한 자리 없음" : p.tabs.map { "\(Self.trim(($0.at / 72 * 254).rounded() / 10))mm" }.joined(separator: " · "), [("더하기", { self.ask("탭 자리(mm)", "맞춤은 왼쪽 · 가운데 · 오른쪽, 채움선은 점 · 줄 · 없음", fields: [("자리", "80", false), ("맞춤", "왼쪽", false), ("채움선", "없음", false)]) { v in
            guard let d = Double(v[0]), d > 0 else { return }
            let a: Align = v[1].hasPrefix("가") ? .center : v[1].hasPrefix("오") ? .right : .left, l = v[2].hasPrefix("점") ? "dot" : v[2].hasPrefix("줄") ? "underscore" : ""
            self.pa("탭 자리", self.setP { $0.tabs = (p.tabs.filter { abs($0.at - d * 72 / 25.4) > 1 } + [TabStop(at: d * 72 / 25.4, align: a, leader: l)]).sorted { $0.at < $1.at } })
        } }), ("모두 지우기", { self.pa("탭 자리", self.setP { $0.tabs = [] }) })])
    }
    private func pickKeeps() {
        let p = model.currentParaStyle; func t(_ on: Bool, _ s: String) -> String { (on ? "✓ " : "") + s }
        choose("줄·쪽 나눔", nil, [(t(p.keepNext, "다음 문단과 한 쪽에"), { self.pa("나눔", self.setP { $0.keepNext = !p.keepNext }) }), (t(p.keepLines, "문단을 나누지 않기"), { self.pa("나눔", self.setP { $0.keepLines = !p.keepLines }) }), (t(p.pageBreakBefore, "문단 앞에서 쪽 나누기"), { self.pa("나눔", self.setP { $0.pageBreakBefore = !p.pageBreakBefore }) })])
    }
    func askTable() {
        ask("표", fields: [("줄 수", "3", false), ("칸 수", "3", false)]) { v in if let r = Int(v[0]), let c = Int(v[1]), (1...200).contains(r), (1...30).contains(c) { self.run("표 넣기") { self.model.insertBlocks([self.file.dialect.makeTable(rows: r, cols: c, width: self.ed.room)]) } } else { self.message("줄은 200, 칸은 30까지입니다") } }
    }
    private func pickShape() {
        choose("도형", nil, [("사각형", "rect"), ("둥근 사각형", "roundRect"), ("타원", "ellipse"), ("삼각형", "triangle"), ("마름모", "diamond"), ("오른쪽 화살표", "rightArrow"), ("아래 화살표", "downArrow"), ("육각형", "hexagon"), ("별", "star5"), ("말풍선", "wedgeRoundRectCallout")].map { t, k in (t, { self.ask("도형 안의 글", "비워도 됩니다.", fields: [("글", "", false)]) { v in self.run("도형") { self.ed.addShape(k, v[0], w: 140, h: 70) } } }) })
    }
    func askLink() {
        let now = ed.linkHere ?? ""
        ask("링크", "https://… 주소나 메일 주소, 또는 #책갈피. 비우면 링크를 풉니다.", fields: [("주소", now, false)] + (model.hasSelection || !now.isEmpty ? [] : [("보일 글", "", false)])) { v in
            var t = v[0].trimmingCharacters(in: .whitespaces); if !t.isEmpty, !t.hasPrefix("#"), !t.contains(":") { t = t.contains("@") ? "mailto:" + t : "https://" + t }
            self.run("링크") { try self.ed.setLink(t, text: v.count > 1 ? v[1] : "") }
        }
    }
    private func bookmarkMenu() {
        choose("책갈피", nil, [("여기에 새 책갈피", { self.ask("책갈피 이름", "글자로 시작하고 빈칸 없이.", fields: [("이름", "", false)]) { v in self.run("책갈피") { try self.ed.addBookmark(v[0]) } } })] + ed.bookmarks.map { b in (b.name, { self.choose(b.name, nil, [("이 자리로 가기", { self.model.moveTo(b.at); self.flow.reveal() }), ("지우기", { self.run("책갈피 지우기") { self.ed.removeBookmark(b.name) } })]) }) })
    }
    private func askBand(footer: Bool) {
        let n = footer ? "바닥글" : "머리글", now = ed.band(footer: footer)
        let go = { self.ask(n, "{쪽} {전체} {날짜} 는 저절로 바뀝니다. 모두 비우면 없어집니다.", fields: [("왼쪽", now?.left ?? "", false), ("가운데", now?.center ?? "", false), ("오른쪽", now?.right ?? "", false)]) { v in self.run(n) { try self.ed.setBand(footer: footer, v[0], v[1], v[2]) } } }
        now == nil ? choose("\(n)에 그림이나 표가 있습니다", "여기서 고치면 글로만 바뀝니다.", [("글로 바꾸기", go)]) : go()
    }
    private func pickPageNumber() {
        func go(_ f: Bool, _ l: String, _ c: String, _ r: String) { run("쪽 번호") { try ed.setBand(footer: f, l, c, r) } }
        choose("쪽 번호", nil, [("아래 가운데  1", { go(true, "", "{쪽}", "") }), ("아래 가운데  1 / 9", { go(true, "", "{쪽} / {전체}", "") }), ("아래 가운데  - 1 -", { go(true, "", "- {쪽} -", "") }), ("아래 오른쪽  1", { go(true, "", "", "{쪽}") }), ("위 오른쪽  1", { go(false, "", "", "{쪽}") }), ("없애기", { go(true, "", "", "") })])
    }
    private func pickDate() {
        func s(_ f: String) -> String { let d = DateFormatter(); d.locale = Locale(identifier: "ko_KR"); d.dateFormat = f; return d.string(from: Date()) }
        choose("날짜·시간", nil, ["yyyy-MM-dd", "yyyy년 M월 d일", "yyyy년 M월 d일 EEEE", "yyyy. M. d.", "a h:mm", "HH:mm"].map { f in (s(f), { self.run("날짜") { self.model.insert(s(f)) } }) } + [("열 때마다 바뀌는 날짜", { self.run("날짜") { self.ed.insertField("DATE \\@ \"yyyy-MM-dd\"", s("yyyy-MM-dd")) } })])
    }
    private func pickField() {
        let i = ed.extras.package.xmlIfPresent("docProps/core.xml")?.root
        choose("필드", "문서가 아는 값을 넣습니다.", [("쪽 번호", { self.run("필드") { self.ed.insertField("PAGE", "\(self.flow.layout.page(atY: self.flow.layout.caret(self.model.focus)?.minY ?? 0) + 1)") } }), ("전체 쪽 수", { self.run("필드") { self.ed.insertField("NUMPAGES", "\(self.flow.layout.pages.count)") } }), ("문서 제목", { self.run("필드") { self.ed.insertField("TITLE", i?.child("title")?.allText ?? "제목") } }), ("만든 이", { self.run("필드") { self.ed.insertField("AUTHOR", i?.child("creator")?.allText ?? "이름") } }), ("파일 이름", { self.run("필드") { self.ed.insertField("FILENAME", self.ref.name) } })])
    }
    private func askCover() { ask("표지", "문서 맨 앞에 한 쪽을 넣습니다.", fields: [("제목", "", false), ("부제", "", false), ("이름", MemoAuthor.name ?? "", false), ("날짜", WordEditor.today, false)]) { v in self.run("표지") { self.ed.cover(v[0], v[1], v[2], v[3]) } } }
    private func askCellSize() {
        ask("줄 높이·열 너비(mm)", "비워 두면 그대로 둡니다.", fields: [("줄 높이", "", false), ("열 너비", "", false)]) { v in self.run("칸 크기") { if let h = Double(v[0]), h > 0 { try self.ed.rowHeight(h * 72 / 25.4) }; if let w = Double(v[1]), w > 2 { try self.ed.colWidth(w * 72 / 25.4) } } }
    }
    private func pickTableStyle() {
        let own = file.dialect.tableStyles.filter { x in !WordEditor.looks.contains { $0.id == x.id } }
        choose("표 스타일", nil, WordEditor.looks.map { l in (l.name, { self.run("표 스타일") { try self.ed.tableStyle(l.id) } }) } + own.prefix(20).map { s in (s.name, { self.run("표 스타일") { try self.ed.tableStyle(s.id) } }) })
    }
    private func pickCellBorder() {
        let kinds: [(String, String?, Int)] = [("가는 선", "single", 4), ("굵은 선", "single", 12), ("아주 굵은 선", "single", 24), ("두 줄", "double", 6), ("점선", "dotted", 6), ("파선", "dashed", 6), ("선 지우기", nil, 0)]
        choose("어디에 그을까요?", nil, [("모든 칸", "all"), ("바깥쪽만", "out"), ("안쪽만", "in"), ("위", "top"), ("아래", "bottom"), ("왼쪽", "left"), ("오른쪽", "right")].map { t, w in (t, { self.choose("선 모양", nil, kinds.map { n, k, z in (n, { self.run("표 테두리") { try self.ed.borders(w, k, width: z) } }) }) }) })
    }
    private func pickFormula() {
        choose("계산식", "칸의 숫자를 계산해 넣습니다.", [("위의 칸 합계", "SUM", true), ("왼쪽 칸 합계", "SUM", false), ("위의 칸 평균", "AVERAGE", true), ("위의 칸 개수", "COUNT", true), ("위의 칸 가운데 가장 큰 값", "MAX", true), ("위의 칸 가운데 가장 작은 값", "MIN", true)].map { t, f, a in (t, { self.run("계산식") { try self.ed.formula(f, above: a) } }) })
    }
    private func askChart(_ p: String) {
        guard let c = ed.chart(p) else { return }
        ask("차트 자료", "줄은 세미콜론(;), 칸은 쉼표로 나눕니다. 첫 줄은 계열 이름, 첫 칸은 항목입니다.", fields: [("자료", c.table.replacingOccurrences(of: "\n", with: " ; "), false)]) { v in
            var n = c; let t = v[0].components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
            guard n.setTable(t) else { return self.message("자료를 읽지 못했습니다", "예: , 매출, 비용 ; 1월, 10, 7 ; 2월, 12, 8") }
            self.run("차트 자료") { try self.ed.setChart(p, n) }
        }
    }
    private func chartLook(_ p: String, _ c: ChartSpec) {
        func go(_ f: (inout ChartSpec) -> Void) { run("차트") { var n = c; f(&n); try ed.setChart(p, n) } }
        choose("차트", nil, [("제목", { self.ask("차트 제목", fields: [("제목", c.title, false)]) { v in go { $0.title = v[0] } } }), (c.legend ? "범례 감추기" : "범례 보이기", { go { $0.legend.toggle() } }), (c.labels ? "값 감추기" : "값 보이기", { go { $0.labels.toggle() } })])
    }
    private func pickMargins() {
        func go(_ a: Double, _ b: Double) { run("여백") { ed.margins(left: a * 72 / 25.4, right: a * 72 / 25.4, top: b * 72 / 25.4, bottom: b * 72 / 25.4) } }
        let p = ed.page; func mm(_ d: Double) -> String { Self.trim((d / 72 * 254).rounded() / 10) }
        choose("여백", nil, [("보통 (25.4mm)", { go(25.4, 25.4) }), ("좁게 (12.7mm)", { go(12.7, 12.7) }), ("넓게 (50.8 · 25.4mm)", { go(50.8, 25.4) }), ("공문서 (20 · 30mm)", { go(20, 30) }), ("직접 적기", { self.ask("여백(mm)", "왼쪽 · 오른쪽 · 위 · 아래", fields: [("왼쪽", mm(p.left), false), ("오른쪽", mm(p.right), false), ("위", mm(p.top), false), ("아래", mm(p.bottom), false)]) { v in
            let n = v.compactMap(Double.init).map { $0 * 72 / 25.4 }; guard n.count == 4, n.allSatisfy({ $0 >= 0 }), n[0] + n[1] < p.w - 60, n[2] + n[3] < p.h - 60 else { return self.message("여백이 너무 큽니다") }
            self.run("여백") { self.ed.margins(left: n[0], right: n[1], top: n[2], bottom: n[3]) }
        } })])
    }
    private func pickWatermark() { choose("워터마크", nil, ["대외비", "초안", "사본", "긴급", "견본"].map { t in (t, { self.run("워터마크") { try self.ed.watermark(t) } }) } + [("직접 적기", { self.ask("워터마크", fields: [("글", "", false)]) { v in self.run("워터마크") { try self.ed.watermark(v[0]) } } }), ("없애기", { self.run("워터마크") { try self.ed.watermark(nil) } })]) }
    private func makeToc() {
        func pages() -> (Path) -> Int { let l = flow.layout; return { p in l.frame(p).map { l.page(atY: $0.top) + 1 } ?? 1 } }
        // 목차가 들어가면 쪽이 밀리므로 한 번 더 고친다.
        run("목차") { try ed.toc(page: pages()); try ed.toc(page: pages()) }
        toast("목차를 만들었습니다")
    }
    private func noteMenu() {
        choose("각주·미주", nil, ed.notes.enumerated().map { i, n in ("\(n.end ? "미주" : "각주") \(i + 1). \(n.text.prefix(40))", { self.choose(n.text, nil, [("이 자리로 가기", { self.model.moveTo(n.at); self.flow.reveal() }), ("고치기", { self.ask("내용", fields: [("내용", n.text.replacingOccurrences(of: "\n", with: " "), false)]) { v in self.run("각주 고치기") { try self.ed.setNote(n.id, end: n.end, v[0]) } } }), ("지우기", { self.run("각주 지우기") { self.ed.removeNote(n.at) } })]) }) })
    }
    private func count() {
        let t = model.hasSelection ? model.selectedText : WordExport.text(model.blocks, [:]), words = t.split(whereSeparator: \.isWhitespace).count
        message(model.hasSelection ? "고른 글" : "단어 수", "쪽 \(flow.layout.pages.count) · 낱말 \(words) · 글자(공백 빼고) \(t.filter { !$0.isWhitespace }.count) · 글자(공백 넣고) \(t.filter { !$0.isNewline }.count) · 문단 \(model.paths.count)")
    }

    // MARK: 찾기

    private func askReplaceEach() {
        ask("하나씩 바꾸기", fields: [("찾을 글", lastFind, false), ("바꿀 글", "", false)]) { v in guard !v[0].isEmpty else { return }; self.lastFind = v[0]; self.model.moveTo(self.model.ordered.0); self.replaceStep(v[0], v[1], 0) }
    }
    private func replaceStep(_ a: String, _ b: String, _ n: Int) {
        guard model.find(a) else { return toast(n > 0 ? "\(n)곳을 바꿨습니다" : "‘\(a)’ 없음") }
        flow.reveal(); refresh()
        choose("바꿀까요?", "\(a) → \(b)", [("바꾸기", { self.run("바꾸기") { b.isEmpty ? self.model.deleteBackward() : self.model.insert(b) }; self.replaceStep(a, b, n + 1) }), ("건너뛰기", { self.replaceStep(a, b, n) }), ("나머지 모두 바꾸기", { let k = self.model.replaceAll(a, with: b); self.toast("\(n + k)곳을 바꿨습니다"); self.flow.reveal(); self.refresh() })], cancel: "그만")
    }
    private func askExact() {
        ask("가려 찾기", fields: [("찾을 글", lastFind, false)]) { v in guard !v[0].isEmpty else { return }; self.lastFind = v[0]
            func go(_ e: Bool, _ w: Bool) { if self.model.find(v[0], exact: e, word: w) { self.flow.reveal() } else { self.toast("‘\(v[0])’ 없음") }; self.refresh() }
            self.choose("무엇을 가릴까요?", nil, [("대소문자를 가려서", { go(true, false) }), ("낱말 전체가 같은 것만", { go(false, true) }), ("둘 다", { go(true, true) })])
        }
    }
    private func askPage() { ask("쪽으로 이동", "1 ~ \(flow.layout.pages.count)", fields: [("쪽", "", false)]) { v in if let n = Int(v[0]) { self.goPage(n) } } }
    func goPage(_ n: Int) {
        let l = flow.layout, k = min(max(1, n), l.pages.count) - 1
        if let f = l.frames.first(where: { f in f.tops.contains { l.page(atY: $0 + 1) >= k } }) { let i = f.tops.firstIndex { l.page(atY: $0 + 1) >= k } ?? 0; model.moveTo(Pos(path: f.path, offset: f.layout.lines[i].range.lowerBound)); flow.toTop(); refresh() }
    }
    private func copyFormat() {
        let (a, _) = model.ordered; guard let p = model.para(a.path) else { return }
        brush = (p.template(at: model.hasSelection ? a.offset + 1 : a.offset).props, p.pPr); toast("서식을 복사했습니다. 바를 글을 고르고 ‘서식 바르기’")
    }
    private func pasteFormat() { guard let b = brush else { return }; run("서식 바르기") { ed.paint(rPr: b.rPr, pPr: b.pPr) } }
}

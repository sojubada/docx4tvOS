# docx4tvOS 0.1.0 — 많이 쓰는 기능 넣기

워드에서 많이 쓰는 기능의 구현률을 23% 에서 **128/161 = 79.5%** 로 올렸다. 세는 기준은 `mcp/features/docx.txt`(됨 ÷ (됨+일부+없음), 범위 밖은 뺌).

## 쓰는 법

- **F8**(⌘/Ctrl+H, 도구 막대 첫 단추) = 모든 기능. 왼쪽 묶음, 오른쪽 명령
- 첫 화면 → 진단 → **기능 시험 연결** = 맥의 MCP 가 기능 목록 엑셀대로 시험(기본 꺼짐, 켤 때마다 새 번호)

## 들어간 것

| 기능 | 자리 |
|---|---|
| 글꼴·취소선·첨자·자간·장평·음영·서식 복사 | App/UI/DocCommands.swift, App/Core/WordDocument.swift |
| 줄·문단 간격, 탭, 테두리, 번호 모양, 스타일 만들기 | App/Core/WordTables.swift |
| 표 줄·열·합치기·스타일·계산식 | App/Core/WordTables.swift |
| 그림·도형·차트·링크·책갈피·각주·목차·캡션 | App/Core/WordInsert.swift |
| 용지·여백·단·머리글·바닥글·워터마크·편집 제한 | App/Core/WordSection.swift, App/UI/PageFurniture.swift |
| 변경 내용 추적 | App/Core/WordSection.swift 의 WordTracker |
| txt·html·rtf 내보내기, txt·md 열기, 서식 파일 | App/Core/WordExport.swift |
| 모든 기능 창·색 고르기 | `Shared/UI/CommandSheet.swift` |
| 기능 시험 연결 | `Shared/App/TestPort.swift`, `Shared/App/Autopilot.swift` |

## 시험

공개판 v0.1.0-32. 시뮬레이터(tvOS 16.4) 전체 시험 403항목 통과, 실패 0. 기능 목록의 자동 시험 119개 모두 통과([실행 52258633549](https://github.com/sojubada/docx4tvOS/actions/runs/52258633549)). 리모컨 시험(XCUITest)도 통과.

**실제 애플TV, 실제 마이크로소프트 오피스에서는 아직 확인하지 못했다.** 저장한 파일은 python 라이브러리와 LibreOffice 로 열어 보았다.

## 기기에서 볼 것

- [ ] 그림(아이폰 사진 등 큰 것)을 넣고 저장한 파일이 워드에서 열리는지
- [ ] 머리글·쪽 번호를 넣은 문서의 쪽 나눔이 워드와 얼마나 다른지
- [ ] 변경 추적을 켜고 고친 파일을 워드에서 받아들이기·되돌리기
- [ ] F8 창을 리모컨·키보드·마우스로 고르기
- [ ] 기능 시험 연결: 맥에서 닿는지(같은 공유기)

## 문제가 생기면

- 설치 되돌리기: 이전 릴리즈의 tipa. 저장은 여전히 사본이 기본이고, 덮어쓰면 `.bak` 이 남는다
- 코드 되돌리기: 이 판의 커밋을 되돌리면 된다. 기능 시험 연결만 빼려면 진단 화면의 단추 줄과 `TestPort.swift` 를 지운다
- 로그: `command | 이름 … ms=`(된 일) · `command refused | 이름 — 까닭`(못 한 일) · `test port | on/off/wrong pin`

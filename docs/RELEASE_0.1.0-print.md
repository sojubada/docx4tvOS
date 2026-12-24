# docx4tvOS 0.1.0 — AirPrint 인쇄

## 들어간 것

| 기능 | 자리 |
|---|---|
| 프린터 말(IPP) 만들기·읽기, AirPrint 그림(URF) 압축, 프린터 능력 읽기, 쪽 범위 | `Shared/Core/Ipp.swift` |
| 프린터 찾기(봉주르)·기억 | `Shared/Print/PrinterFinder.swift` |
| 보내기, 바쁠 때 기다리기, 형식·설정 거절 때 바꿔 보내기, 끝날 때까지 지켜보기 | `Shared/Print/PrinterClient.swift` |
| PDF·URF 만들기, 미리보기, 메모 목록 쪽 | `Shared/Print/PrintRenderer.swift` |
| 인쇄 화면 | `Shared/Print/PrintViewController.swift` |
| 이 앱의 쪽 나누기(고른 문서의 쪽 배치 그대로) | `App/UI/PrintSource.swift` |
| 글 그리기를 화면에서 떼어 냄(화면과 인쇄가 같이 씀) | `Shared/UI/FlowPainter.swift` |

## 확인한 것

tvOS 16.4 시뮬레이터에서 맥의 가상 AirPrint 프린터 두 대(PDF 를 받는 것, URF 만 받는 것)로: 저절로 찾기, 주소로 추가, 매수·양면·흑백, 메모 목록 붙이기, 끝까지 인쇄. 프린터가 받은 PDF 의 쪽 수·글, URF 의 크기·내용을 다시 풀어 확인. URF 는 CUPS 라이브러리로도 풀어 봄.

## 기기에서 볼 것 (아직 확인하지 못함)

- [ ] 실제 프린터에서 종이로 나오는지, 여백·크기·색
- [ ] 프린터가 목록에 저절로 나오는지(안 나오면 주소로 추가)
- [ ] 양면: 뒷면이 거꾸로 나오지 않는지
- [ ] 용지 없음·걸림 알림

## 문제가 생기면

- 앱 안에서: 인쇄 화면의 "보내는 형식"을 PDF ↔ 그림으로 바꿉니다.
- 설치 되돌리기: 이전 릴리즈의 tipa 를 다시 설치합니다. 문서 저장 쪽은 바꾸지 않았습니다.
- 코드 되돌리기: `EditorViewController.printDocument` 의 부름(⌘P)과 각 화면의 `printTool` 한 줄을 빼면 인쇄 화면이 나오지 않습니다.
- 로그(첫 화면 → 진단): `[Print] printer found` → `printer ready`(프린터가 알린 형식·용지) → `document`(쪽·바이트) → `accepted`(status=0) → `job end`. `refused` 의 status 번호가 프린터가 거절한 까닭입니다.

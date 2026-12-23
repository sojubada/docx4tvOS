# docx4tvOS 0.1.0 — 첫 릴리즈 (메모 기능 포함)

## 들어간 것

| 기능 | 자리 |
|---|---|
| 쪽 보기에서 바로 입력, 글자·문단 서식, 표 칸·줄, 찾기·바꾸기 | `App/Core/WordDocument.swift`, `App/UI/DocumentViewController.swift` |
| 이 기기·WebDAV·FTP 열기와 안전 저장(.bak) | `Shared/Remote/{FileStore,RemoteClients,WebDAVClient}.swift` |
| 키보드(한글 두벌식)·X1 마우스·리모컨 | `Shared/Input/`, `Shared/UI/EditorViewController.swift` |
| 메모 달기·답글·고치기·지우기, 목록 | `App/Core/WordMemos.swift`, `Shared/UI/MemoPanel.swift` |
| 복구본·저장 검증·진단 | `Shared/UI/EditorViewController.swift`, `Shared/Diag/` |

## 시뮬레이터에서 확인한 것 (tvOS 16.4)

입력·서식·저장, 한글 조합, 마우스 끌기·두 번 누르기·오른쪽 메뉴, WebDAV·FTP 열기와 덮어쓰기, 새 문서, 오른쪽 목록에서 메모 달기·답글·되돌리기, 리모컨 무작위 누르기 80회, 3,000문단 문서 열고 끝으로 이동·입력. 저장한 파일은 python 라이브러리로 다시 열어 내용을 견주었습니다.

## 기기에서 볼 것 (아직 확인하지 못함)

- [ ] TrollStore 설치와 첫 실행. 첫 화면 "이 기기" 옆이 "앱 안 폴더"이면 공용 폴더를 만들지 못한 것입니다.
- [ ] 블루투스 키보드: 키보드 맞추기 뒤 Ctrl(⌘)+S, 한/영 전환. 글자가 두 번 들어가지 않는지
- [ ] X1 마우스 중계기 연결
- [ ] 실제 NAS 의 WebDAV·FTP 열기와 저장
- [ ] 머리말·글상자·도형이 있는 실제 문서: 저장 뒤 PC 워드에서 그대로인지

- [ ] 메모: 애플TV에서 단 메모·답글이 PC 오피스에서 메모로 보이는지, PC 에서 단 메모가 애플TV에서 보이는지 (LibreOffice·python 으로만 확인했고 실제 MS 오피스로는 확인하지 못함)

## 문제가 생기면

- 설치 되돌리기: 이전 릴리즈의 tipa 를 다시 설치합니다(첫 릴리즈라 이번에는 앱을 지우면 됩니다).
- 문서 되돌리기: 덮어쓴 파일 옆의 `.bak` 을 이름만 바꿔 씁니다.
- 로그: 첫 화면 → 진단. 분류별 단계는 앱 안에서 바꾸므로 로그 때문에 다시 릴리즈할 필요가 없습니다.
- 볼 곳: `[Parse] opened` → `[UI] screen enter` → `[Save]` 순서로 이어지는지. 입력 문제는 `[Input]`, 연결은 `[Network]`, 저장은 `[Save]`.

# 기능 목록(엑셀)과 기능 시험 MCP

- `office4tvos-features.xlsx` — docx·xlsx·pptx 4tvOS 의 기능 목록. 시트마다 한 앱, 한 줄에 한 기능
  - 구현(됨·일부·없음·범위 밖), 앱에서 하는 법, 시험 문서, 시험 명령, 시뮬레이터·기기 결과, 시각, 메모
- `tvtest_mcp.py` — 이 엑셀을 읽어 애플TV 의 앱에 시험을 시키고, 결과를 같은 엑셀에 적는 MCP 서버
- `fixtures/` — 시험 문서
- `features/*.txt`, `build_list.py` — 엑셀을 만드는 원본. 기능을 더하면 여기를 고치고 `python3 build_list.py`(적힌 결과는 이어받는다)

## 준비(맥에서 한 번)

1. 이 저장소를 받는다: `git clone https://github.com/sojubada/docx4tvOS ~/docx4tvOS`
2. 파이썬 3.9 이상과 openpyxl: `python3 -m pip install --user openpyxl`
3. Claude Desktop → 설정 → 개발자 → 구성 편집, 아래를 넣고 다시 켠다

```json
{ "mcpServers": { "office4tvos": { "command": "python3", "args": ["/Users/이름/docx4tvOS/mcp/tvtest_mcp.py"] } } }
```

Claude Code 는 `claude mcp add office4tvos -- python3 ~/docx4tvOS/mcp/tvtest_mcp.py`

## 시험하기

1. 애플TV 앱 첫 화면 → 진단 → **기능 시험 연결 켜기**. 주소와 번호 여섯 자리가 나온다(맥과 같은 공유기에 있어야 한다)
2. Claude 에게: "docx 앱 192.168.0.20, 번호 123456 으로 연결하고 기능 시험 돌려 줘"
3. 결과는 엑셀의 ‘기기’ 칸에 적힌다. 시험하는 동안 엑셀 파일은 닫아 둔다

MCP 없이 명령으로도 된다: `python3 tvtest_mcp.py run docx --host 192.168.0.20 --pin 123456` · `python3 tvtest_mcp.py report`

## 안전

- 연결은 꺼져 있는 것이 기본이다. 번호는 켤 때마다 새로 만들고, 5번 틀리거나 2시간 안 쓰거나 앱을 끄면 꺼진다
- 연결이 켜져 있는 동안 번호를 아는 사람은 그 앱의 화면을 보고 조작할 수 있다. 다 쓰면 끈다
- 암호화하지 않은 집 안 통신이다. 바깥 인터넷에 포트를 열지 않는다
- 시험은 시험 문서만 열고, 저장은 하지 않는다. 앱에서 열려 있던 문서는 저장하지 않고 닫히므로 먼저 저장한다

## 시험 명령

| 명령 | 뜻 |
|---|---|
| `at 자리` | docx: `3`(셋째 문단) · `3:0-5` · `글:낱말` · `표:1,2` / xlsx: `B3` · `시트!A1:B2` / pptx: `2`(슬라이드) · `2/3`(셋째 개체) · `칸:1,2` |
| `do 묶음/명령` | ‘모든 기능’(F8)의 명령 |
| `tap 이름` · `field 번호 글` | 단추·항목 누르기 · 입력 창의 칸 채우기(0부터) |
| `maybe 이름` | 있으면 누르고 없으면 넘어가기 |
| `key ctrl+b` · `type abc` · `click x y` · `drag x y x y` | 키보드 · 마우스 |
| `is 자리 = 값` · `expect 글` · `absent 글` · `xml 부분 글` · `noxml 부분 글` | 확인 |
| `until 글` · `wait 초` · `clear` | 기다리기 · 창 닫기 |

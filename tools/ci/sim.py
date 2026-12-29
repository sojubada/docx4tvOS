#!/usr/bin/env python3
"""macOS 러너: 시뮬레이터에 앱을 깔고, Autopilot 시나리오(키보드·마우스 신호)를 돌리고, 화면·저장 결과를 모은다.
WebDAV(8080)·FTP(2121) 서버를 러너에 띄워 실제 접속·열기·저장을 시험한다. 사용: sim.py 앱.app 확장자 [tvOS 판]"""
import glob, json, os, plistlib, re, shutil, subprocess, sys, threading, time
app, ext = sys.argv[1], sys.argv[2]; want = sys.argv[3] if len(sys.argv) > 3 and sys.argv[3] != "latest" else ""
OUT = os.path.abspath("out"); shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT)
rows = []
def add(ok, name, d=""): rows.append((ok, name, str(d))); print("PASS" if ok else "FAIL", name, str(d).replace("\n", " / "), flush=True)
def sh(*a, check=True, timeout=900):
    p = subprocess.run(a, capture_output=True, text=True, timeout=timeout)
    if check and p.returncode: raise RuntimeError(f"{a[:5]} {p.stdout[-800:]} {p.stderr[-800:]}")
    return p.stdout
sim = lambda *a, **k: sh("xcrun", "simctl", *a, **k)

rem = {k: os.path.abspath(f"srv/{k}") for k in ("dav", "ftp")}
for k, d in rem.items():
    shutil.rmtree(d, ignore_errors=True); os.makedirs(d + "/문서")
    shutil.copy(f"Tests/fixtures/1-sample.{ext}", f"{d}/문서/원격 시험.{ext}")
def dav():
    from wsgidav.wsgidav_app import WsgiDAVApp
    from cheroot import wsgi
    cfg = {"host": "127.0.0.1", "port": 8080, "provider_mapping": {"/": rem["dav"]}, "simple_dc": {"user_mapping": {"*": {"rob": {"password": "pw1"}}}}, "verbose": 1, "logging": {"enable": False}}
    wsgi.Server(("127.0.0.1", 8080), WsgiDAVApp(cfg)).start()
def ftp():
    from pyftpdlib.authorizers import DummyAuthorizer
    from pyftpdlib.handlers import FTPHandler
    from pyftpdlib.servers import FTPServer
    a = DummyAuthorizer(); a.add_user("rob", "pw1", rem["ftp"], perm="elradfmwMT"); FTPHandler.authorizer = a; FTPHandler.permit_foreign_addresses = True
    FTPServer(("127.0.0.1", 2121), FTPHandler).serve_forever()
for f in (dav, ftp): threading.Thread(target=f, daemon=True).start()

# 가상 AirPrint 프린터 둘(맥에 든 CUPS 시험 도구): 하나는 PDF 를, 하나는 AirPrint 그림(URF)만 받는다. 받은 것은 그대로 남긴다.
prn, IPP = os.path.abspath("srv/print"), shutil.which("ippeveprinter")
shutil.rmtree(prn, ignore_errors=True)
def printer(port, kind, formats):
    os.makedirs(f"{prn}/{kind}", exist_ok=True)
    return subprocess.Popen([IPP, "-2", "-k", "-v", "-p", str(port), "-d", f"{prn}/{kind}", "-f", formats, "-s", "60,60", "-M", "Test", "-m", kind.upper(), "-r", "_universal", f"시험 {kind.upper()} 프린터"], stdout=open(f"{prn}/{kind}.log", "w"), stderr=subprocess.STDOUT)
printers = [printer(8631, "pdf", "application/pdf,image/urf"), printer(8632, "urf", "image/urf")] if IPP else []
time.sleep(1.5)
add(bool(printers) and all(p.poll() is None for p in printers), "가상 프린터", f"{IPP} " + " ".join(str(p.poll()) for p in printers))

rts = [r for r in json.loads(sim("list", "-j", "runtimes"))["runtimes"] if r.get("isAvailable") and "tvOS" in r["name"] and r["version"].startswith(want)]
rt = max(rts, key=lambda r: [int(x) for x in r["version"].split(".")])
types = [t for t in (rt.get("supportedDeviceTypes") or json.loads(sim("list", "-j", "devicetypes"))["devicetypes"]) if "Apple-TV" in t["identifier"]]
types.sort(key=lambda t: ("1080" in t["name"], "3rd" not in t["name"], "4K" not in t["name"]))
U = sim("create", "office", types[0]["identifier"], rt["identifier"]).strip()
t0 = time.time(); sim("bootstatus", U, "-b"); add(True, "시뮬레이터", f"{types[0]['name']} tvOS {rt['version']} {time.time() - t0:.0f}초")
info = plistlib.load(open(f"{app}/Info.plist", "rb")); bid, exe = info["CFBundleIdentifier"], info["CFBundleExecutable"]
sim("install", U, app)
data = sim("get_app_container", U, bid, "data").strip()
files = f"{data}/Library/Caches/Files"; os.makedirs(files, exist_ok=True)
for f in glob.glob(f"Tests/fixtures/*.{ext}") + glob.glob("Tests/fixtures/*.csv") * (ext == "xlsx") + glob.glob("Tests/fixtures/*.png"): shutil.copy(f, files)
ap = f"{data}/Library/Caches/autopilot"
def pid_of(): return next((l.split()[0] for l in sim("spawn", U, "launchctl", "list", check=False).splitlines() if bid in l and l.split()[0].isdigit()), None)
def stall(name):
    """앱이 멈춘 것 같을 때 그 순간 무엇을 하고 있었는지(스레드마다 호출 자리)를 남긴다."""
    p = pid_of()
    if not p: return print("STALL", name, "앱 없음", flush=True)
    f = f"{OUT}/stall-{name}.txt"; sh("sample", p, "3", "-file", f, check=False)
    t = open(f, errors="replace").read() if os.path.exists(f) else ""
    print("STALL", name, "pid", p, flush=True); print("\n".join(l for l in t[t.find("Call graph"):].splitlines()[:90]), flush=True)

for sc in sorted(glob.glob("Tests/sim/*.txt")):
    name = os.path.basename(sc)[:-4]
    if len(sys.argv) > 4 and not re.search(sys.argv[4], name): continue
    if "stress" in name and (len(sys.argv) <= 4 or "stress" not in sys.argv[4]): continue
    steps = [l.strip() for l in open(sc, encoding="utf-8") if l.strip() and not l.startswith("#")]
    shutil.rmtree(ap, ignore_errors=True)
    # 끄자마자 다시 켜면 tvOS 26 시뮬레이터가 앱을 뒤에 둔 채로 두는 일이 있다. 쉬었다 켜고, 첫 결과가 안 오면 한 번 더 켠다.
    for go in range(3):
        sim("terminate", U, bid, check=False); time.sleep(3)
        sim("launch", U, bid, "-keyboard.setupOffered", "YES", "-autopilot", ";".join(steps))
        wait = time.time() + 25
        while time.time() < wait and not os.path.exists(f"{ap}/result.txt"): time.sleep(0.3)
        if os.path.exists(f"{ap}/result.txt"): break
    end = time.time() + 60 + 4 * len(steps); size, since, told = 0, time.time(), False
    while time.time() < end and not os.path.exists(f"{ap}/done"):
        for r in glob.glob(f"{ap}/*.req"):
            sim("io", U, "screenshot", "--type=jpeg", f"{OUT}/{name}-{os.path.basename(r)[:-4]}.jpg", check=False); os.remove(r)
        if exe not in sim("spawn", U, "launchctl", "list", check=False) and bid not in sim("spawn", U, "launchctl", "list", check=False): break
        n = os.path.getsize(f"{ap}/result.txt") if os.path.exists(f"{ap}/result.txt") else 0
        if n != size: size, since = n, time.time()
        if time.time() - since > 70 and not told: told = True; stall(name)
        time.sleep(0.2)
    for x in glob.glob(f"{ap}/*.jpg"): shutil.copy(x, f"{OUT}/{name}-{os.path.basename(x)}")
    done = os.path.exists(f"{ap}/done")
    res = open(f"{ap}/result.txt", encoding="utf-8").read().splitlines() if os.path.exists(f"{ap}/result.txt") else []
    for l in [x for x in res if x[:5] in ("PASS ", "FAIL ")]: add(l.startswith("PASS"), f"[{name}]", l[5:])
    if not done:
        sim("io", U, "screenshot", "--type=jpeg", f"{OUT}/{name}-STUCK.jpg", check=False); add(False, f"[{name}] 완주", "중간에 멈추거나 꺼짐")
# 기능 목록의 시험: 앱의 ‘기능 시험 연결’에 MCP 서버의 코드로 붙어 하나씩 돌린다(기기에서 하는 것과 같은 길).
if (len(sys.argv) <= 4 or not sys.argv[4] or "features" in sys.argv[4]) and os.path.exists(f"mcp/features/{ext}.txt"):
    sim("terminate", U, bid, check=False); time.sleep(3)
    sim("launch", U, bid, "-keyboard.setupOffered", "YES", "-testport", "123456"); time.sleep(6)
    os.makedirs(f"{OUT}/mcp", exist_ok=True); book = f"{OUT}/mcp/features.xlsx"
    env = {**os.environ, "TVTEST_BOOK": book, "TVTEST_FIXTURES": os.path.abspath("Tests/fixtures")}
    shutil.copy(f"App/Resources/blank.{ext}", "Tests/fixtures")
    subprocess.run([sys.executable, "mcp/build_list.py", book], check=True)
    more = [x for o in re.findall(r"features:([^|]+)", sys.argv[4] if len(sys.argv) > 4 else "") for k in o.split(",") for x in ("--only", k)]
    p = subprocess.Popen([sys.executable, "mcp/tvtest_mcp.py", "run", ext, "--host", "127.0.0.1", "--pin", "123456", "--target", "시뮬레이터", *more], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
    n = 0; heard = [time.time(), False]
    def listen():
        while p.poll() is None:
            if time.time() - heard[0] > 100 and not heard[1]: heard[1] = True; stall("features")
            time.sleep(2)
    threading.Thread(target=listen, daemon=True).start()
    for l in p.stdout:
        heard[0] = time.time()
        if l[:5] in ("PASS ", "FAIL "): add(l.startswith("PASS"), "[기능]", l[5:].strip()); n += 1
        else: print(l.rstrip(), flush=True)
    add(p.wait() in (0, 1) and n > 0, "[기능] 완주", f"{n}개")
    for x in glob.glob(f"{ap}/*.jpg"): shutil.copy(x, f"{OUT}/기능-{os.path.basename(x)}")
pid = next((l.split()[0] for l in sim("spawn", U, "launchctl", "list", check=False).splitlines() if bid in l and l.split()[0].isdigit()), None)
if pid:
    m = re.search(r"phys_footprint:\s*([\d.]+)\s*(\w+)", sh("footprint", "-p", pid, check=False) or "")
    add(True, "메모리", m.group(0) if m else "측정 못 함")
sim("terminate", U, bid, check=False)
shutil.copytree(files, f"{OUT}/files", dirs_exist_ok=True)
for k, d in rem.items(): shutil.copytree(d, f"{OUT}/{k}", dirs_exist_ok=True)
for p in printers: p.terminate()
if os.path.isdir(prn): shutil.copytree(prn, f"{OUT}/print", dirs_exist_ok=True)
for f in glob.glob(f"{data}/Library/Caches/Diag/*"): shutil.copy(f, OUT)
time.sleep(3)
crash = [f for f in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/**/*.ips"), recursive=True) if os.path.getmtime(f) >= t0 and os.path.basename(f).startswith(exe)]
for f in crash: shutil.copy(f, OUT)
add(not crash, "크래시", f"{len(crash)}건")
# 기능 목록만 돌렸으면 시나리오가 남기는 파일이 없다.
checks = [["Tests/sim/verify.py", OUT]] * (len(sys.argv) <= 4 or not sys.argv[4].startswith("features")) + ([["tools/ci/printcheck.py", OUT, "Tests/sim/print.json"]] if len(sys.argv) <= 4 or re.search(sys.argv[4], "6-print") else [])
for a in checks:
    p = subprocess.run([sys.executable, *a], capture_output=True, text=True)
    for l in (p.stdout + p.stderr).splitlines(): add(l.startswith("PASS"), "저장 결과", l)
sim("shutdown", U, check=False); sim("delete", U, check=False)
bad = [r for r in rows if not r[0]]
md = f"## 시뮬레이터 시험 — {bid}\n\n통과 {len(rows) - len(bad)} · 실패 {len(bad)}\n\n" + "\n".join(f"- {'✅' if o else '❌'} {n} {d}" for o, n, d in rows) + "\n"
open(f"{OUT}/report.md", "w").write(md)
if os.environ.get("GITHUB_STEP_SUMMARY"): open(os.environ["GITHUB_STEP_SUMMARY"], "a").write(md)
sys.exit(bool(bad))

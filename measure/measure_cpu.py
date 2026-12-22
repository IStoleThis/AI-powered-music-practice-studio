"""Runs the app in the simulator and reports how much processor time it uses in each situation."""
import json, os, re, statistics, subprocess, sys, time

UDID, LABEL, APP = sys.argv[1:4]
BUNDLE = "com.istolethis.musicpractice"
REPEATS = 3

def sh(*args, check=True, timeout=120):
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if check and result.returncode:
        raise RuntimeError(f"{args}: {result.stderr[-400:]}")
    return result.stdout

def cpu_times():
    """Processor seconds used so far by every process that belongs to the simulator."""
    found = {}
    for line in sh("ps", "-axo", "pid=,cputime=,command=").splitlines():
        parts = line.split(None, 2)
        if len(parts) < 3: continue
        pid, used, command = parts
        if "CoreSimulator" not in command and "MusicPracticeApp" not in command and "simruntime" not in command: continue
        fields = [float(x) for x in re.split("[:-]", used)]
        seconds = 0.0
        for value in fields: seconds = seconds * 60 + value
        found[int(pid)] = (seconds, command)
    return found

def kind(pid, command, app_pid):
    if pid == app_pid: return "app"
    if "WebKit.WebContent" in command: return "score page"
    if "WebKit.GPU" in command: return "web graphics"
    if "backboardd" in command or "SimRender" in command or "SimMetal" in command: return "drawing"
    return "rest"

SCENARIOS = {
    "Open on Library, nothing playing": (["-screenshotTab", "library"], False),
    "Song open on Practice, paused": (["-screenshotTab", "practice"], False),
    "Playing on Practice": (["-screenshotTab", "practice", "-measurePlay", "YES"], True),
    "Playing with sheet music": (["-screenshotTab", "practice", "-screenshotSheet", "YES", "-screenshotSheetPlay", "YES",
                                  "-sheetMusicLayout", "both"], True),
    "Playing a lesson": (["-screenshotTab", "learn", "-screenshotLesson", "YES", "-measurePlay", "YES",
                          "-sheetMusicLayout", "tab"], True),
}

SHEET = SCENARIOS["Playing with sheet music"][0]
SCENARIOS["Sheet music, stepping cursor"] = (SHEET + ["-measureCalm", "YES"], True)
SCENARIOS["Sheet music, original guitar"] = (SHEET + ["-practiceGuitarSound", "original"], True)
LESSON = SCENARIOS["Playing a lesson"][0]
SCENARIOS["Sheet music, zoom off"] = (SHEET + ["-zoomWhilePlaying", "NO"], True)
SCENARIOS["Lesson, zoom off"] = (LESSON + ["-zoomWhilePlaying", "NO"], True)
SCENARIOS["Sheet music, sideways"] = (SHEET + ["-screenshotLandscape", "YES"], True)
SCENARIOS["Lesson, one bar repeating"] = (LESSON + ["-measureRepeat", "YES"], True)
SCENARIOS["Lesson, stepping cursor"] = (SCENARIOS["Playing a lesson"][0] + ["-measureCalm", "YES"], True)
if os.environ.get("ONLY"):
    SCENARIOS = {name: SCENARIOS[name] for name in os.environ["ONLY"].split("|")}

sh("xcrun", "simctl", "install", UDID, APP)
data = sh("xcrun", "simctl", "get_app_container", UDID, BUNDLE, "data").strip()
state = f"{data}/Documents/measure-state.txt"
results = {}
for name, (arguments, plays) in SCENARIOS.items():
    runs = []
    for attempt in range(REPEATS + 2):
        if len(runs) == REPEATS: break
        sh("xcrun", "simctl", "terminate", UDID, BUNDLE, check=False)
        time.sleep(1.5)
        if os.path.exists(state): os.remove(state)
        out = sh("xcrun", "simctl", "launch", UDID, BUNDLE, "-screenshotDemo", "YES", "-measureLog", "YES", *arguments)
        app_pid = int(out.strip().split(":")[-1])
        def last_state():
            try: return open(state).read().strip().splitlines()[-1]
            except (FileNotFoundError, IndexError): return ""
        deadline = time.time() + 40
        if plays:
            while "playing=true" not in last_state() and time.time() < deadline: time.sleep(0.25)
            if "playing=true" not in last_state():
                print(f"[{LABEL}] {name}: never started playing ({last_state()!r})", flush=True); continue
            time.sleep(2)
        else:
            while not last_state() and time.time() < deadline: time.sleep(0.25)
            time.sleep(6)
        # `top` adds what ps can't: how often the app wakes the processor, and Apple's energy score.
        top = subprocess.Popen(["top", "-l", "2", "-s", "11", "-pid", str(app_pid), "-stats", "pid,cpu,idlew,power"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        first, began = cpu_times(), time.time()
        time.sleep(12)
        second, elapsed = cpu_times(), time.time() - began
        try:
            rows = [l.split() for l in top.communicate(timeout=20)[0].splitlines()]
        except subprocess.TimeoutExpired:
            top.kill(); rows = []
        rows = [r for r in rows if r and r[0].rstrip("*") == str(app_pid)]
        if len(runs) == 0: print(f"[{LABEL}] top says {rows}", flush=True)
        end_state = last_state()
        if plays and "playing=true" not in end_state:
            print(f"[{LABEL}] {name}: stopped early ({end_state!r})", flush=True); continue
        used = {"app": 0.0, "score page": 0.0, "web graphics": 0.0, "drawing": 0.0, "rest": 0.0}
        for pid, (seconds, command) in second.items():
            before = first.get(pid, (seconds, command))[0]
            used[kind(pid, command, app_pid)] += (seconds - before) / elapsed * 100
        runs.append(used)
        print(f"[{LABEL}] {name} run {len(runs)}: " + ", ".join(f"{k} {v:.1f}" for k, v in used.items()) + f"  ({end_state})", flush=True)
    if runs:
        results[name] = {k: statistics.median(r[k] for r in runs) for k in runs[0]}
        results[name]["drawing"] = statistics.median(r["drawing"] for r in runs)
        results[name]["app + score"] = statistics.median(r["app"] + r["score page"] + r["web graphics"] for r in runs)
def profile(name, arguments):
    """Where the app's time goes: samples its call stacks for ten seconds."""
    sh("xcrun", "simctl", "terminate", UDID, BUNDLE, check=False); time.sleep(1.5)
    if os.path.exists(state): os.remove(state)
    pid = sh("xcrun", "simctl", "launch", UDID, BUNDLE, "-screenshotDemo", "YES", "-measureLog", "YES", *arguments).strip().split(":")[-1].strip()
    deadline = time.time() + 40
    while time.time() < deadline:
        try:
            if "playing=true" in open(state).read(): break
        except FileNotFoundError: pass
        time.sleep(0.25)
    time.sleep(2)
    out = f"/tmp/profile.txt"
    subprocess.run(["sudo", "-n", "sample", pid, "10", "1", "-mayDie", "-file", out], capture_output=True, timeout=90)
    lines = sh("sudo", "-n", "cat", out).splitlines()
    print(f"PROFILE {name}")
    graph = [l for l in lines[: next((i for i, l in enumerate(lines) if l.startswith("Total number in stack")), len(lines))]]
    waiting = ("mach_msg", "__psynch", "__workq_kernreturn", "semaphore_wait", "__ulock_wait", "kevent", "__semwait", "start_wqthread")
    for i, line in enumerate(graph):
        m = re.match(r"^    (\d+) (Thread_.*)", line)
        if m: print("THREAD", m.group(1), m.group(2)[:100])
    # The app's own functions, and the big system ones, by samples spent below them.
    totals = {}
    for line in graph:
        m = re.match(r"^[\s+!:|]*(\d+) (.+?)  \(in ([^)]+)\)", line)
        if not m: continue
        count, symbol, image = int(m.group(1)), m.group(2), m.group(3)
        if image == "MusicPracticeApp" or re.search(r"CA::Transaction::commit|GraphHost|ViewGraph|render_block|AVAudio|AURemoteIO|IOThread|UISlider|_UI.*Slider|layoutSubviews|DisplayList|CGContext|RB::|CoreText|WKWebView", symbol):
            totals[(symbol, image)] = max(totals.get((symbol, image), 0), count)
    for (symbol, image), count in sorted(totals.items(), key=lambda x: -x[1])[:70]:
        print(f"  {count:6} {symbol[:150]}  [{image}]")
    start = next((i for i, l in enumerate(lines) if l.startswith("Sort by top of stack")), None)
    if start is not None:
        for line in lines[start:start + 45]: print("  TOP", line[:150])
    sys.stdout.flush()

for name in ("Playing with sheet music", "Playing a lesson"):
    if name in SCENARIOS and os.environ.get("PROFILE"):
        try: profile(name, SCENARIOS[name][0])
        except Exception as problem: print(f"no profile of {name}: {problem}", flush=True)
sh("xcrun", "simctl", "terminate", UDID, BUNDLE, check=False)
json.dump(results, open(f"cpu-{LABEL}.json", "w"), indent=1)
print(f"RESULT {LABEL} " + json.dumps(results), flush=True)

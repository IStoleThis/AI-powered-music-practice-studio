"""Measures both versions of the app in turns, so whatever else the machine does hits both alike."""
import os, re, statistics, subprocess, sys, time
UDID, BEFORE, AFTER = sys.argv[1:4]
BUNDLE = "com.istolethis.musicpractice"
ROUNDS = 7
def sh(*args, check=True, timeout=120):
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if check and result.returncode: raise RuntimeError(f"{args}: {result.stderr[-400:]}")
    return result.stdout
def cpu_times():
    found = {}
    for line in sh("ps", "-axo", "pid=,cputime=,command=").splitlines():
        parts = line.split(None, 2)
        if len(parts) < 3: continue
        pid, used, command = parts
        if "CoreSimulator" not in command and "MusicPracticeApp" not in command and "simruntime" not in command: continue
        seconds = 0.0
        for value in [float(x) for x in re.split("[:-]", used)]: seconds = seconds * 60 + value
        found[int(pid)] = (seconds, command)
    return found
def kind(pid, command, app_pid):
    if pid == app_pid: return "app"
    if "WebKit.WebContent" in command: return "score page"
    if "WebKit.GPU" in command: return "web graphics"
    if "backboardd" in command or "SimRender" in command or "SimMetal" in command: return "drawing"
    return "rest"
SHEET = ["-screenshotTab", "practice", "-screenshotSheet", "YES", "-screenshotSheetPlay", "YES", "-sheetMusicLayout", "both"]
LESSON = ["-screenshotTab", "learn", "-screenshotLesson", "YES", "-measurePlay", "YES", "-sheetMusicLayout", "tab"]
results = {}
def once(label, name, arguments):
    sh("xcrun", "simctl", "terminate", UDID, BUNDLE, check=False); time.sleep(1.5)
    data = sh("xcrun", "simctl", "get_app_container", UDID, BUNDLE, "data").strip(); state = f"{data}/Documents/measure-state.txt"
    if os.path.exists(state): os.remove(state)
    app_pid = int(sh("xcrun", "simctl", "launch", UDID, BUNDLE, "-screenshotDemo", "YES", "-measureLog", "YES", *arguments).strip().split(":")[-1])
    def last():
        try: return open(state).read().strip().splitlines()[-1]
        except (FileNotFoundError, IndexError): return ""
    deadline = time.time() + 40
    while "playing=true" not in last() and time.time() < deadline: time.sleep(0.25)
    if "playing=true" not in last(): print(f"[{label}] {name}: never started playing"); return
    time.sleep(3)
    first, began = cpu_times(), time.time(); time.sleep(12); second, elapsed = cpu_times(), time.time() - began
    if "playing=true" not in last(): print(f"[{label}] {name}: stopped early"); return
    used = dict.fromkeys(("app", "score page", "web graphics", "drawing", "rest"), 0.0)
    for pid, (seconds, command) in second.items():
        used[kind(pid, command, app_pid)] += (seconds - first.get(pid, (seconds, command))[0]) / elapsed * 100
    used["app + score"] = used["app"] + used["score page"] + used["web graphics"]
    results.setdefault((name, label), []).append(used)
    print(f"[{label}] {name}: " + ", ".join(f"{k} {v:.1f}" for k, v in used.items()), flush=True)
for turn in range(ROUNDS):
    order = [("before", BEFORE), ("after", AFTER)]
    if turn % 2: order.reverse()
    for label, app in order:
        sh("xcrun", "simctl", "terminate", UDID, BUNDLE, check=False)
        sh("xcrun", "simctl", "install", UDID, app); time.sleep(6)
        for name, arguments in (("Sheet music", SHEET), ("Lesson", LESSON)): once(label, name, arguments)
print()
for name in ("Sheet music", "Lesson"):
    for key in ("app + score", "app", "score page", "drawing", "rest"):
        cells = []
        for label in ("before", "after"):
            values = sorted(r[key] for r in results.get((name, label), []))
            cells.append(f"{label} median {statistics.median(values):.1f}, lowest {values[0]:.1f}, highest {values[-1]:.1f}" if values else f"{label}: nothing")
        print(f"TURNS {name:12} {key:12} " + "   ".join(cells))

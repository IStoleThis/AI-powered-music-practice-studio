"""When the click went silent and came back, against the bars."""
import glob, re
for path in sorted(glob.glob("/tmp/checks/log-*.txt")):
    rows = [m.groups() for m in (re.match(r"([\d.]+) CLICK (on|off) time=([-\d.]+) bar=(\d+) start=([-\d.]+) end=([-\d.]+) last=([\d.]+) round=(\d+)", l) for l in open(path)) if m]
    if not rows: continue
    print(path, len(rows), "lines")
    before = None
    for at, state, time, bar, start, end, last, turn in rows:
        if state != before:
            time, start, end, last = map(float, (time, start, end, last))
            # The last click of a bar sounds `last` before its end; the next one at the end.
            place = "between bars" if end - last + 0.03 <= time <= end - 0.005 or abs(time - (end - last / 2)) < 0.05 else "INSIDE A BAR"
            print(f"  round {turn} bar {bar:>2}: click {state:<3} at {time:7.3f}, {(end - time) * 1000:6.0f} ms before the bar ends (last count {last * 1000:.0f} ms) {place if before else 'start'}")
            before = state

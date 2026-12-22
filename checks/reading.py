"""What the score page showed, frame by frame, in each stretch of playing the robot marked."""
import glob, json, re
frames = []
for path in glob.glob("/tmp/checks/log-*.txt"):
    for line in open(path):
        m = re.match(r"[\d.]+ SEEN (.*)", line)
        if m: frames += json.loads(m[1])
marks = sorted((f for f in frames if isinstance(f, dict)), key=lambda f: f["at"])
frames = sorted((f for f in frames if isinstance(f, list)), key=lambda f: f[1])
phases, open_ = [], {}
for line in open("robot.txt", errors="replace"):
    m = re.match(r"NOTE ([\d.]+) (BEGIN|END) (.*)", line)
    if m and m[2] == "BEGIN": open_[m[3]] = float(m[1])
    elif m and m[3] in open_: phases.append((m[3], open_.pop(m[3]) * 1000, float(m[1]) * 1000))
print(len(frames), "frames in all")
for name, begin, end in phases:
    part = [f for f in frames if begin + 900 <= f[1] <= end and f[2]]
    if len(part) < 10: print(f"PAGE {name}: only {len(part)} frames"); continue
    lines = sorted({(a, z) for f in part for a, z, _ in f[7]})
    def where(bar): return next((l for l in lines if l[0] <= bar <= l[1]), None)
    def seen(f, bar): return max([s for a, z, s in f[7] if a <= bar <= z] or [0])
    changes = []
    for k in range(1, len(part)):
        if where(part[k][3]) == where(part[k - 1][3]): continue
        j = k
        while j > 0 and seen(part[j - 1], part[k][3]) >= 0.9: j -= 1
        ahead = (part[k][1] - part[j][1]) / 1000 if seen(part[k], part[k][3]) >= 0.9 else -1
        changes.append((part[k][3] + 1, "always" if j == 0 else round(ahead, 2)))
    # The bar being played out of sight, other than just before a line ends.
    hidden, stray = [], []
    for k, f in enumerate(part):
        soon = any(where(g[3]) != where(f[3]) for g in part[k:k + 80] if g[1] < f[1] + 1100)
        if seen(f, f[3]) < 0.9 and not soon: hidden.append((round(f[0], 2), f[3] + 1, seen(f, f[3])))
        if f[4] >= 0 and f[4] != f[3]: stray.append((round(f[0], 2), f[3] + 1, f[4] + 1))
    gaps = [b[1] - a[1] for a, b in zip(part, part[1:])]
    print(f"PAGE {name}: {len(part)} frames in {(part[-1][1] - part[0][1]) / 1000:.1f} s, scale {part[-1][8]}, {part[-1][6]} px high")
    print(f"     new line readable this long before it starts (s): {changes}")
    print(f"     frames where the bar being played is out of sight: {len(hidden)} {hidden[:4]}; cursor on another bar: {len(stray)} {stray[:4]}")
    print(f"     places the page was scrolled to: {len({f[5] for f in part})}; slowest frame {max(gaps)} ms")
    for a, b in zip(part, part[1:]):
        if b[1] - a[1] > 250: print(f"     STALL of {b[1] - a[1]} ms from {a[1] / 1000:.3f}, song at {a[0]} -> {b[0]}")
print("MARKS")
for a, b in zip([None] + marks, marks):
    print(f"  {b['at'] / 1000:.3f} {b['mark']}" + (f"  (+{b['at'] - a['at']} ms)" if a and b["at"] - a["at"] < 5000 else ""))

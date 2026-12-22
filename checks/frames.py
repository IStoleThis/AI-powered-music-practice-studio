"""Contact sheets of the moments the score zooms in and out, from the screen recording."""
import glob, os, re, subprocess
import cv2, numpy as np
start = float(open("/tmp/checks/recording-start.txt").read())
ticks = []
for line in open(sorted(glob.glob("/tmp/checks/log-*.txt"))[0]):
    m = re.match(r"([\d.]+) AT ([\d.]+) playing=(\w+)", line)
    if m: ticks.append((float(m[1]), m[3] == "yes"))
play = next(t for t, on in ticks if on)
stop = next((t for t, on in ticks if not on and t > play + 5), None)
print("played from", round(play - start, 2), "to", round(stop - start, 2) if stop else None, "s into the recording")
os.makedirs("/tmp/frames", exist_ok=True)
windows = {"in": (play - start - 0.3, play - start + 1.4)}
if stop: windows["out"] = (stop - start + 0.3, stop - start + 2.0)
for name, (a, b) in windows.items():
    print(subprocess.run(["xcrun", "swift", "checks/frames.swift", "/tmp/checks/robot.mov", "/tmp/frames", name, str(max(0, a)), str(b), "24"], capture_output=True, text=True))
    tiles = []
    for i, path in enumerate(sorted(glob.glob(f"/tmp/frames/{name}-*.png"))):
        image = cv2.imread(path); h, w = image.shape[:2]
        part = image[int(h * 0.2):int(h * 0.8)]
        part = cv2.resize(part, (190, int(190 * part.shape[0] / part.shape[1])), interpolation=cv2.INTER_AREA)
        cv2.putText(part, f"{a + i / 24 - (a + (0.3 if name == 'in' else -0.3)):+.2f}", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (80, 255, 80), 1, cv2.LINE_AA)
        tiles.append(part)
    if not tiles: continue
    while len(tiles) % 10: tiles.append(np.zeros_like(tiles[0]))
    cv2.imwrite(f"/tmp/checks/zoom-{name}.jpg", np.vstack([np.hstack(tiles[i:i + 10]) for i in range(0, len(tiles), 10)]), [cv2.IMWRITE_JPEG_QUALITY, 80])

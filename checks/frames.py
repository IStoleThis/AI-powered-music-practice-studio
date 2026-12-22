"""Contact sheets of the moments the score zooms in and out, from the screen recording."""
import re, sys
import cv2, numpy as np
start = float(open("/tmp/checks/recording-start.txt").read())
ticks = []
for line in open("/tmp/checks/log-1.txt"):
    m = re.match(r"([\d.]+) AT ([\d.]+) playing=(\w+)", line)
    if m: ticks.append((float(m[1]), m[3] == "yes"))
play = next(t for t, on in ticks if on)
stop = next((t for t, on in ticks if not on and t > play + 5), None)
video = cv2.VideoCapture("/tmp/checks/robot.mov")
frames = {"in": [], "out": []}
windows = {"in": (play - start - 0.25, play - start + 1.6)}
if stop: windows["out"] = (stop - start - 0.1, stop - start + 1.8)
last = None
while True:
    ok, image = video.read()
    if not ok: break
    at = video.get(cv2.CAP_PROP_POS_MSEC) / 1000
    for name, (a, b) in windows.items():
        if a <= at <= b: frames[name].append((at - a, image.copy()))
for name, list_ in frames.items():
    print(name, len(list_), "frames", [round(t, 2) for t, _ in list_][:60])
    if not list_: continue
    if len(list_) > 40: list_ = [list_[round(i * (len(list_) - 1) / 39)] for i in range(40)]
    h, w = list_[0][1].shape[:2]
    tiles = []
    for at, image in list_:
        part = image[int(h * 0.2):int(h * 0.8)]
        part = cv2.resize(part, (190, int(190 * part.shape[0] / part.shape[1])), interpolation=cv2.INTER_AREA)
        cv2.putText(part, f"{at:.2f}", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (80, 255, 80), 1, cv2.LINE_AA)
        tiles.append(part)
    while len(tiles) % 10: tiles.append(np.zeros_like(tiles[0]))
    sheet = np.vstack([np.hstack(tiles[i:i + 10]) for i in range(0, len(tiles), 10)])
    cv2.imwrite(f"/tmp/checks/zoom-{name}.jpg", sheet, [cv2.IMWRITE_JPEG_QUALITY, 80])

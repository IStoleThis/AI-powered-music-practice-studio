"""Contact sheets of the score zooming in, from the films of the app playing by itself."""
import glob, json, os, re, subprocess
import cv2, numpy as np
for name in ("tab", "both"):
    start = float(open(f"/tmp/checks/film-{name}-start.txt").read())
    marks = []
    for line in open(f"/tmp/checks/film-{name}.txt"):
        m = re.match(r"[\d.]+ SEEN (.*)", line)
        if m: marks += [f for f in json.loads(m[1]) if isinstance(f, dict)]
    print("FILM", name, [(round(m["at"] / 1000 - start, 2), m["mark"]) for m in marks])
    zoom = [m["at"] / 1000 - start for m in marks if m["mark"] == "drawing"]
    if len(zoom) < 2: continue
    a = zoom[1] - 0.5
    folder = f"/tmp/frames-{name}"; os.makedirs(folder, exist_ok=True)
    print(subprocess.run(["xcrun", "swift", "checks/frames.swift", f"/tmp/checks/film-{name}.mov", folder, "f", str(max(0, a)), str(a + 3), "30"], capture_output=True, text=True).stdout)
    tiles, last = [], None
    for i, path in enumerate(sorted(glob.glob(f"{folder}/f-*.png"))):
        image = cv2.imread(path); h, w = image.shape[:2]
        part = image[int(h * 0.12):int(h * 0.72)]
        part = cv2.resize(part, (236, int(236 * part.shape[0] / part.shape[1])), interpolation=cv2.INTER_AREA)
        if last is not None and np.abs(part.astype(int) - last).max() < 12: continue   # nothing moved
        last = part.astype(int)
        part = part.copy(); cv2.putText(part, f"{i / 30 - 0.5:+.2f}", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (80, 255, 80), 1, cv2.LINE_AA)
        tiles.append(part)
    print(len(tiles), "different frames")
    tiles = tiles[:48]
    if not tiles: continue
    while len(tiles) % 8: tiles.append(np.zeros_like(tiles[0]))
    cv2.imwrite(f"/tmp/checks/film-{name}.jpg", np.vstack([np.hstack(tiles[i:i + 8]) for i in range(0, len(tiles), 8)]), [cv2.IMWRITE_JPEG_QUALITY, 82])

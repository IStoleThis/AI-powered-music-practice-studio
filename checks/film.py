"""Contact sheets of the score zooming in and out, from films of the app playing by itself."""
import glob, json, os, re, subprocess, sys
import cv2, numpy as np
for name in sys.argv[1:]:
    start = float(open(f"/tmp/checks/film-{name}-start.txt").read())
    marks = []
    for line in open(f"/tmp/checks/film-{name}.txt"):
        m = re.match(r"[\d.]+ SEEN (.*)", line)
        if m: marks += [f for f in json.loads(m[1]) if isinstance(f, dict)]
    print("FILM", name, [(round(m["at"] / 1000 - start, 2), m["mark"]) for m in marks])
    zooms = [m["at"] / 1000 - start for m in marks if m["mark"] == "drawing"][1:]
    slow = name == "slow"
    for number, at in enumerate(zooms[:4]):
        label = f"{name}-{number + 1}-" + ("in" if number % 2 == 0 else "out")
        folder = f"/tmp/frames-{label}"; os.makedirs(folder, exist_ok=True)
        # The recording can lag behind the clock, so look a good deal further.
        rate = 12 if slow else 60
        print(subprocess.run(["xcrun", "swift", "checks/frames.swift", f"/tmp/checks/film-{name}.mov", folder, "f", str(max(0, at - 0.4)), str(at + (5 if slow else 2)), str(rate)], capture_output=True, text=True).stdout.replace("\n", "; "))
        tiles, last, moving = [], None, []
        for i, path in enumerate(sorted(glob.glob(f"{folder}/f-*.png"))):
            image = cv2.imread(path); h, w = image.shape[:2]
            part = image[int(h * 0.22):int(h * 0.80)]
            part = cv2.resize(part, (236, int(236 * part.shape[0] / part.shape[1])), interpolation=cv2.INTER_AREA)
            change = 255 if last is None else np.abs(part.astype(int) - last).max()
            if change < 14: continue   # nothing moved
            big = 0 if last is None else float((np.abs(part.astype(int) - last) > 30).mean())
            last = part.astype(int); part = part.copy()
            cv2.putText(part, f"{i / rate - 0.4:+.2f}", (6, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (80, 255, 80), 1, cv2.LINE_AA)
            tiles.append(part); moving.append(big)
        if not tiles: print(label, "nothing moved"); continue
        # The zoom is where the most changes: show the frames around that.
        middle = max(range(len(moving)), key=lambda k: moving[k])
        first = max(0, middle - (12 if slow else 6)); tiles = tiles[first:first + (40 if slow else 32)]
        print(label, len(moving), "different frames, shown from", first)
        while len(tiles) % 8: tiles.append(np.zeros_like(tiles[0]))
        cv2.imwrite(f"/tmp/checks/film-{label}.jpg", np.vstack([np.hstack(tiles[i:i + 8]) for i in range(0, len(tiles), 8)]), [cv2.IMWRITE_JPEG_QUALITY, 82])

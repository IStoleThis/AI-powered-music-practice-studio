"""Writes one model window (2 x 343980 float32, left then right) of real music for the probe."""
import sys

import librosa
import numpy as np

N = 343980
path = None
for name in ("fishin", "vibeace", "brahms"):
    try:
        path = librosa.example(name)
        break
    except Exception as error:  # an example can be missing from the registry
        print(f"PROBE example {name} unavailable: {error}")
y, _ = librosa.load(path, sr=44100, mono=False)
if y.ndim == 1:
    y = np.stack([y, y])
start = max(0, (y.shape[1] - N) // 2)
window = np.zeros((2, N), dtype=np.float32)
chunk = y[:, start:start + N]
window[:, :chunk.shape[1]] = chunk
window.tofile(sys.argv[1])
print(f"PROBE window from {path} | song {y.shape[1] / 44100:.1f}s | window rms {np.sqrt(np.mean(window ** 2)):.4f}")

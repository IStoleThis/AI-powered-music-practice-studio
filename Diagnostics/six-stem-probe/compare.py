"""Compares the guitar output of each probe variant with the reference variant.

usage: compare.py window.raw ref=guitar-ref.raw name=guitar-name.raw ...
"""
import sys

import numpy as np


def rms(values):
    return float(np.sqrt(np.mean(values.astype(np.float64) ** 2)))


mix = np.fromfile(sys.argv[1], dtype=np.float32)
reference_name, reference_path = sys.argv[2].split("=")
reference = np.fromfile(reference_path, dtype=np.float32)
print(f"PROBE compare mix rms {rms(mix):.4f} | {reference_name} guitar rms {rms(reference):.4f}")
for argument in sys.argv[3:]:
    name, path = argument.split("=")
    try:
        output = np.fromfile(path, dtype=np.float32)
    except FileNotFoundError:
        print(f"PROBE compare {name}: no output")
        continue
    difference = output - reference
    print(f"PROBE compare {name}: guitar rms {rms(output):.4f} | max |diff| vs {reference_name} "
          f"{np.max(np.abs(difference)):.2e} | relative diff {rms(difference) / max(rms(reference), 1e-12):.2e}")

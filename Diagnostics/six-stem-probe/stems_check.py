"""Runs the model unoptimized through Python ONNX Runtime and reports all six stems.

Checks that the stems add back up to the mix and that the bridge's guitar output is stem 4.
usage: stems_check.py model.onnx window.raw guitar-from-bridge.raw
"""
import sys

import numpy as np
import onnxruntime as ort

N = 343980
NAMES = ["drums", "bass", "other", "vocals", "guitar", "piano"]


def rms(values):
    return float(np.sqrt(np.mean(values.astype(np.float64) ** 2)))


mix = np.fromfile(sys.argv[2], dtype=np.float32).reshape(1, 2, N)
options = ort.SessionOptions()
options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_DISABLE_ALL
options.intra_op_num_threads = 2
options.enable_cpu_mem_arena = False
options.enable_mem_pattern = False
session = ort.InferenceSession(sys.argv[1], options, providers=["CPUExecutionProvider"])
stems = session.run(None, {"mix": mix})[0][0]
print(f"PROBE python onnxruntime {ort.__version__} | stems shape {stems.shape}")
print("PROBE stems rms " + ", ".join(f"{name} {rms(stem):.4f}" for name, stem in zip(NAMES, stems)))
residual = stems.sum(axis=0) - mix[0]
print(f"PROBE stems sum vs mix: relative error {rms(residual) / rms(mix[0]):.3f}")
bridge_guitar = np.fromfile(sys.argv[3], dtype=np.float32).reshape(2, N)
print(f"PROBE python stem 4 vs bridge guitar: max |diff| {np.max(np.abs(stems[4] - bridge_guitar)):.2e}")

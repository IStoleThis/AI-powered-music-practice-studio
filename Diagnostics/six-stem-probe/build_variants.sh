#!/usr/bin/env bash
# Builds the probe against copies of the app's ONNXRuntimeBridge.c that differ only in
# session options, so each variant measures exactly what the app would do with that change.
# usage: build_variants.sh ORT_DIR
set -euo pipefail
ORT_DIR="$(cd "$1" && pwd)"
SRC=MusicPracticeApp/Audio

variant() {
  local name="$1"; shift
  mkdir -p "build/$name"
  cp -r "$SRC/ONNXRuntimeHeaders" "$SRC/ONNXRuntimeBridge.h" "build/$name/"
  cp "$SRC/ONNXRuntimeBridge.c" "build/$name/ONNXRuntimeBridge.c"
  for expression in "$@"; do sed -i "$expression" "build/$name/ONNXRuntimeBridge.c"; done
  gcc -O2 -Wall -I"build/$name" Diagnostics/six-stem-probe/probe.c "build/$name/ONNXRuntimeBridge.c" \
    -L"$ORT_DIR/lib" -lonnxruntime -Wl,-rpath,"$ORT_DIR/lib" -lpthread -lm -o "build/probe-$name"
  echo "PROBE built $name: $(grep -o -E 'GraphOptimizationLevel\(options, [A-Z_]+\)|AddSessionConfigEntry\(options, "[^"]+", "[^"]*"\)' "build/$name/ONNXRuntimeBridge.c" | tr '\n' ' ')"
}

# The app's bridge exactly as shipped, and the same bridge with every graph optimization
# turned on (the setting that made loading peak at ~5.3 GB) as the output reference.
# Disabling only ConstantFolding ("optimization.disable_specified_optimizers") or capping it
# ("optimization.constant_folding_max_output_size_in_bytes") aborts ONNX Runtime 1.28.2 on
# this model with an out-of-bounds assertion, so those variants are not built any more.
variant app
variant optimized 's/SetSessionGraphOptimizationLevel(options, ORT_DISABLE_ALL)/SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL)/'
grep -q 'SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL)' build/optimized/ONNXRuntimeBridge.c

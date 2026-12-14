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

# sed expression that adds one more session config entry after the app's existing one.
extra() {
  echo "/session.intra_op.allow_spinning/a\\    if (!check_status(api, api->AddSessionConfigEntry(options, \"$1\", \"$2\"), error, error_capacity)) goto fail;"
}

variant all
variant none 's/SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL)/SetSessionGraphOptimizationLevel(options, ORT_DISABLE_ALL)/'
variant nofold "$(extra optimization.disable_specified_optimizers ConstantFolding)"
variant fold1mb "$(extra optimization.constant_folding_max_output_size_in_bytes 1048576)"

# HTDemucs 6-Stem ONNX Experiment

## Goal

Evaluate a dedicated guitar stem on iPhone without changing or removing the existing four-stem Core ML implementation.

The current production path remains the fallback until the ONNX path has passed build, audio-quality, and on-device performance checks.

## Candidate model contract

Candidate: `StemSplitio/htdemucs-6s-onnx`

- Input: `mix`, float32, shape `[1, 2, 343980]`
- Output: `stems`, float32, shape `[1, 6, 2, 343980]`
- Sample rate: 44,100 Hz, stereo
- Output order: drums, bass, other, vocals, guitar, piano
- Model weights: approximately 258 MB FP32 or 136 MB FP16

The output order must be verified against model metadata and a known inference fixture before mapping outputs into app stem types. Never infer guitar from the four-stem `other` output.

## iOS runtime integration decision

The Xcode project currently resolves Swift packages directly and has no CocoaPods setup. ONNX Runtime's official iOS installation guidance documents the `onnxruntime-objc` CocoaPod (and `onnxruntime-c` for C/C++), rather than a first-party Swift Package Manager product.

Do not add a speculative package URL or commit an app change that breaks the existing GitHub Actions xcodebuild workflow. First establish a reproducible iOS dependency integration that works in the repository's macOS CI. If using the Objective-C API from Swift, add and validate a bridging header and the required CocoaPods workspace/build steps in CI.

Where supported, evaluate ONNX Runtime's Core ML execution provider. Keep a CPU fallback for correctness testing; do not assume the Neural Engine will execute every graph operation.

## Inference requirements

- Resample/decode to stereo 44.1 kHz float32.
- Run the exact model input shape with deterministic padding/chunking for audio longer than one model segment.
- Use overlap-add with normalized weights at chunk boundaries.
- Validate output tensor dimensions and stem ordering at runtime.
- Write each stem to a stereo WAV at the original timeline length.
- Clean up partial output files after errors or cancellation.
- Keep inference off the main thread and serialize access to the runtime session unless its API guarantees otherwise.
- Download the model on demand, verify a pinned SHA-256 digest, and store it in the app cache. Do not bundle the 136–258 MB weights in the IPA.

## Acceptance tests

1. CI resolves dependencies and archives the unsigned iOS app.
2. A known stereo fixture produces six finite, non-empty outputs with matching duration and sample rate.
3. The dedicated guitar output is mapped to a guitar stem; `other` remains a separate stem.
4. Compare the same test songs against the current four-stem Core ML path for guitar isolation, artifacts, vocals/drums/bass quality, and total processing time.
5. Measure peak memory, model download size, cold-start time, and processing time on the target iPhone (iPhone 13 Pro). Do not infer device performance from desktop benchmarks.
6. Keep the current Core ML path as default until the experimental path passes all checks.

## Current status

Design/research only. No production inference path has been replaced. Runtime integration, model hash pinning, fixture validation, and physical-device benchmarking remain required.

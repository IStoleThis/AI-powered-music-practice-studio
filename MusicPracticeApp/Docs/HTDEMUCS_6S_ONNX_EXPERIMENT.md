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

## Dependency availability check (2026-12-12)

A Microsoft-maintained Swift Package Manager wrapper for ONNX Runtime did exist, but GitHub currently returns 404 for `microsoft/onnxruntime-swift-package-manager` through the repository API. Its latest visible release history is 1.24.2, while ONNX Runtime itself has since released 1.32.0. The wrapper therefore cannot currently be treated as a dependable, current dependency source.

The official ONNX Runtime iOS installation documentation still specifies the `onnxruntime-c` or `onnxruntime-objc` CocoaPod. Its Core ML execution provider is included in the iOS Objective-C package. Do not add the inaccessible SPM wrapper or pin an older package solely because cached search results still describe it. Before integrating a runtime, verify a reachable, reproducible binary distribution and checksum in CI. If that cannot be established, evaluate building a pinned ONNX Runtime iOS package from source in macOS CI with `--use_coreml`, or use a maintained, auditable fork with a verified release artifact.

A provisional alternative has now been added on the isolated experiment branch: `csukuangfj/onnxruntime-libs` pinned to exact version `1.28.2`, linking the `OnnxRuntimeKit` product. Its published iOS framework build includes the Core ML provider, and its release archive has a declared SHA-256 checksum in the package manifest. A small Swift smoke-check exposes the linked runtime version. This dependency choice is provisional and must pass the app's CI build before we implement inference. The production Core ML implementation remains unchanged.

## Experimental implementation added

The experiment branch now contains a separate six-stem path and a dedicated **Experiment: isolate guitar (6-stem AI)** control in the practice screen.

- The ONNX model is downloaded on demand to the app cache, not bundled in the IPA.
- The current pinned model artifact is the 136 MB FP16-weights file at immutable revision `49df9b6989cf2150840ea65b0bef77a2e471b678`; SHA-256 is pinned to `7ce55792e2231c93fbf92de95f5fd5b3a5e6c89f7db690dfd693e8f1dce56869`. The model publisher reports parity with FP32 weights; this halves download/storage size but does not reduce expected runtime memory or latency.
- A small native C bridge calls the ONNX Runtime C API. It validates input/output element counts and runs the `mix` → `stems` contract.
- Audio is converted to stereo 44.1 kHz. Inference uses 7.8-second windows with 25% overlap and the model author's linear crossfade method.
- Only output index 4 (guitar) is copied out of the ONNX tensor and written to the project. The native bridge no longer copies all six stems into a second Swift buffer; output index 2 remains `other` and is never relabelled as guitar.
- Guitar audio is overlap-added and written to the WAV incrementally. The previous full-song interleaved guitar array and full-song overlap-weight array have been removed, reducing app-side peak allocations during inference.
- The original Core ML separator and its output files remain available as the fallback.
- The first inference implementation currently uses ONNX Runtime's CPU execution provider. Core ML execution-provider enablement and physical-device performance validation remain follow-up work.

The reference implementation specifies output order `[drums, bass, other, vocals, guitar, piano]`, input `[1,2,343980]`, output `[1,6,2,343980]`, and the 25% overlap-add algorithm. The first on-device test should use a short song before attempting longer tracks because model loading and peak memory have not yet been measured on iPhone 13 Pro.

Do not merge this experimental path into `main` until the latest CI build passes, a physical-device test confirms the guitar file is audible and distinct, and memory/processing time are acceptable.

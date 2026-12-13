# Source-separation model evaluation

## Initial candidate

The first candidate is Demucs v4 / HTDemucs with a Core ML or ExecuTorch + Core ML execution path. It is a practical baseline because it has an established four-stem output: vocals, drums, bass, and accompaniment/other. Public iOS/Core ML conversion efforts are available to study.

The model is not yet bundled or invoked by the app. This integration establishes native synchronized stem playback first. A model adapter must be added only after its exact tensor contract, runtime requirements, license notices, and device performance are verified.

## Important product constraint: guitar

The standard HTDemucs model returns four stems: vocals, drums, bass, and other. The experimental six-source checkpoint adds guitar and piano, but the upstream project describes those extra outputs as lower quality and artifact-prone. Another mobile implementation reports excluding the six-stem variant after poor guitar and piano results in its own evaluation.

Therefore:
- Do not label the four-stem other output as a guitar stem.
- Do not show a Guitar track unless a model actually produces one.
- Benchmark the six-stem model against real guitar-heavy material before deciding whether it is suitable.
- Keep a later guitar-specific model as a replaceable adapter option.

## Device and runtime gates

The first supported device target is iPhone 13 Pro. Before selecting a production model, record:
- minimum supported iOS version;
- model download size and installed footprint;
- peak resident memory during a full-song run;
- warm and cold inference time for a representative 3–5 minute song;
- thermal behavior over repeated runs;
- output quality for guitar-heavy mixes, including bleed and transient smearing;
- whether the runtime uses CPU, GPU, or Neural Engine on the actual device.

A published Core ML conversion lists iOS 17+ and approximately 1 GB peak RAM, and its conversion was verified with CPU-only compute units. A separate mobile implementation reports an ExecuTorch/Core ML GPU backend and faster iPhone inference than its ONNX CPU path. These are useful leads, not substitutes for benchmarking this app on the target phone.

## Licensing and attribution

The Demucs code and pretrained weights are described by the cited Core ML conversion project as MIT-licensed. Keep third-party notices with any distributed model/runtime. Verify the exact checkpoint and its license before downloading or packaging weights. Do not redistribute evaluation datasets such as MUSDB18 without checking their separate terms.

## Integration sequence

1. Complete synchronized stem playback and per-stem gain/mute.
2. Add a model download/installation manager with checksum and version validation.
3. Implement the exact model-specific audio preprocessing, chunking, inference, overlap-add, and output writing.
4. Persist the actual produced stem inventory for each song.
5. Add a separation screen that exposes only stems that were really generated.
6. Benchmark on iPhone 13 Pro before enabling the model by default.

## Current integration candidate: HTDemucs Core ML

The app now has a Core ML implementation branch using the MIT-licensed HTDemucs package hosted in the [Core ML model zoo](https://huggingface.co/mlboydaisuke/coreml-zoo). The archive is approximately 79 MB and is downloaded on demand into the app's cache. The app verifies its SHA-256 checksum before extraction and Core ML compilation.

The published model contract is:
- Minimum runtime: iOS 17.
- Input feature: `mix`, shape `[1, 2, 343980]`, Float32 stereo at 44.1 kHz.
- Output feature: `sources`, shape `[1, 8, 343980]`, Float32.
- Source order: drums, bass, other, vocals (two channels per source).
- Verified compute configuration: CPU-only.
- Published peak memory estimate: approximately 1 GB.

The app resamples imported audio to 44.1 kHz stereo, processes 7.8-second windows with 25% overlap-add, and writes four local WAV tracks. It does not upload source audio. The output inventory is exactly vocals, drums, bass, and other; the other track is never relabelled as guitar.

The model package is MIT-licensed and derives from the MIT-licensed Demucs project. Preserve attribution in distributed builds. ZIPFoundation is used only to unpack the downloaded model archive.

The simulator build and physical-device behavior are separate gates. The Core ML branch still requires:
- iPhone 13 Pro first-run download and model compilation.
- Real-song separation time, peak memory, and thermal measurements.
- Repeated separation and output playback verification.
- Validation of audio quality and synchronization in the existing mixer.
- Recovery from low storage, interrupted download, and model-cache deletion.

The published model card reports roughly 1 GB peak RAM and CPU-only validation. Treat that as a model-provider measurement, not an iPhone 13 Pro benchmark.

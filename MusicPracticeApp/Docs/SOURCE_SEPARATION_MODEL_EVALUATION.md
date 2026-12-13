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

## Current integration candidate: HTDemucs Core ML (pinned waveform-only v1)

The previous runtime download pointed at a newer package whose required input interface includes both `spectral_magnitude` and `audio_waveform`. The app supplied only `mix`, so Core ML correctly rejected prediction with “Feature spectral_magnitude is required but not specified.”

The integration now pins the original `demucs-v1` release from [john-rocky/CoreML-Models](https://github.com/john-rocky/CoreML-Models/releases/tag/demucs-v1), whose published contract matches a waveform-only adapter:
- Archive: `HTDemucs_SourceSeparation_F32.mlpackage.zip`
- SHA-256: `f87aea86519c17674587d1356c3c636bbbcb72f85421411330967bb6f58468d8`
- Input: `mix`, shape `[1, 2, 343980]`, stereo waveform at 44.1 kHz.
- Output: `time_output`, shape `[1, 8, 343980]`, four stereo stems.
- Source order: drums, bass, other, vocals.
- Published I/O format: Float16; the adapter also handles Float32 where declared.
- Compute configuration: CPU-only.

The previous model cache is intentionally isolated under a new versioned cache directory and compiled-model filename so an already-installed incompatible package cannot be reused. The app selects the input tensor data type from the model description and reads the declared output tensor as Float16 or Float32.

Important quality limitation: this v1 release documents that its frequency-domain output overflows Float16 and its published reconstruction uses the time-domain output only. This is a compatibility fix candidate, not proof of production separation quality. After CI, validate on the iPhone 13 Pro with a real song, checking output quality, timing, memory, thermal behavior, and repeat runs. The model publisher's release metadata reports an MIT license and provides the pinned archive checksum.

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

## Current integration candidate: HTDemucs Core ML (demucs-v1)

The packaged Core ML model's actual input contract is **not** waveform-only, despite the release notes and conversion script describing a raw waveform input. The publisher's own DemucsDemo Swift implementation explicitly constructs both required inputs:
- `spectral_magnitude`: Float32 tensor [1, 4, 2048, 336], containing left real/imaginary and right real/imaginary STFT planes.
- `audio_waveform`: Float32 tensor [1, 2, 343980], stereo waveform at 44.1 kHz.
- Outputs include `freq_output` and `time_output`; this app currently reconstructs from `time_output` only.

The runtime adapter now computes the publisher-matched 4096-point periodic-Hann STFT, 1024 hop, reflect padding and normalized complex values, and supplies both required inputs. This directly addresses the on-device error `Feature spectral_magnitude is required but not specified`.

Pinned package:
- Release: [demucs-v1](https://github.com/john-rocky/CoreML-Models/releases/tag/demucs-v1)
- Archive: `HTDemucs_SourceSeparation_F32.mlpackage.zip`
- SHA-256: `f87aea86519c17674587d1356c3c636bbbcb72f85421411330967bb6f58468d8`
- Published source order: drums, bass, other, vocals.
- Published I/O uses Float16 model tensors; the app reads the time output as Float16 or Float32.

The publisher's sample implementation also uses the frequency output and inverse STFT when reconstructing final stems. Using only `time_output` is a compatibility baseline and may reduce separation quality. Device testing must verify actual inference, audio quality, memory, thermals, and repeat runs before this is considered complete.

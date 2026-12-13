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

## Current integration candidate: demucs-swift

The current integration branch uses [SplitFireAI/demucs-swift](https://github.com/SplitFireAI/demucs-swift), a Swift package wrapping HTDemucs v4 through demucs-rs and Metal. The package documents support for iOS 16 and provides asynchronous model download, load, warmup, chunked separation, and progress callbacks. Its default four-stem weights are listed at approximately 84 MB; the fine-tuned variant is substantially larger.

The app downloads the standard four-stem weights on demand into its app cache, decodes the user's local audio with AVFoundation, invokes the package locally, and saves returned stems as WAV files in the song project. No source audio is uploaded by this pipeline.

Licensing must be preserved in any distributed build: demucs-swift is Apache-2.0; its upstream Demucs model/code is MIT. Keep both notices and verify any future model/checkpoint changes independently. The Demucs model package's published API and model list are documented in its repository README.

The integration deliberately uses the four-stem model. The package exposes a six-stem option, but it is not selected by default because guitar/piano isolation quality remains uncertain and published mobile implementations have excluded it after poor results. The `other` output must never be relabelled as guitar.

Before release, validate on an iPhone 13 Pro:
- first-run download completion and cancellation;
- peak memory while decoding and separating a representative 3–5 minute track;
- wall-clock separation time and progress responsiveness;
- thermal behavior across repeated songs;
- output quality and synchronization in the existing mixer;
- disk-space handling and recovery from interrupted downloads or separation.

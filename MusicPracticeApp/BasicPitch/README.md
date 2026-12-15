# Basic Pitch note model

`nmp.onnx` is Spotify's [Basic Pitch](https://github.com/spotify/basic-pitch) model (ICASSP 2022),
bundled with the app so note detection works offline. The app runs it with ONNX Runtime through
`Audio/ONNXRuntimeBridge.c` (`bp_*` functions) and decodes its output in
`Transcription/BasicPitchDecoder.swift`.

| | |
|---|---|
| Source | `basic_pitch/saved_models/icassp_2022/nmp.onnx` at commit `fa5997af0a8210982619003269994a1be25eddf3` |
| Size | 230,444 bytes |
| SHA-256 | `2c3c1d144bfa61ad236e92e169c13535c880469a12a047d4e73451f2c059a0ec` |
| Licence | Apache License 2.0 (`LICENSE.txt`, `NOTICE.txt`) |

## Contract

- Input `serving_default_input_2:0`, float32 `[1, 43844, 1]`: mono audio at 22,050 Hz in windows of
  43,844 samples. Windows step by 36,164 samples, and the first one starts with 3,840 samples of silence.
- Output `StatefulPartitionedCall:1`, float32 `[1, 172, 88]`: note activations (frames × MIDI 21–108).
- Output `StatefulPartitionedCall:2`, float32 `[1, 172, 88]`: onset activations.
- Output `StatefulPartitionedCall:0` (pitch contour, `[1, 172, 264]`) is not used.
- Frames are 256 samples apart (about 86 per second). Frames 15–156 of each window are kept.

## Check

The Swift and C path was compared with Spotify's Python package (`basic-pitch` with ONNX Runtime) on a
153-second guitar recording. The activations matched to within 2 × 10⁻⁷, and with the package's
default settings both found the same 1,396 notes.

# Beat and chord models

Two small models that listen to the whole song, bundled with the app so everything works offline. The
app runs them with ONNX Runtime through `Audio/ONNXRuntimeBridge.c`, next to the note model in
`BasicPitch/`.

## Beat This! (small): `beat_this_small.onnx`

Hears where the beats are and which of them start a bar.

| | |
|---|---|
| Work | F. Foscarin, J. Schlüter, G. Widmer, *Beat this! Accurate beat tracking without DBN postprocessing*, ISMIR 2024 ([CPJKU/beat_this](https://github.com/CPJKU/beat_this)) |
| Source | `models/beat_this_small.onnx` from [danigb/beat-this-rs](https://github.com/danigb/beat-this-rs) at commit `1ae768e78f1ad83b0ed3886241dc29ffde853c40` |
| Size | 10,555,592 bytes |
| SHA-256 | `a5f8d39d989f31859454ba27afe61c5317ca95e4d9373e6853e5361b8937172f` |
| Licence | MIT (`LICENSE-beat-this.txt`) |

- Input `spectrogram`, float32 `[1, frames, 128]`: mono audio at 22,050 Hz, 1,024-sample Hann windows
  441 samples apart (50 frames a second), magnitude ÷ √1024, 128 mel bands from 30 Hz to 11 kHz, then
  `ln(1 + 1000x)`. The sound is mirrored at both ends.
- Outputs `beat` and `downbeat`, float32 `[1, frames]`: above 0 means more likely than not.
- The app reads 750 frames (15 seconds) at a time and leaves out 6 at each end. The model was trained
  on 1,500. On the test songs 750 gave the same beats, with a peak of about 400 MB of memory instead
  of 1 GB.
- `Transcription/BeatReader.swift` makes the spectrogram and turns the answers into one steady pulse
  and into bars.

## ChordNet from ChordMini: `chordnet.onnx`

Hears which chord sounds.

| | |
|---|---|
| Work | Phan et al., arXiv:2602.19778 ([ptnghia-j/ChordMini](https://github.com/ptnghia-j/ChordMini), commit `aa6e3a8d7b017f082fd2aaff9329d5c26af49c03`) |
| Source | The ChordNet 2E1D export in `musetric/chordmini-onnx` on Hugging Face, revision `fbd620e6a7617bbc82795b1f0c828a7721c213f4` |
| Size | 9,604,664 bytes |
| SHA-256 | `9a6570bf611cdc3f2c36286307af46fb94927fe7f6a2bc22a87c0ebf5f6c082e` |
| Licence | MIT (`LICENSE-chordmini.txt`) |

- Input `features`, float32 `[1, 108, 144]`: `ln(|CQT| + 1e-6)` of mono audio at 22,050 Hz, 2,048
  samples between frames, 24 bins per octave from C1 up. `Transcription/ChordReader.swift` computes a
  simpler transform than librosa's: the model gives the same answer in 99.4% of the frames.
- Output `logits`, float32 `[1, 108, 170]`: fourteen kinds of chord on each of the twelve roots, then
  "unclear" and "no chord".
- Every moment is read twice, in stretches of ten seconds that overlap by half, and the answers are
  averaged.

## Checks

- The C bridge gave the same numbers as ONNX Runtime's Python package for all three models
  (`note_model_run`, `beat_model_run`, `chord_model_run`).
- The Swift spectrogram for the beat model is within 3 × 10⁻⁷ of the original, and the constant-Q
  transform within 2 × 10⁻⁶ of the reference implementation used during development.

import Foundation

/// The steps from decoded audio to a `GuitarTranscription`. Kept free of iOS frameworks so
/// it runs, and is tested, anywhere; the app supplies the decoded audio and a way to run the
/// note model (ONNX Runtime on the phone).
enum TranscriptionPipeline {
    /// Runs one model window: `input` holds `BasicPitch.windowSamples` samples; `notes` and
    /// `onsets` receive `framesPerWindow × pitchCount` values, frame-major.
    typealias WindowRunner = (_ input: UnsafeBufferPointer<Float>,
                              _ notes: UnsafeMutableBufferPointer<Float>,
                              _ onsets: UnsafeMutableBufferPointer<Float>) throws -> Void

    /// Note and onset activations for the whole recording, frame-major (`frameCount` × 88).
    struct Activations: Sendable {
        var notes: [Float]
        var onsets: [Float]
        var frameCount: Int
    }

    /// Feeds the recording through the model window by window and joins the middle frames
    /// of each window, as Basic Pitch's `run_inference` and `unwrap_output` do.
    static func activations(for samples: [Float], runWindow: WindowRunner,
                            progress: (_ completed: Int, _ total: Int) -> Void = { _, _ in },
                            isCancelled: () -> Bool = { false }) throws -> Activations {
        let pitches = BasicPitch.pitchCount
        let windows = BasicPitch.windowCount(sampleCount: samples.count)
        let frameCount = BasicPitch.outputFrameCount(sampleCount: samples.count)
        var notes = [Float](repeating: 0, count: frameCount * pitches)
        var onsets = [Float](repeating: 0, count: frameCount * pitches)
        var input = [Float](repeating: 0, count: BasicPitch.windowSamples)
        var windowNotes = [Float](repeating: 0, count: BasicPitch.framesPerWindow * pitches)
        var windowOnsets = [Float](repeating: 0, count: BasicPitch.framesPerWindow * pitches)
        let kept = BasicPitch.keptFrameRange

        try samples.withUnsafeBufferPointer { source in
            for window in 0..<windows {
                if isCancelled() { throw CancellationError() }
                input.withUnsafeMutableBufferPointer { BasicPitch.fillWindow(window, from: source, into: $0) }
                try input.withUnsafeBufferPointer { inputBuffer in
                    try windowNotes.withUnsafeMutableBufferPointer { notesBuffer in
                        try windowOnsets.withUnsafeMutableBufferPointer { onsetsBuffer in
                            try runWindow(inputBuffer, notesBuffer, onsetsBuffer)
                        }
                    }
                }
                let firstFrame = window * BasicPitch.keptFramesPerWindow
                let count = min(kept.count, frameCount - firstFrame)
                if count > 0 {
                    let from = kept.lowerBound * pitches
                    let to = firstFrame * pitches
                    let length = count * pitches
                    notes.replaceSubrange(to..<(to + length), with: windowNotes[from..<(from + length)])
                    onsets.replaceSubrange(to..<(to + length), with: windowOnsets[from..<(from + length)])
                }
                progress(window + 1, windows)
            }
        }
        return Activations(notes: notes, onsets: onsets, frameCount: frameCount)
    }

    /// Notes, beat, key and bar lines from the model's activations.
    /// - Parameters:
    ///   - guitar: the guitar recording the activations came from (mono, 22,050 Hz).
    ///   - song: the full song at the same rate, if available. Drums make the beat much easier
    ///     to find than in the guitar alone.
    static func transcribe(activations: Activations, guitar: [Float], song: [Float]?,
                           sourceFileName: String,
                           options: BasicPitch.DecodingOptions = .guitar) -> GuitarTranscription {
        let notes = BasicPitch.decodeNotes(frames: activations.notes, onsets: activations.onsets,
                                           frameCount: activations.frameCount, options: options)

        let rhythmSource = (song?.isEmpty == false ? song : nil) ?? guitar
        let envelope = OnsetEnvelope.compute(samples: rhythmSource, sampleRate: Double(BasicPitch.sampleRate))
        // Guitar note starts are a second beat cue, from the model's onset activations.
        let pitches = BasicPitch.pitchCount
        let frameTimes = (0..<activations.frameCount).map(BasicPitch.frameTime)
        let onsetStrength = (0..<activations.frameCount).map { frame -> Double in
            var strongest: Float = 0
            for pitch in 0..<pitches { strongest = max(strongest, activations.onsets[frame * pitches + pitch]) }
            return Double(strongest)
        }
        let guitarEnvelope = OnsetEnvelope.resample(times: frameTimes, values: onsetStrength,
                                                    frameRate: envelope.frameRate, frameCount: envelope.values.count)
        let combined = zip(normalized(envelope.values), normalized(guitarEnvelope)).map { $0 + $1 }
        let beats = BeatTracker.track(envelope: combined, frameRate: envelope.frameRate)?.beats ?? []

        let key = KeyDetector.estimate(notes)
        let beatsPerBar = 4
        let barOffset = beats.count >= beatsPerBar * 2
            ? BeatTracker.estimateBarOffset(beats: beats, beatsPerBar: beatsPerBar, notes: notes,
                                            lowBand: envelope.lowBandValues, lowBandFrameRate: envelope.frameRate)
            : 0
        return GuitarTranscription(sourceFileName: sourceFileName, notes: notes, beats: beats,
                                   detectedKey: key?.key ?? MusicalKey(tonic: 0, mode: .major),
                                   keyConfidence: key?.confidence ?? 0,
                                   detectedBeatsPerBar: beatsPerBar, detectedBarOffset: barOffset)
    }

    private static func normalized(_ values: [Double]) -> [Double] {
        let peak = values.max() ?? 0
        guard peak > 1e-9 else { return values.map { _ in 0 } }
        return values.map { $0 / peak }
    }
}

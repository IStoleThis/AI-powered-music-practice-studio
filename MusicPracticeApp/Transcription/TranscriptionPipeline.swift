import Foundation

/// The steps from decoded audio to a `GuitarTranscription`. Kept free of iOS frameworks so
/// it runs, and is tested, anywhere; the app supplies the decoded audio and a way to run the
/// note model (ONNX Runtime on the phone).
enum TranscriptionPipeline {
    /// Runs one model window: `input` holds `BasicPitch.windowSamples` samples; `notes` and
    /// `onsets` receive `framesPerWindow × pitchCount` values and `contour` receives
    /// `framesPerWindow × contourBinCount`, frame-major.
    typealias WindowRunner = (_ input: UnsafeBufferPointer<Float>,
                              _ notes: UnsafeMutableBufferPointer<Float>,
                              _ onsets: UnsafeMutableBufferPointer<Float>,
                              _ contour: UnsafeMutableBufferPointer<Float>) throws -> Void

    /// What the note model says about the whole recording, frame-major.
    struct Activations: Sendable {
        /// `frameCount` × 88 each.
        var notes: [Float]
        var onsets: [Float]
        /// `frameCount` × 264: the fine picture of pitch.
        var contour: [Float] = []
        var frameCount: Int
    }

    /// Feeds the recording through the model window by window and joins the middle frames
    /// of each window, as Basic Pitch's `run_inference` and `unwrap_output` do.
    static func activations(for samples: [Float], runWindow: WindowRunner,
                            progress: (_ completed: Int, _ total: Int) -> Void = { _, _ in },
                            isCancelled: () -> Bool = { false }) throws -> Activations {
        let pitches = BasicPitch.pitchCount, bins = BasicPitch.contourBinCount
        let windows = BasicPitch.windowCount(sampleCount: samples.count)
        let frameCount = BasicPitch.outputFrameCount(sampleCount: samples.count)
        var notes = [Float](repeating: 0, count: frameCount * pitches)
        var onsets = notes
        var contour = [Float](repeating: 0, count: frameCount * bins)
        var input = [Float](repeating: 0, count: BasicPitch.windowSamples)
        var windowNotes = [Float](repeating: 0, count: BasicPitch.framesPerWindow * pitches)
        var windowOnsets = windowNotes
        var windowContour = [Float](repeating: 0, count: BasicPitch.framesPerWindow * bins)
        let kept = BasicPitch.keptFrameRange

        try samples.withUnsafeBufferPointer { source in
            for window in 0..<windows {
                if isCancelled() { throw CancellationError() }
                input.withUnsafeMutableBufferPointer { BasicPitch.fillWindow(window, from: source, into: $0) }
                try input.withUnsafeBufferPointer { inputBuffer in
                    try windowNotes.withUnsafeMutableBufferPointer { notesBuffer in
                        try windowOnsets.withUnsafeMutableBufferPointer { onsetsBuffer in
                            try windowContour.withUnsafeMutableBufferPointer { contourBuffer in
                                try runWindow(inputBuffer, notesBuffer, onsetsBuffer, contourBuffer)
                            }
                        }
                    }
                }
                let firstFrame = window * BasicPitch.keptFramesPerWindow
                let count = min(kept.count, frameCount - firstFrame)
                if count > 0 {
                    func keep(_ values: [Float], width: Int, in all: inout [Float]) {
                        let from = kept.lowerBound * width, to = firstFrame * width, length = count * width
                        all.replaceSubrange(to..<(to + length), with: values[from..<(from + length)])
                    }
                    keep(windowNotes, width: pitches, in: &notes)
                    keep(windowOnsets, width: pitches, in: &onsets)
                    keep(windowContour, width: bins, in: &contour)
                }
                progress(window + 1, windows)
            }
        }
        return Activations(notes: notes, onsets: onsets, contour: contour, frameCount: frameCount)
    }

    /// Notes, how they are played, beat, bars, chords, tuning and key.
    /// - Parameters:
    ///   - activations: what the note model says about the guitar.
    ///   - guitar: the guitar recording the activations came from (mono, 22,050 Hz).
    ///   - song: the full song at the same rate, if available. Drums make the beat much easier
    ///     to find than in the guitar alone.
    ///   - beats: what the beat model says about the song. Without it the beat is worked out from
    ///     where sounds start, and every bar has four beats.
    ///   - chords: what the chord model says about the song. Without it the score has no chord names
    ///     and the key comes from the notes.
    static func transcribe(activations: Activations, guitar: [Float], song: [Float]?,
                           beats beatAnswers: BeatReader.Answers? = nil, chords chordAnswers: ChordReader.Answers? = nil,
                           sourceFileName: String) -> GuitarTranscription {
        var outline = beatAnswers.map { answers in
            BeatReader.outline(answers) { beats in
                chordAnswers.map { ChordReader.change(at: beats, $0) } ?? beats.map { _ in 0.4 }
            }
        } ?? BeatReader.Outline()
        let isHeard = outline.beats.count >= 8
        func chords() -> [SongChord] {
            chordAnswers.map { ChordReader.chords(beats: outline.beats, barStarts: outline.barStarts, $0) } ?? []
        }

        let notes: [DetectedNote], tuning: Tuning, harmony: [SongChord]
        if activations.contour.isEmpty {
            notes = BasicPitch.decodeNotes(frames: activations.notes, onsets: activations.onsets, frameCount: activations.frameCount)
            if !isHeard { outline = findBeats(activations, guitar: guitar, song: song, notes: notes) }
            harmony = chords()
            tuning = .standard
        } else {
            let hearing = NoteReader.Hearing(activations)
            let (read, proposals) = NoteReader.read(hearing, samples: guitar)
            if !isHeard { outline = findBeats(activations, guitar: guitar, song: song, notes: read.map(saved)) }
            harmony = chords()
            tuning = TuningFinder.find(read, chords: harmony)
            notes = StrumShapes.complete(read, proposals: proposals, hearing: hearing, tuning: tuning.midi, chords: harmony).map(saved)
        }

        let byChords = KeyDetector.estimate(chords: harmony), byNotes = byChords == nil ? KeyDetector.estimate(notes) : nil
        var result = GuitarTranscription(sourceFileName: sourceFileName, notes: notes,
                                         beats: outline.beats.map { ($0 * 10_000).rounded() / 10_000 },
                                         detectedKey: byChords?.key ?? byNotes?.key ?? MusicalKey(tonic: 0, mode: .major),
                                         keyConfidence: byChords?.confidence ?? byNotes?.confidence ?? 0,
                                         detectedBeatsPerBar: 4, detectedBarOffset: 0)
        if !outline.barStarts.isEmpty { result.barStarts = outline.barStarts }
        if outline.beatUnit == 8 { result.beatUnit = 8 }
        if !harmony.isEmpty { result.chords = harmony }
        result.detectedTuning = tuning.midi
        // Whether beats go in twos or threes only shows once the rhythm is written down.
        let score = ScoreBuilder.build(result, title: "", songDuration: 0)
        result.detectedMeter = [score.beatsPerBar, score.beatUnit]
        return result
    }

    private static func saved(_ note: NoteReader.Note) -> DetectedNote {
        func short(_ value: Double, _ steps: Double) -> Double { (value * steps).rounded() / steps }
        let technique = note.technique
        return DetectedNote(midi: note.midi, start: short(note.start, 10_000), end: short(note.end, 10_000),
                            amplitude: short(note.amplitude, 1000), certainty: short(note.certainty, 100),
                            technique: technique.isEmpty ? nil : technique)
    }

    /// The beat without the beat model: from where sounds start, with four beats to every bar.
    private static func findBeats(_ activations: Activations, guitar: [Float], song: [Float]?,
                                  notes: [DetectedNote]) -> BeatReader.Outline {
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
        guard beats.count >= 8 else { return BeatReader.Outline(beats: beats, barStarts: beats.isEmpty ? [] : [0]) }
        let offset = BeatTracker.estimateBarOffset(beats: beats, beatsPerBar: 4, notes: notes,
                                                   lowBand: envelope.lowBandValues, lowBandFrameRate: envelope.frameRate)
        return BeatReader.Outline(beats: beats, barStarts: Array(stride(from: offset, to: beats.count, by: 4)))
    }

    private static func normalized(_ values: [Double]) -> [Double] {
        let peak = values.max() ?? 0
        guard peak > 1e-9 else { return values.map { _ in 0 } }
        return values.map { $0 / peak }
    }
}

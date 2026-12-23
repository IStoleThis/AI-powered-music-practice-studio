import Foundation

/// Windowing and note decoding for Spotify's Basic Pitch model (ICASSP 2022, Apache 2.0).
///
/// The model reads 2-second windows of mono 22.05 kHz audio and returns, per 256-sample
/// frame, an 88-key "note is sounding" activation, an 88-key "note starts here" activation
/// and a finer pitch contour. This file is a faithful Swift port of the reference
/// implementation in basic_pitch/inference.py and basic_pitch/note_creation.py
/// (`run_inference`, `unwrap_output`, `output_to_notes_polyphonic`), so its results can be
/// checked against the Python package on the same audio.
enum BasicPitch {
    static let sampleRate = 22_050
    static let hopSize = 256
    /// Model input length: 2 s minus one hop.
    static let windowSamples = 43_844
    /// Frames the model returns per window.
    static let framesPerWindow = 172
    /// Neighbouring windows overlap by 30 frames; 15 are dropped from each end.
    static let overlapFrames = 30
    static let keptFramesPerWindow = framesPerWindow - overlapFrames            // 142
    static let windowHop = windowSamples - overlapFrames * hopSize               // 36_164
    /// Silence added before the audio so the first kept frame lands on time zero.
    static let leadingPadding = overlapFrames * hopSize / 2                     // 3_840
    static let pitchCount = 88
    static let contourBinCount = 264
    /// MIDI number of the model's lowest key (A0).
    static let lowestMIDI = 21

    /// Number of model windows needed for `sampleCount` samples.
    static func windowCount(sampleCount: Int) -> Int {
        max(1, (sampleCount + leadingPadding + windowHop - 1) / windowHop)
    }

    /// Copies window `index` of the zero-padded recording into `window` (windowSamples long).
    static func fillWindow(_ index: Int, from samples: UnsafeBufferPointer<Float>,
                           into window: UnsafeMutableBufferPointer<Float>) {
        precondition(window.count == windowSamples)
        for i in 0..<windowSamples {
            let source = index * windowHop + i - leadingPadding
            window[i] = source >= 0 && source < samples.count ? samples[source] : 0
        }
    }

    /// Frames kept from one model window, in order: the 142 middle frames.
    static let keptFrameRange = (overlapFrames / 2)..<(framesPerWindow - overlapFrames / 2)

    /// Total frames after joining all windows, as the reference implementation trims them.
    static func outputFrameCount(sampleCount: Int) -> Int {
        Int(Double(sampleCount) / Double(windowHop) * Double(keptFramesPerWindow))
    }

    /// Time in seconds of joined frame `frame`. Each window contributes 142 frames but the
    /// windows advance by 36,164 samples (141.27 frames), so the exact time steps back slightly
    /// at every window boundary instead of drifting.
    static func frameTime(_ frame: Int) -> Double {
        let window = frame / keptFramesPerWindow
        let offset = frame % keptFramesPerWindow
        return Double(window * windowHop + offset * hopSize) / Double(sampleRate)
    }

    /// Settings for turning activations into notes. Defaults follow Basic Pitch, except the
    /// shorter minimum length, which keeps fast sixteenth notes at guitar tempos.
    struct DecodingOptions: Sendable {
        var onsetThreshold: Float = 0.5
        var frameThreshold: Float = 0.3
        /// Notes must be longer than this many frames (5 frames ≈ 58 ms).
        var minimumNoteFrames = 5
        var energyTolerance = 11
        var inferOnsets = true
        var melodiaTrick = true
        /// Inclusive MIDI range; notes outside it are ignored. Standard guitar: E2 (40) to E6 (88).
        var lowestMIDI = 40
        var highestMIDI = 88

        static let guitar = DecodingOptions()
        /// A little further on both ends, for guitars tuned down and bends high up the neck.
        static let wide = DecodingOptions(lowestMIDI: 33, highestMIDI: 90)
    }

    /// A note as the model's activations propose it.
    struct Proposal: Equatable, Sendable {
        var midi: Int
        /// Frames, the last one not included.
        var start: Int
        var end: Int
        /// Mean activation, 0...1.
        var amplitude: Double
    }

    /// The notes the activations propose, with the semitones of a bend or vibrato joined into one.
    static func decodeNotes(frames: [Float], onsets: [Float], frameCount: Int,
                            options: DecodingOptions = .guitar) -> [DetectedNote] {
        let decoded = proposals(frames: frames, onsets: onsets, frameCount: frameCount, options: options)
            .map { DetectedNote(midi: $0.midi, start: frameTime($0.start), end: frameTime($0.end), amplitude: $0.amplitude) }
        return mergePitchBendArtifacts(decoded)
    }

    /// Port of `output_to_notes_polyphonic`. `frames` and `onsets` are frame-major
    /// (`frameCount` rows of 88 values). Returns notes sorted by start time, then pitch.
    static func proposals(frames inputFrames: [Float], onsets inputOnsets: [Float],
                          frameCount: Int, options: DecodingOptions = .guitar) -> [Proposal] {
        let p = pitchCount
        let n = frameCount
        guard n > 2, inputFrames.count >= n * p, inputOnsets.count >= n * p else { return [] }

        var frames = Array(inputFrames.prefix(n * p))
        var onsets = Array(inputOnsets.prefix(n * p))

        // constrain_frequency: silence keys outside the instrument's range.
        let lowIndex = max(0, options.lowestMIDI - lowestMIDI)
        let highIndex = min(p - 1, options.highestMIDI - lowestMIDI)
        for t in 0..<n {
            for f in 0..<p where f < lowIndex || f > highIndex {
                frames[t * p + f] = 0
                onsets[t * p + f] = 0
            }
        }

        if options.inferOnsets { onsets = inferredOnsets(onsets: onsets, frames: frames, frameCount: n) }

        // Onset peaks: strict local maxima in time (scipy.signal.argrelmax along axis 0)
        // that reach the onset threshold. Processed latest first, higher key first on ties.
        var candidates: [(time: Int, key: Int)] = []
        if n >= 3 {
            for t in 1..<(n - 1) {
                for f in lowIndex...highIndex {
                    let value = onsets[t * p + f]
                    if value >= options.onsetThreshold,
                       value > onsets[(t - 1) * p + f], value > onsets[(t + 1) * p + f] {
                        candidates.append((t, f))
                    }
                }
            }
        }

        var remaining = frames
        var notes: [(start: Int, end: Int, key: Int, amplitude: Float)] = []
        let threshold = options.frameThreshold
        let tolerance = options.energyTolerance

        func clear(_ t: Int, _ f: Int) {
            remaining[t * p + f] = 0
            if f < p - 1 { remaining[t * p + f + 1] = 0 }
            if f > 0 { remaining[t * p + f - 1] = 0 }
        }
        func meanActivation(_ key: Int, _ start: Int, _ end: Int) -> Float {
            var sum: Float = 0
            for t in start..<end { sum += frames[t * p + key] }
            return sum / Float(end - start)
        }

        for (start, key) in candidates.reversed() {
            if start >= n - 1 { continue }
            // Follow the note until its activation stays below the threshold for `tolerance` frames.
            var i = start + 1
            var k = 0
            while i < n - 1 && k < tolerance {
                if remaining[i * p + key] < threshold { k += 1 } else { k = 0 }
                i += 1
            }
            i -= k
            if i - start <= options.minimumNoteFrames { continue }
            for t in start..<i { clear(t, key) }
            notes.append((start, i, key, meanActivation(key, start, i)))
        }

        if options.melodiaTrick {
            // Repeatedly take the strongest leftover activation and grow a note around it.
            // Values only ever drop to zero here, so visiting cells in descending order
            // (ties by position, as numpy's argmax does) gives the same sequence as
            // re-scanning the whole matrix for its maximum each time, much faster.
            var order: [Int] = []
            for index in remaining.indices where remaining[index] > threshold { order.append(index) }
            order.sort { remaining[$0] != remaining[$1] ? remaining[$0] > remaining[$1] : $0 < $1 }

            for index in order where remaining[index] > threshold {
                let middle = index / p
                let key = index % p
                remaining[index] = 0

                var i = middle + 1
                var k = 0
                while i < n - 1 && k < tolerance {
                    if remaining[i * p + key] < threshold { k += 1 } else { k = 0 }
                    clear(i, key)
                    i += 1
                }
                let end = i - 1 - k

                i = middle - 1
                k = 0
                while i > 0 && k < tolerance {
                    if remaining[i * p + key] < threshold { k += 1 } else { k = 0 }
                    clear(i, key)
                    i -= 1
                }
                let start = i + 1 + k

                if end - start <= options.minimumNoteFrames { continue }
                notes.append((start, end, key, meanActivation(key, start, end)))
            }
        }

        return notes
            .map { Proposal(midi: $0.key + lowestMIDI, start: $0.start, end: $0.end, amplitude: Double($0.amplitude)) }
            .sorted {
                // By time: frames step back a little where two windows meet.
                let first = frameTime($0.start), second = frameTime($1.start)
                return first != second ? first < second : $0.midi < $1.midi
            }
    }

    /// Basic Pitch can report each semitone crossed by a whammy-bar bend or vibrato as a
    /// separate onset. Those false notes overlap in time because they are one continuously
    /// sounding string. Collapse only adjacent pitches with substantial temporal overlap;
    /// genuinely re-articulated notes (which do not overlap) remain separate.
    static func mergePitchBendArtifacts(_ input: [DetectedNote]) -> [DetectedNote] {
        let ordered = input.sorted { $0.start != $1.start ? $0.start < $1.start : $0.midi < $1.midi }
        var result: [DetectedNote] = []

        for note in ordered {
            guard let index = result.indices.last(where: { candidateIndex in
                let candidate = result[candidateIndex]
                let pitchDistance = abs(candidate.midi - note.midi)
                guard pitchDistance == 1 else { return false }
                let overlap = min(candidate.end, note.end) - max(candidate.start, note.start)
                let shorterDuration = min(candidate.duration, note.duration)
                guard shorterDuration > 0 else { return false }
                let overlapRatio = overlap / shorterDuration
                return overlapRatio >= 0.35 && abs(candidate.start - note.start) <= 0.25
            }) else {
                result.append(note)
                continue
            }

            let previous = result[index]
            // Keep the pitch with the clearest model activation as the written pitch.
            let representative = note.amplitude > previous.amplitude ? note : previous
            result[index] = DetectedNote(midi: representative.midi,
                                         start: min(previous.start, note.start),
                                         end: max(previous.end, note.end),
                                         amplitude: max(previous.amplitude, note.amplitude))
        }

        return result.sorted { $0.start != $1.start ? $0.start < $1.start : $0.midi < $1.midi }
    }

    /// Port of `get_infered_onsets`: adds onsets where a key's activation jumps up sharply.
    static func inferredOnsets(onsets: [Float], frames: [Float], frameCount n: Int, differences: Int = 2) -> [Float] {
        let p = pitchCount
        var diff = [Float](repeating: 0, count: n * p)
        var maxDiff: Float = 0
        for t in differences..<max(differences, n) {
            for f in 0..<p {
                var smallest = Float.greatestFiniteMagnitude
                for d in 1...differences {
                    let previous = t - d >= 0 ? frames[(t - d) * p + f] : 0
                    smallest = min(smallest, frames[t * p + f] - previous)
                }
                let value = max(0, smallest)
                diff[t * p + f] = value
                maxDiff = max(maxDiff, value)
            }
        }
        let maxOnset = onsets.max() ?? 0
        guard maxDiff > 0 else { return onsets }
        let scale = maxOnset / maxDiff
        var result = onsets
        for index in result.indices { result[index] = max(result[index], diff[index] * scale) }
        return result
    }
}

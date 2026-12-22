import AVFoundation
import Foundation

/// Turns a lesson into what the practice screen plays: the guitar part in the app's guitar
/// sound, a click with a one-bar count-in, the two mixed, and the notes with their exact strings,
/// frets and fingers for the score and the fretboard.
enum LessonAudio {
    static let sampleRate = 44_100.0

    // MARK: - Notes

    /// The lesson's notes as a transcription, so the practice screen treats it like a song. The score
    /// itself is written from the tab (`LessonScore`).
    static func transcription(for lesson: Lesson, sourceFileName: String) throws -> GuitarTranscription {
        let piece = try lesson.piece()
        let timeline = LessonTimeline(lesson: lesson, piece: piece)
        var notes: [DetectedNote] = []
        for pass in 0..<timeline.repeats {
            for event in piece.events where !event.isRest {
                let start = timeline.time(ofBeat: event.beat, pass: pass)
                let end = start + event.length * timeline.secondsPerBeat * 0.94
                for note in event.notes {
                    notes.append(DetectedNote(midi: note.midi, start: start, end: end, amplitude: 0.95,
                                              string: 6 - note.string, fret: note.fret, finger: note.finger))
                }
            }
        }
        let beatCount = Int((timeline.countInBeats + timeline.musicBeats).rounded(.up)) + 2
        let beats = (0...beatCount).map { Double($0) * timeline.secondsPerBeat }
        return GuitarTranscription(
            sourceFileName: sourceFileName, notes: notes, beats: beats,
            detectedKey: MusicalKey(tonic: lesson.key.tonic, mode: lesson.key.isMinor ? .minor : .major),
            keyConfidence: 1, detectedBeatsPerBar: lesson.beatsPerBar, detectedBarOffset: 0
        )
    }

    // MARK: - Sound

    /// Writes the guitar part, the click and the two mixed as 44.1 kHz WAV files.
    static func render(_ lesson: Lesson, guitarURL: URL, clickURL: URL, mixURL: URL) throws {
        let piece = try lesson.piece()
        let timeline = LessonTimeline(lesson: lesson, piece: piece)
        let frames = Int(timeline.duration * sampleRate)
        var guitar = renderGuitar(lesson, timeline: timeline, frames: frames)
        let click = renderClick(timeline: timeline, frames: frames)

        // Keep the guitar's peaks comfortably below full scale.
        let peak = guitar.reduce(Float(0)) { max($0, abs($1)) }
        if peak > 0.8 {
            let gain = 0.8 / peak
            for index in guitar.indices { guitar[index] *= gain }
        }
        var mix = [Float](repeating: 0, count: frames)
        for index in 0..<frames {
            mix[index] = max(-1, min(1, guitar[index] + click[index]))
        }
        try write(guitar, to: guitarURL)
        try write(click, to: clickURL)
        try write(mix, to: mixURL)
    }

    private static func renderGuitar(_ lesson: Lesson, timeline: LessonTimeline, frames: Int) -> [Float] {
        // Commands go in half a second at a time, so the synth's queue never fills up.
        let synth = GuitarSynth(sampleRate: sampleRate, seed: DailyChallenge.stableHash(lesson.id))
        var output = [Float](repeating: 0, count: frames)
        let commands = LessonPerformance.steps(for: timeline)
        var next = 0
        let block = Int(sampleRate * 0.5)
        var position = 0
        output.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            while position < frames {
                let count = min(block, frames - position)
                let horizon = Double(position + count) / sampleRate + 0.25
                while next < commands.count && commands[next].time < horizon {
                    let sample = Int64(max(commands[next].time, 0) * sampleRate)
                    synth.schedule(commands[next].command, at: max(sample, synth.sampleTime))
                    next += 1
                }
                synth.render(into: base + position, count: count)
                position += count
            }
        }
        return output
    }

    /// A woodblock-like tick on every beat, higher on the first beat of each bar.
    private static func renderClick(timeline: LessonTimeline, frames: Int) -> [Float] {
        var output = [Float](repeating: 0, count: frames)
        let length = Int(0.035 * sampleRate)
        for click in timeline.clicks {
            let start = Int(click.time * sampleRate)
            let frequency: Double, level: Float
            switch click.weight {
            case .bar: (frequency, level) = (1_760, 0.42)
            case .beat: (frequency, level) = (1_175, 0.3)
            case .light: (frequency, level) = (990, 0.13)
            }
            for offset in 0..<length where start + offset < frames {
                let t = Double(offset) / sampleRate
                let envelope = Float(exp(-t * 140))
                output[start + offset] += level * envelope * Float(sin(2 * Double.pi * frequency * t))
            }
        }
        return output
    }

    private static func write(_ samples: [Float], to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            throw NSError(domain: "MusicPractice", code: 20, userInfo: [NSLocalizedDescriptionKey: "Couldn't prepare the lesson audio."])
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
        }
        try file.write(from: buffer)
    }
}

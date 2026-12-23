import AVFoundation
import Foundation
import UIKit

/// Sample library used only for the CI screenshot workflow (Debug builds started
/// with `-screenshotDemo YES`). Release builds compile this to no-ops.
enum DemoContent {
    enum Tab: Int {
        case library = 0, practice, guitar, metronome, learn
    }

    static var isActive: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "screenshotDemo")
        #else
        return false
        #endif
    }

    /// Show empty states instead of the sample songs.
    static var showsEmptyLibrary: Bool {
        isActive && UserDefaults.standard.bool(forKey: "screenshotEmpty")
    }

    static var initialTab: Tab {
        guard isActive else { return .library }
        switch UserDefaults.standard.string(forKey: "screenshotTab") {
        case "practice": return .practice
        case "guitar": return .guitar
        case "metronome": return .metronome
        case "learn": return .learn
        default: return .library   // Settings and Spotify open as sheets over the Library
        }
    }

    /// Screens that signal readiness themselves once their content has loaded (the sheet music
    /// page after drawing, note detection after finishing) instead of after a fixed delay.
    static var marksReadyLater: Bool {
        flag("screenshotDetect") || flag("screenshotSheet") || flag("screenshotFindGuitars")
            || flag("screenshotLesson") || flag("screenshotLessonFingers") || flag("screenshotLessonDone")
            || flag("screenshotHarder")
    }

    /// Tells the screenshot workflow that the first screen has finished drawing.
    static func markReady() {
        #if DEBUG
        guard isActive else { return }
        let marker = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("screenshot-ready")
        try? Data("ready".utf8).write(to: marker)
        #endif
    }

    /// Turns the screen on its side, as if the phone had been rotated.
    @MainActor static func turnSidewaysIfRequested() {
        #if DEBUG
        guard flag("screenshotLandscape") else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        #endif
    }

    static func flag(_ key: String) -> Bool {
        isActive && UserDefaults.standard.bool(forKey: key)
    }

    /// The course lesson to have reached, instead of one in level 3.
    static var lessonID: String? {
        isActive ? UserDefaults.standard.string(forKey: "screenshotLessonID") : nil
    }

    /// Section to scroll to: "sheetmusic" or "instruments" on the practice screen, "challenge",
    /// "riffs", "course", "tiers" (all of them folded) or one tier ("god") in the Learn tab.
    static var scrollTarget: String? {
        isActive ? UserDefaults.standard.string(forKey: "screenshotScroll") : nil
    }

    /// Writes the sample songs before the library loads. Call once at launch.
    static func prepareIfRequested() {
        #if DEBUG
        // The screen after a note detection keeps its songs, to open what was found.
        guard isActive, !flag("screenshotKeepSongs") else { return }
        let songs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Songs", isDirectory: true)
        try? FileManager.default.removeItem(at: songs)
        try? FileManager.default.createDirectory(at: songs, withIntermediateDirectories: true)
        guard !showsEmptyLibrary else { return }

        let day: TimeInterval = 86_400
        let now = Date()
        var projects: [SongProject] = []

        let main = SongProject(title: "Morning Riff Study", fileName: "demo-morning-riff.wav",
                               importedAt: now.addingTimeInterval(-2 * 3600))
        // The note detection gets something to listen to: the demo piece, played on the app's guitar.
        let detects = flag("screenshotDetect")
        if detects {
            writePerformance(to: songs.appendingPathComponent(main.fileName), seconds: 24, withDrums: true)
        } else {
            writeTone(to: songs.appendingPathComponent(main.fileName), seconds: 24, base: 110, shape: .song)
        }
        var mainWithStems = main
        let stems: [(InstrumentStem, Double, ToneShape)] = [
            (.vocals, 330, .phrases), (.guitar, 220, .strums), (.bass, 55, .pulse),
            (.drums, 80, .hits), (.other, 440, .pad)
        ]
        for (instrument, frequency, shape) in stems {
            let name = "demo-morning-riff-\(instrument.rawValue).wav"
            if instrument == .guitar && flag("screenshotGuitars") {
                writeTwoGuitars(to: songs.appendingPathComponent(name), seconds: 24)
            } else if instrument == .guitar && detects {
                writePerformance(to: songs.appendingPathComponent(name), seconds: 24, withDrums: false)
            } else {
                writeTone(to: songs.appendingPathComponent(name), seconds: 24, base: frequency, shape: shape)
            }
            mainWithStems.stems.append(StemAsset(instrument: instrument, fileName: name))
        }
        projects.append(mainWithStems)
        // Notes for the sheet music screens. Left out when the screenshot run detects them itself.
        if !detects,
           let data = try? JSONEncoder().encode(demoTranscription(guitarFile: "demo-morning-riff-guitar.wav")) {
            try? data.write(to: songs.appendingPathComponent(AudioLibrary.transcriptionFileName(for: main.id)))
        }

        let others: [(String, Double, Int)] = [
            ("Blues Shuffle in A", 1, 0),
            ("Campfire Chords", 3, 2),
            ("Fingerstyle Etude No. 2", 6, 0)
        ]
        for (index, entry) in others.enumerated() {
            let file = "demo-extra-\(index).wav"
            writeTone(to: songs.appendingPathComponent(file), seconds: 3, base: 196, shape: .song)
            var project = SongProject(title: entry.0, fileName: file,
                                      importedAt: now.addingTimeInterval(-entry.1 * day))
            for stem in [InstrumentStem.vocals, .drums].prefix(entry.2) {
                let name = "demo-extra-\(index)-\(stem.rawValue).wav"
                writeTone(to: songs.appendingPathComponent(name), seconds: 3, base: 150, shape: .pulse)
                project.stems.append(StemAsset(instrument: stem, fileName: name))
            }
            projects.append(project)
        }

        if let data = try? JSONEncoder().encode(projects) {
            try? data.write(to: songs.appendingPathComponent("library.json"), options: .atomic)
        }
        #endif
    }

    /// A short piece in E minor at 96 BPM: two muted riffs, strummed chords and a lick with triplets, a
    /// bend and vibrato. With `screenshotOldNotes` it is saved the way earlier versions did.
    private static func demoTranscription(guitarFile: String) -> GuitarTranscription {
        let beat = 0.625
        let start = 0.5
        let beats = (0..<38).map { start + Double($0) * beat }
        var notes: [DetectedNote] = [], chords: [SongChord] = []
        func add(_ pitches: [Int], at position: Double, beats length: Double, _ technique: [String]? = nil) {
            let time = start + position * beat
            for (order, pitch) in pitches.enumerated() {
                notes.append(DetectedNote(midi: pitch, start: time + Double(order) * 0.012, end: time + length * beat * 0.92,
                                          amplitude: 0.8, technique: technique))
            }
        }
        func harmony(_ root: Int, _ quality: SongChord.Quality, from first: Double, beats length: Double) {
            chords.append(SongChord(start: start + first * beat, end: start + (first + length) * beat, root: root, quality: quality))
        }
        let mute = ["palmMute"], slur = ["legato"]
        let riffA: [(Int, [String]?)] = [(40, mute), (40, mute), (43, nil), (40, mute), (45, nil), (40, mute), (47, nil), (45, slur)]
        let riffB: [(Int, [String]?)] = [(40, mute), (40, mute), (40, nil), (43, slur), (50, nil), (47, nil), (45, slur), (43, nil)]
        for bar in 0..<9 {
            let first = Double(bar * 4)
            switch bar % 4 {
            case 0, 1:
                for (index, note) in (bar % 4 == 0 ? riffA : riffB).enumerated() {
                    add([note.0], at: first + Double(index) * 0.5, beats: 0.5, note.1)
                }
                if bar % 4 == 0 { harmony(4, .minor, from: first, beats: 8) }
            case 2:
                add([48, 52, 55, 60, 64], at: first, beats: 2)
                add([43, 47, 50, 55, 59, 67], at: first + 2, beats: 1)
                add([50, 57, 62, 66], at: first + 3, beats: 1)
                harmony(0, .major, from: first, beats: 2)
                harmony(7, .major, from: first + 2, beats: 1)
                harmony(2, .major, from: first + 3, beats: 1)
            default:
                let lick: [(Int, [String]?)] = [(64, nil), (67, slur), (64, slur), (62, nil), (59, nil), (62, nil)]
                for (index, note) in lick.enumerated() { add([note.0], at: first + Double(index) / 3, beats: 1 / 3, note.1) }
                add([62], at: first + 2, beats: 1, ["bendRelease"])
                add([59], at: first + 3, beats: 1, ["vibrato"])
                harmony(4, .minor, from: first, beats: 4)
            }
        }
        let key = KeyDetector.estimate(chords: chords)
        var result = GuitarTranscription(sourceFileName: guitarFile, notes: notes, beats: beats,
                                         detectedKey: key?.key ?? MusicalKey(tonic: 4, mode: .minor),
                                         keyConfidence: key?.confidence ?? 0.5,
                                         detectedBeatsPerBar: 4, detectedBarOffset: 0)
        if flag("screenshotOldNotes") {
            result.format = 1
            return result
        }
        result.barStarts = Array(stride(from: 0, to: beats.count, by: 4))
        result.chords = chords
        result.detectedTuning = (flag("screenshotDropD") ? Tuning.dropD : .standard).midi
        result.detectedMeter = [4, 4]
        return result
    }

    /// The demo piece as the app's guitar plays its score, with the hammer-ons, mutes and bends. The whole
    /// song has drums as well.
    private static func writePerformance(to url: URL, seconds: Double, withDrums: Bool) {
        let rate = 44_100.0, frames = Int(seconds * rate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings,
                                          commonFormat: .pcmFormatFloat32, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let output = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        let score = ScoreBuilder.build(demoTranscription(guitarFile: ""), title: "", songDuration: seconds)
        let synth = GuitarSynth(sampleRate: rate, seed: 3)
        var done = 0
        for step in ScorePerformance.steps(for: score) {
            let next = min(max(Int(step.time * rate), done), frames)
            synth.render(into: output + done, count: next - done)
            done = next
            synth.schedule(step.command)
        }
        synth.render(into: output + done, count: frames - done)
        if withDrums {
            var noise: UInt32 = 1
            // Eighth notes: bass drum, hi-hat, snare drum, hi-hat.
            for eighth in 0..<72 {
                let first = Int((0.5 + Double(eighth) * 0.3125) * rate)
                for frame in 0..<Int(0.15 * rate) where first + frame < frames {
                    let t = Double(frame) / rate
                    noise = noise &* 1_664_525 &+ 1_013_904_223
                    let hiss = Double(noise >> 16) / 32_768 - 1
                    let hit: Double
                    switch eighth % 4 {
                    case 0: hit = 0.5 * exp(-t * 25) * sin(2 * .pi * (55 * t + 2 * (1 - exp(-t * 40))))
                    case 2: hit = 0.25 * exp(-t * 30) * (hiss + sin(2 * .pi * 190 * t))
                    default: hit = 0.06 * exp(-t * 90) * hiss
                    }
                    output[first + frame] += Float(hit)
                }
            }
        }
        try? file.write(from: buffer)
    }

    /// The demo song's guitar track as two guitars, one on each side: the demo tab's riff on the
    /// left and strummed chords on the right, for the screens that find each guitar.
    private static func writeTwoGuitars(to url: URL, seconds: Double) {
        let rate = 44_100.0
        let frames = Int(seconds * rate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings,
                                          commonFormat: .pcmFormatFloat32, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        let riff = demoTranscription(guitarFile: "").notes.map {
            DemoNote(midi: $0.midi, start: $0.start, end: $0.end, velocity: Float($0.amplitude))
        }
        var chords: [DemoNote] = []
        let beat = 0.625, start = 0.5
        let shapes = [[52, 55, 59, 64], [52, 55, 59, 64], [55, 59, 62, 67], [57, 61, 64, 69]]
        for bar in 0..<9 {
            for half in 0..<2 {
                let time = start + Double(bar * 4 + half * 2) * beat
                for (index, midi) in shapes[bar % 4].enumerated() {
                    chords.append(DemoNote(midi: midi, start: time + Double(index) * 0.012,
                                           end: time + 2 * beat * 0.95, velocity: 0.6))
                }
            }
        }
        renderGuitar(riff, seed: 3, gain: 0.6, rate: rate, into: channels[0], count: frames)
        renderGuitar(chords, seed: 5, gain: 0.45, rate: rate, into: channels[1], count: frames)
        try? file.write(from: buffer)
    }

    private struct DemoNote {
        var midi: Int
        var start: Double
        var end: Double
        var velocity: Float
    }

    private static func renderGuitar(_ notes: [DemoNote], seed: UInt64, gain: Float, rate: Double,
                                     into output: UnsafeMutablePointer<Float>, count: Int) {
        let synth = GuitarSynth(sampleRate: rate, seed: seed)
        for (index, note) in notes.enumerated() {
            synth.schedule(.pluck(id: index + 1, midi: note.midi, string: nil, velocity: note.velocity),
                           at: Int64(note.start * rate))
            synth.schedule(.release(id: index + 1), at: Int64(note.end * rate))
        }
        synth.render(into: output, count: count)
        for i in 0..<count { output[i] *= gain }
    }

    private enum ToneShape { case song, phrases, strums, pulse, hits, pad }

    /// Short synthetic tones whose loudness changes over time, so waveforms look real.
    private static func writeTone(to url: URL, seconds: Double, base: Double, shape: ToneShape) {
        let rate = 22_050.0
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate,
                                         channels: 1, interleaved: false),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings,
                                          commonFormat: .pcmFormatFloat32, interleaved: false) else { return }
        let frames = Int(seconds * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            let t = Double(i) / rate
            let beat = t.truncatingRemainder(dividingBy: 0.5) / 0.5
            let envelope: Double
            switch shape {
            case .song:
                let progress = t / seconds
                let section: Double
                switch progress {
                case ..<0.12: section = 0.25 + 2.5 * progress
                case ..<0.40: section = 0.55
                case ..<0.62: section = 0.95
                case ..<0.70: section = 0.35
                case ..<0.88: section = 1.0
                default: section = max(0.1, 1.0 - (progress - 0.88) * 7)
                }
                envelope = section * (0.75 + 0.25 * (1 - beat)) * (0.85 + 0.15 * sin(t * 2.3))
            case .phrases: envelope = max(0, sin(t * 0.9)) * (0.6 + 0.4 * sin(t * 3.1))
            case .strums: envelope = pow(1 - t.truncatingRemainder(dividingBy: 1.0), 2) * 0.9
            case .pulse: envelope = 0.5 + 0.4 * (1 - beat)
            case .hits: envelope = pow(1 - beat, 6)
            case .pad: envelope = 0.25 + 0.2 * sin(t * 0.3)
            }
            let tone = sin(2 * .pi * base * t) + 0.4 * sin(2 * .pi * base * 2.01 * t)
            data[i] = Float(0.35 * envelope * tone)
        }
        try? file.write(from: buffer)
    }
}

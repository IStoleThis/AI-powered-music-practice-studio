import Foundation

// Plain value types shared by note detection, beat tracking, key detection and score
// building. This folder only uses Foundation so the same files also build and run their
// unit tests on Linux (see Package.swift at the repository root).

/// One note found in an isolated instrument recording, or written in a lesson.
struct DetectedNote: Codable, Equatable, Sendable {
    /// MIDI pitch (60 = middle C).
    var midi: Int
    /// Start and end in seconds from the start of the recording.
    var start: Double
    var end: Double
    /// Mean model activation while the note sounds, 0...1. Low values are less certain.
    var amplitude: Double
    /// Where the note is played, when that is known (lessons): string 0 = low E ... 5 = high E,
    /// and the fret. Detected notes leave these out and get a suggested fingering in the score.
    var string: Int?
    var fret: Int?
    /// Fretting finger: 1 index ... 4 little finger.
    var finger: Int?

    var duration: Double { end - start }

    init(midi: Int, start: Double, end: Double, amplitude: Double,
         string: Int? = nil, fret: Int? = nil, finger: Int? = nil) {
        self.midi = midi
        self.start = start
        self.end = end
        self.amplitude = amplitude
        self.string = string
        self.fret = fret
        self.finger = finger
    }

    // Short keys keep a few thousand notes per song small on disk.
    private enum CodingKeys: String, CodingKey {
        case midi = "p", start = "s", end = "e", amplitude = "a", string = "g", fret = "f", finger = "h"
    }
}

/// A major or minor key, for example F♯ major.
struct MusicalKey: Codable, Equatable, Hashable, Sendable {
    enum Mode: String, Codable, Sendable { case major, minor }

    /// Pitch class of the tonic, 0 = C ... 11 = B.
    var tonic: Int
    var mode: Mode

    init(tonic: Int, mode: Mode) {
        self.tonic = ((tonic % 12) + 12) % 12
        self.mode = mode
    }

    /// Sharps (positive) or flats (negative) in the key signature, -6...6.
    /// Enharmonic keys use the spelling with fewer accidentals; at six either way,
    /// major keys use F♯ and minor keys use E♭ minor, the more common spellings.
    var fifths: Int {
        let major = mode == .major ? tonic : (tonic + 3) % 12
        var value = (major * 7) % 12          // C=0, G=1, D=2 ... F♯=6, C♯=7 ...
        if value > 6 { value -= 12 }          // C♯ -> D♭, G♯ -> A♭ ...
        if value == 6 && mode == .minor { value = -6 }
        return value
    }

    /// Display name with proper accidentals, for example "F♯ major" or "E♭ minor".
    var name: String { "\(tonicName) \(mode == .major ? "major" : "minor")" }

    var shortName: String { mode == .major ? tonicName : "\(tonicName)m" }

    var tonicName: String {
        // Index by key signature so the tonic is spelled the way the signature implies.
        let majors = ["C♭", "G♭", "D♭", "A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯"]
        let minors = ["A♭", "E♭", "B♭", "F", "C", "G", "D", "A", "E", "B", "F♯", "C♯", "G♯", "D♯", "A♯"]
        let index = fifths + 7
        return mode == .major ? majors[index] : minors[index]
    }

    /// The relative major or minor (same key signature).
    var relative: MusicalKey {
        mode == .major ? MusicalKey(tonic: tonic + 9, mode: .minor) : MusicalKey(tonic: tonic + 3, mode: .major)
    }

    /// All 24 major and minor keys, majors first, in chromatic order.
    static let all: [MusicalKey] = (0..<12).map { MusicalKey(tonic: $0, mode: .major) }
        + (0..<12).map { MusicalKey(tonic: $0, mode: .minor) }
}

/// How the detected notes are laid out as a score. Changing these never reruns detection.
struct ScoreSettings: Codable, Equatable, Sendable {
    /// Beats per bar, each beat a quarter note (2, 3 or 4).
    var beatsPerBar: Int
    /// Which detected beat (0 ..< beatsPerBar) starts a bar.
    var barOffset: Int
    /// 1 uses the detected beats; 2 doubles the tempo (adds a beat between each pair);
    /// 0.5 halves it (keeps every other beat).
    var tempoMultiplier: Double
    /// Shows the score in this key instead of the detected one.
    var keyOverride: MusicalKey?

    init(beatsPerBar: Int = 4, barOffset: Int = 0, tempoMultiplier: Double = 1, keyOverride: MusicalKey? = nil) {
        self.beatsPerBar = beatsPerBar
        self.barOffset = barOffset
        self.tempoMultiplier = tempoMultiplier
        self.keyOverride = keyOverride
    }
}

/// Everything note detection found in one song's guitar track, saved with the song.
struct GuitarTranscription: Codable, Equatable, Sendable {
    static let currentFormat = 1

    var format: Int
    var createdAt: Date
    /// The guitar stem file the notes were detected from.
    var sourceFileName: String
    var notes: [DetectedNote]
    /// Times in seconds of the detected beats (the song's pulse).
    var beats: [Double]
    var detectedKey: MusicalKey
    /// 0...1: how clearly the notes point to `detectedKey` rather than the next best key.
    var keyConfidence: Double
    var detectedBeatsPerBar: Int
    var detectedBarOffset: Int
    var settings: ScoreSettings

    init(createdAt: Date = Date(), sourceFileName: String, notes: [DetectedNote], beats: [Double],
         detectedKey: MusicalKey, keyConfidence: Double, detectedBeatsPerBar: Int, detectedBarOffset: Int) {
        self.format = Self.currentFormat
        self.createdAt = createdAt
        self.sourceFileName = sourceFileName
        self.notes = notes
        self.beats = beats
        self.detectedKey = detectedKey
        self.keyConfidence = keyConfidence
        self.detectedBeatsPerBar = detectedBeatsPerBar
        self.detectedBarOffset = detectedBarOffset
        self.settings = ScoreSettings(beatsPerBar: detectedBeatsPerBar, barOffset: detectedBarOffset)
    }

    var key: MusicalKey { settings.keyOverride ?? detectedKey }

    /// Beat times after the tempo setting: halved, doubled or as detected.
    var effectiveBeats: [Double] {
        BeatGrid.rescale(beats, multiplier: settings.tempoMultiplier)
    }

    /// Tempo in beats per minute of the effective beat grid.
    var tempoBPM: Double { BeatGrid.tempoBPM(of: effectiveBeats) }
}

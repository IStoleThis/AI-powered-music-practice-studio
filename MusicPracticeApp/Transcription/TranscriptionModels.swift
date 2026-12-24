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
    /// Mean model activation while the note sounds, 0...1: roughly how loud it is.
    var amplitude: Double
    /// How sure detection is that this note was played, 0...1. Nil when that wasn't saved.
    var certainty: Double?
    /// Where the note is played, when that is known (lessons): string 0 = low E ... 5 = high E,
    /// and the fret. Detected notes leave these out and get a suggested fingering in the score.
    var string: Int?
    var fret: Int?
    /// Fretting finger: 1 index ... 4 little finger.
    var finger: Int?
    /// How it is played, by the names of `Technique` ("bend", "slide"...). Nil when it is simply picked.
    var technique: [String]?

    var duration: Double { end - start }

    init(midi: Int, start: Double, end: Double, amplitude: Double, certainty: Double? = nil,
         string: Int? = nil, fret: Int? = nil, finger: Int? = nil, technique: [String]? = nil) {
        self.midi = midi
        self.start = start
        self.end = end
        self.amplitude = amplitude
        self.certainty = certainty
        self.string = string
        self.fret = fret
        self.finger = finger
        self.technique = technique
    }

    // Short keys keep a few thousand notes per song small on disk.
    private enum CodingKeys: String, CodingKey {
        case midi = "p", start = "s", end = "e", amplitude = "a", certainty = "c", string = "g", fret = "f", finger = "h", technique = "t"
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

    /// What a chord's root is called in this key: the third of a C major key that is borrowed from minor
    /// is E♭, but the diminished chord on the same note is D♯.
    func rootName(_ root: Int, isDiminished: Bool = false) -> String {
        let letters = Array("CDEFGAB"), naturals = [0, 2, 4, 5, 7, 9, 11]
        // Letters up from the home note of the major key with this signature.
        let steps = isDiminished ? [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6] : [0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6]
        let home = mode == .major ? self : relative
        let letter = letters.firstIndex(of: home.tonicName.first ?? "C") ?? 0
        let place = (letter + steps[((root - home.tonic) % 12 + 12) % 12]) % 7
        switch ((root - naturals[place]) % 12 + 18) % 12 - 6 {
        case -1: return "\(letters[place])♭"
        case 0: return "\(letters[place])"
        case 1: return "\(letters[place])♯"
        default: return Tuning.noteName(root)
        }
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
    /// Beats per bar, each beat a quarter note, in songs read before bars were found one by one.
    var beatsPerBar: Int
    /// How many beats (eighth notes in 7/8 and the like) the bar lines are moved. In songs read before
    /// bars were found one by one: which detected beat starts a bar.
    var barOffset: Int
    /// 1 uses the detected beats; 2 doubles the tempo (adds a beat between each pair);
    /// 0.5 halves it (keeps every other beat).
    var tempoMultiplier: Double
    /// Shows the score in this key instead of the detected one.
    var keyOverride: MusicalKey?
    /// Writes every bar in this time signature ([7, 8]) instead of the ones that were found.
    var meter: [Int]?
    /// Writes the tab for these open strings, low E first, instead of the tuning that was found.
    var tuning: [Int]?
    /// Leaves out the signs for bends, slides, palm mutes and so on.
    var hidesTechniques: Bool?
    var hidesChordNames: Bool?

    init(beatsPerBar: Int = 4, barOffset: Int = 0, tempoMultiplier: Double = 1, keyOverride: MusicalKey? = nil) {
        self.beatsPerBar = beatsPerBar
        self.barOffset = barOffset
        self.tempoMultiplier = tempoMultiplier
        self.keyOverride = keyOverride
    }

    /// The time signatures to choose from.
    static let meters: [[Int]] = [[2, 4], [3, 4], [4, 4], [5, 4], [6, 4], [7, 4], [6, 8], [9, 8], [12, 8], [5, 8], [7, 8]]
}

/// Everything note detection found in one song's guitar track, saved with the song.
struct GuitarTranscription: Codable, Equatable, Sendable {
    /// 2 added chords, bars found one by one, the tuning and how notes are played. Songs saved in an
    /// older format still open; finding their notes again adds the rest.
    static let currentFormat = 2

    var format: Int
    var createdAt: Date
    /// The guitar stem file the notes were detected from.
    var sourceFileName: String
    var notes: [DetectedNote]
    /// Times in seconds of the detected beats (the song's pulse).
    var beats: [Double]
    /// Which of the beats start a bar.
    var barStarts: [Int]?
    /// 8 when the beats are eighth notes, as in 7/8. Otherwise they are quarter notes, or dotted ones in 6/8.
    var beatUnit: Int?
    /// The chords the whole band plays, in order.
    var chords: [SongChord]?
    /// The open strings as MIDI notes, low E first.
    var detectedTuning: [Int]?
    /// The time signature of most bars.
    var detectedMeter: [Int]?
    var detectedKey: MusicalKey
    /// 0...1: how clearly the song points to `detectedKey` rather than the next best key.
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

    /// The notes were found by a version of the app that saw less.
    var isBasic: Bool { format < 2 }

    var key: MusicalKey { settings.keyOverride ?? detectedKey }

    /// The time signature every bar is written in, when they are all the same by choice (or because
    /// bars weren't found one by one).
    var fixedMeter: Meter? {
        let meter = settings.meter ?? (barStarts == nil ? [min(max(settings.beatsPerBar, 2), 7), 4] : nil)
        guard let meter, meter.count == 2 else { return nil }
        return Meter(count: meter[0], unit: meter[1])
    }

    /// "7/8": what the score is written in, mostly.
    var meterName: String {
        if let fixedMeter { return fixedMeter.name }
        return detectedMeter.map { $0.map(String.init).joined(separator: "/") } ?? "\(settings.beatsPerBar)/4"
    }

    var tuning: Tuning {
        guard let midi = settings.tuning ?? detectedTuning, midi.count == 6 else { return .standard }
        return Tuning.common.first { $0.midi == midi } ?? Tuning(name: "Special tuning", midi: midi)
    }

    /// The pulse the score counts in: the detected beats, halved or doubled as the tempo setting says.
    /// Where the beats are eighth notes, every other one counts.
    var effectiveBeats: [Double] {
        let beats = Array(beats.dropFirst(skippedBeats))
        return beatsPerDetectedBeat == 0.25
            ? BeatGrid.rescale(BeatGrid.rescale(beats, multiplier: 0.5), multiplier: 0.5)
            : BeatGrid.rescale(beats, multiplier: beatsPerDetectedBeat)
    }

    /// Where the detected bars start, counted in `effectiveBeats`.
    var barLines: [Double] { (barStarts ?? []).map { Double($0 - skippedBeats) * beatsPerDetectedBeat } }

    private var beatsPerDetectedBeat: Double { settings.tempoMultiplier / (beatUnit == 8 ? 2 : 1) }
    /// Beats left out at the beginning, so that the first bar starts on a beat that is kept.
    private var skippedBeats: Int {
        beatsPerDetectedBeat < 1 ? (barStarts?.first ?? 0) % Int((1 / beatsPerDetectedBeat).rounded()) : 0
    }

    /// Tempo in beats per minute of the effective beat grid.
    var tempoBPM: Double { BeatGrid.tempoBPM(of: effectiveBeats) }

    /// Takes over the choices made for an earlier reading of the song, or for another of its guitars.
    mutating func adoptSettings(of previous: GuitarTranscription, isSameGuitar: Bool) {
        settings.keyOverride = previous.settings.keyOverride
        settings.tempoMultiplier = previous.settings.tempoMultiplier
        settings.hidesTechniques = previous.settings.hidesTechniques
        settings.hidesChordNames = previous.settings.hidesChordNames
        settings.meter = previous.settings.meter
        if previous.barStarts == nil && previous.settings.beatsPerBar != previous.detectedBeatsPerBar {
            settings.meter = [previous.settings.beatsPerBar, 4]
        }
        // Bar lines that were moved stay moved, as long as they are the same bar lines.
        if previous.barStarts != nil && previous.barStarts == barStarts && previous.beats == beats {
            settings.barOffset = previous.settings.barOffset
        }
        if isSameGuitar { settings.tuning = previous.settings.tuning }
    }
}

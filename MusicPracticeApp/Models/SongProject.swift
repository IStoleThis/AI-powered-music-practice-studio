import Foundation

enum InstrumentStem: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case vocals, guitar, bass, drums, piano, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .vocals: return "Vocals"
        case .guitar: return "Guitar"
        case .bass: return "Bass"
        case .drums: return "Drums"
        case .piano: return "Piano"
        case .other: return "Other"
        }
    }
}

struct SongProject: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var fileName: String
    var importedAt: Date
    var stems: [StemAsset]
    var sheetMusicArrangements: [SheetMusicArrangement]

    init(id: UUID = UUID(), title: String, fileName: String, importedAt: Date = .now, stems: [StemAsset] = [], sheetMusicArrangements: [SheetMusicArrangement] = []) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.importedAt = importedAt
        self.stems = stems
        self.sheetMusicArrangements = sheetMusicArrangements
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, fileName, importedAt, stems, guitarNoteEvents, sheetMusicArrangements
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        fileName = try values.decode(String.self, forKey: .fileName)
        importedAt = try values.decode(Date.self, forKey: .importedAt)
        stems = try values.decodeIfPresent([StemAsset].self, forKey: .stems) ?? []
        if let arrangements = try values.decodeIfPresent([SheetMusicArrangement].self, forKey: .sheetMusicArrangements) {
            sheetMusicArrangements = arrangements
        } else if let legacyNotes = try values.decodeIfPresent([InstrumentNoteEvent].self, forKey: .guitarNoteEvents), !legacyNotes.isEmpty {
            sheetMusicArrangements = [SheetMusicArrangement(
                instrument: .guitar,
                sourceFileName: fileName,
                events: legacyNotes,
                tempoBPM: 120,
                timeNumerator: 4,
                timeDenominator: 4,
                keySignatureFifths: 0
            )]
        } else {
            sheetMusicArrangements = []
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(title, forKey: .title)
        try values.encode(fileName, forKey: .fileName)
        try values.encode(importedAt, forKey: .importedAt)
        try values.encode(stems, forKey: .stems)
        try values.encode(sheetMusicArrangements, forKey: .sheetMusicArrangements)
    }
}

struct StemAsset: Identifiable, Codable, Equatable {
    let id: UUID
    let instrument: InstrumentStem
    let fileName: String
    var confidence: Double?

    init(id: UUID = UUID(), instrument: InstrumentStem, fileName: String, confidence: Double? = nil) {
        self.id = id
        self.instrument = instrument
        self.fileName = fileName
        self.confidence = confidence
    }
}

/// Replaceable boundary for an on-device source-separation model.
/// Implementations must return only stems actually produced by the model.
protocol OnDeviceStemSeparationService {
    func separate(audioURL: URL) async throws -> [StemAsset]
}

/// A timestamped note event detected from an isolated instrument recording.
struct InstrumentNoteEvent: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var midiPitch: Int
    var startTime: TimeInterval
    var duration: TimeInterval
    var confidence: Double

    init(id: UUID = UUID(), midiPitch: Int, startTime: TimeInterval, duration: TimeInterval, confidence: Double) {
        self.id = id
        self.midiPitch = midiPitch
        self.startTime = startTime
        self.duration = duration
        self.confidence = confidence
    }
}

/// The transcribed notes and editable score settings for one isolated instrument stem.
struct SheetMusicArrangement: Identifiable, Codable, Equatable, Sendable {
    var id: InstrumentStem { instrument }
    var instrument: InstrumentStem
    var sourceFileName: String
    var events: [InstrumentNoteEvent]
    var tempoBPM: Int
    var timeNumerator: Int
    var timeDenominator: Int
    var keySignatureFifths: Int
    var generatedAt: Date

    init(instrument: InstrumentStem, sourceFileName: String, events: [InstrumentNoteEvent],
         tempoBPM: Int, timeNumerator: Int, timeDenominator: Int,
         keySignatureFifths: Int = 0, generatedAt: Date = .now) {
        self.instrument = instrument
        self.sourceFileName = sourceFileName
        self.events = events
        self.tempoBPM = tempoBPM
        self.timeNumerator = timeNumerator
        self.timeDenominator = timeDenominator
        self.keySignatureFifths = keySignatureFifths
        self.generatedAt = generatedAt
    }
}

/// Replaceable boundary for turning one separated instrument recording into note events.
protocol InstrumentTranscriptionService: Sendable {
    func transcribe(audioURL: URL, instrument: InstrumentStem) async throws -> [InstrumentNoteEvent]
}

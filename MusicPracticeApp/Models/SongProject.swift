import Foundation

enum InstrumentStem: String, CaseIterable, Identifiable, Codable, Hashable {
    case vocals, guitar, guitarPart1, guitarPart2, guitarPart3, guitarPart4, bass, drums, piano, other
    var id: String { rawValue }

    /// Tracks for the separate guitars found in the guitar track, left to right.
    static let guitarParts: [InstrumentStem] = [.guitarPart1, .guitarPart2, .guitarPart3, .guitarPart4]

    var isGuitarPart: Bool { Self.guitarParts.contains(self) }

    /// The guitar track, or one of the guitars found in it.
    var isGuitar: Bool { self == .guitar || isGuitarPart }

    /// Tracks the user can add from a file. The separate guitars come from the guitar track.
    static var importable: [InstrumentStem] { allCases.filter { !$0.isGuitarPart } }

    /// Generic name; a song's separate guitars carry their own names ("Left guitar"), see
    /// `StemAsset.label`.
    var title: String {
        switch self {
        case .vocals: return "Vocals"
        case .guitar: return "Guitar"
        case .guitarPart1: return "Guitar 1"
        case .guitarPart2: return "Guitar 2"
        case .guitarPart3: return "Guitar 3"
        case .guitarPart4: return "Guitar 4"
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
    /// The guitar the sheet music follows when the guitar track was split into separate guitars;
    /// nil for the whole guitar track.
    var tabPart: InstrumentStem?
    /// The guitar track file last searched for separate guitars, so the app doesn't offer to
    /// search it again.
    var checkedGuitarFile: String?
    /// The `GuitarPartSplitter.version` that made the separate guitars; nil for the first.
    var guitarSplit: Int?

    init(id: UUID = UUID(), title: String, fileName: String, importedAt: Date = .now, stems: [StemAsset] = []) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.importedAt = importedAt
        self.stems = stems
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, fileName, importedAt, stems, tabPart, checkedGuitarFile, guitarSplit
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        fileName = try values.decode(String.self, forKey: .fileName)
        importedAt = try values.decode(Date.self, forKey: .importedAt)
        stems = try values.decodeIfPresent([StemAsset].self, forKey: .stems) ?? []
        tabPart = try? values.decodeIfPresent(InstrumentStem.self, forKey: .tabPart)
        checkedGuitarFile = try values.decodeIfPresent(String.self, forKey: .checkedGuitarFile)
        guitarSplit = try values.decodeIfPresent(Int.self, forKey: .guitarSplit)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(title, forKey: .title)
        try values.encode(fileName, forKey: .fileName)
        try values.encode(importedAt, forKey: .importedAt)
        try values.encode(stems, forKey: .stems)
        try values.encodeIfPresent(tabPart, forKey: .tabPart)
        try values.encodeIfPresent(checkedGuitarFile, forKey: .checkedGuitarFile)
        try values.encodeIfPresent(guitarSplit, forKey: .guitarSplit)
    }
}

struct StemAsset: Identifiable, Codable, Equatable {
    let id: UUID
    let instrument: InstrumentStem
    let fileName: String
    var confidence: Double?
    /// Name shown for this track instead of the instrument's, such as "Left guitar".
    var label: String?

    init(id: UUID = UUID(), instrument: InstrumentStem, fileName: String, confidence: Double? = nil,
         label: String? = nil) {
        self.id = id
        self.instrument = instrument
        self.fileName = fileName
        self.confidence = confidence
        self.label = label
    }
}

/// Replaceable boundary for an on-device source-separation model.
/// Implementations must return only stems actually produced by the model.
protocol OnDeviceStemSeparationService {
    func separate(audioURL: URL) async throws -> [StemAsset]
}

/// A timestamped detected note from a monophonic or polyphonic guitar transcription.
struct GuitarNoteEvent: Identifiable, Codable, Equatable {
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

/// A replaceable boundary for converting an isolated guitar recording into note events.
protocol GuitarTranscriptionService {
    func transcribe(audioURL: URL) async throws -> [GuitarNoteEvent]
}

import AVFoundation
import Combine
import Demucs
import Foundation

/// Downloads and runs the four-stem HTDemucs v4 model entirely on device.
/// The standard model deliberately exposes only vocals, drums, bass and other;
/// "other" is never relabelled as guitar.
@MainActor
final class DemucsSeparationService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var status = "AI separation is ready"
    @Published private(set) var progress = 0.0

    private let model = DemucsModel.fourStem

    func separate(audioURL: URL, projectID: UUID, outputDirectory: URL) async throws -> [StemAsset] {
        guard !isBusy else { throw SeparationError.alreadyRunning }
        isBusy = true
        progress = 0
        defer { isBusy = false }

        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DemucsModels", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        DemucsEngine.configureCacheDirectory(cacheDirectory)

        if !DemucsEngine.isDownloaded(model) {
            status = "Downloading the on-device AI model…"
            try await DemucsEngine.download(model) { [weak self] update in
                Task { @MainActor in
                    self?.progress = update.fraction
                    self?.status = "Downloading AI model · \(Int(update.fraction * 100))%"
                }
            }
        }

        status = "Loading AI model…"
        progress = 0
        var engine = DemucsEngine()
        do {
            try await engine.load(model)
            try await engine.warmup()
        } catch {
            // A native worker panic can be caused by a damaged/incomplete cached
            // weights file. Remove it and make one clean download attempt.
            let firstError = error.localizedDescription
            await engine.unload()
            status = "Repairing the downloaded AI model…"
            progress = 0
            _ = DemucsEngine.deleteDownload(model)
            do {
                try await DemucsEngine.download(model) { [weak self] update in
                    Task { @MainActor in
                        self?.progress = update.fraction
                        self?.status = "Re-downloading AI model · \(Int(update.fraction * 100))%"
                    }
                }
                engine = DemucsEngine()
                try await engine.load(model)
                try await engine.warmup()
            } catch {
                await engine.unload()
                throw SeparationError.modelLoadFailed(
                    "The on-device AI model could not load after a clean re-download. First error: \(firstError). Retry error: \(error.localizedDescription). Restart the app and try again; if it continues, the model runtime may be incompatible with this device."
                )
            }
        }

        status = "Preparing audio…"
        let pcm = try await Task.detached(priority: .userInitiated) {
            try Self.readStereoPCM(from: audioURL)
        }.value

        status = "Separating instruments on this iPhone…"
        let separated = try await engine.separate(
            left: pcm.left,
            right: pcm.right,
            sampleRate: pcm.sampleRate
        ) { [weak self] update in
            Task { @MainActor in
                self?.progress = update.fraction
                self?.status = "Separating audio · \(Int(update.fraction * 100))%"
            }
        }

        status = "Saving separated tracks…"
        let assets = try await Task.detached(priority: .utility) {
            try Self.write(stems: separated, projectID: projectID, sampleRate: pcm.sampleRate, directory: outputDirectory)
        }.value
        progress = 1
        status = "Separation complete · \(assets.count) tracks"
        await engine.unload()
        return assets
    }

    private struct StereoPCM: Sendable {
        let left: [Float]
        let right: [Float]
        let sampleRate: UInt32
    }

    private enum SeparationError: LocalizedError {
        case alreadyRunning
        case unsupportedAudio
        case modelLoadFailed(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRunning: return "A separation is already running."
            case .unsupportedAudio: return "The selected audio format could not be decoded as PCM."
            case .modelLoadFailed(let message): return message
            }
        }
    }

    nonisolated private static func readStereoPCM(from url: URL) throws -> StereoPCM {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw SeparationError.unsupportedAudio
        }

        var left = [Float]()
        var right = [Float]()
        let chunkSize: AVAudioFrameCount = 16_384
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize)!
            try file.read(into: buffer, frameCount: chunkSize)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let count = Int(buffer.frameLength)
            let channelCount = Int(format.channelCount)
            left.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: count))
            if channelCount > 1 {
                right.append(contentsOf: UnsafeBufferPointer(start: channels[1], count: count))
            } else {
                right.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: count))
            }
        }

        guard !left.isEmpty, left.count == right.count else {
            throw SeparationError.unsupportedAudio
        }
        return StereoPCM(left: left, right: right, sampleRate: UInt32(format.sampleRate.rounded()))
    }

    nonisolated private static func write(
        stems: [Demucs.Stem],
        projectID: UUID,
        sampleRate: UInt32,
        directory: URL
    ) throws -> [StemAsset] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(sampleRate),
            channels: 2,
            interleaved: false
        )!

        var assets: [StemAsset] = []
        for stem in stems {
            let instrument: InstrumentStem
            switch stem.kind {
            case .vocals: instrument = .vocals
            case .drums: instrument = .drums
            case .bass: instrument = .bass
            case .other: instrument = .other
            case .guitar: instrument = .guitar
            case .piano: instrument = .piano
            }

            let fileName = "\(projectID.uuidString)-\(UUID().uuidString)-demucs-\(instrument.rawValue).wav"
            let outputURL = directory.appendingPathComponent(fileName)
            let audioFile = try AVAudioFile(
                forWriting: outputURL,
                settings: outputFormat.settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            let frameCount = stem.left.count
            guard frameCount > 0, stem.left.count == stem.right.count else {
                throw SeparationError.unsupportedAudio
            }
            let buffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(frameCount)
            )!
            buffer.frameLength = AVAudioFrameCount(frameCount)
            guard let channels = buffer.floatChannelData else {
                throw SeparationError.unsupportedAudio
            }
            stem.left.withUnsafeBufferPointer { source in
                channels[0].update(from: source.baseAddress!, count: frameCount)
            }
            stem.right.withUnsafeBufferPointer { source in
                channels[1].update(from: source.baseAddress!, count: frameCount)
            }
            try audioFile.write(from: buffer)
            assets.append(StemAsset(instrument: instrument, fileName: fileName))
        }
        return assets
    }
}

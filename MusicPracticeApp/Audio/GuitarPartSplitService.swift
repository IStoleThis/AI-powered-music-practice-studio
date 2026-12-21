import AVFoundation
import Foundation

/// What looking for separate guitars found.
struct GuitarSplitResult: Sendable {
    /// Names of the guitars found, left to right ("Left guitar", ...). One or none means the
    /// guitar sound all comes from one place, and nothing was written.
    let titles: [String]
    /// Rough share of the guitar sound for each name.
    let shares: [Double]
    /// A track per guitar, when there are several.
    let parts: [StemAsset]

    var foundSeveral: Bool { parts.count >= 2 }

    /// One line for the screen: what was found.
    var summary: String {
        guard foundSeveral else {
            return "All the guitar sound comes from one place, so the guitar stays as one track."
        }
        let names = titles.map { String($0.prefix(1)).lowercased() + String($0.dropFirst()) }
        let list = names.count == 2 ? "\(names[0]) and \(names[1])"
            : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return "Found \(titles.count) guitars: \(list). Each has its own track now."
    }
}

/// Finds the separate guitars in a song's guitar track and writes each one to its own track
/// (see `GuitarPartSplitter`). Runs on this iPhone in a few seconds.
@MainActor
final class GuitarPartSplitService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = ""
    /// What the last finished search found, until the next one starts.
    @Published private(set) var lastSummary: String?

    private let cancelFlag = CancelFlag()

    func cancel() {
        guard isBusy else { return }
        cancelFlag.cancel()
        status = "Stopping…"
    }

    func dismissSummary() {
        lastSummary = nil
    }

    /// Writes the new tracks to `outputDirectory`, named after `projectID`.
    func split(guitarURL: URL, projectID: UUID, outputDirectory: URL) async throws -> GuitarSplitResult {
        guard !isBusy else { throw SplitError.alreadyRunning }
        isBusy = true
        progress = 0
        status = "Listening for each guitar…"
        lastSummary = nil
        cancelFlag.reset()
        defer { isBusy = false }

        let cancel = cancelFlag
        let service = self
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try Self.run(guitarURL: guitarURL, projectID: projectID, outputDirectory: outputDirectory,
                             cancel: cancel) { fraction, message in
                    Task { @MainActor in service.show(fraction, message) }
                }
            }.value
            progress = 1
            status = ""
            lastSummary = result.summary
            return result
        } catch {
            progress = 0
            status = error is CancellationError ? "Stopped. Nothing was changed." : ""
            throw error
        }
    }

    private func show(_ fraction: Double, _ message: String) {
        guard isBusy, !cancelFlag.isCancelled else { return }
        progress = fraction
        status = message
    }

    // MARK: - Work

    private nonisolated static func run(guitarURL: URL, projectID: UUID, outputDirectory: URL, cancel: CancelFlag,
                                        progress: @escaping @Sendable (Double, String) -> Void) throws -> GuitarSplitResult {
        let probe = try AVAudioFile(forReading: guitarURL)
        let format = probe.processingFormat
        guard format.channelCount >= 2, format.sampleRate > 0, probe.length > 0 else {
            // A mono track has everything in one place.
            return GuitarSplitResult(titles: [], shares: [], parts: [])
        }
        let expected = Int(Double(probe.length) * GuitarPartSplitter.sampleRate / format.sampleRate)

        let analysis = try GuitarPartSplitter.analyze(
            open: { try StereoFileSource(url: guitarURL) },
            expectedSamples: expected,
            progress: { progress(0.4 * $0, "Listening for each guitar…") },
            isCancelled: { cancel.isCancelled }
        )
        guard analysis.hasSeveralGuitars else {
            return GuitarSplitResult(titles: analysis.parts.map(\.title), shares: analysis.parts.map(\.share), parts: [])
        }

        guard let outputFormat = AVAudioFormat(standardFormatWithSampleRate: GuitarPartSplitter.sampleRate, channels: 2) else {
            throw SplitError.output("The track format isn't available.")
        }
        var assets: [StemAsset] = []
        do {
            var writers: [PartWriter] = []
            for (index, part) in analysis.parts.enumerated() {
                let slot = InstrumentStem.guitarParts[index]
                let name = "\(projectID.uuidString)-\(slot.rawValue)-\(UUID().uuidString).wav"
                assets.append(StemAsset(instrument: slot, fileName: name, label: part.title))
                writers.append(try PartWriter(url: outputDirectory.appendingPathComponent(name), format: outputFormat))
            }
            try GuitarPartSplitter.split(
                analysis,
                source: try StereoFileSource(url: guitarURL),
                expectedSamples: expected,
                write: { index, left, right, count in
                    try writers[index].append(left: left, right: right, count: count)
                },
                progress: { progress(0.4 + 0.6 * $0, "Giving each guitar its own track…") },
                isCancelled: { cancel.isCancelled }
            )
            for writer in writers { try writer.finish() }
            // The files are closed (and their headers finished) when the writers go away here.
        } catch {
            for asset in assets {
                try? FileManager.default.removeItem(at: outputDirectory.appendingPathComponent(asset.fileName))
            }
            if error is CancellationError { throw error }
            if let splitError = error as? SplitError { throw splitError }
            throw SplitError.output(error.localizedDescription)
        }
        return GuitarSplitResult(titles: analysis.parts.map(\.title), shares: analysis.parts.map(\.share), parts: assets)
    }
}

// MARK: - Errors

private enum SplitError: LocalizedError {
    case alreadyRunning
    case unreadable
    case output(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "The app is already looking for the separate guitars."
        case .unreadable:
            return "The guitar track couldn't be read. Isolate the guitar again and try once more."
        case .output(let message):
            return "Couldn't write the separate guitar tracks: \(message)"
        }
    }
}

// MARK: - Files

/// Reads an audio file as stereo 44.1 kHz in small pieces.
private final class StereoFileSource: StereoSampleSource {
    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let sourceBuffer: AVAudioPCMBuffer
    private let convertedBuffer: AVAudioPCMBuffer
    private var convertedOffset = 0
    private var sourceFinished = false
    private var converterFinished = false

    init(url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard let targetFormat = AVAudioFormat(standardFormatWithSampleRate: GuitarPartSplitter.sampleRate, channels: 2),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat),
              let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 16_384),
              let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 16_384) else {
            throw SplitError.unreadable
        }
        converter.downmix = true
        self.file = file
        self.converter = converter
        self.sourceBuffer = sourceBuffer
        self.convertedBuffer = convertedBuffer
    }

    func read(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) throws -> Int {
        var written = 0
        while written < count {
            let available = Int(convertedBuffer.frameLength) - convertedOffset
            if available > 0 {
                guard let channels = convertedBuffer.floatChannelData else { throw SplitError.unreadable }
                let frames = min(available, count - written)
                (left + written).update(from: channels[0] + convertedOffset, count: frames)
                (right + written).update(from: channels[1] + convertedOffset, count: frames)
                written += frames
                convertedOffset += frames
                continue
            }
            if converterFinished { break }
            try refill()
        }
        return written
    }

    private func refill() throws {
        convertedBuffer.frameLength = 0
        convertedOffset = 0
        var conversionError: NSError?
        var readError: Error?
        let result = converter.convert(to: convertedBuffer, error: &conversionError) { requested, inputStatus in
            if self.sourceFinished || self.file.framePosition >= self.file.length {
                self.sourceFinished = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            do {
                let frames = min(AVAudioFrameCount(requested), self.sourceBuffer.frameCapacity)
                try self.file.read(into: self.sourceBuffer, frameCount: frames)
            } catch {
                readError = error
                self.sourceFinished = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            if self.sourceBuffer.frameLength == 0 {
                self.sourceFinished = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            inputStatus.pointee = .haveData
            return self.sourceBuffer
        }
        if let readError { throw readError }
        if let conversionError { throw conversionError }
        if result == .error { throw SplitError.unreadable }
        if result == .endOfStream || convertedBuffer.frameLength == 0 {
            converterFinished = true
        }
    }
}

/// Collects a part's samples and writes them to its file in large blocks.
private final class PartWriter {
    private let file: AVAudioFile
    private let buffer: AVAudioPCMBuffer

    init(url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32,
                               interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else {
            throw SplitError.output("Out of memory.")
        }
        self.buffer = buffer
    }

    func append(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) throws {
        guard let channels = buffer.floatChannelData else { throw SplitError.output("Out of memory.") }
        var done = 0
        while done < count {
            let offset = Int(buffer.frameLength)
            let frames = min(Int(buffer.frameCapacity) - offset, count - done)
            (channels[0] + offset).update(from: left + done, count: frames)
            (channels[1] + offset).update(from: right + done, count: frames)
            buffer.frameLength += AVAudioFrameCount(frames)
            done += frames
            if buffer.frameLength == buffer.frameCapacity { try flush() }
        }
    }

    func finish() throws {
        try flush()
    }

    private func flush() throws {
        guard buffer.frameLength > 0 else { return }
        try file.write(from: buffer)
        buffer.frameLength = 0
    }
}

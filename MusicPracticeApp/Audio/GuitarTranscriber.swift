import AVFoundation
import Foundation
import UIKit

/// Writes down what the isolated guitar track plays. Three small models listen, all bundled with the
/// app and run on this iPhone by ONNX Runtime: Spotify's Basic Pitch hears notes in the guitar track,
/// Beat This! hears beats and bars in the whole song, and ChordNet hears its chords.
/// `TranscriptionPipeline` makes sense of their answers.
@MainActor
final class GuitarTranscriber: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = ""

    private let cancelFlag = CancelFlag()
    /// The song heard last. Its other guitars have the same beat and chords.
    private var lastBand: Band?

    /// Stops after the current model window.
    func cancel() {
        guard isBusy else { return }
        cancelFlag.cancel()
        status = "Stopping…"
    }

    /// Uses the original full mix as the note source instead of an isolated guitar stem.
    /// The same polyphonic pitch model and guitar fingering pipeline turn vocals and pitched instruments
    /// into a single playable guitar arrangement.
    func transcribeWholeSong(songURL: URL) async throws -> GuitarTranscription {
        try await transcribe(guitarURL: songURL, songURL: songURL)
    }

    func transcribe(guitarURL: URL, songURL: URL?) async throws -> GuitarTranscription {
        guard !isBusy else { throw TranscriberError.alreadyRunning }
        isBusy = true
        progress = 0
        status = "Reading the guitar track…"
        cancelFlag.reset()
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            isBusy = false
        }

        let cancel = cancelFlag
        let service = self
        let known = lastBand?.songURL == songURL ? lastBand : nil
        do {
            let (result, band) = try await Task.detached(priority: .userInitiated) {
                try Self.run(guitarURL: guitarURL, songURL: songURL, known: known, cancel: cancel) { fraction, message in
                    Task { @MainActor in service.show(fraction, message) }
                }
            }.value
            lastBand = band
            progress = 1
            status = "Found \(result.notes.count) notes"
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

    /// What the beat and chord models hear in a whole song. Nil where a model couldn't run: the beat
    /// and the key are worked out without it then.
    private struct Band: Sendable {
        var songURL: URL?
        var beats: BeatReader.Answers?
        var chords: ChordReader.Answers?
    }

    private nonisolated static func run(guitarURL: URL, songURL: URL?, known: Band?, cancel: CancelFlag,
                                        progress: @escaping @Sendable (Double, String) -> Void) throws -> (GuitarTranscription, Band) {
        let sampleRate = Double(BasicPitch.sampleRate)
        progress(0.01, "Reading the guitar track…")
        let guitar = try decodeMono(url: guitarURL, sampleRate: sampleRate)
        guard guitar.count >= BasicPitch.sampleRate else { throw TranscriberError.tooShort }
        if cancel.isCancelled { throw CancellationError() }

        progress(0.04, "Loading the note model…")
        let activations = try listenForNotes(in: guitar, cancel: cancel) { done in
            progress(0.05 + 0.50 * done, "Listening for notes… \(Int(100 * done))%")
        }

        var band = known ?? Band(songURL: songURL)
        var song: [Float]?
        if band.beats == nil || band.chords == nil {
            progress(0.56, "Listening for the beat…")
            // The full song carries the drums and the bass, which make the beat and the chords far
            // easier to follow.
            song = songURL.flatMap { try? decodeMono(url: $0, sampleRate: sampleRate) }
            if cancel.isCancelled { throw CancellationError() }
            try listen(to: song ?? guitar, into: &band, cancel: cancel, progress: progress)
        }

        progress(0.92, "Working out how it's played…")
        let result = TranscriptionPipeline.transcribe(activations: activations, guitar: guitar, song: song,
                                                      beats: band.beats, chords: band.chords,
                                                      sourceFileName: guitarURL.lastPathComponent)
        return (result, band)
    }

    private nonisolated static func listenForNotes(in guitar: [Float], cancel: CancelFlag,
                                                   progress: (Double) -> Void) throws -> TranscriptionPipeline.Activations {
        let model = try OpenModel(named: "nmp", in: "BasicPitch")
        return try TranscriptionPipeline.activations(for: guitar, runWindow: { input, notes, onsets, contour in
            try model.run {
                note_model_run($0, input.baseAddress, input.count, notes.baseAddress, onsets.baseAddress, contour.baseAddress, $1, $2)
            }
        }, progress: { progress(Double($0) / Double($1)) }, isCancelled: { cancel.isCancelled })
    }

    private nonisolated static func listen(to song: [Float], into band: inout Band, cancel: CancelFlag,
                                           progress: (Double, String) -> Void) throws {
        do {
            let model = try OpenModel(named: "beat_this_small", in: "MusicModels")
            band.beats = try BeatReader.listen(to: song, run: { input, frames, beats, bars in
                try model.run { beat_model_run($0, input.baseAddress, frames, beats.baseAddress, bars.baseAddress, $1, $2) }
            }, progress: { done, total in
                progress(0.58 + 0.20 * Double(done) / Double(total), "Listening for the beat…")
            }, isCancelled: { cancel.isCancelled })
        } catch let error where !(error is CancellationError) {
            band.beats = nil
        }
        progress(0.78, "Listening for the chords…")
        do {
            let model = try OpenModel(named: "chordnet", in: "MusicModels")
            band.chords = try ChordReader.listen(to: song, run: { input, votes in
                try model.run { chord_model_run($0, input.baseAddress, votes.baseAddress, $1, $2) }
            }, progress: { done, total in
                progress(0.84 + 0.07 * Double(done) / Double(total), "Listening for the chords…")
            }, isCancelled: { cancel.isCancelled })
        } catch let error where !(error is CancellationError) {
            band.chords = nil
        }
    }

    /// Decodes a whole audio file to mono 32-bit samples at `sampleRate`.
    nonisolated static func decodeMono(url: URL, sampleRate: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard file.length > 0, sourceFormat.sampleRate > 0,
              let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                               channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat),
              let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 32_768),
              let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 32_768) else {
            throw TranscriberError.unreadableAudio
        }
        converter.downmix = true
        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue

        var samples: [Float] = []
        samples.reserveCapacity(Int(Double(file.length) * sampleRate / sourceFormat.sampleRate) + 32_768)
        var sourceFinished = false
        while true {
            outputBuffer.frameLength = 0
            var conversionError: NSError?
            var readError: Error?
            let result = converter.convert(to: outputBuffer, error: &conversionError) { requested, inputStatus in
                if sourceFinished || file.framePosition >= file.length {
                    sourceFinished = true
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try file.read(into: sourceBuffer, frameCount: min(requested, sourceBuffer.frameCapacity))
                } catch {
                    readError = error
                    sourceFinished = true
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                if sourceBuffer.frameLength == 0 {
                    sourceFinished = true
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                inputStatus.pointee = .haveData
                return sourceBuffer
            }
            if let readError { throw readError }
            if let conversionError { throw conversionError }
            if result == .error { throw TranscriberError.unreadableAudio }
            if outputBuffer.frameLength > 0, let channel = outputBuffer.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(outputBuffer.frameLength)))
            }
            if result == .endOfStream || outputBuffer.frameLength == 0 { break }
        }
        return samples
    }
}

/// One of the bundled models, loaded and ready to run.
private final class OpenModel {
    private let model: OpaquePointer
    private var message = [CChar](repeating: 0, count: 1024)

    init(named name: String, in folder: String) throws {
        guard let url = Bundle.main.url(forResource: name, withExtension: "onnx", subdirectory: folder) else {
            throw TranscriberError.modelMissing
        }
        let threads = Int32(min(2, max(1, ProcessInfo.processInfo.activeProcessorCount)))
        var message = [CChar](repeating: 0, count: 1024)
        let opened = url.path.withCString { path in
            message.withUnsafeMutableBufferPointer { listening_model_open(path, threads, $0.baseAddress, $0.count) }
        }
        guard let opened else { throw TranscriberError.runtime(String(cString: message)) }
        model = opened
    }

    deinit { listening_model_close(model) }

    /// `body` gets the model and room for an error message, and returns 1 when it went well.
    func run(_ body: (_ model: OpaquePointer, _ message: UnsafeMutablePointer<CChar>?, _ capacity: Int) -> Int32) throws {
        let result = message.withUnsafeMutableBufferPointer { body(model, $0.baseAddress, $0.count) }
        guard result == 1 else { throw TranscriberError.runtime(String(cString: message)) }
    }
}

enum TranscriberError: LocalizedError {
    case alreadyRunning
    case modelMissing
    case unreadableAudio
    case tooShort
    case runtime(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning: return "Notes are already being detected."
        case .modelMissing: return "The note detection model is missing from the app. Reinstall the app and try again."
        case .unreadableAudio: return "The guitar track couldn't be read. Isolate the guitar again or add another guitar file."
        case .tooShort: return "The guitar track is too short to find notes in."
        case .runtime(let message):
            return "Note detection failed: \(message.isEmpty ? "the model returned no result" : message)"
        }
    }
}

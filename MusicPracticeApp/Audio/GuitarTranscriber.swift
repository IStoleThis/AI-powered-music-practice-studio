import AVFoundation
import Foundation
import UIKit

/// Writes down what the isolated guitar track plays: the notes come from Spotify's Basic Pitch
/// model (bundled with the app, run on this iPhone by ONNX Runtime); the beat, key and bar
/// lines come from `TranscriptionPipeline`.
@MainActor
final class GuitarTranscriber: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = ""

    private let cancelFlag = CancelFlag()

    /// Stops after the current model window.
    func cancel() {
        guard isBusy else { return }
        cancelFlag.cancel()
        status = "Stopping…"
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
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try Self.run(guitarURL: guitarURL, songURL: songURL, cancel: cancel) { fraction, message in
                    Task { @MainActor in service.show(fraction, message) }
                }
            }.value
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

    private nonisolated static func run(guitarURL: URL, songURL: URL?, cancel: CancelFlag,
                                        progress: @escaping @Sendable (Double, String) -> Void) throws -> GuitarTranscription {
        guard let modelURL = Bundle.main.url(forResource: "nmp", withExtension: "onnx", subdirectory: "BasicPitch") else {
            throw TranscriberError.modelMissing
        }
        let sampleRate = Double(BasicPitch.sampleRate)
        progress(0.01, "Reading the guitar track…")
        let guitar = try decodeMono(url: guitarURL, sampleRate: sampleRate)
        guard guitar.count >= BasicPitch.sampleRate else { throw TranscriberError.tooShort }
        if cancel.isCancelled { throw CancellationError() }

        progress(0.04, "Loading the note model…")
        var errorBuffer = [CChar](repeating: 0, count: 1024)
        let threads = Int32(min(2, max(1, ProcessInfo.processInfo.activeProcessorCount)))
        let session = modelURL.path.withCString { path in
            errorBuffer.withUnsafeMutableBufferPointer { buffer in
                bp_create_session(path, threads, buffer.baseAddress, buffer.count)
            }
        }
        guard let session else {
            throw TranscriberError.runtime(String(cString: errorBuffer))
        }
        defer { bp_destroy_session(session) }

        let activations = try TranscriptionPipeline.activations(for: guitar, runWindow: { input, notes, onsets in
            let ok = errorBuffer.withUnsafeMutableBufferPointer { error in
                bp_run(session, input.baseAddress, input.count, notes.baseAddress, onsets.baseAddress, notes.count,
                       error.baseAddress, error.count)
            }
            guard ok == 1 else { throw TranscriberError.runtime(String(cString: errorBuffer)) }
        }, progress: { done, total in
            progress(0.05 + 0.80 * Double(done) / Double(total), "Listening for notes… \(Int(100 * Double(done) / Double(total)))%")
        }, isCancelled: { cancel.isCancelled })

        progress(0.87, "Finding the beat and the key…")
        // The full song carries the drums, which make the beat far easier to follow.
        let song = songURL.flatMap { try? decodeMono(url: $0, sampleRate: sampleRate) }
        if cancel.isCancelled { throw CancellationError() }
        return TranscriptionPipeline.transcribe(activations: activations, guitar: guitar, song: song,
                                                sourceFileName: guitarURL.lastPathComponent)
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

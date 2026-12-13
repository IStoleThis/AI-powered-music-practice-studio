import AVFoundation
import CryptoKit
import Foundation

/// Experimental six-stem ONNX separator. It intentionally emits only the model's
/// dedicated guitar prediction; it never renames the four-stem model's "other" output.
@MainActor
final class HTDemucsSixStemService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var status = "Six-stem guitar experiment is ready"
    @Published private(set) var progress = 0.0

    private static let sampleRate = 44_100
    private static let segmentSamples = 343_980
    private static let overlapSamples = segmentSamples / 4
    private static let stride = segmentSamples - overlapSamples
    private static let modelName = "htdemucs_6s_fp16weights.onnx"
    private static let modelURL = URL(string:
        "https://huggingface.co/StemSplitio/htdemucs-6s-onnx/resolve/49df9b6989cf2150840ea65b0bef77a2e471b678/htdemucs_6s_fp16weights.onnx"
    )!
    private static let modelSHA256 =
        "7ce55792e2231c93fbf92de95f5fd5b3a5e6c89f7db690dfd693e8f1dce56869"

    func separate(audioURL: URL, projectID: UUID, outputDirectory: URL) async throws -> [StemAsset] {
        guard !isBusy else { throw ExperimentError.alreadyRunning }
        isBusy = true
        progress = 0
        defer { isBusy = false }

        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HTDemucs6sONNX", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let model = cache.appendingPathComponent(Self.modelName)

        if !FileManager.default.fileExists(atPath: model.path) {
            status = "Downloading six-stem guitar model (136 MB)…"
            let (temporary, response) = try await URLSession.shared.download(from: Self.modelURL)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw ExperimentError.download("The model host returned an unsuccessful response.")
            }
            guard try Self.sha256(of: temporary) == Self.modelSHA256 else {
                try? FileManager.default.removeItem(at: temporary)
                throw ExperimentError.download("The downloaded model failed its SHA-256 integrity check.")
            }
            try FileManager.default.moveItem(at: temporary, to: model)
        } else {
            status = "Verifying cached six-stem model…"
            guard try Self.sha256(of: model) == Self.modelSHA256 else {
                try? FileManager.default.removeItem(at: model)
                throw ExperimentError.download("The cached model failed its integrity check. Please retry.")
            }
        }

        status = "Preparing stereo audio at 44.1 kHz…"
        let pcm = try await Task.detached(priority: .userInitiated) {
            try Self.readStereoPCM(from: audioURL)
        }.value

        status = "Running six-stem guitar separation…"
        let output = try await Task.detached(priority: .userInitiated) { [weak self] in
            try Self.runGuitarInference(
                pcm: pcm,
                modelURL: model,
                outputDirectory: outputDirectory,
                projectID: projectID
            ) { fraction in
                Task { @MainActor [weak self] in
                    self?.progress = fraction
                    self?.status = "Separating guitar · \(Int(fraction * 100))%"
                }
            }
        }.value

        progress = 1
        status = "Six-stem guitar extraction complete"
        return [output]
    }

    private enum ExperimentError: LocalizedError {
        case alreadyRunning
        case invalidAudio
        case download(String)
        case runtime(String)
        case output(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRunning: return "The six-stem experiment is already running."
            case .invalidAudio: return "The selected song could not be converted to stereo 44.1 kHz audio."
            case .download(let message): return "Six-stem model download failed: \(message)"
            case .runtime(let message): return "Six-stem ONNX inference failed: \(message)"
            case .output(let message): return "Could not write the isolated guitar track: \(message)"
            }
        }
    }

    private struct StereoPCM: Sendable {
        let left: [Float]
        let right: [Float]
    }

    private nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func readStereoPCM(from url: URL) throws -> StereoPCM {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard file.length > 0,
              file.length <= AVAudioFramePosition(UInt32.max),
              let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw ExperimentError.invalidAudio
        }
        try file.read(into: input)
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate),
                                         channels: 2, interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: target) else {
            throw ExperimentError.invalidAudio
        }
        let capacity = ceil(Double(file.length) * Double(sampleRate) / sourceFormat.sampleRate) + 4096
        guard capacity <= Double(UInt32.max),
              let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(capacity)) else {
            throw ExperimentError.invalidAudio
        }
        var supplied = false
        var conversionError: NSError?
        converter.convert(to: converted, error: &conversionError) { _, inputStatus in
            if supplied { inputStatus.pointee = .endOfStream; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return input
        }
        if let conversionError { throw conversionError }
        guard converted.frameLength > 0, let channels = converted.floatChannelData else {
            throw ExperimentError.invalidAudio
        }
        let count = Int(converted.frameLength)
        return StereoPCM(
            left: Array(UnsafeBufferPointer(start: channels[0], count: count)),
            right: Array(UnsafeBufferPointer(start: channels[1], count: count))
        )
    }

    /// Mirrors the model author's reference overlap-add: 7.8 s windows,
    /// 25% overlap, linear crossfade, fixed model source order.
    private nonisolated static func runGuitarInference(
        pcm: StereoPCM,
        modelURL: URL,
        outputDirectory: URL,
        projectID: UUID,
        progress: @Sendable (Double) -> Void
    ) throws -> StemAsset {
        let total = pcm.left.count
        guard total > 0, pcm.right.count == total else { throw ExperimentError.invalidAudio }

        var errorBuffer = [CChar](repeating: 0, count: 2048)
        let session = modelURL.path.withCString { path in
            errorBuffer.withUnsafeMutableBufferPointer { buffer in
                htd6_create_session(path, buffer.baseAddress, buffer.count)
            }
        }
        guard let session else {
            let message = String(cString: errorBuffer)
            throw ExperimentError.runtime(message.isEmpty ? "Unable to create ONNX session." : message)
        }
        defer { htd6_destroy_session(session) }

        let chunkCount = max(1, (total + stride - 1) / stride)
        var guitar = [Float](repeating: 0, count: total * 2)
        var weights = [Float](repeating: 0, count: total)
        var input = [Float](repeating: 0, count: 2 * segmentSamples)
        let outputCount = 6 * 2 * segmentSamples
        var output = [Float](repeating: 0, count: outputCount)
        var window = [Float](repeating: 1, count: segmentSamples)
        for i in 0..<overlapSamples {
            let fade = Float(i) / Float(max(1, overlapSamples - 1))
            window[i] = fade
            window[segmentSamples - overlapSamples + i] = 1 - fade
        }

        for chunk in 0..<chunkCount {
            if Task.isCancelled { throw CancellationError() }
            let start = chunk * stride
            let end = min(start + segmentSamples, total)
            let count = end - start
            input.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                base.initialize(repeating: 0, count: 2 * segmentSamples)
                for i in 0..<count {
                    base[i] = pcm.left[start + i]
                    base[segmentSamples + i] = pcm.right[start + i]
                }
            }

            errorBuffer = [CChar](repeating: 0, count: 2048)
            let success = input.withUnsafeBufferPointer { inputBuffer in
                output.withUnsafeMutableBufferPointer { outputBuffer in
                    errorBuffer.withUnsafeMutableBufferPointer { error in
                        htd6_run(session, inputBuffer.baseAddress, inputBuffer.count,
                                 outputBuffer.baseAddress, outputBuffer.count,
                                 error.baseAddress, error.count)
                    }
                }
            }
            guard success == 1 else {
                let message = String(cString: errorBuffer)
                throw ExperimentError.runtime(message.isEmpty ? "The model did not return a valid six-stem tensor." : message)
            }

            // Model output order: drums, bass, other, vocals, guitar, piano.
            // Guitar is stem index 4; each stem stores left then right channels.
            let guitarLeft = 4 * 2 * segmentSamples
            let guitarRight = (4 * 2 + 1) * segmentSamples
            for frame in 0..<count {
                let weight = window[frame]
                let destination = (start + frame) * 2
                guitar[destination] += output[guitarLeft + frame] * weight
                guitar[destination + 1] += output[guitarRight + frame] * weight
                weights[start + frame] += weight
            }
            progress(Double(chunk + 1) / Double(chunkCount))
        }

        for frame in 0..<total {
            let divisor = max(weights[frame], 1e-8)
            guitar[frame * 2] /= divisor
            guitar[frame * 2 + 1] /= divisor
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let fileName = "\(projectID.uuidString)-\(UUID().uuidString)-onnx-guitar.wav"
        let outputURL = outputDirectory.appendingPathComponent(fileName)
        do {
            try writeStereoWAV(samples: guitar, to: outputURL, frameCount: total)
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw ExperimentError.output(error.localizedDescription)
        }
        return StemAsset(instrument: .guitar, fileName: fileName)
    }

    private nonisolated static func writeStereoWAV(samples: [Float], to url: URL, frameCount: Int) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate),
                                         channels: 2, interleaved: false) else {
            throw ExperimentError.invalidAudio
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunkSize = 16_384
        var offset = 0
        while offset < frameCount {
            let count = min(chunkSize, frameCount - offset)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                  let channels = buffer.floatChannelData else { throw ExperimentError.invalidAudio }
            buffer.frameLength = AVAudioFrameCount(count)
            for frame in 0..<count {
                let index = (offset + frame) * 2
                channels[0][frame] = samples[index]
                channels[1][frame] = samples[index + 1]
            }
            try file.write(from: buffer)
            offset += count
        }
    }
}

import AVFoundation
import CryptoKit
import Foundation

/// Experimental six-stem ONNX separator. It emits only the model's dedicated guitar
/// prediction and keeps the existing Core ML separator as the production fallback.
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

    /// Runs fixed-size model windows and streams the overlap-added guitar result to disk.
    /// Only two model input channels and the two guitar output channels are retained per window.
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

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let fileName = "\(projectID.uuidString)-\(UUID().uuidString)-onnx-guitar.wav"
        let outputURL = outputDirectory.appendingPathComponent(fileName)
        do {
            guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: Double(sampleRate), channels: 2,
                                             interleaved: false) else {
                throw ExperimentError.invalidAudio
            }
            let writer = try AVAudioFile(forWriting: outputURL, settings: format.settings,
                                         commonFormat: .pcmFormatFloat32, interleaved: false)

            let chunkCount = max(1, (total + stride - 1) / stride)
            var input = [Float](repeating: 0, count: 2 * segmentSamples)
            // The bridge copies only guitar (2 x segmentSamples), not all six stems.
            var guitarOutput = [Float](repeating: 0, count: 2 * segmentSamples)
            var window = [Float](repeating: 1, count: segmentSamples)
            for i in 0..<overlapSamples {
                let fade = Float(i) / Float(max(1, overlapSamples - 1))
                window[i] = fade
                window[segmentSamples - overlapSamples + i] = 1 - fade
            }

            var pendingLeft: [Float] = []
            var pendingRight: [Float] = []
            var pendingWeights: [Float] = []

            for chunk in 0..<chunkCount {
                if Task.isCancelled { throw CancellationError() }
                let start = chunk * stride
                let count = min(segmentSamples, total - start)

                input.withUnsafeMutableBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    base.update(repeating: 0, count: 2 * segmentSamples)
                    for frame in 0..<count {
                        base[frame] = pcm.left[start + frame]
                        base[segmentSamples + frame] = pcm.right[start + frame]
                    }
                }

                errorBuffer = [CChar](repeating: 0, count: 2048)
                let success = input.withUnsafeBufferPointer { inputBuffer in
                    guitarOutput.withUnsafeMutableBufferPointer { outputBuffer in
                        errorBuffer.withUnsafeMutableBufferPointer { error in
                            htd6_run(session, inputBuffer.baseAddress, inputBuffer.count,
                                     outputBuffer.baseAddress, outputBuffer.count,
                                     error.baseAddress, error.count)
                        }
                    }
                }
                guard success == 1 else {
                    let message = String(cString: errorBuffer)
                    throw ExperimentError.runtime(message.isEmpty ? "The model did not return a valid guitar tensor." : message)
                }

                // Bridge layout is guitar-left followed by guitar-right.
                if chunk > 0 {
                    let overlapCount = min(overlapSamples, min(count, pendingLeft.count))
                    var left = [Float](repeating: 0, count: overlapCount)
                    var right = [Float](repeating: 0, count: overlapCount)
                    for frame in 0..<overlapCount {
                        let currentWeight = window[frame]
                        let totalWeight = pendingWeights[frame] + currentWeight
                        let divisor = max(totalWeight, 1e-8)
                        left[frame] = (pendingLeft[frame] + guitarOutput[frame] * currentWeight) / divisor
                        right[frame] = (pendingRight[frame] + guitarOutput[segmentSamples + frame] * currentWeight) / divisor
                    }
                    try writeStereoChunk(left: left, right: right, to: writer, format: format)
                }

                let stableStart = chunk == 0 ? 0 : overlapSamples
                let stableEnd = min(stride, count)
                if stableEnd > stableStart {
                    var left = [Float](repeating: 0, count: stableEnd - stableStart)
                    var right = [Float](repeating: 0, count: stableEnd - stableStart)
                    for frame in stableStart..<stableEnd {
                        let weight = max(window[frame], 1e-8)
                        left[frame - stableStart] = guitarOutput[frame] * window[frame] / weight
                        right[frame - stableStart] = guitarOutput[segmentSamples + frame] * window[frame] / weight
                    }
                    try writeStereoChunk(left: left, right: right, to: writer, format: format)
                }

                pendingLeft.removeAll(keepingCapacity: true)
                pendingRight.removeAll(keepingCapacity: true)
                pendingWeights.removeAll(keepingCapacity: true)
                if count > stride {
                    let tailCount = count - stride
                    pendingLeft.reserveCapacity(tailCount)
                    pendingRight.reserveCapacity(tailCount)
                    pendingWeights.reserveCapacity(tailCount)
                    for frame in stride..<count {
                        let weight = window[frame]
                        pendingLeft.append(guitarOutput[frame] * weight)
                        pendingRight.append(guitarOutput[segmentSamples + frame] * weight)
                        pendingWeights.append(weight)
                    }
                }
                progress(Double(chunk + 1) / Double(chunkCount))
            }

            if !pendingLeft.isEmpty {
                var left = [Float](repeating: 0, count: pendingLeft.count)
                var right = [Float](repeating: 0, count: pendingRight.count)
                for frame in pendingLeft.indices {
                    let divisor = max(pendingWeights[frame], 1e-8)
                    left[frame] = pendingLeft[frame] / divisor
                    right[frame] = pendingRight[frame] / divisor
                }
                try writeStereoChunk(left: left, right: right, to: writer, format: format)
            }
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            if let experimentError = error as? ExperimentError { throw experimentError }
            throw ExperimentError.output(error.localizedDescription)
        }
        return StemAsset(instrument: .guitar, fileName: fileName)
    }

    private nonisolated static func writeStereoChunk(
        left: [Float],
        right: [Float],
        to file: AVAudioFile,
        format: AVAudioFormat
    ) throws {
        guard left.count == right.count, !left.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(left.count)),
              let channels = buffer.floatChannelData else {
            if left.isEmpty && right.isEmpty { return }
            throw ExperimentError.invalidAudio
        }
        buffer.frameLength = AVAudioFrameCount(left.count)
        for frame in left.indices {
            channels[0][frame] = left[frame]
            channels[1][frame] = right[frame]
        }
        try file.write(from: buffer)
    }
}

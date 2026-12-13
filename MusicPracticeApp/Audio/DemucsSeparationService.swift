import AVFoundation
import Combine
import CoreML
import CryptoKit
import Foundation
import ZIPFoundation

/// Downloads and runs the four-stem HTDemucs Core ML model locally.
/// This model produces vocals, drums, bass, and other; "other" is never
/// relabelled as guitar.
@MainActor
final class DemucsSeparationService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var status = "AI separation is ready"
    @Published private(set) var progress = 0.0

    private static let modelURL = URL(string:
        "https://huggingface.co/mlboydaisuke/coreml-zoo/resolve/main/demucs/HTDemucs_SourceSeparation_F32.mlpackage.zip"
    )!
    private static let modelSHA256 =
        "0fbb941e15a5b2fa425d14fe630ed4c14b6dee72780c1f5b2b05f58803bce5f7"
    private static let archiveName = "HTDemucs_SourceSeparation_F32.mlpackage.zip"
    private static let compiledName = "HTDemucs_SourceSeparation_F32.mlmodelc"

    func separate(audioURL: URL, projectID: UUID, outputDirectory: URL) async throws -> [StemAsset] {
        guard !isBusy else { throw SeparationError.alreadyRunning }
        guard #available(iOS 17.0, *) else { throw SeparationError.requiresIOS17 }

        isBusy = true
        progress = 0
        defer { isBusy = false }

        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CoreMLDemucs", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        status = "Preparing the on-device AI model…"
        let runtime = try await loadModel(in: cacheDirectory)
        progress = 0.12

        status = "Preparing audio at 44.1 kHz…"
        let pcm = try await Task.detached(priority: .userInitiated) {
            try Self.readStereoPCM(from: audioURL)
        }.value

        status = "Separating instruments on this iPhone…"
        let assets = try await Task.detached(priority: .userInitiated) { [weak self] in
            try Self.run(
                pcm: pcm,
                runtime: runtime,
                projectID: projectID,
                outputDirectory: outputDirectory
            ) { fraction in
                Task { @MainActor [weak self] in
                    self?.progress = 0.12 + fraction * 0.88
                    self?.status = "Separating audio · \(Int(fraction * 100))%"
                }
            }
        }.value

        progress = 1
        status = "Separation complete · \(assets.count) tracks"
        return assets
    }

    private enum SeparationError: LocalizedError {
        case alreadyRunning
        case requiresIOS17
        case invalidAudio
        case invalidModel(String)
        case modelDownload(String)
        case inference(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRunning:
                return "A separation is already running."
            case .requiresIOS17:
                return "On-device AI separation requires iOS 17 or later. Update iOS and try again."
            case .invalidAudio:
                return "The selected audio could not be converted to 44.1 kHz stereo audio."
            case .invalidModel(let message):
                return "The AI model could not be installed: \(message)"
            case .modelDownload(let message):
                return "The AI model download failed: \(message)"
            case .inference(let message):
                return "AI separation failed: \(message)"
            }
        }
    }

    /// MLModel prediction is serialized because Core ML model instances are not
    /// documented as safe for concurrent prediction calls.
    private final class CoreMLRuntime: @unchecked Sendable {
        let model: MLModel
        let lock = NSLock()

        init(model: MLModel) {
            self.model = model
        }
    }

    private func loadModel(in cacheDirectory: URL) async throws -> CoreMLRuntime {
        let compiledURL = cacheDirectory.appendingPathComponent(Self.compiledName, isDirectory: true)
        let configuration = MLModelConfiguration()
        // This published conversion was verified with CPU-only execution.
        // Switching to GPU or Neural Engine can produce incorrect output or crash.
        configuration.computeUnits = .cpuOnly

        if FileManager.default.fileExists(atPath: compiledURL.path) {
            do {
                status = "Loading installed AI model…"
                return CoreMLRuntime(model: try MLModel(contentsOf: compiledURL, configuration: configuration))
            } catch {
                try? FileManager.default.removeItem(at: compiledURL)
            }
        }

        let archiveURL = cacheDirectory.appendingPathComponent(Self.archiveName)
        if !FileManager.default.fileExists(atPath: archiveURL.path) {
            status = "Downloading the 75 MB AI model…"
            progress = 0.03
            let (temporaryURL, response) = try await URLSession.shared.download(from: Self.modelURL)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw SeparationError.modelDownload("The model host returned an unsuccessful response.")
            }
            let actualHash = try Self.sha256(of: temporaryURL)
            guard actualHash == Self.modelSHA256 else {
                throw SeparationError.modelDownload("The downloaded model failed its integrity check. Delete the partial download and retry.")
            }
            try? FileManager.default.removeItem(at: archiveURL)
            try FileManager.default.moveItem(at: temporaryURL, to: archiveURL)
            progress = 0.08
        } else {
            status = "Checking the downloaded AI model…"
            guard try Self.sha256(of: archiveURL) == Self.modelSHA256 else {
                try? FileManager.default.removeItem(at: archiveURL)
                throw SeparationError.modelDownload("The cached model failed its integrity check. Please try again.")
            }
        }

        let extractionURL = cacheDirectory.appendingPathComponent("ExtractedModel", isDirectory: true)
        try? FileManager.default.removeItem(at: extractionURL)
        try FileManager.default.createDirectory(at: extractionURL, withIntermediateDirectories: true)
        status = "Installing the AI model…"
        try FileManager.default.unzipItem(at: archiveURL, to: extractionURL)

        guard let packageURL = Self.findModelPackage(in: extractionURL) else {
            throw SeparationError.invalidModel("The downloaded archive did not contain an .mlpackage.")
        }

        status = "Compiling the AI model for this iPhone…"
        let newlyCompiled = try await MLModel.compileModel(at: packageURL)
        try? FileManager.default.removeItem(at: compiledURL)
        try FileManager.default.moveItem(at: newlyCompiled, to: compiledURL)

        // Keep only the compiled model to avoid consuming duplicate storage.
        try? FileManager.default.removeItem(at: archiveURL)
        try? FileManager.default.removeItem(at: extractionURL)

        do {
            return CoreMLRuntime(model: try MLModel(contentsOf: compiledURL, configuration: configuration))
        } catch {
            try? FileManager.default.removeItem(at: compiledURL)
            throw SeparationError.invalidModel(error.localizedDescription)
        }
    }

    private nonisolated static func findModelPackage(in directory: URL) -> URL? {
        let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        while let url = enumerator?.nextObject() as? URL {
            if url.pathExtension == "mlpackage" {
                return url
            }
        }
        return nil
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

    private struct StereoPCM: Sendable {
        let left: [Float]
        let right: [Float]
    }

    private nonisolated static func readStereoPCM(from url: URL) throws -> StereoPCM {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard file.length > 0,
              file.length <= AVAudioFramePosition(UInt32.max),
              sourceFormat.sampleRate > 0,
              let input = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(file.length)
              ) else {
            throw SeparationError.invalidAudio
        }
        try file.read(into: input)

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 2,
            interleaved: false
        ), let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw SeparationError.invalidAudio
        }

        let estimatedFrames = ceil(Double(file.length) * 44_100 / sourceFormat.sampleRate) + 4096
        guard estimatedFrames <= Double(UInt32.max),
              let output = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: AVAudioFrameCount(estimatedFrames)
              ) else {
            throw SeparationError.invalidAudio
        }

        var suppliedInput = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if suppliedInput {
                inputStatus.pointee = .endOfStream
                return nil
            }
            suppliedInput = true
            inputStatus.pointee = .haveData
            return input
        }
        if let conversionError { throw conversionError }
        guard output.frameLength > 0,
              let channels = output.floatChannelData else {
            throw SeparationError.invalidAudio
        }

        let count = Int(output.frameLength)
        return StereoPCM(
            left: Array(UnsafeBufferPointer(start: channels[0], count: count)),
            right: Array(UnsafeBufferPointer(start: channels[1], count: count))
        )
    }

    /// Runs fixed-size 7.8-second model windows with 25% overlap-add.
    /// Only the four stems in the published model contract are returned.
    private nonisolated static func run(
        pcm: StereoPCM,
        runtime: CoreMLRuntime,
        projectID: UUID,
        outputDirectory: URL,
        progress: @Sendable (Double) -> Void
    ) throws -> [StemAsset] {
        let segmentSamples = 343_980
        let overlapSamples = segmentSamples / 4
        let stride = segmentSamples - overlapSamples
        let total = pcm.left.count
        guard total > 0, pcm.right.count == total else {
            throw SeparationError.invalidAudio
        }

        let chunkCount = max(1, Int(ceil(Double(max(0, total - segmentSamples)) / Double(stride))) + 1)
        var outputs = (0..<4).map { _ in [Float](repeating: 0, count: total * 2) }
        var weights = [Float](repeating: 0, count: total)

        for chunkIndex in 0..<chunkCount {
            if Task.isCancelled { throw CancellationError() }
            let start = chunkIndex * stride
            let input = try MLMultiArray(
                shape: [1, 2, NSNumber(value: segmentSamples)],
                dataType: .float32
            )
            let inputPointer = input.dataPointer.bindMemory(to: Float.self, capacity: input.count)
            let inputStrides = input.strides.map(\.intValue)
            for frame in 0..<segmentSamples {
                let sourceIndex = start + frame
                let left = sourceIndex < total ? pcm.left[sourceIndex] : 0
                let right = sourceIndex < total ? pcm.right[sourceIndex] : 0
                inputPointer[frame * inputStrides[2]] = left
                inputPointer[inputStrides[1] + frame * inputStrides[2]] = right
            }

            let prediction: MLFeatureProvider
            do {
                runtime.lock.lock()
                defer { runtime.lock.unlock() }
                prediction = try runtime.model.prediction(
                    from: MLDictionaryFeatureProvider(dictionary: ["audio": input])
                )
            } catch {
                throw SeparationError.inference(error.localizedDescription)
            }

            guard let separated = prediction.featureValue(for: "sources")?.multiArrayValue,
                  separated.dataType == .float32,
                  separated.shape.map(\.intValue) == [1, 4, 2, segmentSamples] else {
                throw SeparationError.invalidModel("The model output did not match the expected four-stem tensor.")
            }

            let sourcePointer = separated.dataPointer.bindMemory(to: Float.self, capacity: separated.count)
            let sourceStrides = separated.strides.map(\.intValue)
            for frame in 0..<segmentSamples {
                let globalFrame = start + frame
                if globalFrame >= total { break }

                var weight: Float = 1
                if chunkIndex > 0 && frame < overlapSamples {
                    weight = min(weight, Float(frame) / Float(overlapSamples))
                }
                if chunkIndex < chunkCount - 1 && frame >= segmentSamples - overlapSamples {
                    weight = min(weight, Float(segmentSamples - frame - 1) / Float(overlapSamples))
                }
                weights[globalFrame] += weight

                for stem in 0..<4 {
                    let stemBase = stem * sourceStrides[1]
                    let leftOffset = stemBase + frame * sourceStrides[3]
                    let rightOffset = stemBase + sourceStrides[2] + frame * sourceStrides[3]
                    let destination = globalFrame * 2
                    outputs[stem][destination] += sourcePointer[leftOffset] * weight
                    outputs[stem][destination + 1] += sourcePointer[rightOffset] * weight
                }
            }
            progress(Double(chunkIndex + 1) / Double(chunkCount))
        }

        for frame in 0..<total {
            let divisor = max(weights[frame], 0.000001)
            let index = frame * 2
            for stem in 0..<4 {
                outputs[stem][index] /= divisor
                outputs[stem][index + 1] /= divisor
            }
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let instruments: [InstrumentStem] = [.vocals, .drums, .bass, .other]
        var assets: [StemAsset] = []
        do {
            for (index, instrument) in instruments.enumerated() {
                let fileName = "\(projectID.uuidString)-\(UUID().uuidString)-coreml-\(instrument.rawValue).wav"
                let outputURL = outputDirectory.appendingPathComponent(fileName)
                try writeStereoWAV(samples: outputs[index], to: outputURL, frameCount: total)
                assets.append(StemAsset(instrument: instrument, fileName: fileName))
            }
            return assets
        } catch {
            for asset in assets {
                try? FileManager.default.removeItem(at: outputDirectory.appendingPathComponent(asset.fileName))
            }
            throw error
        }
    }

    private nonisolated static func writeStereoWAV(
        samples: [Float],
        to url: URL,
        frameCount: Int
    ) throws {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 2,
            interleaved: false
        ) else {
            throw SeparationError.invalidAudio
        }
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let chunkSize = 16_384
        var offset = 0
        while offset < frameCount {
            let count = min(chunkSize, frameCount - offset)
            guard let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(count)
            ), let channels = buffer.floatChannelData else {
                throw SeparationError.invalidAudio
            }
            buffer.frameLength = AVAudioFrameCount(count)
            for frame in 0..<count {
                let sourceIndex = (offset + frame) * 2
                channels[0][frame] = samples[sourceIndex]
                channels[1][frame] = samples[sourceIndex + 1]
            }
            try file.write(from: buffer)
            offset += count
        }
    }
}

import AVFoundation
import Accelerate
import Combine
import CoreML
import CryptoKit
import Foundation
import ZIPFoundation

/// Downloads and runs the four-stem HTDemucs Core ML model locally.
/// Each stem is rebuilt from both model branches: time_output plus the inverse
/// STFT of freq_output.
/// This model produces vocals, drums, bass, and other; "other" is never
/// relabelled as guitar.
@MainActor
final class DemucsSeparationService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var status = "AI separation is ready"
    @Published private(set) var progress = 0.0

    private static let modelURL = URL(string:
        "https://github.com/john-rocky/CoreML-Models/releases/download/demucs-v1/HTDemucs_SourceSeparation_F32.mlpackage.zip"
    )!
    private static let modelSHA256 =
        "f87aea86519c17674587d1356c3c636bbbcb72f85421411330967bb6f58468d8"
    private static let archiveName = "HTDemucs_SourceSeparation_F32-v1.mlpackage.zip"
    private static let compiledName = "HTDemucs_SourceSeparation_F32-v1.mlmodelc"

    func separate(audioURL: URL, projectID: UUID, outputDirectory: URL) async throws -> [StemAsset] {
        guard !isBusy else { throw SeparationError.alreadyRunning }
        guard #available(iOS 17.0, *) else { throw SeparationError.requiresIOS17 }

        isBusy = true
        progress = 0
        defer { isBusy = false }

        let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CoreMLDemucs-v2", isDirectory: true)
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
            ) { fraction, isCoolingDown in
                Task { @MainActor [weak self] in
                    self?.progress = 0.12 + fraction * 0.88
                    self?.status = isCoolingDown
                        ? "Letting the iPhone cool down for a moment · \(Int(fraction * 100))%"
                        : "Separating audio · \(Int(fraction * 100))%"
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

    private nonisolated static func reflectPad(signal: [Float], left: Int, right: Int) -> [Float] {
        let n = signal.count
        var padded = [Float](repeating: 0, count: n + left + right)
        for i in 0..<left { padded[i] = signal[left - i] }
        padded.replaceSubrange(left..<(left + n), with: signal)
        for i in 0..<right { padded[left + n + i] = signal[n - 2 - i] }
        return padded
    }

    private nonisolated static func computeSpectralInput(left: [Float], right: [Float]) throws -> [Float] {
        let fftSize = 4096, hop = 1024, bins = 2048, frames = 336
        let padLeft = 1536, padRight = padLeft + frames * hop - 343980
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { throw SeparationError.invalidModel("FFT setup failed.") }
        defer { vDSP_destroy_fftsetup(setup) }
        let window = (0..<fftSize).map { Float(0.5 * (1 - cos(2 * Double.pi * Double($0) / Double(fftSize)))) }
        var result = [Float](repeating: 0, count: 4 * bins * frames)
        for (channel, signal) in [left, right].enumerated() {
            let padded = reflectPad(signal: signal, left: padLeft, right: padRight)
            var realOut = [Float](repeating: 0, count: bins * frames)
            var imagOut = [Float](repeating: 0, count: bins * frames)
            var frame = [Float](repeating: 0, count: fftSize)
            var real = [Float](repeating: 0, count: bins)
            var imag = [Float](repeating: 0, count: bins)
            for f in 0..<frames {
                let start = f * hop
                let count = min(fftSize, max(0, padded.count - start))
                frame.withUnsafeMutableBufferPointer { vDSP_vclr($0.baseAddress!, 1, vDSP_Length(fftSize)) }
                if count > 0 { frame.replaceSubrange(0..<count, with: padded[start..<(start + count)]) }
                vDSP_vmul(frame, 1, window, 1, &frame, 1, vDSP_Length(fftSize))
                frame.withUnsafeBufferPointer { src in
                    src.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: bins) { cp in
                        real.withUnsafeMutableBufferPointer { rp in imag.withUnsafeMutableBufferPointer { ip in
                            var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                            vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(bins))
                        }}
                    }
                }
                real.withUnsafeMutableBufferPointer { rp in imag.withUnsafeMutableBufferPointer { ip in
                    var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                }}
                realOut[f] = real[0] * 0.5
                for k in 1..<bins { realOut[k * frames + f] = real[k] * 0.5; imagOut[k * frames + f] = imag[k] * 0.5 }
            }
            let base = channel * 2 * bins * frames
            result.replaceSubrange(base..<(base + bins * frames), with: realOut)
            result.replaceSubrange((base + bins * frames)..<(base + 2 * bins * frames), with: imagOut)
        }
        var scale = Float(1.0 / sqrt(Double(fftSize)))
        vDSP_vsmul(result, 1, &scale, &result, 1, vDSP_Length(result.count))
        return result
    }
    private enum SpectralShape {
        static let fftSize = 4096
        static let hop = 1024
        static let bins = 2048
        static let frames = 336
    }

    /// Reads one [2048, 336] plane of a [1, C, 2048, 336] Float16/Float32 tensor,
    /// row-major by frequency bin, respecting the tensor's strides.
    private nonisolated static func readPlane(_ array: MLMultiArray, channel: Int) throws -> [Float] {
        let bins = SpectralShape.bins, frames = SpectralShape.frames
        let strides = array.strides.map(\.intValue)
        let base = channel * strides[1]
        var plane = [Float](repeating: 0, count: bins * frames)
        switch array.dataType {
        case .float32:
            let pointer = array.dataPointer.bindMemory(to: Float.self, capacity: array.count)
            for bin in 0..<bins { for frame in 0..<frames {
                plane[bin * frames + frame] = pointer[base + bin * strides[2] + frame * strides[3]]
            }}
        case .float16:
            let pointer = array.dataPointer.assumingMemoryBound(to: UInt16.self)
            for bin in 0..<bins { for frame in 0..<frames {
                plane[bin * frames + frame] = Float(Float16(bitPattern: pointer[base + bin * strides[2] + frame * strides[3]]))
            }}
        default:
            throw SeparationError.invalidModel("The model's freq_output tensor could not be read.")
        }
        return plane
    }

    /// Inverse of `computeSpectralInput` for one channel, matching HTDemucs `_ispec`:
    /// pad 2 empty frames on each side, run a normalized centered iSTFT with a Hann
    /// window, then drop the 2048 centre padding plus the 1536 spectral padding.
    /// Follows the model publisher's reference app (john-rocky/CoreML-Models DemucsDemo).
    private nonisolated static func inverseSpectrogram(real: [Float], imag: [Float], segmentSamples: Int) -> [Float] {
        let fftSize = SpectralShape.fftSize, hop = SpectralShape.hop
        let bins = SpectralShape.bins, frames = SpectralShape.frames
        let paddedFrames = frames + 4
        let rawLength = (paddedFrames - 1) * hop + fftSize
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            return [Float](repeating: 0, count: segmentSamples)
        }
        defer { vDSP_destroy_fftsetup(setup) }
        let window = (0..<fftSize).map { Float(0.5 * (1 - cos(2 * Double.pi * Double($0) / Double(fftSize)))) }

        var output = [Float](repeating: 0, count: rawLength)
        var windowSum = [Float](repeating: 0, count: rawLength)
        var re = [Float](repeating: 0, count: bins)
        var im = [Float](repeating: 0, count: bins)
        var frameSamples = [Float](repeating: 0, count: fftSize)
        // vDSP's packed real FFT scales by 2 forward and by N on inverse; the model's
        // spectrum is torch-normalized (1/sqrt(N)), so undo that with sqrt(N).
        var inverseScale = Float(sqrt(Double(fftSize))) / Float(2 * fftSize)

        // Padded frames 0, 1 and the last 2 are all zero, so they add nothing.
        for f in 0..<frames {
            re[0] = real[f] * 2
            im[0] = 0 // packed Nyquist bin; HTDemucs drops it
            for k in 1..<bins {
                re[k] = real[k * frames + f] * 2
                im[k] = imag[k * frames + f] * 2
            }
            re.withUnsafeMutableBufferPointer { rp in im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Inverse))
                frameSamples.withUnsafeMutableBufferPointer { dst in
                    dst.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: bins) { cp in
                        vDSP_ztoc(&split, 1, cp, 2, vDSP_Length(bins))
                    }
                }
            }}
            vDSP_vsmul(frameSamples, 1, &inverseScale, &frameSamples, 1, vDSP_Length(fftSize))
            vDSP_vmul(frameSamples, 1, window, 1, &frameSamples, 1, vDSP_Length(fftSize))
            let start = (f + 2) * hop
            for i in 0..<fftSize {
                output[start + i] += frameSamples[i]
                windowSum[start + i] += window[i] * window[i]
            }
        }
        // Every padded frame contributes window^2 to the normaliser, even the empty ones.
        for f in [0, 1, frames + 2, frames + 3] {
            let start = f * hop
            for i in 0..<fftSize { windowSum[start + i] += window[i] * window[i] }
        }

        let trimStart = fftSize / 2 + hop / 2 * 3
        var result = [Float](repeating: 0, count: segmentSamples)
        for i in 0..<segmentSamples {
            let sum = windowSum[trimStart + i]
            result[i] = sum > 1e-8 ? output[trimStart + i] / sum : 0
        }
        return result
    }

    /// Runs fixed-size 7.8-second model windows with 25% overlap-add.
    /// Only the four stems in the published model contract are returned.
    /// `progress` gets the finished fraction, and whether the run is waiting for the phone to cool.
    private nonisolated static func run(
        pcm: StereoPCM,
        runtime: CoreMLRuntime,
        projectID: UUID,
        outputDirectory: URL,
        progress: @Sendable (Double, Bool) -> Void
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
            let finished = Double(chunkIndex) / Double(chunkCount)
            CoolDown.pauseIfHot(isCancelled: { Task.isCancelled }, onPause: { progress(finished, true) })
            if Task.isCancelled { throw CancellationError() }
            let start = chunkIndex * stride
            var segmentLeft = [Float](repeating: 0, count: segmentSamples)
            var segmentRight = [Float](repeating: 0, count: segmentSamples)
            let available = max(0, min(segmentSamples, total - start))
            if available > 0 {
                segmentLeft.replaceSubrange(0..<available, with: pcm.left[start..<(start + available)])
                segmentRight.replaceSubrange(0..<available, with: pcm.right[start..<(start + available)])
            }
            let spectralData = try computeSpectralInput(left: segmentLeft, right: segmentRight)
            let spectral = try MLMultiArray(shape: [1, 4, 2048, 336], dataType: .float32)
            let ss = spectral.strides.map(\.intValue)
            let sp = spectral.dataPointer.bindMemory(to: Float.self, capacity: spectral.count)
            for c in 0..<4 { for h in 0..<2048 { for w in 0..<336 {
                sp[c * ss[1] + h * ss[2] + w * ss[3]] = spectralData[c * 2048 * 336 + h * 336 + w]
            }}}
            let waveform = try MLMultiArray(shape: [NSNumber(value: 1), NSNumber(value: 2), NSNumber(value: segmentSamples)], dataType: .float32)
            let ws = waveform.strides.map(\.intValue)
            let wp = waveform.dataPointer.bindMemory(to: Float.self, capacity: waveform.count)
            for frame in 0..<segmentSamples {
                wp[frame * ws[2]] = segmentLeft[frame]
                wp[ws[1] + frame * ws[2]] = segmentRight[frame]
            }
            let inputFeatures = try MLDictionaryFeatureProvider(dictionary: [
                "spectral_magnitude": MLFeatureValue(multiArray: spectral),
                "audio_waveform": MLFeatureValue(multiArray: waveform)
            ])

            let prediction: MLFeatureProvider
            do {
                runtime.lock.lock()
                defer { runtime.lock.unlock() }
                prediction = try runtime.model.prediction(from: inputFeatures)
            } catch {
                throw SeparationError.inference(error.localizedDescription)
            }

            guard let separated = prediction.featureValue(for: "time_output")?.multiArrayValue,
                  separated.shape.map(\.intValue) == [1, 8, segmentSamples],
                  separated.dataType == .float16 || separated.dataType == .float32 else {
                throw SeparationError.invalidModel("The model output did not match the expected Float16/Float32 [1, 8, 343980] time_output tensor.")
            }
            // HTDemucs is a hybrid model: each stem is the time branch plus the inverse
            // STFT of the frequency branch. The frequency branch carries most of the
            // separation (vocals especially), so time_output alone is bleedy and thin.
            guard let frequency = prediction.featureValue(for: "freq_output")?.multiArrayValue,
                  frequency.shape.map(\.intValue) == [1, 16, SpectralShape.bins, SpectralShape.frames],
                  frequency.dataType == .float16 || frequency.dataType == .float32 else {
                throw SeparationError.invalidModel("The model output did not match the expected Float16/Float32 [1, 16, 2048, 336] freq_output tensor.")
            }
            // [stem][channel] -> segmentSamples of frequency-branch audio.
            let frequencyAudio = try (0..<4).map { stem in
                try (0..<2).map { channel in
                    let real = try readPlane(frequency, channel: stem * 4 + channel * 2)
                    let imag = try readPlane(frequency, channel: stem * 4 + channel * 2 + 1)
                    return inverseSpectrogram(real: real, imag: imag, segmentSamples: segmentSamples)
                }
            }

            let sourceFloatPointer = separated.dataType == .float32
                ? separated.dataPointer.bindMemory(to: Float.self, capacity: separated.count)
                : nil
            let sourceHalfPointer = separated.dataType == .float16
                ? separated.dataPointer.assumingMemoryBound(to: UInt16.self)
                : nil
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
                    let leftOffset = (stem * 2) * sourceStrides[1] + frame * sourceStrides[2]
                    let rightOffset = (stem * 2 + 1) * sourceStrides[1] + frame * sourceStrides[2]
                    let destination = globalFrame * 2
                    let leftSample: Float
                    let rightSample: Float
                    if let sourceFloatPointer {
                        leftSample = sourceFloatPointer[leftOffset]
                        rightSample = sourceFloatPointer[rightOffset]
                    } else if let sourceHalfPointer {
                        leftSample = Float(Float16(bitPattern: sourceHalfPointer[leftOffset]))
                        rightSample = Float(Float16(bitPattern: sourceHalfPointer[rightOffset]))
                    } else {
                        throw SeparationError.invalidModel("The model output tensor could not be read.")
                    }
                    outputs[stem][destination] += (leftSample + frequencyAudio[stem][0][frame]) * weight
                    outputs[stem][destination + 1] += (rightSample + frequencyAudio[stem][1][frame]) * weight
                }
            }
            progress(Double(chunkIndex + 1) / Double(chunkCount), false)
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
        let instruments: [InstrumentStem] = [.drums, .bass, .other, .vocals]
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

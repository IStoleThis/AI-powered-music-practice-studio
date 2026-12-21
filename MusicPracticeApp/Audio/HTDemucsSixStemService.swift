import AVFoundation
import CryptoKit
import Foundation
import os
import UIKit

/// Experimental six-stem ONNX separator. It emits only the model's dedicated guitar
/// prediction and keeps the existing Core ML separator as the production fallback.
///
/// iPhone constraints this class is built around:
/// - One 7.8 s model window needs roughly 1 GB of RAM on CPU, so memory is checked
///   before loading and logged after every window instead of letting iOS kill the app.
/// - A run takes minutes. The screen is kept awake, and if the app is sent to the
///   background the run stops cleanly rather than being suspended while holding ~1 GB.
@MainActor
final class HTDemucsSixStemService: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var status = "Six-stem guitar experiment is ready"
    @Published private(set) var progress = 0.0
    /// Set when the previous run never reached its end. On iOS that means the system
    /// closed the app mid-run; the text names the last step and memory reading.
    @Published private(set) var interruptedRunReport: String?

    /// Plain-text log of the most recent run (Documents/Diagnostics).
    nonisolated static var runLogURL: URL { SixStemRunLog.logURL }

    private let cancelFlag = CancelFlag()
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var lifecycleObservers: [NSObjectProtocol] = []

    init() {
        interruptedRunReport = SixStemRunLog.reportForUnfinishedRun()
    }

    /// Stops the run at the end of the current model window.
    func cancel() {
        guard isBusy else { return }
        cancelFlag.cancel()
        status = "Stopping after the current section…"
    }

    func dismissInterruptedRunReport() {
        interruptedRunReport = nil
    }

    private func showProgress(_ fraction: Double, _ message: String) {
        guard isBusy else { return }
        progress = fraction
        status = message
    }

    func separate(audioURL: URL, projectID: UUID, outputDirectory: URL) async throws -> [StemAsset] {
        guard !isBusy else { throw ExperimentError.alreadyRunning }
        isBusy = true
        progress = 0
        interruptedRunReport = nil
        cancelFlag.reset()
        beginKeepingAppActive()
        defer {
            endKeepingAppActive()
            isBusy = false
        }

        let log = SixStemRunLog.start(songFileName: audioURL.lastPathComponent)
        do {
            let model = try await prepareModel(log: log)
            status = "Loading the six-stem model…"
            let cancel = cancelFlag
            let service = self
            let output = try await Task.detached(priority: .userInitiated) {
                try Self.runGuitarInference(
                    audioURL: audioURL,
                    modelURL: model,
                    outputDirectory: outputDirectory,
                    projectID: projectID,
                    cancel: cancel,
                    log: log
                ) { fraction, message in
                    Task { @MainActor in service.showProgress(fraction, message) }
                }
            }.value
            log.finish("finished: guitar track written")
            progress = 1
            status = "Six-stem guitar extraction complete"
            return [output]
        } catch is CancellationError {
            log.finish("stopped before finishing (Stop button or app left the screen)")
            progress = 0
            status = "Six-stem run stopped. Nothing was changed."
            throw CancellationError()
        } catch {
            log.finish("failed: \(error.localizedDescription)")
            progress = 0
            status = "Six-stem run failed"
            throw error
        }
    }

    // MARK: - Model download

    private func prepareModel(log: SixStemRunLog) async throws -> URL {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HTDemucs6sONNX", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let model = cache.appendingPathComponent(SixStemModel.fileName)

        if FileManager.default.fileExists(atPath: model.path) {
            status = "Checking the downloaded six-stem model…"
            let intact = try await Task.detached(priority: .userInitiated) {
                try Self.sha256(of: model) == SixStemModel.sha256
            }.value
            if intact {
                log.note("model already downloaded and verified")
                return model
            }
            try? FileManager.default.removeItem(at: model)
            log.note("cached model failed its checksum; downloading again")
        }

        status = "Downloading the six-stem guitar model (136 MB)…"
        log.note("downloading model")
        let (temporary, response) = try await URLSession.shared.download(from: SixStemModel.downloadURL)
        // Move the download out of the system's temporary area before any other await.
        let partial = cache.appendingPathComponent(SixStemModel.fileName + ".partial")
        try? FileManager.default.removeItem(at: partial)
        try FileManager.default.moveItem(at: temporary, to: partial)
        defer { try? FileManager.default.removeItem(at: partial) }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ExperimentError.download("The model host returned an unsuccessful response.")
        }

        status = "Verifying the six-stem model…"
        let digest = try await Task.detached(priority: .userInitiated) {
            try Self.sha256(of: partial)
        }.value
        guard digest == SixStemModel.sha256 else {
            throw ExperimentError.download("The downloaded model failed its SHA-256 integrity check.")
        }
        try? FileManager.default.removeItem(at: model)
        try FileManager.default.moveItem(at: partial, to: model)
        log.note("model downloaded and verified")
        return model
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

    // MARK: - Keeping the app in the foreground

    private func beginKeepingAppActive() {
        // A run takes minutes; without this the phone auto-locks, iOS suspends the app,
        // and a suspended app holding ~1 GB is the first one the system terminates.
        UIApplication.shared.isIdleTimerDisabled = true
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.appDidEnterBackground() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
        ]
    }

    private func appDidEnterBackground() {
        guard isBusy, backgroundTask == .invalid else { return }
        status = "Return to Music Practice to keep separating…"
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Six-stem separation") { [weak self] in
            MainActor.assumeIsolated {
                // Background time is up: stop at the next window boundary so the model's
                // memory is released instead of being held by a suspended app.
                self?.cancelFlag.cancel()
                self?.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func endKeepingAppActive() {
        UIApplication.shared.isIdleTimerDisabled = false
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers = []
        endBackgroundTask()
    }

    // MARK: - Inference

    /// Streams the song through fixed-size model windows and writes the overlap-added
    /// guitar result to disk as it goes. Only one window of audio is held in memory.
    private nonisolated static func runGuitarInference(
        audioURL: URL,
        modelURL: URL,
        outputDirectory: URL,
        projectID: UUID,
        cancel: CancelFlag,
        log: SixStemRunLog,
        progress: @Sendable (Double, String) -> Void
    ) throws -> StemAsset {
        let sampleRate = SixStemModel.sampleRate
        let segmentSamples = SixStemModel.segmentSamples
        let overlapSamples = SixStemModel.overlapSamples
        let stride = SixStemModel.stride
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: Double(sampleRate), channels: 2,
                                         interleaved: false) else {
            throw ExperimentError.invalidAudio
        }
        let reader = try StreamingStereoReader(url: audioURL, targetFormat: format)
        let estimatedChunks = max(1, (reader.estimatedFrames + stride - 1) / stride)
        log.note("song ≈ \(reader.estimatedFrames / sampleRate) s, ≈ \(estimatedChunks) windows")

        let beforeLoad = MemoryStatus.current()
        log.note("before model load", memory: beforeLoad)
        if let freeBytes = beforeLoad.availableBytes, freeBytes < SixStemModel.minimumFreeMemoryBeforeLoad {
            throw ExperimentError.notEnoughMemory(freeMB: freeBytes / 1_048_576,
                                                  neededMB: SixStemModel.minimumFreeMemoryBeforeLoad / 1_048_576)
        }
        if cancel.isCancelled { throw CancellationError() }

        progress(0.01, "Loading the six-stem model…")
        var errorBuffer = [CChar](repeating: 0, count: 2048)
        let threads = Int32(min(2, max(1, ProcessInfo.processInfo.activeProcessorCount)))
        // Loading takes several seconds on a phone. A heartbeat records memory while ONNX
        // Runtime works, so a log that ends during loading shows how memory was moving.
        let heartbeat = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        heartbeat.schedule(deadline: .now() + 2, repeating: 2)
        heartbeat.setEventHandler { log.note("still loading the model", memory: MemoryStatus.current()) }
        heartbeat.resume()
        let session = modelURL.path.withCString { path in
            errorBuffer.withUnsafeMutableBufferPointer { buffer in
                htd6_create_session(path, threads, buffer.baseAddress, buffer.count)
            }
        }
        heartbeat.cancel()
        guard let session else {
            let message = String(cString: errorBuffer)
            log.note("model load failed: \(message)")
            throw ExperimentError.runtime(message.isEmpty ? "Unable to create ONNX session." : message)
        }
        defer { htd6_destroy_session(session) }

        log.note("model loaded (ONNX Runtime \(String(cString: htd6_runtime_version())))",
                 memory: MemoryStatus.current())

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let fileName = "\(projectID.uuidString)-\(UUID().uuidString)-onnx-guitar.wav"
        let outputURL = outputDirectory.appendingPathComponent(fileName)
        do {
            let writer = try AVAudioFile(forWriting: outputURL, settings: format.settings,
                                         commonFormat: .pcmFormatFloat32, interleaved: false)

            // Planar window: left channel in [0, segment), right in [segment, 2 * segment).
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

            // `count` is the number of real song frames in the current window.
            var count = try input.withUnsafeMutableBufferPointer { buffer -> Int in
                let base = buffer.baseAddress!
                return try reader.read(left: base, right: base + segmentSamples, maxFrames: segmentSamples)
            }
            guard count > 0 else { throw ExperimentError.invalidAudio }

            var chunk = 0
            var fraction = 0.0
            while true {
                CoolDown.pauseIfHot(isCancelled: { cancel.isCancelled }, onPause: {
                    log.note("window \(chunk + 1): the phone is hot, pausing")
                    progress(max(0.01, fraction), "Letting the iPhone cool down for a moment · \(Int(fraction * 100))%")
                })
                if cancel.isCancelled { throw CancellationError() }
                // Each window needs ~700 MB on top of the loaded model. Stopping with a
                // message is better than iOS terminating the app mid-window.
                if let freeBytes = MemoryStatus.current().availableBytes,
                   freeBytes < SixStemModel.minimumFreeMemoryPerWindow {
                    log.note("window \(chunk + 1): not enough free memory", memory: MemoryStatus.current())
                    throw ExperimentError.notEnoughMemory(freeMB: freeBytes / 1_048_576,
                                                          neededMB: SixStemModel.minimumFreeMemoryPerWindow / 1_048_576)
                }

                input.withUnsafeMutableBufferPointer { buffer in
                    let base = buffer.baseAddress!
                    let padding = segmentSamples - count
                    if padding > 0 {
                        (base + count).update(repeating: 0, count: padding)
                        (base + segmentSamples + count).update(repeating: 0, count: padding)
                    }
                }

                for index in errorBuffer.indices { errorBuffer[index] = 0 }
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
                    log.note("window \(chunk + 1) failed: \(message)", memory: MemoryStatus.current())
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
                    for frame in stride..<count {
                        let weight = window[frame]
                        pendingLeft.append(guitarOutput[frame] * weight)
                        pendingRight.append(guitarOutput[segmentSamples + frame] * weight)
                        pendingWeights.append(weight)
                    }
                }

                chunk += 1
                fraction = min(0.99, Double(chunk) / Double(max(estimatedChunks, chunk + 1)))
                log.note("window \(chunk) of ≈\(estimatedChunks) done", memory: MemoryStatus.current())
                progress(fraction, "Separating guitar · \(Int(fraction * 100))%")

                // The next window starts `stride` frames later; it exists only while
                // song frames remain past this window's stride.
                guard count > stride else { break }
                let kept = count - stride
                let newFrames = try input.withUnsafeMutableBufferPointer { buffer -> Int in
                    let base = buffer.baseAddress!
                    base.update(from: base + stride, count: kept)
                    (base + segmentSamples).update(from: base + segmentSamples + stride, count: kept)
                    return try reader.read(left: base + kept, right: base + segmentSamples + kept,
                                           maxFrames: segmentSamples - kept)
                }
                count = kept + newFrames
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
            if error is CancellationError { throw error }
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

// MARK: - Model contract

/// Fixed by the exported model graph; kept outside the main-actor class so the
/// background inference code can read them freely.
private enum SixStemModel {
    static let sampleRate = 44_100
    static let segmentSamples = 343_980
    static let overlapSamples = segmentSamples / 4
    static let stride = segmentSamples - overlapSamples
    static let fileName = "htdemucs_6s_fp16weights.onnx"
    static let downloadURL = URL(string:
        "https://huggingface.co/StemSplitio/htdemucs-6s-onnx/resolve/49df9b6989cf2150840ea65b0bef77a2e471b678/htdemucs_6s_fp16weights.onnx"
    )!
    static let sha256 = "7ce55792e2231c93fbf92de95f5fd5b3a5e6c89f7db690dfd693e8f1dce56869"
    /// Measured with ONNX Runtime 1.28.2 on arm64, graph optimizations off
    /// (Diagnostics/six-stem-probe): loading peaks at ~250 MB, and each 7.8 s window
    /// adds ~700 MB on top of the loaded model, ~1 GB in all. Below these limits iOS
    /// would terminate the app, so the run stops with a message instead.
    static let minimumFreeMemoryBeforeLoad = 1_150 * 1_048_576
    /// Checked after loading and before every window.
    static let minimumFreeMemoryPerWindow = 850 * 1_048_576
}

// MARK: - Errors

fileprivate enum ExperimentError: LocalizedError {
    case alreadyRunning
    case invalidAudio
    case notEnoughMemory(freeMB: Int, neededMB: Int)
    case download(String)
    case runtime(String)
    case output(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "The six-stem experiment is already running."
        case .invalidAudio:
            return "The selected song could not be converted to stereo 44.1 kHz audio."
        case .notEnoughMemory(let freeMB, let neededMB):
            return "Not enough free memory for the six-stem model: iOS allows this app about \(freeMB) MB more, and the model needs about \(neededMB) MB. Close other apps and try again. The standard separator still works."
        case .download(let message):
            return "Six-stem model download failed: \(message)"
        case .runtime(let message):
            return "Six-stem ONNX inference failed: \(message)"
        case .output(let message):
            return "Could not write the isolated guitar track: \(message)"
        }
    }
}

// MARK: - Cancellation

/// Thread-safe stop flag checked between model windows.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    func reset() {
        lock.lock(); cancelled = false; lock.unlock()
    }
}

// MARK: - Streaming audio input

/// Decodes and resamples a song to stereo 44.1 kHz in small pieces, so the whole song
/// never has to sit in memory next to the model.
private final class StreamingStereoReader {
    let estimatedFrames: Int
    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let sourceBuffer: AVAudioPCMBuffer
    private let convertedBuffer: AVAudioPCMBuffer
    private var convertedOffset = 0
    private var sourceFinished = false
    private var converterFinished = false

    init(url: URL, targetFormat: AVAudioFormat) throws {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard file.length > 0, sourceFormat.sampleRate > 0, sourceFormat.channelCount > 0,
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat),
              let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 16_384),
              let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 16_384) else {
            throw ExperimentError.invalidAudio
        }
        converter.downmix = true
        self.file = file
        self.converter = converter
        self.sourceBuffer = sourceBuffer
        self.convertedBuffer = convertedBuffer
        estimatedFrames = Int((Double(file.length) * targetFormat.sampleRate / sourceFormat.sampleRate).rounded(.up))
    }

    /// Writes up to `maxFrames` frames per channel. Returns fewer only at the end of the song.
    func read(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, maxFrames: Int) throws -> Int {
        var written = 0
        while written < maxFrames {
            let available = Int(convertedBuffer.frameLength) - convertedOffset
            if available > 0 {
                guard let channels = convertedBuffer.floatChannelData else { throw ExperimentError.invalidAudio }
                let frames = min(available, maxFrames - written)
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
        if result == .error { throw ExperimentError.invalidAudio }
        // An empty refill can only mean the converter has nothing left to give.
        if result == .endOfStream || convertedBuffer.frameLength == 0 {
            converterFinished = true
        }
    }
}

// MARK: - Memory and run log

/// Memory as iOS counts it against the app's limit.
private struct MemoryStatus {
    let footprintBytes: Int?
    /// Bytes the app may still allocate before iOS terminates it; nil where no limit
    /// is reported (Simulator).
    let availableBytes: Int?

    static func current() -> MemoryStatus {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let available = os_proc_available_memory()
        return MemoryStatus(
            footprintBytes: result == KERN_SUCCESS ? Int(info.phys_footprint) : nil,
            availableBytes: available > 0 ? Int(available) : nil
        )
    }

    var summary: String {
        let used = footprintBytes.map { "\($0 / 1_048_576) MB" } ?? "unknown"
        let remaining = availableBytes.map { "\($0 / 1_048_576) MB" } ?? "unknown"
        return "app memory \(used), iOS allows \(remaining) more"
    }
}

/// Step-by-step log of one run in Documents/Diagnostics. A marker file exists while a
/// run is active; if it is still there at the next launch, iOS ended the app mid-run.
private final class SixStemRunLog: @unchecked Sendable {
    private let lock = NSLock()

    private static var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Diagnostics", isDirectory: true)
    }
    static var logURL: URL { directory.appendingPathComponent("six-stem-run.log") }
    private static var markerURL: URL { directory.appendingPathComponent("six-stem-run.active") }

    static func start(songFileName: String) -> SixStemRunLog {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data().write(to: logURL)
        try? Data().write(to: markerURL)
        let log = SixStemRunLog()
        let physicalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        let info = Bundle.main.infoDictionary
        let appVersion = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        log.note("start · app \(appVersion) · \(deviceModel()) · \(String(format: "%.1f", physicalGB)) GB RAM · \(ProcessInfo.processInfo.operatingSystemVersionString) · song \(songFileName)",
                 memory: MemoryStatus.current())
        return log
    }

    func note(_ message: String, memory: MemoryStatus? = nil) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        var line = "\(stamp) \(message)"
        if let memory { line += " · \(memory.summary)" }
        line += "\n"
        lock.lock(); defer { lock.unlock() }
        guard let data = line.data(using: .utf8),
              let handle = try? FileHandle(forWritingTo: Self.logURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    func finish(_ outcome: String) {
        note(outcome, memory: MemoryStatus.current())
        try? FileManager.default.removeItem(at: Self.markerURL)
    }

    /// Returns a description of the last run if it never finished, then clears the marker.
    static func reportForUnfinishedRun() -> String? {
        guard FileManager.default.fileExists(atPath: markerURL.path) else { return nil }
        try? FileManager.default.removeItem(at: markerURL)
        let lines = ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
        guard let last = lines.last else {
            return "The app closed before the run could record any progress."
        }
        let step = last.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? last
        return "iOS closed the app during this step: \(step). This usually means the phone ran out of memory for the model or the app was left in the background."
    }

    private static func deviceModel() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}

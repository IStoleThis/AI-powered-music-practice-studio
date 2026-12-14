import AVFoundation
import Combine
import Foundation

/// On-device polyphonic guitar transcription using Spotify Basic Pitch's small ONNX model.
/// The six-stem separator supplies the isolated guitar WAV; this service never analyzes the mix.
@MainActor
final class BasicPitchTranscriptionService: ObservableObject, GuitarTranscriptionService {
    @Published private(set) var isBusy = false
    @Published private(set) var status = ""

    private static let modelRevision = "fa5997af0a8210982619003269994a1be25eddf3"
    private static let modelURL = URL(string:
        "https://raw.githubusercontent.com/spotify/basic-pitch/\(modelRevision)/basic_pitch/saved_models/icassp_2022/nmp.onnx"
    )!
    private static let expectedModelBytes = 230_444
    private static let sampleRate = 22_050.0
    private static let windowSamples = 43_844
    private static let hopSamples = 256
    private static let windowStride = 33_024
    private static let framesPerWindow = 172
    private static let pitchesPerFrame = 88
    private static let contoursPerFrame = 264
    private static let acceptedFramesPerWindow = 129

    func transcribe(audioURL: URL) async throws -> [GuitarNoteEvent] {
        guard !isBusy else { throw TranscriptionError.alreadyRunning }
        isBusy = true
        status = "Preparing guitar audio…"
        defer {
            isBusy = false
            status = ""
        }

        let model = try await ensureModel()
        status = "Analyzing guitar notes…"
        let url = audioURL
        let events = try await Task.detached(priority: .userInitiated) {
            try Self.run(modelURL: model, audioURL: url)
        }.value
        status = "Found \(events.count) note events"
        return events
    }

    private func ensureModel() async throws -> URL {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BasicPitch", isDirectory: true)
        let destination = directory.appendingPathComponent("nmp.onnx")
        if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path),
           (attributes[.size] as? NSNumber)?.intValue == Self.expectedModelBytes {
            return destination
        }

        status = "Downloading the small transcription model…"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let (temporaryURL, response) = try await URLSession.shared.download(from: Self.modelURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw TranscriptionError.modelDownload
        }
        let size = (try FileManager.default.attributesOfItem(atPath: temporaryURL.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size == Self.expectedModelBytes else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw TranscriptionError.invalidModel
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    private nonisolated static func run(modelURL: URL, audioURL: URL) throws -> [GuitarNoteEvent] {
        let samples = try loadMonoSamples(from: audioURL)
        guard !samples.isEmpty else { throw TranscriptionError.emptyAudio }

        var errorBuffer = [CChar](repeating: 0, count: 2048)
        let threadCount = Int32(min(2, max(1, ProcessInfo.processInfo.activeProcessorCount)))
        let session = modelURL.path.withCString { path in
            errorBuffer.withUnsafeMutableBufferPointer { error in
                bp_create_session(path, threadCount, error.baseAddress, error.count)
            }
        }
        guard let session else {
            let message = String(cString: errorBuffer)
            throw TranscriptionError.runtime(message.isEmpty ? "Unable to load the transcription model." : message)
        }
        defer { bp_destroy_session(session) }

        let inputCount = windowSamples
        let noteCount = framesPerWindow * pitchesPerFrame
        let contourCount = framesPerWindow * contoursPerFrame
        var input = [Float](repeating: 0, count: inputCount)
        var noteOutput = [Float](repeating: 0, count: noteCount)
        var onsetOutput = [Float](repeating: 0, count: noteCount)
        var contourOutput = [Float](repeating: 0, count: contourCount)
        var allNotes: [Float] = []
        var allOnsets: [Float] = []

        var offset = 0
        while offset < samples.count {
            let realCount = min(windowSamples, samples.count - offset)
            input.withUnsafeMutableBufferPointer { buffer in
                buffer.baseAddress!.update(repeating: 0, count: inputCount)
                samples.withUnsafeBufferPointer { source in
                    buffer.baseAddress!.update(from: source.baseAddress! + offset, count: realCount)
                }
            }

            errorBuffer = [CChar](repeating: 0, count: 2048)
            let succeeded = input.withUnsafeBufferPointer { inputBuffer in
                noteOutput.withUnsafeMutableBufferPointer { notes in
                    onsetOutput.withUnsafeMutableBufferPointer { onsets in
                        contourOutput.withUnsafeMutableBufferPointer { contours in
                            errorBuffer.withUnsafeMutableBufferPointer { error in
                                bp_run(session,
                                       inputBuffer.baseAddress, inputBuffer.count,
                                       notes.baseAddress, notes.count,
                                       onsets.baseAddress, onsets.count,
                                       contours.baseAddress, contours.count,
                                       error.baseAddress, error.count)
                            }
                        }
                    }
                }
            }
            guard succeeded == 1 else {
                let message = String(cString: errorBuffer)
                throw TranscriptionError.runtime(message.isEmpty ? "The transcription model failed on an audio window." : message)
            }

            let isLastWindow = offset + windowSamples >= samples.count
            let availableFrames = min(framesPerWindow,
                                      max(1, Int(ceil(Double(realCount) / Double(hopSamples)))))
            let framesToKeep = isLastWindow ? availableFrames : min(acceptedFramesPerWindow, availableFrames)
            let valuesToKeep = framesToKeep * pitchesPerFrame
            allNotes.append(contentsOf: noteOutput.prefix(valuesToKeep))
            allOnsets.append(contentsOf: onsetOutput.prefix(valuesToKeep))
            offset += windowStride
        }

        return makeEvents(notes: allNotes, onsets: allOnsets)
    }

    /// Decode and resample once to the model's mono 22.05 kHz input format.
    /// The current first pass caps duration to keep peak memory predictable on iPhone.
    private nonisolated static func loadMonoSamples(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        guard file.length > 0,
              file.length <= Int64(sourceFormat.sampleRate * 8 * 60),
              file.length <= Int64(UInt32.max) else {
            throw TranscriptionError.audioTooLong
        }

        guard let inputBuffer = AVAudioPCMBuffer(
            pcmFormat: sourceFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ) else {
            throw TranscriptionError.invalidAudio
        }
        try file.read(into: inputBuffer)
        guard inputBuffer.frameLength > 0 else { throw TranscriptionError.emptyAudio }

        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                               sampleRate: sampleRate,
                                               channels: 1,
                                               interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw TranscriptionError.invalidAudio
        }

        let estimatedFrames = Int(ceil(Double(inputBuffer.frameLength) * sampleRate / sourceFormat.sampleRate)) + 2048
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat,
                                                  frameCapacity: AVAudioFrameCount(estimatedFrames)) else {
            throw TranscriptionError.invalidAudio
        }

        var suppliedInput = false
        var conversionError: NSError?
        let conversionStatus = converter.convert(to: outputBuffer, error: &conversionError) { _, inputStatus in
            if suppliedInput {
                inputStatus.pointee = .noDataNow
                return nil
            }
            suppliedInput = true
            inputStatus.pointee = .haveData
            return inputBuffer
        }
        if let conversionError { throw conversionError }
        guard conversionStatus != .error,
              let channel = outputBuffer.floatChannelData?.pointee,
              outputBuffer.frameLength > 0 else {
            throw TranscriptionError.invalidAudio
        }
        return Array(UnsafeBufferPointer(start: channel, count: Int(outputBuffer.frameLength)))
    }

    private nonisolated static func makeEvents(notes: [Float], onsets: [Float]) -> [GuitarNoteEvent] {
        let frameCount = min(notes.count, onsets.count) / pitchesPerFrame
        guard frameCount > 0 else { return [] }
        let framesPerSecond = sampleRate / Double(hopSamples)
        let activationThreshold: Float = 0.34
        let onsetThreshold: Float = 0.55
        let minimumFrames = 5 // about 58 ms; filters short harmonic flashes

        var events: [GuitarNoteEvent] = []
        for pitchIndex in 0..<pitchesPerFrame {
            let midiPitch = 21 + pitchIndex
            // Standard guitar's practical range, including a 24th fret on high E.
            guard (40...88).contains(midiPitch) else { continue }

            var start: Int?
            var confidenceSum: Float = 0
            var confidenceCount = 0

            func appendEvent(endingAt endFrame: Int) {
                guard let startFrame = start else { return }
                let length = endFrame - startFrame
                if length >= minimumFrames {
                    let confidence = confidenceCount > 0 ? Double(confidenceSum / Float(confidenceCount)) : 0
                    events.append(GuitarNoteEvent(
                        midiPitch: midiPitch,
                        startTime: Double(startFrame) / framesPerSecond,
                        duration: Double(length) / framesPerSecond,
                        confidence: min(1, max(0, confidence))
                    ))
                }
                start = nil
                confidenceSum = 0
                confidenceCount = 0
            }

            for frame in 0..<frameCount {
                let index = frame * pitchesPerFrame + pitchIndex
                let activation = notes[index]
                let onset = onsets[index]
                let isActive = activation.isFinite && activation >= activationThreshold
                let isNewAttack = onset.isFinite && onset >= onsetThreshold

                if isActive {
                    if start == nil {
                        start = frame
                    } else if isNewAttack && frame - (start ?? frame) >= minimumFrames {
                        appendEvent(endingAt: frame)
                        start = frame
                    }
                    confidenceSum += activation
                    confidenceCount += 1
                } else if start != nil {
                    appendEvent(endingAt: frame)
                }
            }
            appendEvent(endingAt: frameCount)
        }
        return events.sorted {
            if $0.startTime == $1.startTime { return $0.midiPitch < $1.midiPitch }
            return $0.startTime < $1.startTime
        }
    }

    private enum TranscriptionError: LocalizedError {
        case alreadyRunning, modelDownload, invalidModel, emptyAudio, invalidAudio, audioTooLong, runtime(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRunning: return "A guitar transcription is already running."
            case .modelDownload: return "The transcription model could not be downloaded. Check your internet connection and try again."
            case .invalidModel: return "The downloaded transcription model was incomplete or invalid."
            case .emptyAudio: return "The guitar track contains no audio."
            case .invalidAudio: return "The guitar track could not be converted into the format needed for transcription."
            case .audioTooLong: return "For this first version, guitar transcription is limited to eight minutes per run."
            case .runtime(let message): return "Guitar transcription failed: \(message)"
            }
        }
    }
}

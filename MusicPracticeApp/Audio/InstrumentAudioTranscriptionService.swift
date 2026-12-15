import AVFoundation
import Foundation

/// Local note and drum onset analysis for a single separated instrument stem.
/// Pitched stems currently produce a dominant monophonic line, not complete chords.
final class InstrumentAudioTranscriptionService: InstrumentTranscriptionService {
    private static let sampleRate = 22_050.0
    private static let hopSize = 512

    func transcribe(audioURL: URL, instrument: InstrumentStem) async throws -> [InstrumentNoteEvent] {
        try await Task.detached(priority: .userInitiated) {
            try Self.transcribeFile(at: audioURL, instrument: instrument)
        }.value
    }

    private static func transcribeFile(at url: URL, instrument: InstrumentStem) throws -> [InstrumentNoteEvent] {
        let samples = try readMonoSamples(from: url)
        guard samples.count >= 4_096 else { throw TranscriptionError.audioTooShort }
        if instrument == .drums { return detectDrumEvents(in: samples) }

        let (minimumMIDI, maximumMIDI) = pitchRange(for: instrument)
        let pitchCount = maximumMIDI - minimumMIDI + 1

        let frameCount = (samples.count + hopSize - 1) / hopSize + 1
        var activations = [Float](repeating: 0, count: frameCount * pitchCount)
        let analyzedFrames = samples.withUnsafeBufferPointer { source in
            activations.withUnsafeMutableBufferPointer { destination in
                mp_analyze_audio_pitches(
                    source.baseAddress,
                    Int32(source.count),
                    Float(sampleRate),
                    Int32(minimumMIDI),
                    Int32(maximumMIDI),
                    destination.baseAddress,
                    Int32(destination.count)
                )
            }
        }
        guard analyzedFrames > 0 else { throw TranscriptionError.analysisFailed }
        return segmentNotes(activations, frameCount: Int(analyzedFrames), minimumMIDI: minimumMIDI, pitchCount: pitchCount)
    }

    private static func pitchRange(for instrument: InstrumentStem) -> (Int, Int) {
        switch instrument {
        case .vocals: return (48, 88)
        case .guitar: return (40, 88)
        case .bass: return (28, 76)
        case .piano: return (28, 96)
        case .other: return (36, 88)
        case .drums: return (0, 0)
        }
    }

    private static func readMonoSamples(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        guard duration > 0, duration <= 60 * 12 else {
            throw TranscriptionError.audioLengthUnsupported
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ), let converter = AVAudioConverter(from: file.processingFormat, to: targetFormat) else {
            throw TranscriptionError.audioFormatUnsupported
        }

        let sourceChunkSize: AVAudioFrameCount = 8_192
        guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: sourceChunkSize),
              let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: 32_768) else {
            throw TranscriptionError.audioFormatUnsupported
        }

        var output: [Float] = []
        let estimatedCount = Int(Double(file.length) * sampleRate / file.processingFormat.sampleRate)
        output.reserveCapacity(max(estimatedCount, 4_096))

        while file.framePosition < file.length {
            let remaining = file.length - file.framePosition
            let count = AVAudioFrameCount(min(Int64(sourceChunkSize), remaining))
            try file.read(into: sourceBuffer, frameCount: count)
            guard sourceBuffer.frameLength > 0 else { break }

            var suppliedInput = false
            var conversionError: NSError?
            outputBuffer.frameLength = 0
            _ = converter.convert(to: outputBuffer, error: &conversionError) { _, status in
                guard !suppliedInput else {
                    status.pointee = .noDataNow
                    return nil
                }
                suppliedInput = true
                status.pointee = .haveData
                return sourceBuffer
            }
            if let conversionError { throw conversionError }
            if let channel = outputBuffer.floatChannelData?.pointee, outputBuffer.frameLength > 0 {
                output.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(outputBuffer.frameLength)))
            }
        }
        return output
    }

    private static func segmentNotes(_ values: [Float], frameCount: Int, minimumMIDI: Int, pitchCount: Int) -> [InstrumentNoteEvent] {
        let framesPerPitch = frameCount
        var events: [InstrumentNoteEvent] = []
        let secondsPerFrame = Double(hopSize) / sampleRate

        for pitchIndex in 0..<pitchCount {
            var active = [Bool](repeating: false, count: framesPerPitch)
            for frame in 0..<framesPerPitch {
                active[frame] = values[frame * pitchCount + pitchIndex] >= 0.40
            }

            // Bridge brief gaps caused by pluck transients and overlapping harmonics.
            if active.count > 2 {
                for frame in 1..<(active.count - 1) where !active[frame] && active[frame - 1] {
                    var gap = 1
                    while frame + gap < active.count && !active[frame + gap] && gap <= 2 { gap += 1 }
                    if gap <= 2 && frame + gap < active.count && active[frame + gap] {
                        for bridged in frame..<(frame + gap) { active[bridged] = true }
                    }
                }
            }

            var start: Int?
            for frame in 0...framesPerPitch {
                let isActive = frame < framesPerPitch && active[frame]
                if isActive && start == nil { start = frame }
                if !isActive, let noteStart = start {
                    let durationFrames = frame - noteStart
                    let duration = Double(durationFrames) * secondsPerFrame
                    if duration >= 0.12 {
                        let confidenceStart = noteStart * pitchCount + pitchIndex
                        let confidenceEnd = frame * pitchCount + pitchIndex
                        let confidence = values[confidenceStart..<confidenceEnd].reduce(0, +) / Float(durationFrames)
                        events.append(InstrumentNoteEvent(
                            midiPitch: minimumMIDI + pitchIndex,
                            startTime: Double(noteStart) * secondsPerFrame,
                            duration: duration,
                            confidence: Double(confidence)
                        ))
                    }
                    start = nil
                }
            }
        }
        return events.sorted {
            if $0.startTime != $1.startTime { return $0.startTime < $1.startTime }
            return $0.midiPitch < $1.midiPitch
        }
    }

    /// Turns transient energy in a separated drum stem into kick, snare, and hi-hat events.
    private static func detectDrumEvents(in samples: [Float]) -> [InstrumentNoteEvent] {
        let frameCount = (samples.count + hopSize - 1) / hopSize
        var lowEnergy = [Float](repeating: 0, count: frameCount)
        var midEnergy = [Float](repeating: 0, count: frameCount)
        var highEnergy = [Float](repeating: 0, count: frameCount)
        var totalSamples = [Int](repeating: 0, count: frameCount)
        let lowAlpha = Float(1 - exp(-2 * .pi * 150 / sampleRate))
        let midAlpha = Float(1 - exp(-2 * .pi * 2_800 / sampleRate))
        var lowState: Float = 0
        var midState: Float = 0

        for (index, sample) in samples.enumerated() {
            lowState += lowAlpha * (sample - lowState)
            midState += midAlpha * (sample - midState)
            let low = lowState
            let mid = midState - lowState
            let high = sample - midState
            let frame = index / hopSize
            lowEnergy[frame] += low * low
            midEnergy[frame] += mid * mid
            highEnergy[frame] += high * high
            totalSamples[frame] += 1
        }

        var totalRMS = [Float](repeating: 0, count: frameCount)
        var bandRMS = [(low: Float, mid: Float, high: Float)](repeating: (0, 0, 0), count: frameCount)
        for frame in 0..<frameCount where totalSamples[frame] > 0 {
            let count = Float(totalSamples[frame])
            let low = sqrt(lowEnergy[frame] / count)
            let mid = sqrt(midEnergy[frame] / count)
            let high = sqrt(highEnergy[frame] / count)
            bandRMS[frame] = (low, mid, high)
            totalRMS[frame] = sqrt(low * low + mid * mid + high * high)
        }

        var events: [InstrumentNoteEvent] = []
        var lastHitFrame = -10
        for frame in 1..<(max(1, frameCount - 1)) {
            let from = max(0, frame - 10)
            let preceding = totalRMS[from..<frame]
            let localAverage = preceding.isEmpty ? 0 : preceding.reduce(0, +) / Float(preceding.count)
            let energy = totalRMS[frame]
            let rise = energy - totalRMS[frame - 1]
            guard energy >= totalRMS[frame + 1],
                  energy > max(0.006, localAverage * 1.5),
                  rise > max(0.0025, localAverage * 0.18),
                  frame - lastHitFrame >= 6 else { continue }

            let bands = bandRMS[frame]
            let sum = max(0.0001, bands.low + bands.mid + bands.high)
            let pitch: Int
            if bands.low / sum > 0.52 { pitch = 36 }       // Bass drum
            else if bands.high / sum > 0.42 { pitch = 42 } // Closed hi-hat
            else { pitch = 38 }                            // Snare drum
            let confidence = min(1, Double(rise / max(energy, 0.001)))
            events.append(InstrumentNoteEvent(
                midiPitch: pitch,
                startTime: Double(frame * hopSize) / sampleRate,
                duration: 0.12,
                confidence: confidence
            ))
            lastHitFrame = frame
        }
        return events
    }

    private enum TranscriptionError: LocalizedError {
        case audioTooShort
        case audioLengthUnsupported
        case audioFormatUnsupported
        case analysisFailed

        var errorDescription: String? {
            switch self {
            case .audioTooShort: return "This recording is too short to transcribe."
            case .audioLengthUnsupported: return "This recording is longer than the current 12-minute transcription limit."
            case .audioFormatUnsupported: return "The recording's audio format could not be converted for note detection."
            case .analysisFailed: return "No stable notes could be detected in this recording. Try a cleaner isolated instrument track."
            }
        }
    }
}

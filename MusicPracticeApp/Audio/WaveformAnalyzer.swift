import AVFoundation
import Foundation

/// Builds the peak envelope shown in the practice screen's waveform scrubber.
enum WaveformAnalyzer {
    /// Returns `buckets` values in 0...1 (empty if the file can't be read).
    static func envelope(of url: URL, buckets: Int = 80) async -> [Float] {
        await Task.detached(priority: .utility) {
            (try? computeEnvelope(of: url, buckets: buckets)) ?? []
        }.value
    }

    private static func computeEnvelope(of url: URL, buckets: Int) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let total = file.length
        let format = file.processingFormat
        guard total > 0, buckets > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else {
            return []
        }

        var peaks = [Float](repeating: 0, count: buckets)
        var position: AVAudioFramePosition = 0
        while position < total {
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
            let frames = Int(buffer.frameLength)
            guard frames > 0, let channels = buffer.floatChannelData else { break }
            for channel in 0..<Int(format.channelCount) {
                let samples = channels[channel]
                // Every 4th sample is plenty for a ~80-column picture.
                var frame = 0
                while frame < frames {
                    let bucket = Int((position + AVAudioFramePosition(frame)) * AVAudioFramePosition(buckets) / total)
                    let index = min(buckets - 1, max(0, bucket))
                    let value = abs(samples[frame])
                    if value > peaks[index] { peaks[index] = value }
                    frame += 4
                }
            }
            position += AVAudioFramePosition(frames)
        }

        guard let loudest = peaks.max(), loudest > 0 else { return peaks }
        // Square root lifts quiet passages so the shape stays readable.
        return peaks.map { 0.10 + 0.90 * ($0 / loudest).squareRoot() }
    }
}

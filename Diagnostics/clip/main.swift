import AVFoundation
import Foundation

// Plays clips through the app's NotePlayer and records the mixer's output. The file has a
// 10 ms burst every half second, so the bursts heard say which part of the file was played.
func write(_ url: URL, rate: Double, channels: AVAudioChannelCount, _ value: (Double) -> Double) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
    let frames = Int(rate * 6)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
    buffer.frameLength = AVAudioFrameCount(frames)
    for channel in 0..<Int(channels) { for i in 0..<frames { buffer.floatChannelData![channel][i] = Float(value(Double(i) / rate)) } }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
}
final class Recorder: @unchecked Sendable {
    private let lock = NSLock(); private var chunks: [(Double, Double, [Float])] = []
    func add(_ b: AVAudioPCMBuffer, _ t: AVAudioTime) {
        let s = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        lock.lock(); chunks.append((AVAudioTime.seconds(forHostTime: t.hostTime), b.format.sampleRate, s)); lock.unlock()
    }
    /// First and last audible sample, bursts, and the loudest sample-to-sample jump.
    func report(_ label: String) {
        lock.lock(); let all = chunks; chunks = []; lock.unlock()
        var first: Double?, last = 0.0, starts: [Double] = [], previous: Float = 0, jump: Float = 0, peak: Float = 0, lastLoud = -1.0
        for (host, rate, samples) in all { for (i, v) in samples.enumerated() {
            let t = host + Double(i) / rate
            if abs(v) > 0.002 { if first == nil { first = t }; last = t }
            if abs(v) > 0.1 { if t - lastLoud > 0.06 { starts.append(t) }; lastLoud = t }
            jump = max(jump, abs(v - previous)); previous = v; peak = max(peak, abs(v))
        } }
        guard let first else { print("CLIP \(label): silent"); return }
        print(String(format: "CLIP %@: lasts %.3f s, peak %.2f, largest jump %.3f, loud parts %d, spacing %@", label, last - first, peak, jump, starts.count,
                     zip(starts, starts.dropFirst()).map { String(format: "%.3f", $1 - $0) }.joined(separator: " ")))
    }
}
@MainActor func run() throws {
    let folder = FileManager.default.temporaryDirectory
    let bursts = folder.appendingPathComponent("bursts.caf"), tone = folder.appendingPathComponent("tone.caf"), mono = folder.appendingPathComponent("mono.caf")
    try write(bursts, rate: 44_100, channels: 2) { t in let l = t.truncatingRemainder(dividingBy: 0.5); return l < 0.01 ? 0.5 * sin(2 * .pi * 1000 * l) : 0 }
    try write(tone, rate: 44_100, channels: 2) { 0.5 * sin(2 * .pi * 220 * $0) }
    try write(mono, rate: 48_000, channels: 1) { 0.5 * sin(2 * .pi * 330 * $0) }
    try AVAudioSession.sharedInstance().setCategory(.playback); try AVAudioSession.sharedInstance().setActive(true)
    let notes = NotePlayer(), recorder = Recorder()
    notes.engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { recorder.add($0, $1) }
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    notes.stopClip()
    notes.play(bursts, from: 0.985, to: 2.2); wait(2); recorder.report("0.985-2.2 of bursts (expect 3)")
    notes.play(bursts, from: -0.015, to: 0.4); wait(1); recorder.report("start of the file (expect 1)")
    notes.play(tone, from: 1.003, to: 1.803); wait(1.5); recorder.report("0.8 s of a steady tone")
    notes.play(tone, from: 5.5, to: 9); wait(1.5); recorder.report("past the end (expect 0.5 s)")
    notes.play(tone, from: 7, to: 8); wait(0.6); recorder.report("outside the file")
    notes.play(tone, from: 1, to: 4); wait(0.3); notes.play(bursts, from: 0.985, to: 1.4); wait(1); recorder.report("replaced after 0.3 s")
    notes.play(tone, from: 1, to: 4); wait(0.4); notes.stopClip(); wait(0.6); recorder.report("stopped after 0.4 s")
    notes.play(mono, from: 1, to: 1.5); wait(1); recorder.report("another format, 0.5 s")
    notes.play(frequency: 110); wait(0.3); notes.play(bursts, from: 0.985, to: 2.2); wait(2); recorder.report("plucked string, then a clip")
    notes.play(folder.appendingPathComponent("missing.caf"), from: 0, to: 1); wait(0.4); recorder.report("missing file")
}
MainActor.assumeIsolated { do { try run() } catch { print("clip check failed: \(error)") } }

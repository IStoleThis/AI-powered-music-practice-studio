import AVFoundation
import AudioToolbox
setbuf(stdout, nil)
let S = 44_100.0
/// A pluck every half second: single notes, and a strummed chord every fourth.
func pluck(_ t: Double) -> Float {
    let k = Int(t / 0.5), inside = t - 0.5 * Double(k); guard inside < 0.45 else { return 0 }
    let notes: [Double] = k % 4 == 3 ? [82.4, 123.5, 164.8, 207.7, 246.9] : [[110, 146.8, 196, 220, 164.8][k % 5]]
    var x = 0.0
    for (j, f) in notes.enumerated() {
        let u = inside - 0.004 * Double(j); guard u > 0 else { continue }
        for (h, a) in [(1.0, 0.5), (2.0, 0.35), (3.0, 0.25), (4.0, 0.12), (5.0, 0.15), (8.0, 0.1), (12.0, 0.06)] { x += a * exp(-u * 6 * h.squareRoot()) * sin(2 * .pi * f * h * u) * min(1, u / 0.0015) }
    }
    return Float(0.25 * x / Double(notes.count).squareRoot())
}
func render(_ rate: Float, _ set: (AVAudioUnitTimePitch) -> Void) throws -> [Float] {
    let engine = AVAudioEngine(), pitch = AVAudioUnitTimePitch(), format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    var n = 0
    let source = AVAudioSourceNode(format: format) { _, _, count, list -> OSStatus in
        for b in UnsafeMutableAudioBufferListPointer(list) { let p = b.mData!.assumingMemoryBound(to: Float.self); for i in 0..<Int(count) { p[i] = pluck(Double(n + i) / S) } }
        n += Int(count); return noErr
    }
    engine.attach(source); engine.attach(pitch)
    engine.connect(source, to: pitch, format: format); engine.connect(pitch, to: engine.mainMixerNode, format: format)
    pitch.rate = rate; set(pitch)
    try engine.start()
    var out: [Float] = []; let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    while Double(out.count) < 12 * S { guard try engine.renderOffline(1024, to: buffer) == .success else { break }; out += Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 1024)) }
    return out
}
/// When each note reaches half of its attack, against when it should; and how long the attack takes (ms).
func judge(_ out: [Float], _ rate: Double) -> (late: [Double], rise: Double) {
    let hop = 44, frames = out.count / hop
    let loud = (0..<frames).map { k -> Double in var s = 0.0; for i in (k * hop)..<((k + 1) * hop) { s += Double(out[i] * out[i]) }; return s }
    let smooth = loud.indices.map { k -> Double in (loud[max(0, k - 2)...min(frames - 1, k + 2)].reduce(0, +)).squareRoot() }
    var late: [Double] = [], rises: [Double] = []
    for k in 2..<Int(11 * rate / 0.5) {
        let due = 0.5 * Double(k) / rate * S / Double(hop), a = max(0, Int(due) - 60), b = min(frames - 1, Int(due) + 110)
        guard b > a + 20 else { continue }
        // The steepest climb.
        var best = (0.0, a)
        for i in (a + 6)..<b { let d = smooth[i] - smooth[i - 6]; if d > best.0 { best = (d, i) } }
        late.append((Double(best.1) - 3 - due) * Double(hop) / S * 1000)
        let top = smooth[best.1...min(frames - 1, best.1 + 12)].max()!, low = smooth[max(0, best.1 - 45)...best.1].min()!
        if let t9 = (max(0, best.1 - 45)...min(frames - 1, best.1 + 12)).first(where: { smooth[$0] > low + 0.9 * (top - low) }), let t1 = (max(0, best.1 - 45)...min(frames - 1, best.1 + 12)).first(where: { smooth[$0] > low + 0.1 * (top - low) }) { rises.append(Double(t9 - t1) * Double(hop) / S * 1000) }
    }
    return (late, rises.sorted()[rises.count / 2])
}
func line(_ name: String, _ rate: Float, _ set: (AVAudioUnitTimePitch) -> Void) {
    do {
        let started = Date(), out = try render(rate, set), took = Date().timeIntervalSince(started), j = judge(out, Double(rate)), s = j.late.sorted()
        print("LAB \(rate) \(name): late \(j.late.prefix(8).map { String(format: "%.0f", $0) }.joined(separator: " ")) ... median \(String(format: "%.0f", s[s.count / 2])), from \(String(format: "%.0f", s.first!)) to \(String(format: "%.0f", s.last!)) ms; attack \(String(format: "%.0f", j.rise)) ms; \(String(format: "%.1f", took / 12 * 100))% of a core")
    } catch { print("LAB \(error)") }
}
let probe = AVAudioUnitTimePitch()
var size: UInt32 = 0, writable = DarwinBoolean(false)
if AudioUnitGetPropertyInfo(probe.audioUnit, kAudioUnitProperty_ParameterList, kAudioUnitScope_Global, 0, &size, &writable) == noErr {
    var ids = [AudioUnitParameterID](repeating: 0, count: Int(size) / 4)
    AudioUnitGetProperty(probe.audioUnit, kAudioUnitProperty_ParameterList, kAudioUnitScope_Global, 0, &ids, &size)
    for id in ids {
        var info = AudioUnitParameterInfo(), n = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
        AudioUnitGetProperty(probe.audioUnit, kAudioUnitProperty_ParameterInfo, kAudioUnitScope_Global, id, &info, &n)
        var value: Float = 0; AudioUnitGetParameter(probe.audioUnit, id, kAudioUnitScope_Global, 0, &value)
        let name = info.cfNameString?.takeUnretainedValue() as String? ?? withUnsafePointer(to: info.name) { $0.withMemoryRebound(to: CChar.self, capacity: 52) { String(cString: $0) } }
        print("LAB parameter \(id) \(name) \(info.minValue)...\(info.maxValue), default \(info.defaultValue), now \(value)")
    }
}
for rate in [Float(0.5), 0.75, 0.9, 1.1, 1.25, 1.5] {
    for overlap in [Float(8), 32] {
        line("overlap \(overlap)", rate) { $0.overlap = overlap }
        line("overlap \(overlap), parameter 7 off", rate) { $0.overlap = overlap; AudioUnitSetParameter($0.audioUnit, 7, kAudioUnitScope_Global, 0, 0, 0) }
    }
    line("overlap 32, 6 off", rate) { $0.overlap = 32; AudioUnitSetParameter($0.audioUnit, 6, kAudioUnitScope_Global, 0, 0, 0) }
    line("overlap 32, 6 and 7 off", rate) { $0.overlap = 32; AudioUnitSetParameter($0.audioUnit, 6, kAudioUnitScope_Global, 0, 0, 0); AudioUnitSetParameter($0.audioUnit, 7, kAudioUnitScope_Global, 0, 0, 0) }
    line("overlap 16", rate) { $0.overlap = 16 }
}

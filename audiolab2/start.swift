import AVFoundation
import AudioToolbox
setbuf(stdout, nil)
let S = 44_100.0
func f0(_ x: Double) -> String { String(format: "%.0f", x) }
/// A pluck every half second of the song: single notes, and a strummed chord every fourth.
func pluck(_ t: Double) -> Float {
    guard t >= 0 else { return 0 }
    let k = Int(t / 0.5), inside = t - 0.5 * Double(k); guard inside < 0.45 else { return 0 }
    let notes: [Double] = k % 4 == 3 ? [82.4, 123.5, 164.8, 207.7, 246.9] : [[110, 146.8, 196, 220, 164.8][k % 5]]
    var x = 0.0
    for (j, f) in notes.enumerated() {
        let u = inside - 0.004 * Double(j); guard u > 0 else { continue }
        for (h, a) in [(1.0, 0.5), (2.0, 0.35), (3.0, 0.25), (4.0, 0.12), (5.0, 0.15), (8.0, 0.1), (12.0, 0.06)] { x += a * exp(-u * 6 * h.squareRoot()) * sin(2 * .pi * f * h * u) * min(1, u / 0.0015) }
    }
    return Float(0.25 * x / Double(notes.count).squareRoot())
}
let song: [Float] = (0..<Int(70 * S)).map { pluck(Double($0) / S) }
struct Result { var out: [Float]; var pulls: [(at: Int, frames: Int)] }
/// `content` says which frame of the song input frame `n` is.
func render(_ rate: Float, seconds: Double, _ set: (AVAudioUnitTimePitch) -> Void, content: @escaping (Int) -> Int) throws -> Result {
    let engine = AVAudioEngine(), pitch = AVAudioUnitTimePitch(), format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
    var n = 0, out: [Float] = [], pulls: [(Int, Int)] = []
    let source = AVAudioSourceNode(format: format) { _, _, count, list -> OSStatus in
        for b in UnsafeMutableAudioBufferListPointer(list) { let p = b.mData!.assumingMemoryBound(to: Float.self); for i in 0..<Int(count) { let k = content(n + i); p[i] = k >= 0 && k < song.count ? song[k] : 0 } }
        pulls.append((out.count, Int(count))); n += Int(count); return noErr
    }
    engine.attach(source); engine.attach(pitch)
    engine.connect(source, to: pitch, format: format); engine.connect(pitch, to: engine.mainMixerNode, format: format)
    pitch.rate = rate; set(pitch)
    try engine.start()
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
    while Double(out.count) < seconds * S { guard try engine.renderOffline(1024, to: buffer) == .success else { break }; out += Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 1024)) }
    return Result(out: out, pulls: pulls)
}
/// How late (ms) the steepest climb near `due` (seconds in the output) comes.
func lateness(_ out: [Float], due: Double) -> Double {
    let hop = 44, a = Int(due * S) / hop - 110, b = a + 230; guard a > 6, b * hop + hop < out.count else { return .nan }
    let loud = (a - 8..<b).map { k -> Double in var s = 0.0; for i in (k * hop)..<((k + 1) * hop) { s += Double(out[i] * out[i]) }; return s }
    let smooth = loud.indices.map { k -> Double in (loud[max(0, k - 2)...min(loud.count - 1, k + 2)].reduce(0, +)).squareRoot() }
    var best = (0.0, 0)
    for i in 8..<smooth.count { let d = smooth[i] - smooth[i - 6]; if d > best.0 { best = (d, i) } }
    return (Double((a - 8 + best.1 - 3) * hop) / S - due) * 1000
}
func median(_ x: [Double]) -> Double { let s = x.filter { !$0.isNaN }.sorted(); return s.isEmpty ? .nan : s[s.count / 2] }
func gulps(_ r: Result, _ rate: Double) -> String {
    // The input taken, against the output it was taken for.
    var taken = 0, at = 0, events: [String] = [], extra = 0.0, last = 0.0, shown = 0
    var perBlock: [Int: Int] = [:]
    for p in r.pulls { perBlock[p.at, default: 0] += p.frames }
    let blocks = perBlock.keys.sorted()
    for b in blocks { taken += perBlock[b]!; at = b + 1024; extra = Double(taken) - Double(at) * rate
        if abs(extra - last) > 12 { shown += 1; if shown <= 30 { events.append("\(String(format: "%.2f", Double(b) / S))s:\(f0(extra - last))") } }
        last = extra }
    return "input taken beyond the speed: after 1 s \(f0(value(blocks, perBlock, rate, 1))), 5 s \(f0(value(blocks, perBlock, rate, 5))), 20 s \(f0(value(blocks, perBlock, rate, 20))), at the end \(f0(extra)); \(shown) jumps: \(events.joined(separator: " "))"
}
func value(_ blocks: [Int], _ per: [Int: Int], _ rate: Double, _ t: Double) -> Double { var taken = 0, at = 0; for b in blocks where Double(b) < t * S { taken += per[b]!; at = b + 1024 }; return Double(taken) - Double(at) * rate }
for rate in [Float(0.5), 0.6, 0.7, 0.75, 0.8, 0.9, 1.25] {
    for (name, transients) in [("transients on", Float(1)), ("off", 0)] {
        if rate > 1, transients == 1 { continue }
        let r = Double(rate), set: (AVAudioUnitTimePitch) -> Void = { $0.overlap = rate < 1 ? 32 : 8; AudioUnitSetParameter($0.audioUnit, 7, kAudioUnitScope_Global, 0, transients, 0) }
        do {
            // Straight on.
            let one = try render(rate, seconds: 40, set) { $0 }
            let late = (2..<Int(39 * r / 0.5)).map { lateness(one.out, due: 0.5 * Double($0) / r) }, q = late.count / 4
            print("LAB \(rate) \(name), straight on: notes late by \(f0(median(Array(late[0..<q])))) \(f0(median(Array(late[q..<2 * q])))) \(f0(median(Array(late[2 * q..<3 * q])))) \(f0(median(Array(late[(3 * q)...])))) ms (quarters of 40 s), from \(f0(late.filter { !$0.isNaN }.min()!)) to \(f0(late.filter { !$0.isNaN }.max()!)); \(gulps(one, r))")
            // Going round and round 1.5 seconds of the song, from the middle of a note.
            let loop = Int(1.5 * S), first = Int(1.75 * S)
            let two = try render(rate, seconds: 40, set) { first + $0 % loop }
            var offs: [Double] = []
            for k in 0..<Int(39 * r / 1.5) { for note in [0.25, 0.75, 1.25] { offs.append(lateness(two.out, due: (1.5 * Double(k) + note) / r)) } }
            let p = offs.count / 4
            print("LAB \(rate) \(name), loops: notes late by \(f0(median(Array(offs[1..<p])))) \(f0(median(Array(offs[p..<2 * p])))) \(f0(median(Array(offs[2 * p..<3 * p])))) \(f0(median(Array(offs[(3 * p)...])))) ms; \(gulps(two, r))")
        } catch { print("LAB \(error)") }
    }
}

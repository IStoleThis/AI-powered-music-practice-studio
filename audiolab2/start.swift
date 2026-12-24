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
let song: [Float] = (0..<Int(34 * S)).map { pluck(Double($0) / S) }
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
func quarters(_ x: [Double]) -> String {
    var parts: [String] = []
    let q = x.count / 4
    for k in 0..<4 { let piece = Array(x[(k * q)..<((k + 1) * q)]); parts.append(f0(median(piece))) }
    return parts.joined(separator: " ")
}
func gulps(_ r: Result, _ rate: Double) -> String {
    // The input taken, against the output it was taken for.
    var perBlock: [Int: Int] = [:]
    for p in r.pulls { perBlock[p.at, default: 0] += p.frames }
    var taken = 0, last = 0.0, shown = 0, events = "", marks = "", next = 1.0
    for b in perBlock.keys.sorted() {
        taken += perBlock[b]!
        let given: Double = Double(b + 1024) * rate
        let extra: Double = Double(taken) - given
        let jump: Double = extra - last
        let seconds: Double = Double(b) / S
        if abs(jump) > 12 { shown += 1; if shown <= 24 { events += String(format: " %.2f:%.0f", seconds, jump) } }
        if seconds >= next { marks += String(format: " %.0fs:%.0f", next, extra); next *= 2 }
        last = extra
    }
    return "input taken beyond the speed:\(marks), at the end \(f0(last)); \(shown) jumps:\(events)"
}
print("LAB begins")
let started = Date()
for rate in [Float(0.5), 0.75, 0.9, 0.6, 1.25] {
    for transients in [Float(1), 0] {
        if rate > 1, transients == 1 { continue }
        let r = Double(rate), name = "\(rate) transients \(transients)"
        func set(_ unit: AVAudioUnitTimePitch) {
            unit.overlap = rate < 1 ? 32 : 8
            AudioUnitSetParameter(unit.audioUnit, 7, kAudioUnitScope_Global, 0, transients, 0)
        }
        do {
            // Straight on.
            let one = try render(rate, seconds: 24, set) { $0 }
            var late: [Double] = []
            for k in 2..<Int(23 * r / 0.5) { late.append(lateness(one.out, due: 0.5 * Double(k) / r)) }
            print("LAB \(name), straight on: notes late by \(quarters(late)) ms; \(gulps(one, r))")
            // Going round and round 1.5 seconds of the song, from the middle of a note.
            let loop = Int(1.5 * S), first = Int(1.75 * S)
            let two = try render(rate, seconds: 24, set) { first + $0 % loop }
            var offs: [Double] = []
            for k in 1..<Int(23 * r / 1.5) {
                for note in [0.25, 0.75, 1.25] { let due: Double = (1.5 * Double(k) + note) / r; offs.append(lateness(two.out, due: due)) }
            }
            print("LAB \(name), loops: notes late by \(quarters(offs)) ms; \(gulps(two, r))")
            print("LAB  after \(f0(Date().timeIntervalSince(started))) s")
        } catch { print("LAB \(error)") }
    }
}

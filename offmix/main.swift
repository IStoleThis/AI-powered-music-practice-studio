import AVFoundation
import AudioToolbox
// Temporary: the app's mixer feeding the speed unit, off line, for minutes.
setbuf(stdout, nil)
let S = 44_100.0, OUT = Double(ProcessInfo.processInfo.environment["LAB_OUT"] ?? "48000")!
func f0(_ x: Double) -> String { x.isNaN ? "-" : String(format: "%.0f", x) }
func pluck(_ t: Double) -> Float {
    guard t >= 0 else { return 0 }
    let k = Int(t / 0.5), inside = t - 0.5 * Double(k)
    guard inside < 0.45 else { return 0 }
    let chord: [Double] = [82.4, 123.5, 164.8, 207.7, 246.9], single: [Double] = [110, 146.8, 196, 220, 164.8]
    let notes: [Double] = k % 4 == 3 ? chord : [single[k % 5]]
    let partials: [(Double, Double)] = [(1.0, 0.5), (2.0, 0.35), (3.0, 0.25), (4.0, 0.12), (5.0, 0.15), (8.0, 0.1), (12.0, 0.06)]
    var x = 0.0
    for (j, f) in notes.enumerated() {
        let u = inside - 0.004 * Double(j); guard u > 0 else { continue }
        for (h, a) in partials { x += a * exp(-u * 6 * h.squareRoot()) * sin(2 * .pi * f * h * u) * min(1, u / 0.0015) }
    }
    return Float(0.25 * x / Double(notes.count).squareRoot())
}
// Ten seconds of it, over and over.
let ten: [Float] = (0..<Int(10 * S)).map { pluck(Double($0) / S) }
let format = AVAudioFormat(standardFormatWithSampleRate: S, channels: 2)!, outFormat = AVAudioFormat(standardFormatWithSampleRate: OUT, channels: 2)!

final class Player {
    let engine = AVAudioEngine(), unit = AVAudioUnitTimePitch(), mixer = track_mixer_create(S)!
    let buffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: 1024)!
    var out: [Float] = [], now = 100.0, runs: [(run: Int32, first: Int)] = [], pulled = 0, smallest = 99_999, largest = 0
    let left = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
    init(_ rate: Float, _ set: (AVAudioUnitTimePitch) -> Void) throws {
        track_mixer_set_tracks(mixer, 1)
        try engine.enableManualRenderingMode(.offline, format: outFormat, maximumFrameCount: 1024)
        let source = AVAudioSourceNode(format: format) { [unowned self] _, _, count, list -> OSStatus in
            let b = UnsafeMutableAudioBufferListPointer(list)
            self.fill()
            self.pulled += Int(count)
            if self.now > 102 { self.smallest = min(self.smallest, Int(count)); self.largest = max(self.largest, Int(count)) }
            _ = track_mixer_render(self.mixer, 1, b[0].mData!.assumingMemoryBound(to: Float.self), b[1].mData!.assumingMemoryBound(to: Float.self), Int32(count), self.now)
            return noErr
        }
        engine.attach(source); engine.attach(unit)
        engine.connect(source, to: unit, format: format); engine.connect(unit, to: engine.mainMixerNode, format: format)
        unit.rate = rate; set(unit)
        track_mixer_set_speed(mixer, 1, Double(rate), rate < 1 ? Int32(2048 * (1 - rate)) + 256 : 0)
        try engine.start()
    }
    deinit { engine.stop(); track_mixer_destroy(mixer); left.deallocate() }
    func fill() {
        runs.removeAll { !track_mixer_is_in_use(mixer, $0.run) }
        for r in runs {
            var from: Int64 = 0
            while track_mixer_room(mixer, r.run, &from) >= 4096 {
                for i in 0..<4096 { left[i] = ten[(r.first + Int(from) + i) % ten.count] }
                track_mixer_write(mixer, r.run, 0, from, left, left, 4096)
                track_mixer_commit(mixer, r.run, from + 4096)
            }
        }
    }
    func play(from place: Double, at moment: Double) {
        let run = track_mixer_new_run(mixer)
        guard run >= 0 else { print("LAB no run"); return }
        runs.append((run, Int((place * S).rounded()))); fill()
        track_mixer_start(mixer, 1, run, moment)
    }
    func render(_ seconds: Double) throws {
        let end = out.count + Int(seconds * OUT)
        while out.count < end {
            guard try engine.renderOffline(1024, to: buffer) == .success else { print("LAB stopped"); return }
            out += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: 1024)
            now += 1024 / OUT
        }
    }
    /// How late (ms) the steepest climb near `due` (on the clock) comes.
    func lateness(_ due: Double) -> Double {
        let hop = 44, a = Int((due - 100) * OUT) / hop - 140, b = a + 420
        guard a > 8, b * hop + hop < out.count else { return .nan }
        var loud: [Double] = []
        for k in (a - 8)..<b { var s = 0.0; for i in (k * hop)..<((k + 1) * hop) { s += Double(out[i] * out[i]) }; loud.append(s) }
        var best = 0.0, at = 0, smooth: [Double] = []
        for k in loud.indices { var s = 0.0; for j in max(0, k - 2)...min(loud.count - 1, k + 2) { s += loud[j] }; smooth.append(s.squareRoot()) }
        for i in 8..<smooth.count { let d = smooth[i] - smooth[i - 6]; if d > best { best = d; at = i } }
        return (Double((a - 8 + at - 3) * hop) / OUT - (due - 100)) * 1000
    }
}
func median(_ x: [Double]) -> Double { let s = x.filter { !$0.isNaN }.sorted(); return s.isEmpty ? .nan : s[s.count / 2] }
func stretchDelay(_ rate: Double) -> Double { 2048 / S * (1 + 1 / rate) }
/// As in the app.
func exact(_ rate: Float) -> Float { let step: Float = rate < 1 ? 128 : 512; return (rate * step).rounded() / step }
func setUp(_ unit: AVAudioUnitTimePitch) {
    let slow = unit.rate < 1
    unit.overlap = slow ? 32 : 8
    AudioUnitSetParameter(unit.audioUnit, 7, kAudioUnitScope_Global, 0, slow ? 1 : 0, 0)
}
print("LAB begins, output at \(OUT) Hz")
// Every speed of the app, straight on.
for step in stride(from: 50, through: 150, by: 5) where step != 100 {
    let rate = exact(Float(step) / 100), r = Double(rate)
    let p = try Player(rate, setUp)
    try p.render(0.3)
    let moment = 100.6, seconds = 90.0
    p.play(from: 1, at: moment - stretchDelay(r))
    try p.render(seconds)
    var line = "", from = 0.0
    for to in [3.0, 10, 20, 40, 60, 90] {
        var late: [Double] = []
        for k in 3..<Int(seconds * r / 0.5) { let due = moment + (0.5 * Double(k) - 1) / r; if due - moment >= from, due - moment < to { late.append(p.lateness(due)) } }
        line += " until \(f0(to)) s: \(f0(median(late)))"
        from = to
    }
    var first = ""
    for k in 3..<9 { first += " \(f0(p.lateness(moment + (0.5 * Double(k) - 1) / r)))" }
    print("LAB \(rate): notes late by, ms:\(line); the first ones\(first); blocks of \(p.smallest) to \(p.largest)")
}
// Loops of two seconds of the song.
for rate in [Float(0.5), 0.6, 0.75, 0.8, 0.9, 1.1].map(exact) {
    let r = Double(rate), p = try Player(rate, setUp)
    try p.render(0.3)
    var moment = 100.6, late: [Double] = []
    for _ in 0..<20 {
        p.play(from: 1.25, at: moment - stretchDelay(r))
        let end = moment + 2 / r
        while p.now < end - 0.35 { try p.render(1024 / OUT) }
        moment = end
    }
    try p.render(1)
    moment = 100.6
    for _ in 0..<20 { for note in [0.25, 0.75, 1.25, 1.75] { late.append(p.lateness(moment + note / r)) }; moment += 2 / r }
    var line = ""
    for k in 0..<5 { line += " \(f0(median(Array(late[(k * 16)..<(k * 16 + 16)]))))" }
    print("LAB \(rate) twenty loops: notes late by, ms:\(line)")
}

// The phone is busy three times, and leaves out 60 ms each.
for rate in [Float(0.5), 0.6, 0.75, 0.9, 1.25].map(exact) {
    let r = Double(rate), p = try Player(rate, setUp)
    try p.render(0.3)
    let moment = 100.6
    p.play(from: 1, at: moment - stretchDelay(r))
    var line = "", lost = 0.0
    for _ in 0..<4 {
        let from = p.now
        try p.render(6)
        var late: [Double] = []
        // What is in `out` comes that much later on the clock.
        for k in 3..<60 { let due = moment + (0.5 * Double(k) - 1) / r; if due > from + 0.6, due < p.now - 0.5 { late.append(p.lateness(due - lost)) } }
        line += " \(f0(median(late)))"
        p.now += 0.06; lost += 0.06
    }
    print("LAB \(rate) with hiccups: notes late by, ms:\(line)")
}

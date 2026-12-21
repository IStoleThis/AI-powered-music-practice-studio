import Foundation

/// The guitar voice behind every note the app plays itself: taps on the fretboard, chord strums
/// and the generated guitar part in the practice workspace.
///
/// Each note is a plucked-string model (extended Karplus–Strong). Two slightly detuned loops
/// stand for the string's two directions of vibration: one carries the bright attack and fades
/// first, the other keeps ringing, which gives a guitar note its "pluck, then sustain" shape.
/// The pluck itself is the bridge force of a plucked string, a pulse wave whose width is where
/// the pick hits, softened for gentle plucks. A fractional-delay allpass keeps every note within
/// about a cent of equal temperament. Releasing a note damps the string the way lifting a finger
/// does rather than cutting the sound, and a new note on the same string stops the old one, as on
/// a real guitar. All voices then pass through a small guitar-body stage (wood resonances, a
/// little presence, a gentle top end).
///
/// Plain Swift with no audio frameworks, so it builds and is unit-tested on Linux. Not
/// thread-safe: the app drives it only from its audio render callback (see `NotePlayer`).
final class GuitarSynth {
    enum Command: Equatable {
        /// Plucks `midi`. `string` is any number that identifies the string (the app uses
        /// 0 = low E ... 5 = high E); nil when unknown, in which case only a repeat of the same
        /// pitch stops the earlier note.
        case pluck(id: Int, midi: Int, string: Int?, velocity: Float)
        /// Damps one plucked note, like lifting the fretting finger.
        case release(id: Int)
        /// Quickly damps everything and drops whatever is still scheduled.
        case stopAll
    }

    let sampleRate: Double
    /// Samples rendered so far. Scheduled commands are placed on this timeline.
    private(set) var sampleTime: Int64 = 0

    /// Seconds for a released note to fade by 60 dB.
    static let releaseTime = 0.11
    /// How quickly a note is cut when the same string is plucked again.
    static let restrikeTime = 0.05
    /// How quickly `stopAll` silences everything.
    static let stopTime = 0.03

    private let voiceCount: Int
    private let voices: UnsafeMutablePointer<Voice>
    private let maxDelay: Int
    private let scratch: UnsafeMutablePointer<Float>
    private let pending: UnsafeMutablePointer<Scheduled>
    private let pendingCapacity = 1024
    private var pendingCount = 0
    private var sequence: Int64 = 0
    private var body: Body
    private var random: Random
    private let glide: Float
    private let follow: Float
    private let master: Float = 0.16
    private var tail: Float = 0

    init(sampleRate: Double, voiceCount: Int = 16, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        self.sampleRate = sampleRate
        self.voiceCount = max(1, voiceCount)
        maxDelay = Int(sampleRate / 30) + 8
        voices = .allocate(capacity: self.voiceCount)
        for index in 0..<self.voiceCount {
            let a = UnsafeMutablePointer<Float>.allocate(capacity: maxDelay)
            let b = UnsafeMutablePointer<Float>.allocate(capacity: maxDelay)
            a.initialize(repeating: 0, count: maxDelay)
            b.initialize(repeating: 0, count: maxDelay)
            (voices + index).initialize(to: Voice(a: Loop(line: a), b: Loop(line: b)))
        }
        scratch = .allocate(capacity: maxDelay)
        scratch.initialize(repeating: 0, count: maxDelay)
        pending = .allocate(capacity: pendingCapacity)
        pending.initialize(repeating: Scheduled(command: .stopAll, at: 0, sequence: 0), count: pendingCapacity)
        body = Body(sampleRate: sampleRate)
        random = Random(state: seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed)
        glide = Float(1 - exp(-1 / (0.004 * sampleRate)))      // ~4 ms gain smoothing
        follow = Float(exp(-1 / (0.04 * sampleRate)))          // level follower, ~40 ms
    }

    deinit {
        for index in 0..<voiceCount {
            voices[index].a.line.deallocate()
            voices[index].b.line.deallocate()
        }
        voices.deinitialize(count: voiceCount)
        voices.deallocate()
        scratch.deallocate()
        pending.deinitialize(count: pendingCapacity)
        pending.deallocate()
    }

    /// Notes that are still sounding.
    var activeVoiceCount: Int {
        var count = 0
        for index in 0..<voiceCount where voices[index].isActive { count += 1 }
        return count
    }

    /// Nothing is sounding, nothing is scheduled and the body has stopped ringing.
    var isSilent: Bool { pendingCount == 0 && activeVoiceCount == 0 && tail < 1e-6 }

    /// Runs `command` at `sample` on the `sampleTime` timeline, or with the next rendered sample
    /// when nil or already past. `stopAll` always happens at once.
    func schedule(_ command: Command, at sample: Int64? = nil) {
        if case .stopAll = command {
            perform(command)
            return
        }
        guard pendingCount < pendingCapacity else { return }
        sequence += 1
        pending[pendingCount] = Scheduled(command: command, at: max(sample ?? sampleTime, sampleTime), sequence: sequence)
        pendingCount += 1
    }

    /// Renders `count` mono samples, running scheduled commands on the exact sample they are due.
    func render(into output: UnsafeMutablePointer<Float>, count: Int) {
        var done = 0
        while done < count {
            let blockEnd = sampleTime + Int64(count - done)
            var index = -1
            var dueAt = blockEnd
            var dueSequence = Int64.max
            for candidate in 0..<pendingCount {
                let event = pending[candidate]
                guard event.at < blockEnd else { continue }
                if index < 0 || event.at < dueAt || (event.at == dueAt && event.sequence < dueSequence) {
                    index = candidate
                    dueAt = event.at
                    dueSequence = event.sequence
                }
            }
            let until = index >= 0 ? max(dueAt, sampleTime) : blockEnd
            let run = Int(until - sampleTime)
            if run > 0 {
                renderVoices(into: output + done, count: run)
                done += run
                sampleTime += Int64(run)
            }
            if index >= 0 {
                let event = pending[index]
                pendingCount -= 1
                pending[index] = pending[pendingCount]
                perform(event.command)
            }
        }
    }

    static func frequency(midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    // MARK: - Commands

    private func perform(_ command: Command) {
        switch command {
        case let .pluck(id, midi, string, velocity):
            pluck(id: id, midi: midi, string: string ?? -1, velocity: velocity)
        case let .release(id):
            for index in 0..<voiceCount where voices[index].isActive && voices[index].noteID == id {
                damp(index, t60: Self.releaseTime)
            }
        case .stopAll:
            pendingCount = 0
            for index in 0..<voiceCount where voices[index].isActive {
                damp(index, t60: Self.stopTime)
            }
        }
    }

    private func damp(_ index: Int, t60: Double) {
        let gain = Float(Self.loopGain(t60: t60, frequency: voices[index].frequency))
        voices[index].a.targetGain = min(voices[index].a.targetGain, gain)
        voices[index].b.targetGain = min(voices[index].b.targetGain, gain)
        voices[index].isReleased = true
    }

    private func pluck(id: Int, midi: Int, string: Int, velocity: Float) {
        let fs = sampleRate
        let f0 = min(max(Self.frequency(midi: midi), 30), fs / 6)
        let velocity = min(max(velocity, 0.05), 1)

        // A new note on the same string stops the one already ringing there.
        for index in 0..<voiceCount where voices[index].isActive && !voices[index].isReleased {
            let sameString = string >= 0 && voices[index].string == string
            let samePitchNoString = string < 0 && voices[index].string < 0 && voices[index].midi == midi
            if sameString || samePitchNoString { damp(index, t60: Self.restrikeTime) }
        }

        let index = freeVoice()
        voices[index].isActive = true
        voices[index].isReleased = false
        voices[index].noteID = id
        voices[index].midi = midi
        voices[index].string = string
        voices[index].frequency = f0
        voices[index].level = 1
        voices[index].age = 0

        // The A polarization carries the bright attack and fades first; B rings on.
        let longest = Self.sustainTime(frequency: f0)
        let timeA = 0.5 * longest, timeB = longest
        let poleA = Self.pole(frequency: f0, t60Low: timeA, t60High: 0.45, at: 3000, sampleRate: fs)
        let poleB = Self.pole(frequency: f0, t60Low: timeB, t60High: 0.60, at: 3000, sampleRate: fs)
        voices[index].a.tune(frequency: f0, sampleRate: fs, pole: poleA, capacity: maxDelay)
        voices[index].b.tune(frequency: f0 * 1.0004, sampleRate: fs, pole: poleB, capacity: maxDelay)  // ~0.7 cent apart
        let gainA = Float(Self.loopGain(t60: timeA, frequency: f0))
        let gainB = Float(Self.loopGain(t60: timeB, frequency: f0))
        voices[index].a.gain = gainA
        voices[index].a.targetGain = gainA
        voices[index].b.gain = gainB
        voices[index].b.targetGain = gainB
        voices[index].mixA = 0.7
        voices[index].mixB = 0.3

        // The pluck: a zero-mean pulse as wide as the pick's distance from the bridge (about over
        // the soundhole), a little pick noise, then two smoothing poles that open up with force.
        let length = voices[index].a.length
        let width = 0.22 + 0.02 * Double(random.bipolar())
        let edge = min(max(Int((width * Double(length)).rounded()), 1), length - 1)
        let high = Float(length - edge) / Float(length)
        let low = -Float(edge) / Float(length)
        for i in 0..<length {
            scratch[i] = (i < edge ? high : low) + 0.12 * random.bipolar()
        }
        let cutoff = 1500 + 3500 * Double(velocity * velocity)
        let k = Float(exp(-2 * Double.pi * cutoff / fs))
        for _ in 0..<2 {
            var state: Float = 0
            for pass in 0..<2 {    // the second pass starts from the steady state around the loop
                for i in 0..<length {
                    state = (1 - k) * scratch[i] + k * state
                    if pass == 1 { scratch[i] = state }
                }
            }
        }
        var mean: Double = 0
        for i in 0..<length { mean += Double(scratch[i]) }
        mean /= Double(length)
        var energy: Double = 0
        for i in 0..<length {
            scratch[i] -= Float(mean)
            energy += Double(scratch[i]) * Double(scratch[i])
        }
        let rms = (energy / Double(length)).squareRoot()
        let amplitude = Float((0.22 + 0.78 * Double(velocity)) / (rms > 1e-9 ? rms : 1))
        for i in 0..<length { voices[index].a.line[i] = scratch[i] * amplitude }
        let lengthB = voices[index].b.length
        for i in 0..<lengthB { voices[index].b.line[i] = scratch[i % length] * amplitude }
    }

    private func freeVoice() -> Int {
        var quietest = 0
        for index in 0..<voiceCount {
            if !voices[index].isActive { return index }
            if voices[index].level < voices[quietest].level { quietest = index }
        }
        return quietest
    }

    // MARK: - Rendering

    /// Works on local copies of the state, one voice at a time. They can stay in registers for the
    /// whole block, where going back to memory for every sample would cost several times as much
    /// processor time (and battery) for the same sound.
    private func renderVoices(into output: UnsafeMutablePointer<Float>, count: Int) {
        let maxAge = Int(sampleRate * 30)
        output.update(repeating: 0, count: count)
        for index in 0..<voiceCount where voices[index].isActive {
            var voice = voices[index]
            voice.add(to: output, count: count, glide: glide, follow: follow, maxAge: maxAge)
            voices[index] = voice
        }

        var body = self.body
        var tail = self.tail
        for frame in 0..<count {
            var y = body.tick(output[frame]) * master
            let magnitude = abs(y)
            tail = magnitude > tail ? magnitude : tail * follow
            if magnitude > 0.8 {   // soft ceiling for big chords
                let over = Double((magnitude - 0.8) / 0.2)
                y = (0.8 + 0.2 * Float(tanh(over))) * (y < 0 ? -1 : 1)
            }
            output[frame] = y
        }
        self.body = body
        self.tail = tail
    }

    // MARK: - String design

    /// T60 in seconds of the longest-ringing part of a plain pluck. Lower strings ring longer.
    static func sustainTime(frequency: Double) -> Double {
        min(max(14 * pow(82.41 / frequency, 0.75), 2.5), 15)
    }

    /// Loop gain per period that makes a note fade by 60 dB in `t60` seconds.
    static func loopGain(t60: Double, frequency: Double) -> Double {
        pow(10, -3 / (max(t60, 0.001) * frequency))
    }

    /// One-pole loop lowpass so that the fundamental fades in `t60Low` seconds and partials near
    /// `hz` fade in `t60High` seconds.
    static func pole(frequency: Double, t60Low: Double, t60High: Double, at hz: Double, sampleRate: Double) -> Double {
        guard t60High < t60Low else { return 0 }
        let r = pow(10, -3 / frequency * (1 / t60High - 1 / t60Low))
        let c = cos(2 * Double.pi * hz / sampleRate)
        let r2 = r * r
        let a = 1 - r2 * c, b = 1 - r2
        let p = (a - max(a * a - b * b, 0).squareRoot()) / b
        return min(max(p, 0), 0.95)
    }

    /// Phase delay in samples of the allpass (c + z⁻¹) / (1 + c z⁻¹) at `w` radians per sample.
    static func allpassDelay(_ c: Double, _ w: Double) -> Double {
        var phase = atan2(-sin(w), c + cos(w)) - atan2(-c * sin(w), 1 + c * cos(w))
        while phase > 0 { phase -= 2 * Double.pi }
        return -phase / w
    }

    // MARK: - Parts

    private struct Scheduled {
        var command: Command
        var at: Int64
        var sequence: Int64
    }

    /// One direction of vibration: a delay line closed by a lowpass (losses) and an allpass
    /// (the fraction of a sample that integer delays can't reach).
    private struct Loop {
        let line: UnsafeMutablePointer<Float>
        var length = 2
        var position = 0
        var gain: Float = 0
        var targetGain: Float = 0
        var pole: Float = 0
        var lowpass: Float = 0
        var allpass: Float = 0
        var allpassIn: Float = 0
        var allpassOut: Float = 0

        init(line: UnsafeMutablePointer<Float>) { self.line = line }

        @inline(__always)
        mutating func tick(glide: Float) -> Float {
            let x = line[position]
            gain += (targetGain - gain) * glide
            lowpass = (1 - pole) * x + pole * lowpass
            let v = gain * lowpass
            let a = allpass * v + allpassIn - allpass * allpassOut
            allpassIn = v
            allpassOut = a
            line[position] = a
            position += 1
            if position >= length { position = 0 }
            return x
        }

        /// Sets the length and filters so the whole loop is one period of `frequency` long.
        mutating func tune(frequency: Double, sampleRate: Double, pole p: Double, capacity: Int) {
            let w = 2 * Double.pi * frequency / sampleRate
            let total = sampleRate / frequency
            let lowpassDelay = atan2(p * sin(w), 1 - p * cos(w)) / w
            let whole = min(max(Int((total - lowpassDelay - 0.1).rounded(.down)), 2), capacity)
            let wanted = total - lowpassDelay - Double(whole)   // 0.1 ..< 1.1 samples
            var fraction = wanted
            var c = (1 - fraction) / (1 + fraction)
            for _ in 0..<4 {   // exact at the note's frequency, not just at DC
                fraction += wanted - GuitarSynth.allpassDelay(c, w)
                c = (1 - fraction) / (1 + fraction)
            }
            length = whole
            position = 0
            pole = Float(p)
            allpass = Float(c)
            lowpass = 0
            allpassIn = 0
            allpassOut = 0
        }
    }

    private struct Voice {
        var a: Loop
        var b: Loop
        var isActive = false
        var isReleased = false
        var noteID = 0
        var midi = 0
        var string = -1
        var frequency: Double = 110
        var mixA: Float = 0.7
        var mixB: Float = 0.3
        var level: Float = 0
        var age = 0

        init(a: Loop, b: Loop) {
            self.a = a
            self.b = b
        }

        /// Adds the voice's next `count` samples to `output`, or fewer if it fades out on the way.
        @inline(__always)
        mutating func add(to output: UnsafeMutablePointer<Float>, count: Int, glide: Float, follow: Float, maxAge: Int) {
            for frame in 0..<count {
                let x = mixA * a.tick(glide: glide) + mixB * b.tick(glide: glide)
                output[frame] += x
                let magnitude = abs(x)
                level = magnitude > level ? magnitude : level * follow
                age += 1
                if (level < 0.00012 && age > 2 * a.length) || age > maxAge {
                    isActive = false
                    return
                }
            }
        }
    }

    private struct Biquad {
        var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
        var z1: Float = 0, z2: Float = 0

        @inline(__always)
        mutating func tick(_ x: Float) -> Float {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }

        init(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
            self.b0 = Float(b0 / a0)
            self.b1 = Float(b1 / a0)
            self.b2 = Float(b2 / a0)
            self.a1 = Float(a1 / a0)
            self.a2 = Float(a2 / a0)
        }

        // Robert Bristow-Johnson's audio EQ cookbook.
        static func highpass(_ hz: Double, q: Double, sampleRate: Double) -> Biquad {
            let w = 2 * Double.pi * hz / sampleRate, alpha = sin(w) / (2 * q), c = cos(w)
            return Biquad(b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
        }

        static func lowpass(_ hz: Double, q: Double, sampleRate: Double) -> Biquad {
            let w = 2 * Double.pi * hz / sampleRate, alpha = sin(w) / (2 * q), c = cos(w)
            return Biquad(b0: (1 - c) / 2, b1: 1 - c, b2: (1 - c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
        }

        /// Peak gain 0 dB.
        static func bandpass(_ hz: Double, q: Double, sampleRate: Double) -> Biquad {
            let w = 2 * Double.pi * hz / sampleRate, alpha = sin(w) / (2 * q), c = cos(w)
            return Biquad(b0: alpha, b1: 0, b2: -alpha, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
        }

        static func peak(_ hz: Double, q: Double, decibels: Double, sampleRate: Double) -> Biquad {
            let a = pow(10, decibels / 40), w = 2 * Double.pi * hz / sampleRate, alpha = sin(w) / (2 * q), c = cos(w)
            return Biquad(b0: 1 + alpha * a, b1: -2 * c, b2: 1 - alpha * a, a0: 1 + alpha / a, a1: -2 * c, a2: 1 - alpha / a)
        }
    }

    /// A small acoustic-guitar body: the air and top-plate resonances that make it sound wooden,
    /// a touch of presence, no rumble and no fizz.
    private struct Body {
        var highpass: Biquad
        var air: Biquad
        var top: Biquad
        var second: Biquad
        var presence: Biquad
        var lowpass: Biquad
        let dcCoefficient: Float
        var dcIn: Float = 0
        var dcOut: Float = 0

        init(sampleRate fs: Double) {
            highpass = .highpass(60, q: 0.7, sampleRate: fs)
            air = .bandpass(102, q: 9, sampleRate: fs)
            top = .bandpass(205, q: 8, sampleRate: fs)
            second = .bandpass(420, q: 6, sampleRate: fs)
            presence = .peak(2800, q: 0.9, decibels: 1.5, sampleRate: fs)
            lowpass = .lowpass(9000, q: 0.6, sampleRate: fs)
            dcCoefficient = Float(exp(-2 * Double.pi * 18 / fs))
        }

        @inline(__always)
        mutating func tick(_ x: Float) -> Float {
            let d = x - dcIn + dcCoefficient * dcOut   // DC blocker
            dcIn = x
            dcOut = d
            let y = highpass.tick(d)
            var s = y + 0.9 * air.tick(y)
            s += 0.7 * top.tick(y)
            s += 0.35 * second.tick(y)
            return lowpass.tick(presence.tick(s))
        }
    }

    /// xorshift64*: fast, allocation-free and repeatable for tests.
    private struct Random {
        var state: UInt64

        mutating func next() -> UInt32 {
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            return UInt32(truncatingIfNeeded: (state &* 2_685_821_657_736_338_717) >> 32)
        }

        /// Uniform in -1 ..< 1.
        mutating func bipolar() -> Float {
            Float(next() >> 8) * (2 / 16_777_216) - 1
        }
    }
}

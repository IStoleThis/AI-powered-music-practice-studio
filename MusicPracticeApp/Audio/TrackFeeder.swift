import AVFoundation
import Foundation

/// Reads the tracks of a song a little ahead of the sound and hands them to the `TrackMixer`, on a thread
/// of its own.
final class TrackFeeder: @unchecked Sendable {
    /// What the mixer works with. The separated tracks are in this format already.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    /// For the audio thread.
    let mixer: OpaquePointer
    /// These play what leaves the mixer through outlets 1 and 2 at other speeds.
    let stretchers: [OpaquePointer]

    /// Frames read at a time.
    fileprivate static let piece = 4096
    /// Frames a run needs before it can start: a fifth of a second.
    private static let headStart = 8192
    /// The mixer holds 0.75 seconds. Looking after it this often leaves plenty of time to spare.
    private static let interval = 0.2

    /// A run that is being read for.
    private struct Feed {
        let run: Int32
        /// Where in the song it starts, in frames.
        let first: Int64
    }

    private let queue = DispatchQueue(label: "TrackFeeder", qos: .userInitiated)
    // Only touched on the queue:
    private var files: [TrackFile] = []
    /// What is heard, and what comes next until it takes over.
    private var feeds: [Feed] = []
    /// Goes up with every run, so that reading starts over.
    private var turn = 0
    private var timer: DispatchSourceTimer?
    private let left = UnsafeMutablePointer<Float>.allocate(capacity: TrackFeeder.piece)
    private let right = UnsafeMutablePointer<Float>.allocate(capacity: TrackFeeder.piece)

    init() {
        guard let mixer = track_mixer_create(Self.format.sampleRate) else { fatalError("Out of memory") }
        self.mixer = mixer
        stretchers = [1, 2].compactMap { track_stretcher_create(mixer, $0, Self.format.sampleRate) }
        left.initialize(repeating: 0, count: Self.piece)
        right.initialize(repeating: 0, count: Self.piece)
    }

    deinit {
        timer?.cancel()
        for stretcher in stretchers { track_stretcher_destroy(stretcher) }
        track_mixer_destroy(mixer)
        left.deallocate()
        right.deallocate()
    }

    /// Opens the files that play together, in place of the ones before. Returns the length of the longest.
    func load(_ urls: [URL]) throws -> TimeInterval {
        try queue.sync {
            finish()
            files = []
            track_mixer_set_tracks(mixer, 0)
            let opened = try urls.map(TrackFile.init)
            guard track_mixer_set_tracks(mixer, Int32(opened.count)) else {
                throw NSError(domain: "MusicPractice", code: 9,
                              userInfo: [NSLocalizedDescriptionKey: "There isn't enough memory to play these tracks."])
            }
            files = opened
            return opened.map(\.duration).max() ?? 0
        }
    }

    /// Reads the start of what plays from song position `time` on, and returns the run it is in, for `play`.
    /// The first time after loading a song this can take a moment.
    func prepare(from time: TimeInterval) -> Int32? {
        queue.sync {
            var run = track_mixer_new_run(mixer), patience = 20
            while run < 0, patience > 0 {
                // After many jumps in a row. The audio thread lets go of the old ones within a moment...
                Thread.sleep(forTimeInterval: 0.003)
                run = track_mixer_new_run(mixer)
                patience -= 1
            }
            if run < 0 {
                // ...unless it stands still.
                track_mixer_reset(mixer)
                run = track_mixer_new_run(mixer)
            }
            guard run >= 0 else { return nil }
            let feed = Feed(run: run, first: Int64((max(0, time) * Self.format.sampleRate).rounded()))
            feeds.removeAll { $0.run == run }
            feeds.append(feed)
            for _ in 0..<(Self.headStart / Self.piece) { readPiece(for: feed) }
            return run
        }
    }

    /// The time-pitch unit comes with iOS, so this has always been true.
    var canChangeSpeed: Bool { stretchers.count == 2 }

    /// Lets the stretcher at an outlet (1 or 2) begin anew at a speed.
    func setSpeed(_ speed: Double, ofOutlet outlet: Int) { track_stretcher_set_speed(stretchers[outlet - 1], speed) }

    /// Lets what `prepare` has read leave through an outlet at `moment` on the host clock. What plays goes on
    /// until then.
    func play(_ run: Int32, at moment: TimeInterval, outlet: Int) {
        track_mixer_start(mixer, Int32(outlet), run, moment)
        queue.async { [weak self] in self?.keepReading() }
    }

    /// Ends what leaves through an outlet, at `moment`.
    func end(outlet: Int, at moment: TimeInterval) { track_mixer_end(mixer, Int32(outlet), moment) }

    /// Fades out everywhere, now.
    func stop() {
        track_mixer_stop(mixer)
        queue.async { [weak self] in self?.finish() }
    }

    /// Forgets everything, for when the audio engine starts again after standing still.
    func reset() {
        queue.sync {
            finish()
            track_mixer_reset(mixer)
        }
    }

    func setGain(_ gain: Float, ofTrack index: Int) { track_mixer_set_gain(mixer, Int32(index), gain) }

    // MARK: - On the queue

    private func finish() {
        feeds = []
        turn += 1
        timer?.cancel()
        timer = nil
    }

    private func keepReading() {
        turn += 1
        readOn(turn)
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .milliseconds(40))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.readOn(self.turn)
        }
        timer.resume()
        self.timer = timer
    }

    /// Reads until there is no room left, piece by piece, so that a jump never has to wait for more than one.
    /// What comes next goes first: what is heard still has some in store.
    private func readOn(_ turn: Int) {
        guard turn == self.turn else { return }
        feeds.removeAll { !track_mixer_is_in_use(mixer, $0.run) }
        for feed in feeds.reversed() {
            guard readPiece(for: feed) else { continue }
            queue.async { [weak self] in self?.readOn(turn) }
            return
        }
    }

    /// Reads a piece of every track. False when there is no room for it.
    @discardableResult
    private func readPiece(for feed: Feed) -> Bool {
        var from: Int64 = 0
        guard track_mixer_room(mixer, feed.run, &from) >= Int32(Self.piece) else { return false }
        for (index, file) in files.enumerated() {
            file.read(from: feed.first + from, count: Self.piece, left: left, right: right)
            track_mixer_write(mixer, feed.run, Int32(index), from, left, right, Int32(Self.piece))
        }
        track_mixer_commit(mixer, feed.run, from + Int64(Self.piece))
        return true
    }
}

/// The file of one track, read from any place as 44.1 kHz stereo.
private final class TrackFile {
    let duration: TimeInterval

    private let file: AVAudioFile
    /// As it is in the file.
    private let buffer: AVAudioPCMBuffer
    /// For files with another sample rate: turns `buffer` into `converted`.
    private let converter: AVAudioConverter?
    private let converted: AVAudioPCMBuffer?
    /// After a jump the converter needs a run-up, or it would click. This is where that goes.
    private let runUp: AVAudioPCMBuffer?
    /// The frame that reading goes on with, when it goes on.
    private var next: Int64 = -1

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
        let format = file.processingFormat, rate = TrackFeeder.format.sampleRate
        let failure = NSError(domain: "MusicPractice", code: 10,
                              userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) can't be played."])
        let piece = AVAudioFrameCount(TrackFeeder.piece)
        guard format.sampleRate > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: piece) else { throw failure }
        self.buffer = buffer
        duration = Double(file.length) / format.sampleRate
        if format.sampleRate == rate {
            converter = nil
            converted = nil
            runUp = nil
        } else {
            // The converter fills the whole buffer, so that has to be as long as what is read at a time.
            guard let same = format.channelLayout.map({ AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: $0) })
                    ?? AVAudioFormat(standardFormatWithSampleRate: rate, channels: format.channelCount),
                  let converter = AVAudioConverter(from: format, to: same),
                  let converted = AVAudioPCMBuffer(pcmFormat: same, frameCapacity: piece),
                  let runUp = AVAudioPCMBuffer(pcmFormat: same, frameCapacity: 512) else { throw failure }
            self.converter = converter
            self.converted = converted
            self.runUp = runUp
        }
    }

    /// Fills `left` and `right` with the next `count` frames (a piece, or less), silent after the end of the file.
    func read(from frame: Int64, count: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        left.update(repeating: 0, count: count)
        right.update(repeating: 0, count: count)
        if let converter, let converted {
            readConverted(from: frame, with: converter, into: converted)
            copy(converted, to: left, right, room: count)
            return
        }
        guard frame >= 0, frame < file.length else { return }
        if file.framePosition != frame { file.framePosition = frame }
        var done = 0
        while done < count, file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: AVAudioFrameCount(min(count - done, Int(buffer.frameCapacity)))) } catch { return }
            guard buffer.frameLength > 0 else { return }
            done += copy(buffer, to: left + done, right + done, room: count - done)
        }
    }

    private func readConverted(from frame: Int64, with converter: AVAudioConverter, into converted: AVAudioPCMBuffer) {
        if frame != next {
            converter.reset()
            let start = Int64(runUp?.frameCapacity ?? 0), hasRunUp = frame >= start
            let place = Double(hasRunUp ? frame - start : frame) * file.processingFormat.sampleRate / converter.outputFormat.sampleRate
            file.framePosition = min(max(0, AVAudioFramePosition(place.rounded())), file.length)
            if hasRunUp, let runUp { convert(with: converter, into: runUp) }
        }
        next = frame + Int64(converted.frameCapacity)
        convert(with: converter, into: converted)
    }

    /// Fills the whole buffer, or less at the end of the file.
    private func convert(with converter: AVAudioConverter, into output: AVAudioPCMBuffer) {
        output.frameLength = 0
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { [file, buffer] wanted, status in
            guard file.framePosition < file.length,
                  (try? file.read(into: buffer, frameCount: min(wanted, buffer.frameCapacity))) != nil,
                  buffer.frameLength > 0 else {
                status.pointee = .endOfStream
                return nil
            }
            status.pointee = .haveData
            return buffer
        }
        if status == .error { output.frameLength = 0 }
    }

    /// Mono goes to both sides; of more than two channels the first two are heard.
    @discardableResult
    private func copy(_ buffer: AVAudioPCMBuffer, to left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
                      room: Int) -> Int {
        guard let channels = buffer.floatChannelData else { return 0 }
        let count = min(room, Int(buffer.frameLength))
        left.update(from: channels[0], count: count)
        right.update(from: channels[buffer.format.channelCount > 1 ? 1 : 0], count: count)
        return count
    }
}

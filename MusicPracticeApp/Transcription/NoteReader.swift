import Foundation

/// Reads the notes of a guitar recording, and how they are played, from what the note model hears.
///
/// The model alone proposes far too much: it hears overtones as notes, starts a ringing note again
/// and again, and cuts bends and vibrato into semitones. So every proposal is judged by what the
/// model and the recording say around it, and what isn't a new note is handed to the note it belongs
/// to. The pitch picture then shows bends, releases, vibrato and slides, and the sound of the attack
/// tells a hammer-on or pull-off from a picked note and a palm mute from an open string.
enum NoteReader {
    /// How a note starts.
    enum Beginning: Equatable, Sendable { case picked, hammered, pulled, slid }

    /// A note being read.
    final class Note: StruckNote {
        var midi: Int
        var startFrame: Int
        var endFrame: Int
        var start: Double
        var end: Double
        var amplitude: Double
        /// How sure the judge is that this is a note, 0...1.
        var certainty: Double
        var beginning = Beginning.picked
        var gesture = PitchGesture()
        var isMuted = false
        /// Added to complete a chord; nothing was noticed on this string.
        var isFilledIn = false

        // While reading:
        fileprivate var row = JudgeRow()
        /// What sounds of it last, when it glides: the pitch, and until when.
        fileprivate var currentPitch: Int
        fileprivate var partsEnd = 0.0
        fileprivate var partFrames: [Int] = []
        fileprivate var source: Int?

        init(midi: Int, startFrame: Int, endFrame: Int, amplitude: Double, certainty: Double = 0) {
            self.midi = midi
            self.startFrame = startFrame
            self.endFrame = endFrame
            start = BasicPitch.frameTime(startFrame)
            end = BasicPitch.frameTime(endFrame)
            self.amplitude = amplitude
            self.certainty = certainty
            currentPitch = midi
        }

        var isPicked: Bool { beginning == .picked }

        /// The names `score.js` knows for the way it is played.
        var technique: [String] {
            var names: [String] = []
            switch beginning {
            case .picked: break
            case .hammered, .pulled: names.append("legato")
            case .slid: names.append("slide")
            }
            if gesture.bend > 0 {
                let released = gesture.isReleased ? "Release" : ""
                names.append((gesture.bend == 1 ? "halfBend" : gesture.bend == 2 ? "bend" : "wideBend") + released)
            } else if gesture.preBend > 0 {
                names.append(gesture.preBend == 1 ? "halfPreBendRelease" : "preBendRelease")
            }
            if gesture.hasVibrato { names.append("vibrato") }
            if isMuted { names.append("palmMute") }
            return names
        }
    }

    /// What the note model says about a recording: `Activations` with the pitch contour.
    struct Hearing {
        let notes: [Float]
        let onsets: [Float]
        let pitch: PitchPicture
        let frameCount: Int

        init(_ activations: TranscriptionPipeline.Activations) {
            notes = activations.notes
            onsets = activations.onsets
            frameCount = activations.frameCount
            pitch = PitchPicture(values: activations.contour, frameCount: activations.frameCount)
        }

        private static let pitches = BasicPitch.pitchCount

        /// Mean activation of a pitch between two frames around another one.
        func mean(_ midi: Int, _ frame: Int, _ from: Int, _ to: Int) -> Double {
            let key = midi - BasicPitch.lowestMIDI, a = max(0, frame + from), b = min(frameCount, frame + to)
            guard key >= 0, key < Self.pitches, a < b else { return 0 }
            var sum = 0.0
            for t in a..<b { sum += Double(notes[t * Self.pitches + key]) }
            return sum / Double(b - a)
        }

        /// The strongest sign that a pitch starts close to a frame.
        func onset(_ midi: Int, _ frame: Int) -> Double {
            let key = midi - BasicPitch.lowestMIDI, a = max(0, frame - 2), b = min(frameCount, frame + 3)
            guard key >= 0, key < Self.pitches, a < b else { return 0 }
            var peak: Float = 0
            for t in a..<b { peak = max(peak, onsets[t * Self.pitches + key]) }
            return Double(peak)
        }

        /// Mean strength of a pitch in the pitch picture.
        func contour(_ midi: Int, _ frame: Int, _ from: Int, _ to: Int) -> Double {
            let a = max(0, frame + from), b = min(frameCount, frame + to)
            guard a < b else { return 0 }
            var sum = 0.0
            for t in a..<b { sum += pitch.strength(of: midi, frame: t) }
            return sum / Double(b - a)
        }
    }

    /// Intervals from a note to its own loudest overtones.
    static let overtones = [12, 19, 24, 28, 31]
    private static let enough = 0.4

    // MARK: - Reading

    /// The notes in a recording, sorted by start and pitch. `proposals` also returns everything the
    /// model proposed, with how sure the judge is; `StrumShapes` looks for missing strings there.
    static func read(_ hearing: Hearing, samples: [Float]) -> (notes: [Note], proposals: [Note]) {
        let proposals = BasicPitch.proposals(frames: hearing.notes, onsets: hearing.onsets,
                                             frameCount: hearing.frameCount, options: .wide)
            .map { Note(midi: $0.midi, startFrame: $0.start, endFrame: $0.end, amplitude: $0.amplitude) }
        guard !proposals.isEmpty else { return ([], []) }
        // Reading joins notes and moves their ends; the proposals stay as they were.
        let untouched = { proposals.map { Note(midi: $0.midi, startFrame: $0.startFrame, endFrame: $0.endFrame,
                                               amplitude: $0.amplitude, certainty: $0.certainty) } }
        let sound = SoundPicture(samples: samples)
        judge(proposals, hearing, sound)
        let original = untouched()

        var kept: [Note] = [], rest: [Note] = []
        for note in proposals {
            let isNote = note.certainty >= enough && !swingsOn(note, among: proposals)
            if isNote { kept.append(note) } else { rest.append(note) }
        }
        kept = attach(rest, to: kept, hearing)
        let live = findBeginnings(kept, hearing, sound)
        readGestures(kept, live: live, hearing)
        let notes = live.map { kept[$0] }
        findMutes(notes, hearing, sound)
        return (notes.sorted { $0.start != $1.start ? $0.start < $1.start : $0.midi < $1.midi }, original)
    }

    // MARK: - Is it a note?

    /// What the judge looks at, besides what `SoundPicture` measures.
    fileprivate struct JudgeRow {
        var attack = SoundPicture.Attack()
        /// Frames a smooth line of pitch leads into the start, and how far away it comes from.
        var leadLength = 0
        var leadDistance = 0.0
    }

    private static func judge(_ notes: [Note], _ hearing: Hearing, _ sound: SoundPicture) {
        var lastStart: [Int: Double] = [:]
        var rows: [[Double]] = [], onsets: [Double] = []
        for note in notes {
            let midi = note.midi, f = note.startFrame
            let attack = sound.attack(at: note.start)
            let onset = hearing.onset(midi, f)
            let onsetNear = max(hearing.onset(midi - 1, f), hearing.onset(midi + 1, f))
            let onsetBelow = overtones.map { hearing.onset(midi - $0, f) }.max()!
            let before = hearing.mean(midi, f, -7, -2), after = hearing.mean(midi, f, 2, 9)
            let nearBefore = [-2, -1, 1, 2].map { hearing.mean(midi + $0, f, -7, -1) }.max()!
            let nearAfter = max(hearing.mean(midi - 1, f, 2, 9), hearing.mean(midi + 1, f, 2, 9))
            let below = overtones.map { hearing.mean(midi - $0, f, 2, 9) }.max()!
            let above = max(hearing.mean(midi + 12, f, 2, 9), hearing.mean(midi + 19, f, 2, 9))
            let lead = hearing.pitch.leading(to: f + 1, midi: midi, notBefore: f - 12)
            let leadDistance = lead.first { !$0.isNaN }.map { abs($0 - Double(midi)) } ?? 0
            let sinceLast = lastStart[midi].map { min(1.5, note.start - $0) } ?? 1.5
            lastStart[midi] = note.start
            note.row = JudgeRow(attack: attack, leadLength: lead.count, leadDistance: leadDistance)
            onsets.append(onset)
            let length = min(note.end - note.start, 1.5), contour = hearing.contour(midi, f, 2, 9)
            let level = sound.harmonics(of: midi, at: attack.frame + 7)
            let row: [Double] = [onset, onsetNear, onsetBelow, before, after, nearBefore, nearAfter, above, length,
                                 leadDistance, contour, sinceLast, attack.rise, attack.relativeRise, level, attack.bandDip,
                                 after - below, onset - onsetBelow, after - before, Double(midi)]
            rows.append(row)
        }
        // What starts and sounds together with it. Notes are sorted by start.
        let longest = notes.map { $0.end - $0.start }.max() ?? 0
        for (i, note) in notes.enumerated() {
            var together = 0, strong = 0, topOnset = 0.0, loudest = 0.0
            var j = i
            while j > 0 && notes[j - 1].start > note.start - longest - 0.05 { j -= 1 }
            while j < notes.count && notes[j].start < note.start + 0.05 {
                let other = notes[j]
                let startsWithIt = abs(other.start - note.start) < 0.05
                if startsWithIt {
                    together += 1
                    if other.amplitude > 0.5 { strong += 1 }
                    topOnset = max(topOnset, onsets[j])
                }
                if startsWithIt || (other.start < note.start + 0.03 && other.end > note.start + 0.03) {
                    loudest = max(loudest, other.amplitude)
                }
                j += 1
            }
            rows[i] += [Double(together), topOnset - onsets[i], Double(strong), loudest - note.amplitude]
            note.certainty = TrainedTrees.noteJudge.probability(rows[i])
        }
    }

    /// Nothing was struck and the pitch swings in from somewhere near: the note that is sounding goes on.
    private static func swingsOn(_ note: Note, among all: [Note]) -> Bool {
        let row = note.row
        guard row.attack.quietest < 1.5, row.attack.louder < 2.5, row.attack.rise < 7,
              row.leadLength >= 5, row.leadDistance >= 0.3 else { return false }
        return all.contains {
            $0 !== note && $0.start < note.start - 0.04 && note.start <= $0.end + 0.13 && abs($0.midi - note.midi) <= 2
        }
    }

    /// Hands what isn't a note to the note it carries on. Strong sounds that no note explains become
    /// notes after all.
    private static func attach(_ rest: [Note], to notes: [Note], _ hearing: Hearing) -> [Note] {
        var kept = notes, left: [Note] = []
        for part in rest {
            var owner: Note?
            for note in kept where note.midi == part.midi && note.start < part.start && part.start <= note.end + 0.10 {
                if owner == nil || note.start > owner!.start { owner = note }
            }
            if owner == nil {
                // A longer gap is fine when the pitch plainly goes on through it.
                var last: Note?
                for note in kept where note.midi == part.midi && note.end < part.start && part.start <= note.end + 0.6
                    && part.startFrame - note.endFrame < 50 {
                    if last == nil || note.end > last!.end { last = note }
                }
                if let last {
                    let way = hearing.pitch.leading(to: part.startFrame + 1, midi: part.midi, notBefore: last.endFrame - 1)
                    let heard = way.filter { !$0.isNaN }
                    if way.count >= part.startFrame - last.endFrame, !heard.isEmpty,
                       heard.allSatisfy({ abs($0 - Double(part.midi)) < 0.45 }) { owner = last }
                }
            }
            if let owner {
                owner.end = max(owner.end, part.end)
                owner.endFrame = max(owner.endFrame, part.endFrame)
                owner.currentPitch = part.midi
                continue
            }
            // One to three semitones away: a bend, a slide or vibrato on its way.
            for note in kept where (1...3).contains(abs(note.currentPitch - part.midi))
                && note.start < part.start && part.start <= max(note.end, note.partsEnd) + 0.06 {
                if let best = owner {
                    let isLater = note.start > best.start
                        || (note.start == best.start && abs(note.midi - part.midi) < abs(best.midi - part.midi))
                    if isLater { owner = note }
                } else {
                    owner = note
                }
            }
            if let owner { owner.take(part) } else { left.append(part) }
        }

        // What is left over, joined where one runs into the next.
        var groups: [[Note]] = []
        for part in left where part.amplitude >= 0.42 {
            if let index = groups.firstIndex(where: { group in
                let last = group[group.count - 1]
                return abs(last.midi - part.midi) <= 2 && last.start < part.start && part.start <= last.end + 0.05
            }) {
                groups[index].append(part)
            } else {
                groups.append([part])
            }
        }
        for group in groups {
            let first = group[0], start = first.start, end = group.map(\.end).max()!
            guard end - start >= 0.12, group.contains(where: { $0.amplitude >= 0.55 }),
                  group.contains(where: { $0.certainty >= 0.05 }) else { continue }
            var covered = 0.0
            for note in kept {
                let distance = first.midi - note.midi
                guard abs(distance) <= 3 || overtones.contains(distance) || distance == -12 else { continue }
                covered += max(0, min(end, max(note.end, note.partsEnd)) - max(start, note.start))
            }
            guard covered <= 0.3 * (end - start) else { continue }
            for part in group.dropFirst() {
                if part.midi == first.midi {
                    first.end = max(first.end, part.end)
                    first.endFrame = max(first.endFrame, part.endFrame)
                } else {
                    first.partFrames.append(part.endFrame)
                    first.partsEnd = max(first.partsEnd, part.end)
                }
            }
            kept.append(first)
        }
        return kept
    }

    // MARK: - How does it begin?

    /// Finds hammer-ons, pull-offs and slides, and joins notes that are only the far end of a bend.
    /// Returns the notes that remain, in order of time.
    private static func findBeginnings(_ notes: [Note], _ hearing: Hearing, _ sound: SoundPicture) -> [Int] {
        let order = notes.indices.sorted { notes[$0].start != notes[$1].start ? notes[$0].start < notes[$1].start : $0 < $1 }
        var joined: [Int: Int] = [:]
        func current(_ index: Int) -> Int {
            var index = index
            while let next = joined[index] { index = next }
            return index
        }

        for (place, i) in order.enumerated() {
            let note = notes[i], f = note.startFrame
            // The note it may come from: close in pitch, sounding up to here, not long ago.
            var source: Int?, lowest = Double.infinity
            for j in order[..<place] {
                let other = notes[j], distance = abs(other.midi - note.midi)
                guard (1...12).contains(distance), other.start < note.start - 0.045, other.end >= note.start - 0.13 else { continue }
                let cost = Double(distance) + 40 * max(0, note.start - other.end - 0.03) + 0.6 * min(2, note.start - other.start)
                if cost < lowest {
                    lowest = cost
                    source = j
                }
            }
            guard let source else { continue }

            let old = notes[source].midi, distance = note.midi - old
            let attack = sound.attack(at: BasicPitch.frameTime(f))
            let passage = hearing.pitch.passage(around: f, from: old, to: note.midi)
            let isAlone = !order.contains { $0 != i && abs(notes[$0].start - note.start) < 0.05 }
            let size = Double(abs(distance)), direction = distance > 0 ? 1.0 : -1.0
            let oldBefore = hearing.mean(old, f, -7, -2), newBefore = hearing.mean(note.midi, f, -9, -4)
            let since = min(1.5, note.start - notes[source].start), alone = isAlone ? 1.0 : 0.0
            let row: [Double] = [hearing.onset(note.midi, f), attack.rise, attack.relativeRise, attack.louder, attack.dip,
                                 attack.highDecay, attack.highs, Double(note.midi), attack.quietest, attack.bandDip,
                                 size, direction, Double(passage.between), Double(passage.crossing), passage.jump,
                                 passage.jump * size, oldBefore, newBefore, hearing.contour(note.midi, f, 3, 9), since, alone]
            let answer = TrainedTrees.noteStarts.probabilities(row)
            // 0 picked, 1 hammered or pulled, 2 slid, 3 no new note at all.
            let best = answer.indices.max { answer[$0] < answer[$1] }!
            let from = current(source)
            guard from != i else { continue }
            if best == 3 && answer[3] >= 0.5 {
                joined[i] = from
                notes[from].end = max(notes[from].end, note.end)
                notes[from].endFrame = max(notes[from].endFrame, note.endFrame)
                notes[from].partFrames.append(note.endFrame)
                notes[from].partsEnd = max(notes[from].partsEnd, note.partsEnd)
            } else if best == 1 && answer[1] >= 0.55 && abs(note.midi - notes[from].midi) <= 7 {
                note.beginning = note.midi > notes[from].midi ? .hammered : .pulled
                note.source = from
            } else if best == 2 && answer[2] >= 0.45 {
                note.beginning = .slid
                note.source = from
            }
        }
        return order.filter { joined[$0] == nil }
    }

    // MARK: - What happens while it sounds?

    private static func readGestures(_ notes: [Note], live: [Int], _ hearing: Hearing) {
        // The frames as they are before any of them moves.
        let starts = live.map { (index: $0, note: notes[$0], frame: notes[$0].startFrame, time: notes[$0].start,
                                 midi: notes[$0].midi) }
        for (place, item) in starts.enumerated() {
            let (index, note, frame, time, midi) = item
            let furthest = max(note.endFrame, note.partFrames.max() ?? 0)
            var limit = furthest + 2, earliest = frame - 16, crowd = 0
            for (otherPlace, other) in starts.enumerated() where otherPlace != place {
                let follows = other.note.source == index
                if other.time > time + 0.05 && (abs(other.midi - midi) <= 3 || follows) { limit = min(limit, other.frame - 1) }
                if other.time < time - 0.02 && abs(other.midi - midi) <= 4 { earliest = max(earliest, min(other.note.endFrame, frame)) }
                if other.time < time + 0.06 && other.note.end > time + 0.06 && !follows { crowd += 1 }
            }
            var path = hearing.pitch.follow(from: frame + 1, midi: midi, until: max(limit, frame + 4))
            var startFrame = frame
            if note.beginning == .picked && !path.isEmpty {
                // A bend can start so softly that the model only noticed where it went.
                let lead = hearing.pitch.entry(to: frame, midi: midi, notBefore: earliest)
                let heard = lead.filter { !$0.isNaN }, first = path.prefix(4).filter { !$0.isNaN }
                let here = first.isEmpty ? Double(midi) : SoundPicture.median(Array(first))
                if heard.count >= 3, (0.4...3.2).contains(abs(here - heard[0])) {
                    path = lead + path
                    startFrame = max(0, frame - lead.count)
                }
            }
            // In the middle of a chord the pitch picture is too crowded to see bends.
            if crowd < 2 {
                let read = PitchGesture.read(path, midi: midi)
                note.gesture = read.gesture
                note.midi = read.fretted
            }
            if startFrame != frame {
                note.startFrame = startFrame
                note.start = BasicPitch.frameTime(startFrame)
            }
            if !note.partFrames.isEmpty && !path.isEmpty {
                note.endFrame = max(note.endFrame, min(furthest, note.startFrame + path.count))
                note.end = max(note.end, BasicPitch.frameTime(min(note.endFrame, hearing.frameCount - 1)))
            }
        }
    }

    // MARK: - Is it muted?

    /// Palm mutes die fast and sound dull. They are judged one by one, then by the company they keep.
    private static func findMutes(_ notes: [Note], _ hearing: Hearing, _ sound: SoundPicture) {
        let picked = notes.filter { $0.beginning == .picked && $0.midi <= 64 }
        guard !picked.isEmpty else { return }
        let rows = picked.map { note -> (row: [Double], dullness: Double) in
            let i = sound.frame(at: note.start) + 3
            let levels = [3, 8, 16, 40].map { sound.harmonics(of: note.midi, at: i + $0) }
            let later = note.startFrame + 10 < hearing.frameCount ? hearing.mean(note.midi, note.startFrame, 10, 16) : 0
            let fall = sound.mean(sound.full, i + 2, i + 6) - sound.mean(sound.full, i + 14, i + 22)
            let middleFall = sound.mean(sound.middle, i + 2, i + 6) - sound.mean(sound.middle, i + 12, i + 20)
            let dullness = sound.mean(sound.middle, i + 8, i + 18) - sound.mean(sound.full, i + 8, i + 18)
            let row: [Double] = [levels[0] - levels[1], levels[0] - levels[2], levels[0] - levels[3], 0, fall, middleFall,
                                 Double(note.midi), later, levels.max()!]
            return (row, dullness)
        }
        let usual = SoundPicture.median(rows.map(\.dullness))
        let likely = rows.map { item -> Double in
            var row = item.row
            row[3] = item.dullness - usual
            return TrainedTrees.palmMutes.probability(row)
        }
        for (i, note) in picked.enumerated() {
            let around = likely[max(0, i - 2)..<min(likely.count, i + 3)]
            let company = around.reduce(0, +) / Double(around.count)
            note.isMuted = likely[i] >= 0.85 || (likely[i] >= 0.5 && company >= 0.6)
        }
    }
}

private extension NoteReader.Note {
    /// Takes over a stretch at another pitch: part of a bend, a slide or vibrato.
    func take(_ part: NoteReader.Note) {
        partFrames.append(part.endFrame)
        partsEnd = max(partsEnd, part.end)
        currentPitch = part.midi
    }
}

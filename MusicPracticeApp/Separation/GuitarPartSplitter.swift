import Foundation

/// A stereo recording read block by block, at `GuitarPartSplitter.sampleRate`.
protocol StereoSampleSource: AnyObject {
    /// Fills up to `count` samples of each channel and returns how many it wrote; 0 at the end.
    func read(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) throws -> Int
}

/// Finds the separate guitars in an isolated guitar track and splits the track into one track per
/// guitar.
///
/// When a song has several guitars, the mix almost always places them apart between the speakers:
/// a rhythm part recorded twice and panned hard left and right, a lead in the middle, an acoustic
/// off to one side. So the track is taken apart by where each moment of its sound comes from:
///
/// 1. **Where is the sound?** Every short-time frequency bin gets a left-right position from its
///    level in each channel, and a check of whether both channels carry the same sound (in phase:
///    one guitar panned somewhere) or different sounds (out of phase: a different take on each
///    side, or stereo effects). An energy histogram of the in-phase positions has a peak for each
///    panned guitar, and the out-of-phase sound on each side is a candidate of its own. About a
///    fifth of unrelated sound lines up in phase by chance; that share is taken out first, so two
///    takes on the sides don't invent a guitar in the middle.
/// 2. **Which candidates are one guitar?** Each candidate's notes (energy per semitone over
///    ~2-second stretches) and rhythm (when notes start) are compared. A part recorded twice plays
///    the same notes on both sides, and a guitar's reverb or echo shares its notes and timing,
///    while a lead and a rhythm part differ in both.
/// 3. **Split.** Soft masks around each guitar's position and side cut the track into one track
///    per guitar. Whatever a mask gives to one guitar it takes from another, so the parts add back
///    up to the track.
///
/// Masks leave marks: a bin that flickers between two guitars sounds watery, and the sound that lines
/// up by chance would play on in the middle like an echo of the guitars at the sides. So a mask moves
/// with the sound over a few frames, a panned guitar only gets what is in its place in both channels,
/// and it gets nothing while no more lines up there than chance can explain: then it isn't playing.
///
/// Guitars stacked at the same position can't be told apart this way and stay together.
///
/// Plain Swift with no audio frameworks, so it is unit-tested on Linux. It reads the track three
/// times (two analysis passes, then the split) and holds only a few frames of audio at a time.
enum GuitarPartSplitter {
    static let sampleRate = 44_100.0
    static let frameSize = 4096
    static let hop = 1024
    /// At most this many parts; any more are merged into the ones they sound most like.
    static let maximumParts = 4
    /// Goes up when the same track would now be split clearly better, so the app can offer to do it again.
    static let version = 2

    /// A place in the stereo field where guitar sound gathers.
    struct Region: Equatable {
        /// −1 (left) ... +1 (right).
        var position: Double
        /// Share of the track's sound found there.
        var mass: Double
        /// −1 or +1 for the sound that differs between the channels on that side (heard only from
        /// that side); 0 for a guitar panned to `position`.
        var side: Int
    }

    /// One guitar found in the track.
    struct Part: Equatable {
        /// Indices into `Analysis.regions`.
        var regionIndices: [Int]
        /// −1 (left) ... +1 (right), weighted by loudness.
        var position: Double
        /// Rough share of the track's sound.
        var share: Double
        /// Heard from both sides, like a rhythm part recorded twice and panned apart.
        var isWide: Bool
        /// "Left guitar", "Middle guitar", "Right guitar" or "Wide guitar".
        var title: String
    }

    struct Analysis {
        var regions: [Region]
        /// Left to right. Fewer than two means the track has one guitar (or one place).
        var parts: [Part]
        /// Samples per channel that were read.
        var sampleCount: Int
        fileprivate var realShare: [Float]
        /// For every panned region and frame, whether that guitar is playing: 0...1. Empty for the sides.
        fileprivate var presence: [[Float]] = []

        /// True when the track holds more than one guitar.
        var hasSeveralGuitars: Bool { parts.count >= 2 }
    }

    /// Finds the guitars. `open` is called twice and must return the track from the start each
    /// time. `progress` gets 0...1; `isCancelled` is checked every few frames.
    static func analyze(open: () throws -> StereoSampleSource, expectedSamples: Int = 0,
                        progress: ((Double) -> Void)? = nil,
                        isCancelled: (() -> Bool)? = nil) throws -> Analysis {
        let engine = SplitEngine()
        let histogram = try engine.measurePositions(source: try open(), expectedSamples: expectedSamples,
                                                    progress: { progress?(0.5 * $0) }, isCancelled: isCancelled)
        let found = findRegions(histogram)
        var analysis = Analysis(regions: found.regions, parts: [], sampleCount: histogram.samples,
                                realShare: found.realShare)
        guard found.regions.count >= 2 else {
            if !found.regions.isEmpty {
                analysis.parts = makeParts(groups: [Array(found.regions.indices)], regions: found.regions)
            }
            progress?(1)
            return analysis
        }
        let model = MaskModel(regions: found.regions, realShare: found.realShare)
        let features = try engine.measureFeatures(source: try open(), regions: found.regions, model: model,
                                                  expectedSamples: expectedSamples,
                                                  progress: { progress?(0.5 + 0.5 * $0) }, isCancelled: isCancelled)
        let groups = group(regions: found.regions, features: features)
        analysis.parts = makeParts(groups: groups, regions: found.regions)
        analysis.presence = features.map(\.presence)
        progress?(1)
        return analysis
    }

    /// Writes each part of `analysis` through `write(part, left, right, count)`, a block at a
    /// time, in order; every part gets exactly `analysis.sampleCount` samples in all. `source`
    /// must read the same track from the start. Does nothing when there is only one guitar.
    static func split(_ analysis: Analysis, source: StereoSampleSource, expectedSamples: Int = 0,
                      write: (Int, UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void,
                      progress: ((Double) -> Void)? = nil,
                      isCancelled: (() -> Bool)? = nil) throws {
        guard analysis.hasSeveralGuitars else { return }
        let model = MaskModel(regions: analysis.regions, realShare: analysis.realShare)
        var groupOf = [Int](repeating: 0, count: analysis.regions.count)
        for (index, part) in analysis.parts.enumerated() {
            for region in part.regionIndices { groupOf[region] = index }
        }
        let engine = SplitEngine()
        try engine.synthesize(source: source, model: model, presence: analysis.presence, groupOf: groupOf,
                              groups: analysis.parts.count,
                              expectedSamples: expectedSamples > 0 ? expectedSamples : analysis.sampleCount,
                              write: write, progress: progress, isCancelled: isCancelled)
    }

    /// Names for parts in left-to-right order: by where each sits, numbered when two would
    /// otherwise share a name.
    static func titles(for parts: [Part]) -> [String] {
        let base = parts.map { part -> String in
            if part.isWide { return "Wide guitar" }
            if part.position <= -0.35 { return "Left guitar" }
            if part.position >= 0.35 { return "Right guitar" }
            return "Middle guitar"
        }
        var totals: [String: Int] = [:]
        for title in base { totals[title, default: 0] += 1 }
        var seen: [String: Int] = [:]
        return base.map { title in
            guard totals[title, default: 0] > 1 else { return title }
            let number = seen[title, default: 0] + 1
            seen[title] = number
            return "\(title) \(number)"
        }
    }

    // MARK: - Tuning

    fileprivate static let positionBins = 81
    fileprivate static let lookupSteps = 2048
    /// Share of unrelated sound that lines up in phase by chance (measured on noise).
    fileprivate static let chanceAlignment = 0.194
    /// How much that share varies from bin to bin (standard deviation).
    fileprivate static let chanceSpread = 0.345
    /// How far from its place a panned guitar's sound is counted when asking whether it plays.
    fileprivate static let placeWidth = 0.15
    /// A mask is averaged over this many frames before and after (23 ms each).
    fileprivate static let maskReach = 2
    /// Frames per note-comparison stretch (about 2 seconds).
    fileprivate static let featureWindow = 86
    /// Semitones compared: E2 ... E7.
    fileprivate static let semitoneCount = 61
    /// A candidate needs this share of the sound.
    fileprivate static let minimumRegionMass = 0.06
    /// A part needs this share of the sound, or it joins the part it sounds most like.
    fileprivate static let minimumPartMass = 0.08

    fileprivate static func bins(from low: Double, to high: Double) -> ClosedRange<Int> {
        let lower = Int((low * Double(frameSize) / sampleRate).rounded(.up))
        let upper = Int((high * Double(frameSize) / sampleRate).rounded(.down))
        return lower...upper
    }

    /// Where the guitars are measured: below 80 Hz there is little guitar, above 8 kHz mostly noise.
    fileprivate static let positionBand = bins(from: 80, to: 8000)
    fileprivate static let fluxBand = bins(from: 75, to: 8000)

    /// The semitone (0 = E2 ... 60 = E7) each bin from 75 Hz to 2.7 kHz falls in; −1 elsewhere.
    fileprivate static let semitoneOfBin: [Int] = (0...(frameSize / 2)).map { k in
        let frequency = Double(k) * sampleRate / Double(frameSize)
        guard frequency >= 75, frequency <= 2700 else { return -1 }
        let semitone = Int((12 * log2(frequency / 440) + 69).rounded()) - 40
        return (0..<semitoneCount).contains(semitone) ? semitone : -1
    }

    fileprivate static func center(ofBin index: Int) -> Double {
        -1 + (2 * Double(index) + 1) / Double(positionBins)
    }

    @inline(__always)
    fileprivate static func lookupIndex(_ position: Float) -> Int {
        min(max(Int((position + 1) * Float(lookupSteps / 2) + 0.5), 0), lookupSteps)
    }

    /// Level in each channel, position (−1 left ... +1 right) and how much the two channels carry
    /// the same sound (1) rather than different sounds (0), for one frequency bin.
    @inline(__always)
    fileprivate static func describe(_ lr: Float, _ li: Float, _ rr: Float, _ ri: Float)
        -> (left: Float, right: Float, position: Float, alignment: Float) {
        let a = (lr * lr + li * li).squareRoot()
        let b = (rr * rr + ri * ri).squareRoot()
        let position = atan2(b, a) * (4 / Float.pi) - 1
        let ratio = min(a, b) / (max(a, b) + 1e-20)
        if ratio < 0.05 {
            return (a, b, position, 1)   // heard on one side only: a guitar panned there
        }
        let cosine = (lr * rr + li * ri) / (a * b + 1e-20)
        return (a, b, position, min(max((cosine - 0.6) / 0.4, 0), 1))
    }

    // MARK: - Finding the places

    fileprivate struct PositionHistogram {
        var aligned = [Double](repeating: 0, count: GuitarPartSplitter.positionBins)
        var outOfPhase = [Double](repeating: 0, count: GuitarPartSplitter.positionBins)
        var sideLeft = 0.0
        var sideRight = 0.0
        var total = 0.0
        var samples = 0
    }

    private static func findRegions(_ histogram: PositionHistogram) -> (regions: [Region], realShare: [Float]) {
        guard histogram.total > 0 else { return ([], []) }
        let excess = chanceAlignment / (1 - chanceAlignment)
        let genuine = (0..<positionBins).map { max(histogram.aligned[$0] - excess * histogram.outOfPhase[$0], 0) }
        let share = genuine.map { $0 / histogram.total }

        // Smooth a little (reflecting at the ends) and take the peaks.
        let rawKernel = (-4...4).map { exp(-0.5 * pow(Double($0) / 1.5, 2)) }
        let kernelSum = rawKernel.reduce(0, +)
        let kernel = rawKernel.map { $0 / kernelSum }
        func reflected(_ index: Int) -> Double {
            var j = abs(index)
            if j >= positionBins { j = 2 * (positionBins - 1) - j }
            return share[j]
        }
        let smooth = (0..<positionBins).map { i in
            (0..<9).reduce(0.0) { sum, tap in sum + kernel[tap] * reflected(i + tap - 4) }
        }
        var candidates: [Region] = []
        for i in 0..<positionBins {
            let below = i > 0 ? smooth[i - 1] : -1
            let above = i < positionBins - 1 ? smooth[i + 1] : -1
            guard smooth[i] >= below, smooth[i] > above else { continue }
            let mass = share[max(0, i - 5)...min(positionBins - 1, i + 5)].reduce(0, +)
            if mass >= minimumRegionMass {
                candidates.append(Region(position: center(ofBin: i), mass: mass, side: 0))
            }
        }
        let sideLeft = histogram.sideLeft / histogram.total
        let sideRight = histogram.sideRight / histogram.total
        if sideLeft >= minimumRegionMass { candidates.append(Region(position: -1, mass: sideLeft, side: -1)) }
        if sideRight >= minimumRegionMass { candidates.append(Region(position: 1, mass: sideRight, side: 1)) }

        // Biggest first; a smaller peak close to a bigger one belongs to it.
        let order = candidates.indices.sorted { a, b in
            candidates[a].mass != candidates[b].mass ? candidates[a].mass > candidates[b].mass : a < b
        }
        var regions: [Region] = []
        for index in order {
            let candidate = candidates[index]
            if candidate.side == 0,
               let near = regions.firstIndex(where: { $0.side == 0 && abs($0.position - candidate.position) < 0.3 }) {
                regions[near].mass += candidate.mass
            } else {
                regions.append(candidate)
            }
        }
        regions.sort { ($0.position, $0.side) < ($1.position, $1.side) }

        // How much of the in-phase sound at each position is a real panned guitar, not chance.
        let ratio = (0..<positionBins).map { min(max(genuine[$0] / (histogram.aligned[$0] + 1e-20), 0), 1) }
        let firstCenter = center(ofBin: 0), lastCenter = center(ofBin: positionBins - 1)
        let realShare = (0...lookupSteps).map { step -> Float in
            let position = -1 + 2 * Double(step) / Double(lookupSteps)
            let value: Double
            if position <= firstCenter {
                value = ratio[0]
            } else if position >= lastCenter {
                value = ratio[positionBins - 1]
            } else {
                let exact = (position + 1) * Double(positionBins) / 2 - 0.5
                let index = min(Int(exact), positionBins - 2)
                let fraction = (position - center(ofBin: index)) / (center(ofBin: index + 1) - center(ofBin: index))
                value = ratio[index] + (ratio[index + 1] - ratio[index]) * fraction
            }
            return Float(min(max(value, 0), 1))
        }
        return (regions, realShare)
    }

    // MARK: - When a guitar plays

    /// The sound near one place in one frame.
    fileprivate struct Nearby {
        var total: Float = 0
        /// The part of it that lines up in both channels.
        var aligned: Float = 0
        /// Few loud tones make this large next to `total` squared, many soft ones small.
        var squares: Float = 0

        mutating func add(_ energy: Float, alignment: Float) {
            total += energy
            aligned += energy * alignment
            squares += energy * energy
        }
    }

    /// Whether a panned guitar plays, for every frame: 0...1.
    ///
    /// Guitars at the sides line up in part by chance, and two takes of the same chord can do so for
    /// half a second at a time. That is no guitar in the middle, but giving it to the one that rests
    /// makes it sound like an echo. So it takes clearly more than chance, looking at the second around
    /// the frame; how much more depends on how many tones there are, as chance evens out over many.
    fileprivate static func presence(_ sound: [Nearby]) -> [Float] {
        let spread = 16.0, reach = 64
        let kernel = (-reach...reach).map { Float(exp(-0.5 * pow(Double($0) / spread, 2))) }
        return sound.indices.map { frame in
            var total: Float = 0, aligned: Float = 0, squares: Float = 0, loudness: Float = 0
            for tap in max(-reach, -frame)...min(reach, sound.count - 1 - frame) {
                let weight = kernel[tap + reach], near = sound[frame + tap]
                total += weight * near.total
                aligned += weight * near.aligned
                squares += weight * near.squares
                loudness += weight * near.total * near.total
            }
            guard total > 0, loudness > 0 else { return 0 }
            let chance = Float(chanceAlignment) + 1.5 * Float(chanceSpread) * (squares / loudness).squareRoot()
            return min(1, max(0, (aligned / total - chance) / 0.08))
        }
    }

    // MARK: - Which places are one guitar

    fileprivate struct Features {
        /// Per ~2-second stretch: energy in each semitone.
        var windows: [[Double]]
        /// Per frame, for a panned region: whether it is playing (see `Analysis.presence`).
        var presence: [Float] = []
        /// Per frame: how strongly new notes start, smoothed over a few frames.
        var onsets: [Double]
    }

    /// (notes, rhythm) similarity of two regions, each −1 ... 1.
    private static func compare(_ a: Features, _ b: Features) -> (pitch: Double, rhythm: Double) {
        func normalized(_ windows: [[Double]]) -> [[Double]] {
            let count = windows.reduce(0) { $0 + $1.count }
            let mean = windows.reduce(0.0) { $0 + $1.reduce(0, +) } / Double(max(count, 1))
            return windows.map { row in row.map { log1p($0 / (mean + 1e-20)) } }
        }
        let la = normalized(a.windows), lb = normalized(b.windows)
        let energyA = a.windows.map { $0.reduce(0, +) }, energyB = b.windows.map { $0.reduce(0, +) }
        let peakA = energyA.max() ?? 0, peakB = energyB.max() ?? 0
        var weighted = 0.0, weights = 0.0
        for w in 0..<min(la.count, lb.count) {
            let both = min(energyA[w] / (peakA + 1e-20), energyB[w] / (peakB + 1e-20))
            var dot = 0.0, normA = 0.0, normB = 0.0
            for s in 0..<min(la[w].count, lb[w].count) {
                dot += la[w][s] * lb[w][s]
                normA += la[w][s] * la[w][s]
                normB += lb[w][s] * lb[w][s]
            }
            weighted += both * dot / ((normA * normB).squareRoot() + 1e-12)
            weights += both
        }
        let pitch = weighted / (weights + 1e-12)

        let count = min(a.onsets.count, b.onsets.count)
        guard count > 0 else { return (pitch, 0) }
        let meanA = a.onsets.prefix(count).reduce(0, +) / Double(count)
        let meanB = b.onsets.prefix(count).reduce(0, +) / Double(count)
        var cross = 0.0, varA = 0.0, varB = 0.0
        for i in 0..<count {
            let x = a.onsets[i] - meanA, y = b.onsets[i] - meanB
            cross += x * y
            varA += x * x
            varB += y * y
        }
        return (pitch, cross / ((varA * varB).squareRoot() + 1e-12))
    }

    /// Joins regions that are the same guitar, then folds parts too small to stand alone (or past
    /// `maximumParts`) into the part they sound most like. Groups come back left to right.
    private static func group(regions: [Region], features: [Features]) -> [[Int]] {
        let count = regions.count
        var similarity = [[(pitch: Double, rhythm: Double)]](
            repeating: [(pitch: Double, rhythm: Double)](repeating: (0, 0), count: count), count: count)
        for a in 0..<count {
            for b in (a + 1)..<max(a + 1, count) {
                let value = compare(features[a], features[b])
                similarity[a][b] = value
                similarity[b][a] = value
            }
        }
        func general(_ value: (pitch: Double, rhythm: Double)) -> Bool {
            (value.pitch >= 0.85 && value.rhythm >= 0.5) || (value.rhythm >= 0.92 && value.pitch >= 0.5)
        }
        func edge(_ region: Region) -> Int {
            if region.side != 0 { return region.side }
            return region.position > 0 ? 1 : (region.position < 0 ? -1 : 0)
        }
        // Two different guitars on opposite sides overlap in time and pitch. Where they do, each
        // channel's sound is out of phase with the other's, which looks like one part recorded
        // twice (a take per side) but is each guitar where the other one also plays.
        func strongest(towards sign: Double) -> Int? {
            regions.indices.filter { regions[$0].side == 0 && regions[$0].position * sign >= 0.5 }
                .max { regions[$0].mass < regions[$1].mass }
        }
        let edgeLeft = strongest(towards: -1), edgeRight = strongest(towards: 1)
        var edgesDiffer = false
        if let left = edgeLeft, let right = edgeRight { edgesDiffer = !general(similarity[left][right]) }
        let sideLeft = regions.indices.first { regions[$0].side == -1 }
        let sideRight = regions.indices.first { regions[$0].side == 1 }
        var sidesMatch = false
        if let left = sideLeft, let right = sideRight, !edgesDiffer {
            sidesMatch = similarity[left][right].pitch >= 0.88 && similarity[left][right].rhythm >= 0.5
        }
        func pairs(_ a: Int, _ b: Int, _ x: Int?, _ y: Int?) -> Bool {
            guard let x, let y else { return false }
            return (a == x && b == y) || (a == y && b == x)
        }
        var same = [[Bool]](repeating: [Bool](repeating: false, count: count), count: count)
        for a in 0..<count {
            for b in (a + 1)..<max(a + 1, count) {
                let (pitch, rhythm) = similarity[a][b]
                let ra = regions[a], rb = regions[b]
                let sideAndPanned = (ra.side != 0) != (rb.side != 0) && edge(ra) == edge(rb)
                let nearest = min(abs(ra.position), abs(rb.position))
                let joined: Bool
                if ra.side != 0 && rb.side != 0 {
                    // One part recorded twice, a take on each side.
                    joined = sidesMatch
                } else if edgesDiffer && (pairs(a, b, sideLeft, edgeLeft) || pairs(a, b, sideRight, edgeRight)) {
                    // Each side's guitar where the other side's guitar overlaps it.
                    joined = true
                } else if !sidesMatch && sideAndPanned && nearest >= 0.95 {
                    // A guitar panned hard to one side, where another guitar overlaps it.
                    joined = true
                } else if !sidesMatch && sideAndPanned && nearest >= 0.7 {
                    // A guitar near one edge and that edge's out-of-phase sound: the same guitar
                    // where it overlaps another, unless the two clearly play different things.
                    joined = pitch >= 0.6 || rhythm >= 0.75
                } else {
                    // A guitar and its own reverb, echo or chorus.
                    joined = general(similarity[a][b])
                }
                same[a][b] = joined
                same[b][a] = joined
            }
        }
        var groups: [[Int]] = []
        for region in 0..<count {
            let linked = groups.indices.filter { g in groups[g].contains { same[region][$0] } }
            var merged = [region]
            for g in linked { merged += groups[g] }
            groups = groups.indices.filter { !linked.contains($0) }.map { groups[$0] } + [merged.sorted()]
        }
        func mass(_ group: [Int]) -> Double { group.reduce(0) { $0 + regions[$1].mass } }
        while groups.count > 1 && (groups.contains { mass($0) < minimumPartMass } || groups.count > maximumParts) {
            let smallest = groups.indices.min { a, b in
                let weakA = mass(groups[a]) < minimumPartMass, weakB = mass(groups[b]) < minimumPartMass
                if weakA != weakB { return weakA }
                if mass(groups[a]) != mass(groups[b]) { return mass(groups[a]) < mass(groups[b]) }
                return a < b
            }!
            var best = groups.indices.first { $0 != smallest }!
            var bestScore = -Double.infinity
            for other in groups.indices where other != smallest {
                var score = -Double.infinity
                for a in groups[smallest] {
                    for b in groups[other] {
                        score = max(score, similarity[a][b].pitch + similarity[a][b].rhythm)
                    }
                }
                if score > bestScore {
                    bestScore = score
                    best = other
                }
            }
            groups[best] = (groups[best] + groups[smallest]).sorted()
            groups.remove(at: smallest)
        }
        return groups.sorted { a, b in
            let left = a.map { regions[$0].position }.min() ?? 0
            let right = b.map { regions[$0].position }.min() ?? 0
            return left != right ? left < right : (a.first ?? 0) < (b.first ?? 0)
        }
    }

    private static func makeParts(groups: [[Int]], regions: [Region]) -> [Part] {
        let totalMass = regions.reduce(0) { $0 + $1.mass }
        var parts = groups.map { members -> Part in
            let mass = members.reduce(0.0) { $0 + regions[$1].mass }
            let position = members.reduce(0.0) { $0 + regions[$1].mass * regions[$1].position } / max(mass, 1e-12)
            let positions = members.map { regions[$0].position }
            let isWide = (positions.min() ?? 0) <= -0.6 && (positions.max() ?? 0) >= 0.6
            return Part(regionIndices: members, position: position, share: mass / max(totalMass, 1e-12),
                        isWide: isWide, title: "")
        }
        let names = titles(for: parts)
        for index in parts.indices { parts[index].title = names[index] }
        return parts
    }
}

// MARK: - Masks

/// Turns a bin's position and alignment into each part's share of it. In-phase sound goes to
/// the panned guitars by position (Gaussian weights that add up to one); near an edge with no
/// panned guitar of its own, it goes to that edge's side region, since a guitar panned hard to
/// one side sounds in phase wherever it plays alone. Out-of-phase sound goes to the side regions
/// by channel, or to the outermost panned guitar on a side without one.
private struct MaskModel {
    /// The region that each row of `weights` belongs to.
    let anchors: [Int]
    /// For every row the share of each channel in a guitar panned there, or nil for a side, where sound
    /// isn't in one place.
    let gains: [(left: Float, right: Float)?]
    /// `anchors.count` rows of `lookupSteps + 1` weights.
    let weights: [Float]
    let realShare: [Float]
    let coherentLeft: Int
    let coherentRight: Int
    let homeLeft: Int
    let homeRight: Int

    init(regions: [GuitarPartSplitter.Region], realShare: [Float]) {
        let steps = GuitarPartSplitter.lookupSteps
        let panned = regions.indices.filter { regions[$0].side == 0 }
        let leftSide = regions.indices.first { regions[$0].side == -1 }
        let rightSide = regions.indices.first { regions[$0].side == 1 }
        var anchors = panned
        var anchorPositions = panned.map { regions[$0].position }
        if let left = leftSide, !panned.contains(where: { regions[$0].position <= -0.7 }) {
            anchors.append(left)
            anchorPositions.append(-1)
        }
        if let right = rightSide, !panned.contains(where: { regions[$0].position >= 0.7 }) {
            anchors.append(right)
            anchorPositions.append(1)
        }
        var weights = [Float](repeating: 0, count: anchors.count * (steps + 1))
        if !anchors.isEmpty {
            let positions = panned.map { regions[$0].position }.sorted()
            var gap = 1.0
            if positions.count > 1 {
                gap = zip(positions.dropFirst(), positions).map { $0 - $1 }.min() ?? 1
            }
            let width = min(max(0.35 * gap, 0.08), 0.2)
            for step in 0...steps {
                let position = -1 + 2 * Double(step) / Double(steps)
                let exponents = anchorPositions.map { 0.5 * pow((position - $0) / width, 2) }
                let smallest = exponents.min() ?? 0
                let raw = exponents.map { exp(-($0 - smallest)) }
                let sum = raw.reduce(0, +)
                for row in anchors.indices {
                    weights[row * (steps + 1) + step] = Float(raw[row] / sum)
                }
            }
        }
        let leftmost = panned.min { regions[$0].position < regions[$1].position }
        let rightmost = panned.max { regions[$0].position < regions[$1].position }
        self.anchors = anchors
        gains = anchors.map { index in
            guard regions[index].side == 0 else { return nil }
            let angle = (regions[index].position + 1) * Double.pi / 4
            return (Float(cos(angle)), Float(sin(angle)))
        }
        self.weights = weights
        self.realShare = realShare
        coherentLeft = leftSide ?? rightSide ?? 0
        coherentRight = rightSide ?? leftSide ?? 0
        homeLeft = leftSide ?? leftmost ?? 0
        homeRight = rightSide ?? rightmost ?? 0
    }

    /// The share of a bin that is in phase and belongs to the guitar or side of `row`.
    @inline(__always)
    func share(ofRow row: Int, position: Float, alignment: Float) -> Float {
        let step = GuitarPartSplitter.lookupIndex(position)
        return alignment * realShare[step] * weights[row * (GuitarPartSplitter.lookupSteps + 1) + step]
    }

    /// Writes each group's left and right mask for one bin (`groupOf` maps region to group) and
    /// returns the bin's in-phase share after removing chance alignment.
    @inline(__always)
    func masks(position: Float, alignment: Float, groupOf: UnsafePointer<Int>, groups: Int,
               left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) -> Float {
        let step = GuitarPartSplitter.lookupIndex(position)
        let coherent = alignment * realShare[step]
        for group in 0..<groups {
            left[group] = 0
            right[group] = 0
        }
        if anchors.isEmpty {
            left[groupOf[coherentLeft]] += coherent
            right[groupOf[coherentRight]] += coherent
        } else {
            let stride = GuitarPartSplitter.lookupSteps + 1
            for row in 0..<anchors.count {
                let share = coherent * weights[row * stride + step]
                let group = groupOf[anchors[row]]
                left[group] += share
                right[group] += share
            }
        }
        left[groupOf[homeLeft]] += 1 - coherent
        right[groupOf[homeRight]] += 1 - coherent
        return coherent
    }
}

// MARK: - Streaming

/// Steps through a source one frame at a time. Frame f covers samples
/// f·hop − (frameSize − hop) ..< f·hop + hop: the first frames start before the track (zeros)
/// and three frames run past its end, so every sample is covered by four frames.
private final class FrameReader {
    let left: UnsafeMutablePointer<Float>
    let right: UnsafeMutablePointer<Float>
    private(set) var index = -1
    private(set) var samplesRead = 0
    private(set) var isExhausted = false
    private let source: StereoSampleSource

    init(source: StereoSampleSource) {
        self.source = source
        left = .allocate(capacity: GuitarPartSplitter.frameSize)
        right = .allocate(capacity: GuitarPartSplitter.frameSize)
        left.initialize(repeating: 0, count: GuitarPartSplitter.frameSize)
        right.initialize(repeating: 0, count: GuitarPartSplitter.frameSize)
    }

    deinit {
        left.deallocate()
        right.deallocate()
    }

    /// Moves to the next frame; false once the last sample has been covered.
    func advance() throws -> Bool {
        let hop = GuitarPartSplitter.hop
        let next = index + 1
        if isExhausted && (next - 3) * hop >= samplesRead { return false }
        let keep = GuitarPartSplitter.frameSize - hop
        left.update(from: left + hop, count: keep)
        right.update(from: right + hop, count: keep)
        var got = 0
        while got < hop && !isExhausted {
            let count = try source.read(left: left + keep + got, right: right + keep + got, count: hop - got)
            if count <= 0 {
                isExhausted = true
            } else {
                got += min(count, hop - got)
            }
        }
        for i in keep..<(keep + got) {
            // A damaged file must not poison the whole analysis.
            if !left[i].isFinite { left[i] = 0 }
            if !right[i].isFinite { right[i] = 0 }
        }
        if got < hop {
            (left + keep + got).update(repeating: 0, count: hop - got)
            (right + keep + got).update(repeating: 0, count: hop - got)
        }
        samplesRead += got
        index = next
        return true
    }
}

/// The three passes over the track, with their working buffers.
private final class SplitEngine {
    private let fft = StereoFFT(size: GuitarPartSplitter.frameSize)
    private let binCount = GuitarPartSplitter.frameSize / 2 + 1
    private let window: UnsafeMutablePointer<Float>
    private let leftReal: UnsafeMutablePointer<Float>
    private let leftImag: UnsafeMutablePointer<Float>
    private let rightReal: UnsafeMutablePointer<Float>
    private let rightImag: UnsafeMutablePointer<Float>

    init() {
        let size = GuitarPartSplitter.frameSize
        let bins = size / 2 + 1
        let hann = UnsafeMutablePointer<Float>.allocate(capacity: size)
        for i in 0..<size {
            // Square root of a periodic Hann window, for analysis and again for synthesis.
            hann[i] = Float((0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(size))).squareRoot())
        }
        func spectrum() -> UnsafeMutablePointer<Float> {
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: bins)
            pointer.initialize(repeating: 0, count: bins)
            return pointer
        }
        window = hann
        leftReal = spectrum()
        leftImag = spectrum()
        rightReal = spectrum()
        rightImag = spectrum()
    }

    deinit {
        for buffer in [window, leftReal, leftImag, rightReal, rightImag] { buffer.deallocate() }
    }

    private func transform(_ reader: FrameReader) {
        fft.forward(left: reader.left, right: reader.right, window: window,
                    leftReal: leftReal, leftImag: leftImag, rightReal: rightReal, rightImag: rightImag)
    }

    private func report(_ reader: FrameReader, expectedSamples: Int, progress: ((Double) -> Void)?,
                        isCancelled: (() -> Bool)?) throws {
        guard reader.index % 32 == 0 else { return }
        if isCancelled?() == true { throw CancellationError() }
        if let progress, expectedSamples > 0 {
            progress(min(1, Double(reader.samplesRead) / Double(expectedSamples)))
        }
    }

    /// Pass 1: where the sound sits.
    func measurePositions(source: StereoSampleSource, expectedSamples: Int, progress: ((Double) -> Void)?,
                          isCancelled: (() -> Bool)?) throws -> GuitarPartSplitter.PositionHistogram {
        var histogram = GuitarPartSplitter.PositionHistogram()
        let bins = GuitarPartSplitter.positionBins
        let band = GuitarPartSplitter.positionBand
        let reader = FrameReader(source: source)
        while try reader.advance() {
            transform(reader)
            var sideLeft: Float = 0, sideRight: Float = 0, total: Float = 0
            for k in band {
                let bin = GuitarPartSplitter.describe(leftReal[k], leftImag[k], rightReal[k], rightImag[k])
                let energyLeft = bin.left * bin.left
                let energyRight = bin.right * bin.right
                let energy = energyLeft + energyRight
                guard energy > 0 else { continue }
                let slot = min(max(Int((bin.position + 1) * 0.5 * Float(bins)), 0), bins - 1)
                histogram.aligned[slot] += Double(energy * bin.alignment)
                histogram.outOfPhase[slot] += Double(energy * (1 - bin.alignment))
                sideLeft += (1 - bin.alignment) * energyLeft
                sideRight += (1 - bin.alignment) * energyRight
                total += energy
            }
            histogram.sideLeft += Double(sideLeft)
            histogram.sideRight += Double(sideRight)
            histogram.total += Double(total)
            try report(reader, expectedSamples: expectedSamples, progress: progress, isCancelled: isCancelled)
        }
        histogram.samples = reader.samplesRead
        return histogram
    }

    /// Pass 2: what each region plays, for telling which regions are one guitar.
    func measureFeatures(source: StereoSampleSource, regions: [GuitarPartSplitter.Region], model: MaskModel,
                         expectedSamples: Int, progress: ((Double) -> Void)?,
                         isCancelled: (() -> Bool)?) throws -> [GuitarPartSplitter.Features] {
        let count = regions.count
        let band = GuitarPartSplitter.fluxBand
        let semitones = GuitarPartSplitter.semitoneCount
        let sides = regions.map(\.side)
        var windows = [[[Double]]](repeating: [], count: count)
        var current = [Double](repeating: 0, count: count * semitones)
        var framesInWindow = 0
        var onsets = [[Double]](repeating: [], count: count)
        var previous = [Float](repeating: 0, count: count * band.count)
        var frameOnset = [Float](repeating: 0, count: count)
        let identity = Array(0..<count)
        let semitoneOfBin = GuitarPartSplitter.semitoneOfBin
        let maskLeft = UnsafeMutablePointer<Float>.allocate(capacity: count)
        let maskRight = UnsafeMutablePointer<Float>.allocate(capacity: count)
        defer {
            maskLeft.deallocate()
            maskRight.deallocate()
        }
        // Around the place of each panned guitar, frame by frame: how much sound there is, how much of
        // it lines up in both channels, and the squares of its loudness, which tell how many tones it
        // is spread over.
        let steps = GuitarPartSplitter.lookupSteps, positionBand = GuitarPartSplitter.positionBand
        let places = regions.map { region -> [Float] in
            guard region.side == 0 else { return [] }
            return (0...steps).map { step in
                let distance = -1 + 2 * Double(step) / Double(steps) - region.position
                return Float(exp(-0.5 * pow(distance / GuitarPartSplitter.placeWidth, 2)))
            }
        }
        let panned = regions.indices.filter { regions[$0].side == 0 }
        var near = [[GuitarPartSplitter.Nearby]](repeating: [], count: count)
        let reader = FrameReader(source: source)
        while try reader.advance() {
            transform(reader)
            let first = reader.index == 0
            for r in 0..<count { frameOnset[r] = 0 }
            for r in panned { near[r].append(GuitarPartSplitter.Nearby()) }
            identity.withUnsafeBufferPointer { groupOf in
                for k in band {
                    let bin = GuitarPartSplitter.describe(leftReal[k], leftImag[k], rightReal[k], rightImag[k])
                    let coherent = model.masks(position: bin.position, alignment: bin.alignment,
                                               groupOf: groupOf.baseAddress!, groups: count,
                                               left: maskLeft, right: maskRight)
                    if positionBand.contains(k) {
                        let energy = bin.left * bin.left + bin.right * bin.right
                        let step = GuitarPartSplitter.lookupIndex(bin.position)
                        for r in panned { near[r][reader.index].add(energy * places[r][step], alignment: bin.alignment) }
                    }
                    let semitone = semitoneOfBin[k]
                    for r in 0..<count {
                        let magnitude: Float
                        switch sides[r] {
                        case -1: magnitude = (1 - coherent) * bin.left
                        case 1: magnitude = (1 - coherent) * bin.right
                        default: magnitude = maskLeft[r] * bin.left + maskRight[r] * bin.right
                        }
                        if semitone >= 0 {
                            current[r * semitones + semitone] += Double(magnitude * magnitude)
                        }
                        let level = log1p(100 * magnitude)
                        let slot = r * band.count + (k - band.lowerBound)
                        if !first { frameOnset[r] += max(level - previous[slot], 0) }
                        previous[slot] = level
                    }
                }
            }
            for r in 0..<count { onsets[r].append(Double(frameOnset[r])) }
            framesInWindow += 1
            if framesInWindow == GuitarPartSplitter.featureWindow {
                for r in 0..<count {
                    windows[r].append(Array(current[(r * semitones)..<((r + 1) * semitones)]))
                }
                for i in current.indices { current[i] = 0 }
                framesInWindow = 0
            }
            try report(reader, expectedSamples: expectedSamples, progress: progress, isCancelled: isCancelled)
        }
        if windows.first?.isEmpty ?? true {
            // Shorter than one stretch: compare the whole track at once.
            for r in 0..<count {
                windows[r].append(Array(current[(r * semitones)..<((r + 1) * semitones)]))
            }
        }
        // Takes of the same part start their notes a few milliseconds apart.
        let kernel = [0.25, 0.5, 1.0, 0.5, 0.25]
        return (0..<count).map { r in
            let raw = onsets[r]
            let smoothed = raw.indices.map { i -> Double in
                var sum = 0.0
                for tap in 0..<kernel.count {
                    let j = i + tap - 2
                    if j >= 0 && j < raw.count { sum += kernel[tap] * raw[j] }
                }
                return sum
            }
            return GuitarPartSplitter.Features(windows: windows[r], presence: GuitarPartSplitter.presence(near[r]),
                                               onsets: smoothed)
        }
    }

    /// Pass 3: masks each frame for every part and adds the frames back together.
    ///
    /// The mask of a frame is an average over the frames around it, louder ones counting more, so a
    /// frame can only be finished a little after it was read.
    func synthesize(source: StereoSampleSource, model: MaskModel, presence: [[Float]], groupOf: [Int], groups: Int,
                    expectedSamples: Int,
                    write: (Int, UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void,
                    progress: ((Double) -> Void)?, isCancelled: (() -> Bool)?) throws {
        let size = GuitarPartSplitter.frameSize, hop = GuitarPartSplitter.hop, bins = binCount
        let reach = GuitarPartSplitter.maskReach, held = 2 * reach + 1
        // Without a guitar in any one place, sound that is in phase belongs to the sides.
        let rows = max(1, model.anchors.count), isPlaced = !model.anchors.isEmpty
        func allocate(_ count: Int) -> UnsafeMutablePointer<Float> {
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: count)
            pointer.initialize(repeating: 0, count: count)
            return pointer
        }
        // The last few frames: both spectra, how loud each bin is, and its shares times that.
        let frames = (0..<4).map { _ in allocate(held * bins) }
        let levels = allocate(held * bins), shares = allocate(held * rows * bins)
        let parts = (0..<4).map { _ in allocate(groups * bins) }
        let rest = (0..<4).map { _ in allocate(bins) }
        let mask = allocate(bins), loudness = allocate(bins)
        let sumLeft = allocate(groups * size), sumRight = allocate(groups * size)
        let frameLeft = allocate(size), frameRight = allocate(size)
        defer {
            for buffer in frames + parts + rest + [levels, shares, mask, loudness, sumLeft, sumRight, frameLeft, frameRight] {
                buffer.deallocate()
            }
        }
        let reader = FrameReader(source: source)

        /// Keeps the frame that was just read, with what each guitar gets of it.
        func hold() {
            let slot = reader.index % held
            for (kept, now) in zip(frames, [leftReal, leftImag, rightReal, rightImag]) {
                (kept + slot * bins).update(from: now, count: bins)
            }
            let level = levels + slot * bins, share = shares + slot * rows * bins
            let playing = (0..<rows).map { row -> Float in
                guard isPlaced, !presence.isEmpty else { return 1 }
                let known = presence[model.anchors[row]]
                return reader.index < known.count ? known[reader.index] : 1
            }
            for k in 0..<bins {
                let bin = GuitarPartSplitter.describe(leftReal[k], leftImag[k], rightReal[k], rightImag[k])
                level[k] = (bin.left * bin.left + bin.right * bin.right).squareRoot()
                if isPlaced {
                    for row in 0..<rows {
                        let own = model.share(ofRow: row, position: bin.position, alignment: bin.alignment)
                        share[row * bins + k] = level[k] * playing[row] * own
                    }
                } else {
                    share[k] = level[k] * bin.alignment * model.realShare[GuitarPartSplitter.lookupIndex(bin.position)]
                }
            }
        }

        /// Takes one frame apart. `last` is the last frame that was read.
        func finish(_ frame: Int, last: Int) throws {
            let around = max(0, frame - reach)...min(last, frame + reach)
            loudness.update(repeating: 0, count: bins)
            for other in around {
                let level = levels + (other % held) * bins
                for k in 0..<bins { loudness[k] += level[k] }
            }
            let slot = frame % held
            let lr = frames[0] + slot * bins, li = frames[1] + slot * bins, rr = frames[2] + slot * bins, ri = frames[3] + slot * bins
            for part in parts { part.update(repeating: 0, count: groups * bins) }
            for (left, all) in zip(rest, [lr, li, rr, ri]) { left.update(from: all, count: bins) }
            let restLR = rest[0], restLI = rest[1], restRR = rest[2], restRI = rest[3]

            for row in 0..<rows {
                mask.update(repeating: 0, count: bins)
                for other in around {
                    let share = shares + ((other % held) * rows + row) * bins
                    for k in 0..<bins { mask[k] += share[k] }
                }
                for k in 0..<bins { mask[k] /= loudness[k] + 1e-20 }
                // Which part gets the sound of each channel, and how much of each channel is this guitar's.
                let group = isPlaced ? groupOf[model.anchors[row]] : groupOf[model.coherentLeft]
                let other = isPlaced ? group : groupOf[model.coherentRight]
                let toLR = parts[0] + group * bins, toLI = parts[1] + group * bins
                let toRR = parts[2] + other * bins, toRI = parts[3] + other * bins
                let gain = isPlaced ? model.gains[row] : nil
                for k in 0..<bins {
                    var a = mask[k] * lr[k], b = mask[k] * li[k], c = mask[k] * rr[k], d = mask[k] * ri[k]
                    if let gain {
                        // Only what is in this guitar's place in both channels.
                        let real = gain.left * a + gain.right * c, imag = gain.left * b + gain.right * d
                        a = gain.left * real
                        b = gain.left * imag
                        c = gain.right * real
                        d = gain.right * imag
                    }
                    toLR[k] += a
                    toLI[k] += b
                    toRR[k] += c
                    toRI[k] += d
                    restLR[k] -= a
                    restLI[k] -= b
                    restRR[k] -= c
                    restRI[k] -= d
                }
            }
            let homeLeft = groupOf[model.homeLeft] * bins, homeRight = groupOf[model.homeRight] * bins
            for k in 0..<bins {
                parts[0][homeLeft + k] += rest[0][k]
                parts[1][homeLeft + k] += rest[1][k]
                parts[2][homeRight + k] += rest[2][k]
                parts[3][homeRight + k] += rest[3][k]
            }

            for g in 0..<groups {
                fft.inverse(leftReal: parts[0] + g * bins, leftImag: parts[1] + g * bins,
                            rightReal: parts[2] + g * bins, rightImag: parts[3] + g * bins,
                            left: frameLeft, right: frameRight)
                let outLeft = sumLeft + g * size, outRight = sumRight + g * size
                for i in 0..<size {
                    // The two square-root Hann windows make a Hann window, and Hann windows a
                    // quarter-frame apart add up to 2.
                    outLeft[i] += 0.5 * frameLeft[i] * window[i]
                    outRight[i] += 0.5 * frameRight[i] * window[i]
                }
            }
            // The first `hop` samples of each sum are complete now.
            let start = (frame - 3) * hop, count = min(hop, reader.samplesRead - start)
            if start >= 0, count > 0 {
                for g in 0..<groups { try write(g, UnsafePointer(sumLeft + g * size), UnsafePointer(sumRight + g * size), count) }
            }
            for g in 0..<groups {
                for sum in [sumLeft + g * size, sumRight + g * size] {
                    sum.update(from: sum + hop, count: size - hop)
                    (sum + size - hop).update(repeating: 0, count: hop)
                }
            }
        }

        while try reader.advance() {
            transform(reader)
            hold()
            if reader.index >= reach { try finish(reader.index - reach, last: reader.index) }
            try report(reader, expectedSamples: expectedSamples, progress: progress, isCancelled: isCancelled)
        }
        for frame in max(0, reader.index - reach + 1)..<max(0, reader.index + 1) { try finish(frame, last: reader.index) }
        progress?(1)
    }
}

import Foundation

/// A set of small decision trees that vote (gradient boosting). They were trained on recordings whose
/// notes are known; see Docs/GUITAR_SHEET_MUSIC.md.
///
/// Every tree is a list of nodes. A node with a feature asks whether that value is at most its
/// threshold: if so the next node goes on, otherwise the one `skip` places further. A leaf adds its
/// value to the vote of its class.
struct DecisionTrees: Sendable {
    /// 1 for a yes-or-no question, otherwise one for every answer.
    let classCount: Int
    private let base: [Double]
    private let roots: [Int]
    private let features: [UInt8]
    private let skips: [UInt8]
    private let values: [Float]

    private static let leaf = UInt8.max

    /// Little-endian: class count and tree count (UInt16), a base vote per class (Float), then every
    /// tree as its node count (UInt16) and its nodes: feature, skip (UInt8 each) and value (Float).
    init?(base64: String) {
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return nil }
        let bytes = [UInt8](data)
        var place = 0
        func number() -> Int? {
            guard place + 2 <= bytes.count else { return nil }
            defer { place += 2 }
            return Int(bytes[place]) | Int(bytes[place + 1]) << 8
        }
        func float() -> Float? {
            guard place + 4 <= bytes.count else { return nil }
            defer { place += 4 }
            var bits: UInt32 = 0
            for k in 0..<4 { bits |= UInt32(bytes[place + k]) << UInt32(8 * k) }
            return Float(bitPattern: bits)
        }

        guard let classes = number(), let trees = number(), classes > 0 else { return nil }
        var base: [Double] = [], roots: [Int] = [], features: [UInt8] = [], skips: [UInt8] = [], values: [Float] = []
        for _ in 0..<classes {
            guard let value = float() else { return nil }
            base.append(Double(value))
        }
        for _ in 0..<trees {
            guard let nodes = number() else { return nil }
            roots.append(features.count)
            for _ in 0..<nodes {
                guard place + 2 <= bytes.count else { return nil }
                features.append(bytes[place])
                skips.append(bytes[place + 1])
                place += 2
                guard let value = float() else { return nil }
                values.append(value)
            }
        }
        classCount = classes
        self.base = base
        self.roots = roots
        self.features = features
        self.skips = skips
        self.values = values
    }

    /// The votes for every class.
    func votes(_ row: [Double]) -> [Double] {
        var total = base
        for (tree, root) in roots.enumerated() {
            var node = root
            while features[node] != Self.leaf {
                node += Float(row[Int(features[node])]) <= values[node] ? 1 : Int(skips[node])
            }
            total[tree % classCount] += Double(values[node])
        }
        return total
    }

    /// How likely "yes" is.
    func probability(_ row: [Double]) -> Double { 1 / (1 + exp(-votes(row)[0])) }

    /// How likely every answer is.
    func probabilities(_ row: [Double]) -> [Double] {
        let votes = self.votes(row), top = votes.max() ?? 0
        let shares = votes.map { exp($0 - top) }, sum = shares.reduce(0, +)
        return shares.map { $0 / sum }
    }
}

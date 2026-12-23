import Foundation

extension ScoreDocument {
    /// How to count the music, in words: everything about its rhythm that isn't plain 4/4.
    var countingHints: [String] {
        var hints: [String] = []
        let usual = [beatsPerBar, beatUnit]
        if usual != [4, 4] {
            let groups = bars.first { $0.meter == usual }?.groups
            hints.append(Self.hint(for: usual, groups: groups ?? []))
        }
        if Set(bars.compactMap(\.meter)).count > 1 {
            hints.append("The time signature changes along the way: watch for new numbers at the start of a bar.")
        }
        if feel == "swing" {
            hints.append("Swing: hold the first of every two eighth notes longer, and let the second one come late.")
        }
        let beats = bars.lazy.flatMap(\.beats)
        if beats.contains(where: { $0.tuplet != nil }) {
            hints.append("A small 3 joins three notes that take the time of two.")
        }
        if beats.contains(where: { $0.pick != nil }) {
            hints.append("⊓ is a strum down, V a strum up.")
        }
        return hints
    }

    private static func hint(for meter: [Int], groups: [Int]) -> String {
        let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        func word(_ number: Int) -> String { numbers.indices.contains(number - 1) ? numbers[number - 1] : "\(number)" }
        let name = "\(meter[0])/\(meter[1])"
        if meter[1] == 4 { return "\(name): count \(word(meter[0])) beats to every bar." }
        if groups.allSatisfy({ $0 == 3 }) {
            return "\(name): count \(word(meter[0] / 3)) beats to every bar, each split in three."
        }
        let counts = groups.map { group in (["ONE"] + (2...max(2, group)).map(word)).joined(separator: " ") }
        return "\(name): count the eighth notes in groups, \(counts.joined(separator: ", "))."
    }
}

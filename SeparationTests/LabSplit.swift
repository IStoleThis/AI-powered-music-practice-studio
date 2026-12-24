import XCTest
@testable import MusicPracticeCore

/// Temporary: writes the splitter's test guitars and what it makes of them, to compare with the prototype.
final class LabSplit: XCTestCase {
    func testWrite() throws {
        guard let out = ProcessInfo.processInfo.environment["LAB_OUT"] else { return }
        let folder = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        typealias T = GuitarPartSplitterTests
        func save(_ x: [Float], _ name: String) throws {
            var bytes = Data(capacity: 2 * x.count)
            for v in x { withUnsafeBytes(of: Int16(max(-32767, min(32767, (v * 32767).rounded()))).littleEndian) { bytes.append(contentsOf: $0) } }
            try bytes.write(to: folder.appendingPathComponent(name))
        }
        func back(_ x: [Float]) -> [Float] { x.map { ($0 * 32767).rounded() / 32767 } }
        let a = back(T.rhythmA), b = back(T.rhythmB), lead = back(T.lead)
        try save(a, "rhythmA.i16")
        try save(b, "rhythmB.i16")
        try save(lead, "lead.i16")
        try save(T.acoustic, "acoustic.i16")
        let middle = Float(0.5.squareRoot())
        let track = (left: zip(a, lead).map { $0 + middle * $1 }, right: zip(b, lead).map { $0 + middle * $1 })
        let analysis = try GuitarPartSplitter.analyze(open: { ArraySource(track) }, expectedSamples: track.left.count)
        var parts = [[Float]](repeating: [], count: analysis.parts.count)
        try GuitarPartSplitter.split(analysis, source: ArraySource(track)) { index, left, _, count in
            parts[index].append(contentsOf: UnsafeBufferPointer(start: left, count: count))
        }
        for (index, part) in parts.enumerated() { try save(part, "part\(index).i16") }
        try JSONEncoder().encode(analysis.presence).write(to: folder.appendingPathComponent("presence.json"))
        print("LAB split \(analysis.parts.map(\.title)) presence \(analysis.presence.map(\.count))")
    }
}

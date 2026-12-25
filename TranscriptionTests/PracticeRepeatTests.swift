import XCTest
@testable import MusicPracticeCore

final class PracticeRepeatTests: XCTestCase {
    /// Bars of two seconds after a one-second intro.
    private let bars = (0..<6).map { index in
        ScoreDocument.Bar(beats: [], sync: [], start: 1 + Double(index) * 2, end: 3 + Double(index) * 2)
    }

    private func span(_ mode: RepeatMode, songEnd: Double = 14) -> RepeatSpan? {
        RepeatSpan(mode, bars: bars, songEnd: songEnd)
    }

    func testWhatRepeats() {
        XCTAssertNil(span(.off))
        XCTAssertEqual(span(.bar(0)), RepeatSpan(start: 1, end: 3))
        XCTAssertEqual(span(.bars(2...4)), RepeatSpan(start: 5, end: 11))
        XCTAssertEqual(span(.bars(3...3)), span(.bar(3)))
        XCTAssertEqual(span(.song), RepeatSpan(start: 0, end: 14), "with the intro and the ending")
    }

    func testStaysInsideTheSong() {
        XCTAssertEqual(span(.bars(4...5), songEnd: 12.5), RepeatSpan(start: 9, end: 12.5), "the recording can stop inside the last bar")
        XCTAssertNil(span(.bar(5), songEnd: 11), "nothing left to repeat")
        XCTAssertNil(span(.bars(4...9)), "bars that aren't there")
        XCTAssertNil(RepeatSpan(.bar(0), bars: [], songEnd: 14))
        XCTAssertNil(span(.song, songEnd: 0))
    }

    func testTurnsBackOnlyWhenPlayingThroughTheEnd() throws {
        let chosen = try XCTUnwrap(span(.bars(2...4)))
        XCTAssertTrue(chosen.turnsBack(from: 0), "playing into the chosen bars from before them")
        XCTAssertTrue(chosen.turnsBack(from: 7))
        XCTAssertTrue(chosen.turnsBack(from: 11.05), "a little late")
        XCTAssertFalse(chosen.turnsBack(from: 12), "the player went to a later part of the song")
    }

    func testRepeatsAreDroppedWithTheirBars() {
        XCTAssertEqual(RepeatMode.bars(2...4).limited(toBars: 5), .bars(2...4))
        XCTAssertEqual(RepeatMode.bars(2...4).limited(toBars: 4), .off)
        XCTAssertEqual(RepeatMode.bar(3).limited(toBars: 0), .off)
        XCTAssertEqual(RepeatMode.song.limited(toBars: 0), .song)
        XCTAssertEqual(RepeatMode.off.limited(toBars: 3), .off)
    }

    func testExtendingARepeatByTappingAnAdjacentBar() {
        XCTAssertEqual(RepeatMode.bars(2...4).extended(to: 5, count: 8), .bars(2...5))
        XCTAssertEqual(RepeatMode.bars(2...4).extended(to: 1, count: 8), .bars(1...4))
        XCTAssertEqual(RepeatMode.bar(3).extended(to: 4, count: 8), .bars(3...4))
        XCTAssertEqual(RepeatMode.bar(3).extended(to: 2, count: 8), .bars(2...3))
        XCTAssertEqual(RepeatMode.bars(2...4).extended(to: 3, count: 8), .bars(2...4), "tapping inside the range does not change it")
        XCTAssertEqual(RepeatMode.bars(2...4).extended(to: 6, count: 8), .bars(2...4), "only the immediately adjacent bar is added")
        XCTAssertEqual(RepeatMode.off.extended(to: 2, count: 8), .off)
        XCTAssertEqual(RepeatMode.bars(2...4).extended(to: 8, count: 8), .bars(2...4), "out-of-range taps are ignored")
    }

    func testPreviousBar() {
        for mode in [RepeatMode.off, .bar(3), .song, .bars(2...4)] {
            XCTAssertEqual(mode.previousBar(from: 3, secondsIn: 1), 3, "back to the start of this bar first")
            XCTAssertEqual(mode.previousBar(from: 3, secondsIn: 0.1), 2)
        }
        XCTAssertEqual(RepeatMode.off.previousBar(from: 0, secondsIn: 0), 0)
        XCTAssertEqual(RepeatMode.bars(2...4).previousBar(from: 2, secondsIn: 0.1), 2, "doesn't leave the chosen bars")
        XCTAssertEqual(RepeatMode.bars(2...4).previousBar(from: 5, secondsIn: 0.1), 4, "walks back into them")
    }

    func testNextBar() {
        XCTAssertEqual(RepeatMode.off.nextBar(from: 2, count: 6), 3)
        XCTAssertEqual(RepeatMode.off.nextBar(from: 5, count: 6), 5, "stops at the last bar")
        XCTAssertEqual(RepeatMode.bar(2).nextBar(from: 2, count: 6), 3)
        XCTAssertEqual(RepeatMode.bars(2...4).nextBar(from: 3, count: 6), 4)
        XCTAssertEqual(RepeatMode.bars(2...4).nextBar(from: 4, count: 6), 2, "starts the chosen bars again")
        XCTAssertEqual(RepeatMode.bars(2...4).nextBar(from: 5, count: 6), 5, "outside them it's just the next bar")
        XCTAssertEqual(RepeatMode.song.nextBar(from: 5, count: 6), 0, "and the song")
        XCTAssertEqual(RepeatMode.off.nextBar(from: 0, count: 0), 0)
    }

    func testPickingBarsByTapping() {
        var picker = BarPicker(bars: 3...3, count: 8)
        XCTAssertEqual(picker.step, .first)
        picker.tap(5)
        XCTAssertEqual(picker.bars, 5...5)
        XCTAssertEqual(picker.step, .last)
        picker.tap(7)
        XCTAssertEqual(picker.bars, 5...7)
        XCTAssertEqual(picker.step, .done)
        picker.tap(4)
        XCTAssertEqual(picker.bars, 4...4, "a third tap starts over")
        picker.tap(1)
        XCTAssertEqual(picker.bars, 1...4, "the last bar can be tapped first")
        picker.tap(2)
        picker.tap(2)
        XCTAssertEqual(picker.bars, 2...2, "one bar is fine too")
        picker.tap(8)
        XCTAssertEqual(picker.bars, 2...2, "there is no such bar")
    }

    func testPickingBarsWithTheButtons() {
        var picker = BarPicker(bars: 2...4, count: 6)
        picker.setLast(5)
        XCTAssertEqual(picker.bars, 2...5)
        picker.setFirst(3)
        XCTAssertEqual(picker.bars, 3...5)
        XCTAssertEqual(picker.step, .done)
        picker.setLast(1)
        XCTAssertEqual(picker.bars, 1...1, "the first bar makes way")
        picker.setFirst(4)
        XCTAssertEqual(picker.bars, 4...4, "and so does the last")
        picker.setLast(6)
        picker.setFirst(-1)
        XCTAssertEqual(picker.bars, 4...4, "never outside the score")
        picker.tap(0)
        XCTAssertEqual(picker.bars, 0...0, "a tap after that starts over")
    }

    func testPickerKeepsToTheScore() {
        XCTAssertEqual(BarPicker(bars: 3...9, count: 6).bars, 3...5)
        XCTAssertEqual(BarPicker(bars: 8...9, count: 6).bars, 5...5)
        XCTAssertEqual(BarPicker(bars: 0...0, count: 0).bars, 0...0)
    }
}

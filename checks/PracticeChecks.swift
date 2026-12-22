import XCTest

/// Uses the practice screen the way a player does: real taps, real menus, a real rotation.
final class PracticeChecks: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.istolethis.musicpractice")
    private let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? "/tmp/checks")
    private var logPath: String { folder.appendingPathComponent("log-\(logNumber).txt").path }
    /// Seconds since 1970, so no launch overwrites the notes of another.
    private var logNumber = 0
    private static let question = "Did you play it all the way through?"

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() { app.terminate() }

    // MARK: - Helpers

    private func launch(_ arguments: [String]) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        logNumber = Int(Date().timeIntervalSince1970)
        app.launchArguments = ["-screenshotDemo", "YES", "-checkLog", logPath] + arguments
        app.launch()
    }

    private func launchLesson(_ more: [String] = []) {
        launch(["-screenshotTab", "learn", "-screenshotLesson", "YES", "-sheetMusicLayout", "tab"] + more)
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60), "the lesson opens")
        sleep(3)
    }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
        note("shot \(name)")
    }

    private func note(_ text: String) {
        print(String(format: "NOTE %.3f ", Date().timeIntervalSince1970) + text)
    }

    /// What the app wrote down since `moment`.
    private func log(since moment: Date = .distantPast) -> [String] {
        let text = (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init).filter {
            (Double($0.prefix { $0 != " " }) ?? 0) >= moment.timeIntervalSince1970
        }
    }

    private struct Tick { var time: Double; var playing: Bool; var bar: Int }
    private func ticks(since moment: Date) -> [Tick] {
        log(since: moment).compactMap { line in
            let parts = line.split(separator: " ")
            guard parts.count >= 5, parts[1] == "AT", let time = Double(parts[2]), let bar = Int(parts[4].dropFirst(4)) else { return nil }
            return Tick(time: time, playing: parts[3] == "playing=yes", bar: bar)
        }
    }

    private func turns(since moment: Date) -> [String] { log(since: moment).filter { $0.contains(" TURN ") } }

    private func tap(_ button: String) {
        let element = app.buttons[button].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "there is a “\(button)” button")
        element.tap()
    }

    private func choose(_ item: String) {
        tap("Repeat")
        tap(item)
        sleep(1)
    }

    private func wait(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    /// Marks a stretch of playing, so the score page's own record of it can be looked at afterwards.
    private func phase(_ name: String, _ work: () -> Void) {
        note("BEGIN \(name)"); work(); note("END \(name)")
    }

    private func drag(from start: CGVector, to end: CGVector) {
        app.coordinate(withNormalizedOffset: start).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
        sleep(1)
    }

    // MARK: - Checks

    func test1RepeatingTheWholeSong() {
        launchLesson()
        XCTAssertFalse(app.staticTexts["Hum the tune as you play: it helps you keep your place."].exists, "how to play it starts minimized")
        shot("t01-lesson-open")
        tap("Repeat")
        sleep(1)
        shot("t02-repeat-menu")
        tap("Whole song")
        sleep(1)
        shot("t03-repeating-song")
        let start = Date()
        note("PLAY")
        tap("Play")
        phase("whole song, upright, tab") {
            wait(5)
            shot("t04-playing")
            wait(24)
        }
        shot("t05-second-time")
        XCTAssertFalse(app.staticTexts[Self.question].exists, "nothing pops up while the song repeats")
        let turned = turns(since: start)
        note("turns: \(turned)")
        XCTAssertEqual(turned.count, 1, "went back to the start once")
        let times = ticks(since: start.addingTimeInterval(3))
        XCTAssertTrue(!times.isEmpty && times.allSatisfy(\.playing), "kept playing without a break")
        XCTAssertGreaterThan(times.map(\.time).max() ?? 0, 24)
        note("PAUSE")
        tap("Pause")
        wait(2)
        shot("t06-paused")
    }

    func test2TheQuestionAtTheEnd() {
        launchLesson()
        app.sliders["Song position"].firstMatch.adjust(toNormalizedSliderPosition: 0.9)
        tap("Play")
        XCTAssertTrue(app.staticTexts[Self.question].waitForExistence(timeout: 30), "asks how it went when nothing repeats")
        sleep(1)
        shot("t10-question")
        let start = Date()
        tap("Keep practicing")
        wait(4)
        XCTAssertFalse(app.staticTexts[Self.question].exists)
        shot("t11-keep-practicing")
        wait(25)
        XCTAssertFalse(app.staticTexts[Self.question].exists, "doesn't ask again after the next time through")
        XCTAssertEqual(turns(since: start).count, 1, "and goes on from the top")
        shot("t12-still-practicing")
        tap("Done")
        XCTAssertTrue(app.staticTexts[Self.question].waitForExistence(timeout: 10), "Done asks")
        tap("Yes, I played it")
        sleep(2)
        shot("t13-result")
        // Switched off altogether.
        tap("Keep practicing")
        wait(2)
        tap("Pause")
        choose("Off")
        tap("Score settings")
        sleep(1)
        shot("t14-settings")
        tap("Ask how it went")
        sleep(1)
        app.sliders["Song position"].firstMatch.adjust(toNormalizedSliderPosition: 0.9)
        tap("Play")
        wait(8)
        XCTAssertFalse(app.staticTexts[Self.question].exists, "turned off: nothing pops up")
        XCTAssertTrue(app.buttons["Play"].firstMatch.exists, "the song just ends")
        shot("t15-ended-quietly")
        tap("Score settings")
        tap("Ask how it went")
    }

    func test3ChoosingBars() {
        launch(["-screenshotTab", "practice", "-screenshotSheet", "YES", "-sheetMusicLayout", "tab"])
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60))
        sleep(4)
        choose("Choose bars…")
        shot("t20-choose-first")
        let score = app.webViews.firstMatch
        XCTAssertTrue(app.staticTexts["Tap the first bar"].exists)
        score.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.35)).tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Now tap the last bar"].exists, "a tap on the score picks the first bar")
        shot("t21-choose-last")
        score.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        sleep(1)
        shot("t22-chosen")
        var start = Date()
        tap("Play these bars")
        phase("bars 3-4, upright, tab") {
            wait(4)
            shot("t23-playing-chosen")
            wait(14)
        }
        let played = ticks(since: start.addingTimeInterval(1))
        note("bars heard: \(Set(played.map(\.bar)).sorted()), turns: \(turns(since: start))")
        XCTAssertGreaterThanOrEqual(turns(since: start).count, 1)
        XCTAssertTrue(!played.isEmpty && played.allSatisfy(\.playing))
        tap("Next bar")
        tap("Pause")
        // One bar, and moving it along.
        choose("This bar")
        start = Date()
        tap("Play")
        phase("this bar, upright, tab") {
            wait(6)
            shot("t24-this-bar")
        }
        let first = Set(ticks(since: start.addingTimeInterval(1)).map(\.bar))
        tap("Next bar")
        let moved = Date()
        phase("the bar after it, upright, tab") { wait(6) }
        let second = Set(ticks(since: moved.addingTimeInterval(1.5)).map(\.bar))
        note("this bar: \(first.sorted()), after Next bar: \(second.sorted()), turns \(turns(since: start))")
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertNotEqual(first, second)
        tap("Pause")
        // Opening the chooser and backing out again.
        choose("Choose bars…")
        tap("Cancel")
        sleep(1)
        shot("t25-cancelled")
    }

    func test4Sideways() {
        launchLesson()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("t30-sideways")
        tap("Play")
        phase("lesson, sideways, tab") {
            wait(5)
            shot("t31-sideways-playing")
            wait(12)
        }
        tap("Pause")
        sleep(2)
        tap("Repeat")
        sleep(1)
        shot("t32-sideways-menu")
        tap("Choose bars…")
        sleep(2)
        shot("t33-sideways-choosing")
        let dones = app.buttons.matching(identifier: "Done").allElementsBoundByIndex
        note("Done buttons: \(dones.map { "\($0.frame) enabled \($0.isEnabled) hittable \($0.isHittable)" })")
        note("what is there: " + app.debugDescription.split(separator: "\n").filter { $0.contains("Done") }.joined(separator: " | "))
        let score = app.webViews.firstMatch
        score.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        sleep(1)
        score.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.45)).tap()
        sleep(1)
        shot("t34-sideways-chosen")
        tap("Play these bars")
        phase("two bars, sideways, tab") { wait(14) }
        shot("t36-sideways-repeating")
        tap("Pause")
        sleep(2)
        // Can the player get to what is below the score, by the strip at the bottom or beside it?
        let below = app.staticTexts["What you hear"].firstMatch
        let resting = below.frame.minY
        drag(from: CGVector(dx: 0.3, dy: 0.78), to: CGVector(dx: 0.3, dy: 0.15))
        let byStrip = below.frame.minY
        shot("t37-sideways-dragged-strip")
        drag(from: CGVector(dx: 0.5, dy: 0.25), to: CGVector(dx: 0.5, dy: 0.98))
        drag(from: CGVector(dx: 0.5, dy: 0.25), to: CGVector(dx: 0.5, dy: 0.98))
        let back = below.frame.minY
        drag(from: CGVector(dx: 0.045, dy: 0.7), to: CGVector(dx: 0.045, dy: 0.1))
        let bySide = below.frame.minY
        shot("t38-sideways-dragged-side")
        note("below the score at \(Int(resting)); after dragging the strip \(Int(byStrip)); back \(Int(back)); after dragging the side \(Int(bySide))")
        XCTAssertLessThan(byStrip, resting - 60, "dragging the strip below the score scrolls the page")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        shot("t35-upright-again")
    }

    func test5SidewaysSong() {
        launch(["-screenshotTab", "practice"])
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 60))
        XCUIDevice.shared.orientation = .landscapeRight
        sleep(3)
        shot("t40-practice-sideways")
        app.terminate()
        launch(["-screenshotTab", "practice", "-screenshotSheet", "YES", "-screenshotSheetPlay", "YES", "-sheetMusicLayout", "both"])
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60))
        phase("song, sideways, both") {
            sleep(6)
            shot("t41-song-sideways-playing")
            sleep(8)
        }
    }
}

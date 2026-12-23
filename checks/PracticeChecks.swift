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

    /// Opens a course lesson. `harder` starts at the "Make it harder" card with "Get faster" on.
    private func launchLesson(_ id: String, harder: Bool = false) {
        launch(["-screenshotTab", "learn", "-screenshotLessonID", id, harder ? "-screenshotHarder" : "-screenshotLesson", "YES", "-sheetMusicLayout", "tab"])
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 120), "the lesson opens")
        sleep(4)
    }

    /// Flips a switch by its title: a tap on the knob, not on the text.
    private func flip(_ title: String) {
        let element = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "there is a “\(title)” switch")
        note("\(title) was \(element.value ?? "?")")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        note("\(title) is \(element.value ?? "?")")
    }

    private func text(containing part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    /// Taps the button on top that starts with `part`: a menu can have the same words as the page below.
    private func tapVisible(startingWith part: String) {
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", part))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 10), "there is a button “\(part)…”")
        let found = all.allElementsBoundByIndex
        note("“\(part)…”: \(found.map { "\($0.label.prefix(40)) hittable \($0.isHittable)" })")
        (found.last { $0.isHittable } ?? all.firstMatch).tap()
    }

    private func button(startingWith part: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", part)).firstMatch
    }

    private func see(_ part: String, _ why: String, timeout: Double = 10, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(text(containing: part).waitForExistence(timeout: timeout), "\(why): “\(part)”", file: file, line: line)
    }

    /// Scrolls the page by its margin, where nothing else reacts to a drag.
    private func scroll(down: Bool) {
        drag(from: CGVector(dx: 0.012, dy: down ? 0.72 : 0.3), to: CGVector(dx: 0.012, dy: down ? 0.2 : 0.75))
    }

    private func scroll(to element: XCUIElement, down: Bool = true) {
        for _ in 0..<12 where !(element.exists && element.isHittable) { scroll(down: down) }
    }

    /// Plays from here until the app asks how it went.
    private func playToTheEnd(within seconds: Double) {
        tap("Play")
        XCTAssertTrue(app.staticTexts[Self.question].waitForExistence(timeout: seconds), "asks at the end")
        sleep(1)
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

    /// Until the repeat has gone back to the start.
    private func waitForTurn(since moment: Date) {
        for _ in 0..<120 where turns(since: moment).isEmpty { wait(0.5) }
        XCTAssertFalse(turns(since: moment).isEmpty, "starts over")
        note("bar \(ticks(since: moment).last?.bar ?? 0) after the turn")
    }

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

    func test1GetFaster() {
        launchLesson("8-1", harder: true)
        see("getting faster", "says so next to the bar")
        shot("h01-faster")
        let start = Date()
        tap("Play")
        wait(48)
        shot("h02-faster-later")
        let rounds = log(since: start).filter { $0.contains(" ROUND ") }
        note("rounds: \(rounds)")
        XCTAssertGreaterThanOrEqual(rounds.count, 3, "went around three times")
        for (line, speed) in zip(rounds, ["1.05", "1.10", "1.15"]) { XCTAssertTrue(line.hasSuffix("speed \(speed)"), line) }
        tap("Done")
        see("At 1.1×: three stars and the crown!", "counts the last full round")
        shot("h03-faster-question")
        tap("Yes, I played it")
        see("Crowned!", "gives the crown")
        sleep(1)
        shot("h04-crowned")
        tap("Keep practicing")
        wait(3)
        tap("Pause")
        // Switching the repeat off ends it.
        choose("Off")
        XCTAssertFalse(text(containing: "getting faster").exists, "stops with the repeat")
        shot("h05-faster-off")
    }

    func test2ClickDropsOut() {
        launchLesson("14-2", harder: true)
        flip("Get faster")
        flip("Click drops out")
        shot("h10-click")
        let start = Date()
        tap("Play")
        wait(42)
        tap("Pause")
        let clicks = log(since: start).filter { $0.contains(" CLICK ") }
        note("click lines: \(clicks.count)")
        XCTAssertFalse(clicks.isEmpty)
        // Turned off in the middle of a silence, the click is back.
        flip("Click drops out")
        shot("h11-click-off")
    }

    func test3FromMemory() {
        launchLesson("14-4")
        shot("h20-before")
        let memory = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "From memory")).firstMatch
        scroll(to: memory)
        shot("h21-card")
        flip("From memory")
        XCTAssertFalse(app.staticTexts["Play now"].exists || app.staticTexts["Get ready"].exists, "the fretboard goes away too")
        let peek = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Hold to peek")).firstMatch
        scroll(to: peek, down: false)
        shot("h22-hidden")
        playToTheEnd(within: 60)
        see("At full speed, from memory: three stars and the crown!", "knows the notes were hidden")
        shot("h23-memory-question")
        tap("Yes, I played it")
        see("Crowned!", "gives the crown")
        // Peeking spoils it.
        tap("Keep practicing")
        var start = Date()
        wait(4)
        // The workflow takes a picture as soon as the app says that the notes show.
        peek.press(forDuration: 4)
        wait(1)
        shot("h25-hidden-again")
        note("peeks: \(log().filter { $0.contains(" PEEK ") })")
        XCTAssertEqual(turns(since: start).count, 0, "still the round with the peek")
        waitForTurn(since: start)
        tap("Done")
        XCTAssertTrue(app.staticTexts[Self.question].waitForExistence(timeout: 10))
        see("At full speed: three stars.", "the round before had a peek, so no crown")
        shot("h26-after-peek")
        // A full round without one.
        tap("Keep practicing")
        start = Date()
        waitForTurn(since: start)
        tap("Done")
        see("At full speed, from memory: three stars and the crown!", "the round before was from memory")
        shot("h26b-after-hidden-round")
    }

    func test4Boss() {
        launchLesson("15-5")
        see("Boss", "the title says what it is")
        shot("h30-boss")
        tap("Playback speed")
        tap("0.7×")
        sleep(1)
        tap("Done")
        see("It takes 0.75× to beat the boss.", "says what is missing")
        shot("h31-boss-slow")
        tap("Yes, I played it")
        see("So close!", "not beaten")
        XCTAssertFalse(button(startingWith: "Next:").exists, "nothing opens")
        shot("h32-boss-not-beaten")
        tap("Keep practicing")
        wait(3)
        tap("Pause")
        tap("Playback speed")
        tap("0.75×")
        sleep(1)
        tap("Done")
        tap("Yes, I played it")
        see("Boss beaten!", "beaten at 0.75×")
        see("tier unlocked", "and Master opens", timeout: 5)
        shot("h33-boss-beaten")
        button(startingWith: "Next:").tap()
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60), "the next lesson opens")
        sleep(3)
        shot("h34-next")
        see("First taps", "it is the first of the Master tier")
    }

    func test5Tuning() {
        launchLesson("17-1")
        see("Tune to FACGCE first", "asks for another tuning")
        shot("h40-tuning")
        app.buttons["String 6: F"].firstMatch.tap()
        tap("I'm in tune")
        sleep(1)
        XCTAssertFalse(text(containing: "Tune to FACGCE").exists, "goes away")
        shot("h41-tuned")
        tap("Done")
        tap("Yes, I played it")
        sleep(1)
        button(startingWith: "Next:").tap()
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60))
        sleep(4)
        see("Porch light", "the next lesson")
        XCTAssertFalse(text(containing: "Tune to FACGCE").exists, "still in tune for the next lesson")
        shot("h42-next-in-tune")
        tap("Close lesson")
        sleep(2)
        shot("h43-closed")
    }

    func test6SkipAhead() {
        launch(["-screenshotTab", "learn", "-screenshotScroll", "tiers"])
        let god = button(startingWith: "God")
        XCTAssertTrue(god.waitForExistence(timeout: 60))
        sleep(2)
        god.tap()
        sleep(1)
        let skip = app.buttons["Skip ahead to this tier"].firstMatch
        scroll(to: skip)
        shot("h50-locked-tier")
        skip.tap()
        sleep(1)
        shot("h51-really")
        app.buttons["Skip ahead"].firstMatch.tap()
        sleep(2)
        shot("h52-skipped")
        for _ in 0..<8 { scroll(down: false) }
        shot("h53-top")
        see("Level 21 of 25", "the player is at the first God level")
        tap("Continue")
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60), "and can play it")
        sleep(3)
        shot("h54-shred")
    }

    func test7Chords() {
        launch(["-screenshotTab", "guitar", "-screenshotChord", "YES"])
        XCTAssertTrue(app.staticTexts["Chords to know"].waitForExistence(timeout: 60))
        sleep(2)
        shot("h60-chords")
        tap("7ths")
        sleep(1)
        button(startingWith: "A seventh").tap()
        sleep(1)
        see("A seventh", "names the chord")
        see("A · E · G · C♯ · E", "and its notes")
        shot("h61-a7")
        button(startingWith: "See all").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        sleep(1)
        shot("h62-all")
        search.tap()
        search.typeText("F#m")
        sleep(1)
        shot("h63-search")
        button(startingWith: "F♯ minor:").tap()
        sleep(1)
        shot("h63b-searched-and-tapped")
        note("buttons while searching: \(app.buttons.allElementsBoundByIndex.prefix(40).map(\.label).filter { !$0.contains("string") && $0.count > 1 })")
        for name in ["Cancel", "Close", "close", "cancel"] where !app.buttons["Done"].exists && app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap(); sleep(1) }
        tap("Done")
        sleep(1)
        see("F♯ minor", "shows it on the neck")
        shot("h64-fsharp-minor")
        tap("Clear")
        see("Build a chord", "and can start over")
        let neck = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "A string, fret 3, C")).firstMatch
        scroll(to: neck)
        neck.tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "G string, fret 5, C")).firstMatch.tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "D string, fret 5, G")).firstMatch.tap()
        sleep(1)
        shot("h65-built")
        see("C5", "names a shape of your own")
    }

    func test9SongSideways() {
        launch(["-screenshotTab", "practice", "-screenshotSheet", "YES", "-sheetMusicLayout", "tab"])
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 120))
        sleep(4)
        let memory = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "From memory")).firstMatch
        scroll(to: memory)
        shot("h80-song-harder")
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Click drops out")).firstMatch.exists, "songs have no click")
        flip("Get faster")
        flip("From memory")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        for _ in 0..<5 { drag(from: CGVector(dx: 0.045, dy: 0.25), to: CGVector(dx: 0.045, dy: 0.7)) }
        shot("h81-song-sideways-hidden")
        tap("Play")
        wait(5)
        shot("h82-song-sideways-playing")
        tap("Pause")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        shot("h83-song-upright-hidden")
    }

    func test8MathRiff() {
        launch(["-screenshotTab", "learn", "-screenshotScroll", "riffs"])
        XCTAssertTrue(app.buttons["Math"].waitForExistence(timeout: 60))
        sleep(2)
        tap("Math")
        app.buttons["Riff level"].firstMatch.tap()
        sleep(1)
        shot("h70-level-menu")
        tapVisible(startingWith: "God")
        sleep(1)
        shot("h71-god-levels")
        tapVisible(startingWith: "25. God mode")
        sleep(1)
        tap("Another")
        sleep(1)
        see("Level 25 · Math", "makes a riff at that level")
        shot("h72-math-riff")
        tap("Practice it")
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 60))
        sleep(4)
        shot("h73-riff-open")
        tap("Play")
        wait(6)
        shot("h74-riff-playing")
    }
}

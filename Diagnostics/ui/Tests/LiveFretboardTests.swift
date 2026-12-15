import XCTest

final class LiveFretboardTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.istolethis.musicpractice")
    private var neck: XCUIElement { app.descendants(matching: .any)["Guitar neck"].firstMatch }
    private var place: String { neck.value as? String ?? "no value" }
    private var next: XCUIElement { app.buttons["Next note or chord"].firstMatch }
    private var previous: XCUIElement { app.buttons["Previous note or chord"].firstMatch }
    private var play: XCUIElement { app.buttons["Play"].firstMatch }
    private var pause: XCUIElement { app.buttons["Pause"].firstMatch }

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ arguments: String...) {
        app.terminate()
        app.launchArguments = ["-screenshotDemo", "YES"] + arguments
        app.launch()
    }

    private func openLive(at time: String) {
        launch("-screenshotTab", "guitar", "-screenshotTime", time)
        XCTAssertTrue(app.buttons["Live"].waitForExistence(timeout: 90))
        app.buttons["Live"].firstMatch.tap()
        XCTAssertTrue(neck.waitForExistence(timeout: 20), "no neck")
    }

    /// Half speed makes the 24-second demo song last 48 seconds; taps are slow while it plays.
    private func halfSpeed() {
        app.buttons["Playback speed"].firstMatch.tap()
        app.buttons["0.5×"].firstMatch.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
    }
    /// The time on the left of the slider.
    private var clock: String { app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+:[0-9][0-9]'")).allElementsBoundByIndex.map(\.label).first ?? "?" }

    private func shot(_ name: String) {
        let device = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "phone"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "/tmp/ui-shots/\(device.replacingOccurrences(of: ",", with: "_"))-\(name).png"))
    }

    private func note(_ text: String) { print("CHECK \(text)") }

    func test1StepsThroughTheSong() {
        openLive(at: "5.6")
        XCTAssertEqual(place, "Frets 0 2 2 x x x")
        shot("chord")
        var seen = [place]
        for expected in ["Frets 3 x 0 0 x x", "Frets x 0 2 2 x x", "Open high E string", "B string · 3rd fret"] {
            next.tap(); XCTAssertEqual(place, expected); seen.append(place)
        }
        shot("single-note")
        for expected in ["Open high E string", "Frets x 0 2 2 x x", "Frets 3 x 0 0 x x", "Frets 0 2 2 x x x", "Low E string · 3rd fret"] {
            previous.tap(); XCTAssertEqual(place, expected); seen.append(place)
        }
        note("steps: \(seen)")
        XCTAssertTrue(play.exists, "stepping must not start playback")
        app.buttons["Hear this again"].firstMatch.tap()
        XCTAssertEqual(place, "Low E string · 3rd fret")

        // From the middle of a chord, back returns to its start first.
        openLive(at: "6.2")
        previous.tap(); XCTAssertEqual(place, "Frets 0 2 2 x x x")
        previous.tap(); XCTAssertEqual(place, "Low E string · 3rd fret")

        // Both ends of the song.
        openLive(at: "0.1")
        note("before the first note: \(place)")
        shot("before-first-note")
        previous.tap(); XCTAssertEqual(place, "")
        next.tap(); XCTAssertEqual(place, "Open low E string")
    }

    func test2FollowsPlayback() {
        openLive(at: "4.0")
        play.tap()
        var seen: [String] = [], shown = false
        let start = Date()
        while Date().timeIntervalSince(start) < 6 {
            let now = place
            if seen.last != now { seen.append(now) }
            if now == "Frets x 0 2 2 x x", !shown { shot("playing-chord"); shown = true }
        }
        note("while playing: \(seen)")
        XCTAssertTrue(seen.contains("Frets 0 2 2 x x x"))
        XCTAssertGreaterThan(seen.count, 5)
        // Skipping while it plays keeps playing.
        next.tap(); previous.tap(); previous.tap()
        XCTAssertTrue(pause.exists)
        pause.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        let stopped = place
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(place, stopped)
        // Slower.
        app.buttons["Playback speed"].firstMatch.tap()
        XCTAssertTrue(app.buttons["0.5×"].waitForExistence(timeout: 5))
        shot("speed-menu")
        app.buttons["0.5×"].firstMatch.tap()
        play.tap(); Thread.sleep(forTimeInterval: 1); shot("playing-half-speed")
        XCTAssertTrue(pause.exists)
    }

    func test3SoundMenu() {
        openLive(at: "0.1")
        let guitarOnly = app.buttons["Sound: guitar only"].firstMatch
        XCTAssertTrue(guitarOnly.waitForExistence(timeout: 5))
        halfSpeed()
        play.tap()
        let opened = Date()
        guitarOnly.tap()
        XCTAssertTrue(app.buttons["Instrument mix"].waitForExistence(timeout: 5))
        shot("sound-menu")
        note(String(format: "sound menu while playing: %.1f s", Date().timeIntervalSince(opened)))
        app.buttons["Instrument mix"].firstMatch.tap()
        let mix = app.buttons["Sound: Instrument mix"].firstMatch
        XCTAssertTrue(mix.waitForExistence(timeout: 5))
        XCTAssertTrue(pause.exists, "changing the sound must not stop the music (at \(clock))")
        shot("playing-mix")
        mix.tap()
        XCTAssertTrue(app.buttons["Guitar only"].waitForExistence(timeout: 5))
        app.buttons["Guitar only"].firstMatch.tap()
        XCTAssertTrue(guitarOnly.waitForExistence(timeout: 5))
        XCTAssertTrue(pause.exists, "back to the guitar must not stop the music (at \(clock))")
        note("after two sound changes: \(clock)")
        if pause.exists { pause.tap() }
        guitarOnly.tap()
        let rings = app.descendants(matching: .any)["Show the next notes"].firstMatch
        XCTAssertTrue(rings.waitForExistence(timeout: 5))
        rings.tap()
        Thread.sleep(forTimeInterval: 0.6)
        shot("without-next-notes")
        guitarOnly.tap(); _ = rings.waitForExistence(timeout: 5); rings.tap()
    }

    /// Practice plays the full song; Live plays the guitar alone; Practice gets its song back.
    func test3bFullSongComesBack() {
        openLive(at: "0.1")
        halfSpeed()
        app.tabBars.buttons["Practice"].firstMatch.tap()
        let song = app.segmentedControls.buttons["Full song"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        play.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        app.tabBars.buttons["Fretboard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Sound: guitar only"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(pause.exists, "keeps playing on Live (at \(clock))")
        app.tabBars.buttons["Practice"].firstMatch.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "keeps playing back on Practice")
        XCTAssertTrue(song.isSelected, "the full song is still chosen")
        pause.tap()
    }

    func test4TabsAndModes() {
        openLive(at: "1.0")
        play.tap()
        app.tabBars.buttons["Practice"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "still playing on Practice")
        note("Practice source: \(app.segmentedControls.buttons.allElementsBoundByIndex.map { "\($0.label)\($0.isSelected ? " ✓" : "")" })")
        app.tabBars.buttons["Fretboard"].firstMatch.tap()
        XCTAssertTrue(neck.waitForExistence(timeout: 5))
        XCTAssertTrue(pause.exists)
        // Explore has no play button, so the music stops.
        app.buttons["Explore"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Show every note"].firstMatch.waitForExistence(timeout: 5) || app.switches["Show every note"].exists)
        app.tabBars.buttons["Practice"].firstMatch.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5), "paused after leaving Live")
        // The button on the sheet music card opens Live mode.
        let button = app.buttons["Live fretboard"].firstMatch
        for _ in 0..<6 where !button.isHittable { app.swipeUp(velocity: .slow) }
        shot("practice-card")
        button.tap()
        XCTAssertTrue(neck.waitForExistence(timeout: 5), "the card's button opens Live")
    }

    func test5TappingFrets() {
        openLive(at: "5.6")
        // A string (second of six), around the fifth fret.
        neck.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.42)).tap()
        shot("live-tap")
        XCTAssertEqual(place, "Frets 0 2 2 x x x", "a tap must not move the song")
        app.buttons["Explore"].firstMatch.tap()
        let fret = app.buttons["A string, fret 2, B"].firstMatch
        XCTAssertTrue(fret.waitForExistence(timeout: 5))
        fret.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'A string · 2nd fret'")).firstMatch.waitForExistence(timeout: 5)
                      || app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS 'A string · 2nd fret'")).firstMatch.exists)
        shot("explore-tap")
    }

    func test6Landscape() {
        openLive(at: "5.6")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        shot("landscape")
        for button in [play, next, previous, app.buttons["Playback speed"].firstMatch, app.buttons["Sound: guitar only"].firstMatch] {
            XCTAssertTrue(button.isHittable, "\(button) is out of reach")
        }
        next.tap()
        XCTAssertEqual(place, "Frets 3 x 0 0 x x")
        play.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        shot("landscape-playing")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(neck.exists)
        shot("back-to-portrait")
    }

    func test7SetupStates() {
        launch("-screenshotTab", "guitar", "-screenshotEmpty", "YES", "-fretboardMode", "live")
        XCTAssertTrue(app.buttons["Choose a song"].waitForExistence(timeout: 90))
        app.buttons["Choose a song"].firstMatch.tap()
        XCTAssertFalse(app.buttons["Choose a song"].firstMatch.isHittable)
        launch("-screenshotTab", "guitar", "-screenshotNoNotes", "YES", "-fretboardMode", "live")
        XCTAssertTrue(app.buttons["Detect guitar notes"].waitForExistence(timeout: 90))
        app.buttons["Detect guitar notes"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 3) || neck.exists)
        shot("detecting")
        XCTAssertTrue(neck.waitForExistence(timeout: 240), "lights after detection")
        Thread.sleep(forTimeInterval: 1)
        note("detected from the live screen: \(place)")
        shot("detected")
    }

    /// Opens each menu while the song plays. A menu that keeps being rebuilt holds the test up until the music stops.
    func test8MenusWhilePlaying() {
        func time(_ name: String, _ open: () -> Void, item: String) {
            let start = Date()
            open()
            let found = app.buttons[item].firstMatch.waitForExistence(timeout: 5)
            note(String(format: "%@: %.1f s, item found: %@, still playing: %@", name, Date().timeIntervalSince(start),
                        found ? "yes" : "no", pause.exists ? "yes" : "behind the menu or stopped"))
            shot("menu-" + name.lowercased().replacingOccurrences(of: " ", with: "-"))
        }
        openLive(at: "0.1")
        halfSpeed()
        play.tap()
        time("Speed", { app.buttons["Playback speed"].firstMatch.tap() }, item: "0.75×")
        app.buttons["0.5×"].firstMatch.tap()
        app.tabBars.buttons["Practice"].firstMatch.tap()
        let add = app.buttons["Add a track file"].firstMatch
        for _ in 0..<6 where !add.isHittable { app.swipeUp(velocity: .slow) }
        time("Add a track", { add.tap() }, item: "Piano")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()

        launch("-screenshotTab", "practice", "-screenshotSheet", "YES", "-screenshotTime", "0.1")
        let settings = app.buttons["Score settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 90))
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Playback speed"].firstMatch.tap(); app.buttons["0.5×"].firstMatch.tap()
        play.tap()
        time("Score settings", { settings.tap() }, item: "Move one beat later")
        app.buttons["Move one beat later"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        shot("score-after-change")

        launch("-screenshotTab", "practice", "-screenshotTime", "0.1")
        XCTAssertTrue(play.waitForExistence(timeout: 90))
        play.tap()
        app.tabBars.buttons["Library"].firstMatch.tap()
        let song = app.staticTexts["Blues Shuffle in A"].firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        time("Library song", { song.press(forDuration: 1) }, item: "Delete")
    }
}

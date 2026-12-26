import SwiftUI
import UIKit

/// What plays for the guitar part while practising with the sheet music.
enum GuitarSound: String, CaseIterable, Identifiable {
    /// The guitar from the recording.
    case original
    /// The notes in the tab, played with the app's guitar sound.
    case tab
    /// No guitar, so the player can play the part themselves.
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Original"
        case .tab: return "From tab"
        case .off: return "Off"
        }
    }

    var explanation: String {
        switch self {
        case .original: return "The guitar from the recording."
        case .tab: return "The app plays the notes in the tab, so you hear exactly what's written."
        case .off: return "No guitar: play the part yourself along with the band."
        }
    }
}

/// Full-screen practice workspace for the current song's guitar part: the score (lighting up and
/// zooming in as the song plays, tap a note to jump there), where to put your fingers, what you
/// hear, and a transport that moves bar by bar and can repeat a bar, some bars or everything.
struct SheetMusicView: View {
    @ObservedObject var library: AudioLibrary
    /// What plays over and over. Kept outside this screen, so it is still set when it opens again.
    @Binding var repeats: RepeatMode
    /// Set when practising a lesson from the Learn tab: adds the lesson's guide, keeps the click
    /// on, and offers to finish the lesson.
    var lesson: LessonSession? = nil
    /// Called when a lesson has been played to the end, or the player taps Done.
    var onLessonFinished: ((LessonRun) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("sheetMusicLayout") private var layout: ScoreLayout = .both
    @AppStorage("sheetMusicZoom") private var zoom = 1.0
    @AppStorage("zoomWhilePlaying") private var zoomsWhilePlaying = true
    @AppStorage("askAfterLesson") private var asksAfterLesson = true
    @AppStorage("practiceGuitarSound") private var guitarSound: GuitarSound = .tab
    @StateObject private var guitarPart = GuitarPartPlayer()
    @StateObject private var loopAlarm = Alarm()
    @StateObject private var clickAlarm = Alarm()
    @ObservedObject private var power = PowerState.shared
    @State private var document: ScoreDocument?
    /// Changes whenever the score is rebuilt; cheaper to compare than the score itself.
    @State private var documentVersion = 0
    @State private var isRendered = false
    @State private var renderError: String?
    @State private var barIndex = 0
    /// Set while the player chooses which bars repeat.
    @State private var picker: BarPicker?
    /// The song was playing when choosing started.
    @State private var playsAfterChoosing = false
    /// The mix as it was before this screen opened, restored when it closes.
    @State private var savedMutes: Set<InstrumentStem>?
    @State private var savedSource: PlaybackSource?
    /// In a lesson: play along with the lesson's guitar, or just the click.
    @State private var lessonGuitarOn = true
    @State private var guideExpanded = false
    /// The guitar is tuned the way the lesson needs it.
    @State private var isTuned = false

    // What the player has turned on to make it harder.
    @State private var getsFaster = false
    @State private var clickDropsOut = false
    @State private var fromMemory = false
    @State private var isPeeking = false
    /// The notes were shown at some point during this run.
    @State private var hasPeeked = false
    /// Times the music has started over, to count bars with and without the click.
    @State private var roundsPlayed = 0
    /// How the last full round went, while the whole piece repeats.
    @State private var lastRound: LessonRun?

    private let zoomSteps = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5]
    private var bars: [ScoreDocument.Bar] { document?.bars ?? [] }
    /// A phone on its side: little height, so the music gets what there is.
    private var isCompact: Bool { verticalSizeClass == .compact }
    private var repeatSpan: RepeatSpan? { RepeatSpan(repeats, bars: bars, songEnd: library.playbackEnd) }
    private var hidesNotes: Bool { fromMemory && !isPeeking && picker == nil }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { area in
                ScrollViewReader { proxy in
                    ScrollView {
                        content(scoreHeight: scoreHeight(in: area.size.height))
                    }
                    .onAppear { showDemo(proxy) }
                    .onChange(of: isRendered) { rendered in
                        if rendered { showDrawnDemo(proxy) }
                    }
                    // The score is what matters after turning the phone, and for tapping bars.
                    .onChange(of: isCompact) { _ in
                        DispatchQueue.main.async { proxy.scrollTo("score", anchor: .top) }
                    }
                    .onChange(of: picker == nil) { closed in
                        if !closed { withAnimation { proxy.scrollTo("score", anchor: .top) } }
                    }
                }
            }
            PracticeTransport(library: library, barIndex: barIndex, barCount: bars.count, wholeName: wholeName,
                              isCompact: isCompact, getsFaster: getsFaster, repeats: $repeats, picker: $picker,
                              onChooseBars: chooseBars, onFinishChoosing: finishChoosing,
                              onStep: { goToBar(previous: $0) })
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .task(id: library.sheetMusicTranscription) { rebuild() }
        // A lesson's screen changes lessons itself; a song's closes when another song opens.
        .onChange(of: library.currentSong?.id) { _ in if lesson == nil { dismiss() } }
        .onReceive(library.clock.changes) { _ in tick() }
        .onReceive(library.ended) { playedToTheEnd() }
        .onChange(of: library.isAnythingPlaying) { _ in tick() }
        .onChange(of: repeats) { mode in
            if mode == .off { getsFaster = false }
            roundsPlayed = 0
            lastRound = nil
            tick()
        }
        .onChange(of: getsFaster) { isOn in
            lastRound = nil
            // There has to be a next time around.
            if isOn, repeats == .off { repeats = .song }
        }
        .onChange(of: clickDropsOut) { _ in
            roundsPlayed = 0
            tick()
        }
        .onChange(of: isPeeking) { peeking in if peeking { hasPeeked = true } }
        .onChange(of: fromMemory) { isOn in
            isPeeking = false
            lastRound = nil
            hasPeeked = isOn && library.currentTime > (bars.first?.start ?? 0)   // seen what came before
        }
        .onChange(of: guitarSound) { _ in
            applyGuitarSound()
            tick()
        }
        .onChange(of: lessonGuitarOn) { _ in applyGuitarSound() }
        .onAppear(perform: setUp)
        .onDisappear(perform: tearDown)
    }

    private func content(scoreHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: isCompact ? 10 : 14) {
            if !isCompact {
                tuningCard
                guide
            }
            scorePanel(height: scoreHeight).id("score")
            if !fromMemory {
                VStack(spacing: 0) {
                    LiveGuitarFretboardCard(library: library, isPlaying: library.isAnythingPlaying,
                                            document: document, repeating: repeatSpan, isLesson: lesson != nil)
                        .id(documentVersion)
                }
                .id("fretboard")
            }
            // On its side the phone has no room to spare above the music.
            if isCompact {
                tuningCard
                guide
            }
            soundCard.id("sound")
            HarderCard(getsFaster: $getsFaster, clickDropsOut: $clickDropsOut, fromMemory: $fromMemory,
                       hasClick: lesson != nil, hasCrown: lesson?.hasCrown ?? false)
                .id("harder")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isCompact ? 6 : 12)
        .frame(maxWidth: isCompact ? .infinity : 760)
        .frame(maxWidth: .infinity)
    }

    /// The tuning this music needs, and the one the guitar most likely has now, if they differ.
    private var retuning: (to: Tuning, from: Tuning)? {
        if let lesson { return lesson.lesson.retuning.map { (lesson.lesson.tuning, $0) } }
        guard let transcription = library.sheetMusicTranscription else { return nil }
        let now = GuitarInHand.tuning ?? .standard
        return transcription.tuning.midi == now.midi ? nil : (transcription.tuning, now)
    }

    @ViewBuilder private var tuningCard: some View {
        if !isTuned, let retuning {
            TuningCard(tuning: retuning.to, from: retuning.from) {
                Haptics.success()
                GuitarInHand.tuning = retuning.to
                withAnimation(.easeInOut(duration: 0.2)) { isTuned = true }
            }
        }
    }

    @ViewBuilder private var guide: some View {
        if let lesson {
            LessonGuideCard(lesson: lesson.lesson, isExpanded: $guideExpanded)
        } else if let document, document.noteCount > 0 {
            SongGuideCard(document: document, isExpanded: $guideExpanded)
        }
    }

    /// On its side the score fills the screen, except for the top of the next card: that shows
    /// there is more, and gives the finger something to scroll by.
    private func scoreHeight(in available: CGFloat) -> CGFloat {
        // In portrait the horizontal score is a single system, so a fixed 410pt
        // panel leaves a large blank area beneath the notation on most phones.
        // Keep enough room for both staves and the cursor without reserving space
        // intended for a multi-system page.
        if isCompact { return max(150, available - 6 - 2 * 8 - 10 - 22) }
        switch layout {
        case .both: return 285
        case .notation: return 225
        case .tab: return 245
        }
    }

    private func showDemo(_ proxy: ScrollViewProxy) {
        if DemoContent.flag("screenshotSound") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                proxy.scrollTo("sound", anchor: .bottom)
            }
        }
        if DemoContent.flag("screenshotGuide") { guideExpanded = true }
        if DemoContent.flag("screenshotMemory") { fromMemory = true }
        if DemoContent.flag("screenshotPeek") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { isPeeking = true }
        }
        if DemoContent.flag("screenshotHarder") {
            getsFaster = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                proxy.scrollTo("harder", anchor: .bottom)
            }
        }
    }

    private func showDrawnDemo(_ proxy: ScrollViewProxy) {
        if DemoContent.flag("screenshotChooseBars"), !bars.isEmpty {
            chooseBars()
            picker?.tap(min(1, bars.count - 1))
            picker?.tap(min(2, bars.count - 1))
        }
        guard lesson != nil else { return }
        if DemoContent.flag("screenshotLessonFingers") {
            // Paused on a fretted note, scrolled to where the fingers go.
            if let note = library.sheetMusicTranscription?.notes.first(where: { ($0.fret ?? 0) > 0 }) {
                library.seek(to: note.start + 0.05)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                proxy.scrollTo("fretboard", anchor: .bottom)
            }
        }
        if DemoContent.flag("screenshotLessonDone") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onLessonFinished?(LessonRun(speed: 1)) }
        }
    }

    // MARK: - Score

    private var layoutPicker: some View {
        Picker("Show", selection: $layout) {
            ForEach(ScoreLayout.allCases) { option in Text(option.title).tag(option) }
        }
        .pickerStyle(.segmented)
    }

    private func scorePanel(height: CGFloat) -> some View {
        VStack(spacing: 10) {
            if !isCompact { layoutPicker }
            ZStack {
                if let document {
                    ScoreWebView(
                        document: document,
                        layout: layout,
                        zoom: zoom,
                        library: library,
                        isPlaying: library.isAnythingPlaying,
                        rate: library.playbackRate,
                        motion: hidesNotes ? .step : power.shouldSaveEnergy ? .calm : .glide,
                        zoomsWhilePlaying: zoomsWhilePlaying,
                        markedBars: picker?.bars ?? repeats.barRange,
                        repeating: repeatSpan,
                        isPickingBars: picker != nil || repeats.barRange != nil,
                        onSeek: { library.seek(to: $0) },
                        onPickBar: { bar in
                            Haptics.selection()
                            if picker != nil {
                                picker?.tap(bar)
                            } else {
                                repeats = repeats.extended(to: bar, count: bars.count)
                            }
                        },
                        onRendered: {
                            withAnimation(.easeOut(duration: 0.2)) { isRendered = true }
                            if DemoContent.isActive {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { DemoContent.markReady() }
                            }
                        },
                        onError: { renderError = $0 }
                    )
                    .opacity(isRendered && !hidesNotes ? 1 : 0)
                    .accessibilityHidden(hidesNotes)
                    if isRendered, fromMemory, picker == nil {
                        MemoryCover(bar: barIndex, barCount: bars.count, isCompact: isCompact, isPeeking: $isPeeking)
                    }
                }
                if let renderError {
                    messageView(renderError, systemImage: "exclamationmark.triangle")
                } else if library.sheetMusicTranscription == nil {
                    messageView("Find the guitar's notes on the Practice screen first.", systemImage: "music.note")
                } else if !isRendered {
                    ProgressView("Writing out the score…").tint(Theme.accent).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: height)
        }
        .card(padding: isCompact ? 8 : 12)
    }

    private func rebuild() {
        guard let transcription = library.sheetMusicTranscription, let song = library.currentSong else {
            document = nil
            guitarPart.load(nil)
            documentVersion += 1
            return
        }
        // Rebuilt whenever a score setting changes; this takes a few hundredths of a second. A lesson's
        // score is written straight from its tab.
        let built = lesson.flatMap { try? LessonScore.document(for: $0.lesson) }
            ?? ScoreBuilder.build(transcription, title: song.title, songDuration: library.duration)
        document = built
        guitarPart.load(built)
        documentVersion += 1
        let kept = repeats.limited(toBars: built.bars.count)
        if kept != repeats { repeats = kept }
        picker = nil
        updateBar(for: library.currentTime)
    }

    private func messageView(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(32)
    }

    // MARK: - What you hear

    /// Everything except the guitar being practised (other guitars included).
    private var bandStems: [InstrumentStem] {
        let guitar = library.tabStems
        return library.availableStems.filter { !guitar.contains($0) }
    }

    private var soundCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "What you hear", systemImage: "speaker.wave.2.fill", tint: InstrumentStem.guitar.color)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    InstrumentIcon(stem: library.tabPart, size: 13)
                        .frame(width: 26, height: 26)
                        .background(library.tabPart.color.opacity(0.16), in: Circle())
                    Text(library.guitarParts.isEmpty ? "Guitar" : library.tabTitle)
                        .font(.rounded(.subheadline, weight: .bold))
                }
                if lesson != nil {
                    Picker("Guitar", selection: $lessonGuitarOn) {
                        Text("Play along").tag(true)
                        Text("On your own").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Text(lessonGuitarOn ? "Hear the part while you play it."
                                        : "Only the click plays: the part is all yours.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if library.sheetMusicSource == .wholeSong {
                    Text("Generated guitar notes")
                        .font(.rounded(.subheadline, weight: .semibold))
                    Text("The original recording is hidden. The notes written in this whole-song guitar arrangement play with the app's guitar sound.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker("Guitar", selection: $guitarSound) {
                        ForEach(GuitarSound.allCases) { sound in
                            Text(sound.title).tag(sound)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(guitarSound.explanation)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !bandStems.isEmpty && library.sheetMusicSource != .wholeSong {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    Text(lesson == nil ? "Band" : "Metronome")
                        .font(.rounded(.subheadline, weight: .bold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                              spacing: 8) {
                        ForEach(bandStems) { stem in bandToggle(stem) }
                    }
                }
            }
        }
        .card()
    }

    private func bandToggle(_ stem: InstrumentStem) -> some View {
        let isOn = !library.isStemMuted(stem)
        return Button {
            Haptics.selection()
            library.setStemMuted(isOn, for: stem)
        } label: {
            HStack(spacing: 8) {
                InstrumentIcon(stem: stem, size: 13, color: isOn ? stem.color : Theme.tertiaryText)
                    .frame(width: 20)
                Text(library.title(for: stem))
                    .font(.rounded(.subheadline, weight: .semibold))
                    .foregroundStyle(isOn ? Color.white : Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isOn ? stem.color : Theme.tertiaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(stem.color.opacity(isOn ? 0.16 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(stem.color.opacity(isOn ? 0.45 : 0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(library.title(for: stem))
        .accessibilityValue(isOn ? "On" : "Muted")
    }

    private func setUp() {
        if lesson != nil {
            // A lesson plays its own two tracks: the guitar (unless turned off) and the click.
            // Nothing to restore afterwards: the Learn tab puts the previous song back.
            library.setPlaybackSource(.mix)
            for stem in bandStems { library.setStemMuted(false, for: stem) }
            applyGuitarSound()
            return
        }
        guard savedMutes == nil else { return }
        savedMutes = library.mutedStems
        savedSource = library.playbackSource
        if library.sheetMusicSource == .wholeSong {
            // Keep the song transport running for timing, repeats and the live fretboard,
            // but silence every recorded source. The generated tab notes are the audio.
            library.setOriginalAudioMuted(true)
            for stem in library.availableStems {
                library.setStemMuted(true, for: stem)
            }
            library.setPlaybackSource(.mix)
            applyGuitarSound()
            return
        }
        // The workspace works on the separated tracks, so the guitar can be swapped or muted.
        library.setPlaybackSource(.mix)
        // Lessons start focused on the guitar; the band (other guitars too) is one tap away.
        for stem in bandStems {
            library.setStemMuted(true, for: stem)
        }
        applyGuitarSound()
        if DemoContent.flag("screenshotSheetPlay") {
            library.seek(to: 3)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { library.play() }
        }
    }

    private func tearDown() {
        loopAlarm.cancel()
        clickAlarm.cancel()
        library.duckStem(.drums, false)
        guitarPart.stop()
        if let savedMutes {
            for stem in library.availableStems {
                library.setStemMuted(savedMutes.contains(stem), for: stem)
            }
        }
        library.setOriginalAudioMuted(false)
        if let savedSource { library.setPlaybackSource(savedSource) }
    }

    /// What plays for the guitar. Lessons have their own guitar track, so it's on or off.
    private var effectiveSound: GuitarSound {
        if lesson != nil { return lessonGuitarOn ? .original : .off }
        // A whole-song arrangement is the practice instrument, not accompaniment:
        // always play its score-generated notes rather than the recorded guitar.
        return library.sheetMusicSource == .wholeSong ? .tab : guitarSound
    }

    private func applyGuitarSound() {
        for stem in library.tabStems {
            library.setStemMuted(effectiveSound != .original, for: stem)
        }
    }

    // MARK: - Playback

    /// Runs on every playback tick: follows the bar, goes back to the start of what repeats, and
    /// keeps the generated guitar part playing in time.
    private func tick() {
        let time = library.livePlaybackTime
        updateBar(for: time)
        gateClick(at: time)
        if let first = bars.first, time < first.start, hasPeeked != isPeeking { hasPeeked = isPeeking }   // a new run
        loopAlarm.cancel()
        if case let .bar(bar) = repeats, bars.indices.contains(bar), barIndex != bar,
           time < bars[bar].start - 0.3 || time >= bars[bar].end + RepeatSpan.grace {
            repeats = .bar(barIndex)   // moved somewhere else: repeat the bar there instead
        }
        var limit: Double?
        if library.isAnythingPlaying, let span = repeatSpan, span.turnsBack(from: time) {
            // Playing starts a moment after a jump, so jump that much early: the first beat comes
            // right after the last, in time.
            let wait = (span.end - time) / Double(max(library.heardRate, 0.01)) - library.jumpDelay
            if wait <= 0, time > span.start + 0.01 {
                guitarPart.turnBack()
                startNextRound()
                library.seek(to: span.start, after: span.end)
                return
            }
            limit = span.end
            // The clock ticks too coarsely to turn around in time: come back at the right moment.
            if wait < PlaybackClock.interval * 1.5 {
                loopAlarm.set(in: wait) { tick() }
            }
        }
        let playsTab = effectiveSound == .tab && library.isAnythingPlaying
        guitarPart.update(time: time, rate: Double(library.heardRate),
                          heardAt: playsTab ? library.hostTime(atSongTime: time) : nil,
                          limit: limit)
    }

    /// The song has ended by itself. It starts over when something repeats; otherwise a lesson asks
    /// how it went, unless the player turned that off.
    private func playedToTheEnd() {
        if let span = repeatSpan {
            startNextRound()
            library.seek(to: span.start)
            library.play()
        } else if lesson != nil, asksAfterLesson {
            finishLesson()
        }
    }

    /// The music starts over: a notch faster if the player wants that, up to one and a half times.
    private func startNextRound() {
        roundsPlayed += 1
        if repeats == .song { lastRound = thisRound }
        guard getsFaster else { return }
        library.playbackRate = min(((library.playbackRate + 0.05) * 20).rounded() / 20, 1.5)
    }

    /// The speed, and whether the notes stayed hidden.
    private var thisRound: LessonRun {
        LessonRun(speed: Double(library.playbackRate), fromMemory: fromMemory && !hasPeeked)
    }

    /// Counts this round if it has got to its last bar. When the music has just started over, that is
    /// the round before.
    private func finishLesson() {
        onLessonFinished?(barIndex >= bars.count - 1 ? thisRound : lastRound ?? thisRound)
    }

    /// Two bars with the click, two without. It turns on and off halfway between the last click of a
    /// bar and the first of the next, where nothing can be cut off.
    private func gateClick(at time: Double) {
        clickAlarm.cancel()
        guard lesson != nil else { return }
        guard clickDropsOut, library.isAnythingPlaying, bars.indices.contains(barIndex) else {
            library.duckStem(.drums, false)
            return
        }
        let bar = bars[barIndex]
        // Bars since the music started, counting every time around.
        let first = repeats.barRange?.lowerBound ?? 0
        let perRound = repeats.barRange?.count ?? bars.count
        let count = roundsPlayed * perRound + max(0, barIndex - first)
        func isSilent(_ count: Int) -> Bool { (count / 2) % 2 == 1 }

        let turn = bar.end - bar.lastCount / 2
        library.duckStem(.drums, isSilent(time < turn ? count : count + 1))
        guard time < turn, isSilent(count) != isSilent(count + 1) else { return }
        let wait = (turn - time) / Double(max(library.heardRate, 0.01))
        if wait < PlaybackClock.interval * 1.5 {
            clickAlarm.set(in: wait + 0.002) { gateClick(at: library.livePlaybackTime) }
        }
    }

    /// What the music on this screen is called.
    private var wholeName: String {
        switch lesson?.lesson.kind {
        case nil, .song?: return "song"
        case .riff?: return "riff"
        case .technique?, .chords?, .boss?: return "lesson"
        }
    }

    // MARK: - Choosing bars

    private func chooseBars() {
        guard !bars.isEmpty else { return }
        playsAfterChoosing = library.isAnythingPlaying
        // The score has to hold still to be tapped.
        library.pause()
        picker = BarPicker(bars: repeats.barRange ?? barIndex...barIndex, count: bars.count)
    }

    private func finishChoosing(_ end: PracticeTransport.ChoosingEnd) {
        guard let chosen = picker?.bars else { return }
        picker = nil
        if end != .cancel, bars.indices.contains(chosen.upperBound) {
            repeats = .bars(chosen)
            library.seek(to: bars[chosen.lowerBound].start)
        }
        if end == .play || playsAfterChoosing { library.play() }
    }

    private func updateBar(for time: Double) {
        guard !bars.isEmpty else {
            if barIndex != 0 { barIndex = 0 }
            return
        }
        if bars.indices.contains(barIndex), time >= bars[barIndex].start, time < bars[barIndex].end { return }
        var low = 0, high = bars.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if bars[middle].start <= time { low = middle } else { high = middle - 1 }
        }
        if barIndex != low { barIndex = low }
    }

    private func goToBar(previous: Bool) {
        guard !bars.isEmpty else {
            library.seek(to: library.currentTime + (previous ? -5 : 5))
            return
        }
        let bar = min(barIndex, bars.count - 1)
        let target = previous
            ? repeats.previousBar(from: bar, secondsIn: library.livePlaybackTime - bars[bar].start)
            : repeats.nextBar(from: bar, count: bars.count)
        guitarPart.stop()
        barIndex = target
        if case .bar = repeats { repeats = .bar(target) }
        library.seek(to: bars[target].start)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            CircleIconButton(systemImage: "xmark", size: isCompact ? 32 : 36,
                             accessibilityLabel: lesson == nil ? "Close sheet music" : "Close lesson") { dismiss() }
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson?.lesson.title ?? library.currentSong?.title ?? "Guitar practice")
                    .font(.rounded(.headline, weight: .bold))
                    .lineLimit(1)
                if let subtitle = lesson?.subtitle ?? summary {
                    Text(subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if isCompact { layoutPicker.frame(width: 230) }
            if lesson != nil {
                // While choosing bars, "Done" is at the bottom.
                if picker == nil { finishButton } else { finishButton.hidden() }
            }
            settingsMenu
        }
        .padding(.horizontal, 16)
        .padding(.top, isCompact ? 6 : 10)
        .padding(.bottom, isCompact ? 0 : 6)
    }

    private var finishButton: some View {
        Button {
            Haptics.tap()
            library.pause()
            finishLesson()
        } label: {
            Text("Done")
                .font(.rounded(.subheadline, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: isCompact ? 32 : 36)
                .background(Theme.accentGradient, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Finish the lesson and collect your stars")
    }

    private var summary: String? {
        guard let transcription = library.sheetMusicTranscription else { return nil }
        return "\(transcription.key.name) · \(Int(transcription.tempoBPM.rounded())) BPM · \(transcription.meterName)"
    }

    // MARK: - Settings

    private var settings: ScoreSettings {
        library.sheetMusicTranscription?.settings ?? ScoreSettings()
    }

    private func change(_ edit: (inout ScoreSettings) -> Void) {
        var updated = settings
        edit(&updated)
        Haptics.selection()
        library.updateScoreSettings(updated)
    }

    private var settingsMenu: some View {
        Menu {
            if lesson == nil, let transcription = library.sheetMusicTranscription { songSettings(transcription) }
            Section("Size") {
                Button {
                    zoom = zoomSteps.last(where: { $0 < zoom - 0.001 }) ?? zoom
                } label: {
                    Label("Smaller", systemImage: "textformat.size.smaller")
                }
                .disabled(zoom <= zoomSteps.first! + 0.001)
                Button {
                    zoom = zoomSteps.first(where: { $0 > zoom + 0.001 }) ?? zoom
                } label: {
                    Label("Larger", systemImage: "textformat.size.larger")
                }
                .disabled(zoom >= zoomSteps.last! - 0.001)
                Toggle(isOn: $zoomsWhilePlaying) {
                    Label("Zoom in while playing", systemImage: "plus.magnifyingglass")
                }
            }
            if lesson != nil {
                Section("At the end") {
                    Toggle(isOn: $asksAfterLesson) {
                        Label("Ask how it went", systemImage: "star")
                    }
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: isCompact ? 32 : 36, height: isCompact ? 32 : 36)
                .background(Color.white.opacity(0.09), in: Circle())
        }
        .accessibilityLabel("Score settings")
    }

    /// How the song is written out. None of this finds the notes again.
    @ViewBuilder private func songSettings(_ transcription: GuitarTranscription) -> some View {
        Section("Music") {
            choice("Time", value: transcription.meterName, systemImage: "metronome", selection: \.meter) {
                if let found = transcription.detectedMeter {
                    Text("As found: mostly \(name(of: found))").tag([Int]?.none)
                } else {
                    Text("\(transcription.settings.beatsPerBar)/4").tag([Int]?.none)
                }
                ForEach(ScoreSettings.meters, id: \.self) { meter in
                    Text(name(of: meter)).tag([Int]?.some(meter))
                }
            }
            choice("Tuning", value: transcription.tuning.name, systemImage: "tuningfork", selection: \.tuning) {
                let found = transcription.detectedTuning.flatMap { midi in Tuning.common.first { $0.midi == midi } }
                Text("As found: \((found ?? .standard).name)").tag([Int]?.none)
                ForEach(Tuning.common, id: \.self) { tuning in
                    Text(tuning.name).tag([Int]?.some(tuning.midi))
                }
            }
            choice("Key", value: transcription.key.name, systemImage: "music.quarternote.3", selection: \.keyOverride) {
                Text("As found: \(transcription.detectedKey.name)").tag(MusicalKey?.none)
                ForEach(MusicalKey.all, id: \.self) { key in
                    Text(key.name).tag(MusicalKey?.some(key))
                }
            }
            let detected = BeatGrid.tempoBPM(of: transcription.beats) / (transcription.beatUnit == 8 ? 2 : 1)
            choice("Tempo", value: "\(Int(transcription.tempoBPM.rounded())) BPM", systemImage: "speedometer", selection: \.tempoMultiplier) {
                Text("As found (\(Int(detected.rounded())) BPM)").tag(1.0)
                Text("Half time (\(Int((detected / 2).rounded())) BPM)").tag(0.5)
                Text("Double time (\(Int((detected * 2).rounded())) BPM)").tag(2.0)
            }
        }
        Section("Bar lines") {
            Button {
                change { $0.barOffset -= 1 }
            } label: {
                Label("Move one count earlier", systemImage: "arrow.left")
            }
            Button {
                change { $0.barOffset += 1 }
            } label: {
                Label("Move one count later", systemImage: "arrow.right")
            }
            if settings.barOffset != transcription.detectedBarOffset {
                Button {
                    change { $0.barOffset = transcription.detectedBarOffset }
                } label: {
                    Label("Back to where they were found", systemImage: "arrow.uturn.backward")
                }
            }
        }
        Section("Show") {
            Toggle(isOn: Binding(get: { settings.hidesChordNames != true }, set: { isOn in change { $0.hidesChordNames = isOn ? nil : true } })) {
                Label("Chord names", systemImage: "textformat")
            }
            Toggle(isOn: Binding(get: { settings.hidesTechniques != true }, set: { isOn in change { $0.hidesTechniques = isOn ? nil : true } })) {
                Label("Bends, slides and other signs", systemImage: "scribble.variable")
            }
        }
    }

    /// One setting as a menu of its own that shows what is chosen.
    private func choice<Value: Hashable>(_ title: String, value: String, systemImage: String,
                                         selection: WritableKeyPath<ScoreSettings, Value>,
                                         @ViewBuilder options: () -> some View) -> some View {
        Menu {
            Picker(title, selection: Binding(get: { settings[keyPath: selection] },
                                             set: { value in change { $0[keyPath: selection] = value } }), content: options)
        } label: {
            Label("\(title): \(value)", systemImage: systemImage)
        }
    }

    private func name(of meter: [Int]) -> String { meter.map(String.init).joined(separator: "/") }
}

// MARK: - Live guitar guidance

/// Follows the written guitar notes along with the song and shows where to put your fingers.
private struct LiveGuitarFretboardCard: View {
    /// Not observed: `guide` follows its clock and says when there is something new to show.
    let library: AudioLibrary
    let isPlaying: Bool
    let document: ScoreDocument?
    let repeating: RepeatSpan?
    /// Lessons show a short neck around the frets they use.
    var isLesson = false

    @StateObject private var guide = FretboardGuide()

    fileprivate struct Position: Identifiable, Equatable {
        let midi: Int
        let string: Int
        let fret: Int
        /// The finger the music asks for, or a suggestion for a song.
        let finger: Int?
        /// How to play it, beyond picking.
        let techniques: [Technique]
        var id: String { "\(midi)-\(string)-\(fret)" }
        /// The music says how to play it.
        var isExplained: Bool { finger != nil || !techniques.isEmpty }
    }

    private static let stringNames = ["Low E", "A", "D", "G", "B", "High E"]
    private static let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    var body: some View {
        let shown = guide.shown
        let positions = shown.notes.map { note in
            Position(midi: note.midi, string: note.string - 1, fret: note.fret, finger: note.finger,
                     techniques: (note.technique ?? []).compactMap(Technique.init(rawValue:)))
        }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: shown.isUpcoming ? "Get ready" : "Play now", systemImage: "guitars",
                       tint: InstrumentStem.guitar.color) {
                if let countdown = shown.countdown {
                    Text(String(format: "in %.1fs", Double(countdown) / 10))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            if document == nil {
                Label("Find the guitar notes to see where to put your fingers.", systemImage: "music.note")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if positions.isEmpty {
                Label("No written guitar notes at this point in the song.", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                LiveFretboardNeck(positions: positions, isUpcoming: shown.isUpcoming,
                                  frets: isLesson ? NeckWindow.frets(around: Array(guide.usedFrets)) : 1...24,
                                  strings: neckStrings)
                    .frame(height: isLesson ? 150 : 174)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(positions.enumerated()), id: \.offset) { item in
                        let position = item.element
                        HStack(spacing: 7) {
                            Text(Self.noteName(position.midi))
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 30, alignment: .leading)
                            Text("\(stringName(position.string)) · \(position.fret == 0 ? "open" : "fret \(position.fret)")")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(Self.hint(position))
                                .font(position.isExplained ? .caption2.weight(.bold) : .caption2)
                                .foregroundStyle(position.isExplained ? Theme.accent : Theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
        }
        .card()
        .onAppear {
            guide.load(document)
            guide.repeating = repeating
            guide.follow(library)
        }
        .onChange(of: repeating) { span in
            guide.repeating = span
            guide.follow(library)
        }
        .onReceive(library.clock.changes) { _ in guide.follow(library) }
        .onChange(of: isPlaying) { _ in guide.follow(library) }
    }

    private static func noteName(_ midi: Int) -> String {
        "\(noteNames[((midi % 12) + 12) % 12])\(midi / 12 - 1)"
    }

    /// "Low E string", or "String 6" when the guitar is tuned another way and the names don't fit.
    private func stringName(_ string: Int) -> String {
        let index = min(max(string, 0), 5)
        return document?.tuningName == nil ? "\(Self.stringNames[index]) string" : "String \(6 - index)"
    }

    /// What the strings are tuned to, thinnest first.
    private var neckStrings: [String] {
        guard let document, document.tuningName != nil, document.tuning.count == 6 else { return ["e", "B", "G", "D", "A", "E"] }
        return document.tuning.map { Self.noteNames[(($0 % 12) + 12) % 12] }
    }

    /// What to do: the technique if there is one, and the finger.
    private static func hint(_ position: Position) -> String {
        let finger = fingerHint(position)
        for technique in position.techniques {
            switch technique {
            case .tap: return "Tap: picking hand"
            case .harmonic: return "Harmonic: touch, don't press"
            case .dead: return "Muted click"
            case .hammer: return "Hammer down · \(finger)"
            case .legato: return "Don't pick · \(finger)"
            case .slide: return "Slide · \(finger)"
            case .preBendRelease, .halfPreBendRelease: return "Bend first, then pick · \(finger)"
            case .bend, .halfBend, .wideBend: return "Bend · \(finger)"
            case .bendRelease, .halfBendRelease, .wideBendRelease: return "Bend and let down · \(finger)"
            case .vibrato: return "Vibrato · \(finger)"
            case .palmMute: return "Palm mute · \(finger)"
            case .accent, .letRing: continue
            }
        }
        return finger
    }

    private static let fingerNames = ["Index finger", "Middle finger", "Ring finger", "Little finger"]

    private static func fingerHint(_ position: Position) -> String {
        if position.fret > 0, let finger = position.finger, (1...4).contains(finger) {
            return fingerNames[finger - 1]
        }
        switch position.fret {
        case 0: return "Open string"
        case 1: return "Index finger"
        case 2: return "Middle finger"
        case 3: return "Ring finger"
        case 4: return "Little finger"
        default: return "Shift your hand up"
        }
    }
}

/// Compact six-string neck with the current or upcoming notes highlighted.
private struct LiveFretboardNeck: View {
    let positions: [LiveGuitarFretboardCard.Position]
    let isUpcoming: Bool
    /// All 24 frets for songs, so high notes stay on the neck; the part that is used for lessons.
    let frets: ClosedRange<Int>
    /// The notes of the open strings, thinnest first.
    let strings: [String]

    var body: some View {
        ZStack {
            BareNeck(frets: frets, strings: strings)
            GeometryReader { geometry in
                let layout = NeckLayout(size: geometry.size, frets: frets)
                ForEach(positions) { position in
                    let isTap = position.techniques.contains(.tap)
                    // The finger, or T for a tap. Anything else shows its note.
                    let sign = position.fret > 0 ? (isTap ? "T" : position.finger.map(String.init)) : nil
                    Circle()
                        .fill(isTap ? AnyShapeStyle(Theme.violet) : AnyShapeStyle(Theme.accentGradient))
                        .frame(width: sign == nil ? 22 : 26, height: sign == nil ? 22 : 26)
                        .overlay {
                            Text(sign ?? Self.noteLetter(position.midi))
                                .font(.system(size: sign == nil ? 8 : 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: (isTap ? Theme.violet : Theme.accent).opacity(0.55), radius: 4)
                        .opacity(isUpcoming ? 0.72 : 1)
                        .position(x: layout.x(pressing: position.fret), y: layout.y(row: 5 - position.string))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Guitar neck with \(positions.count) \(isUpcoming ? "upcoming" : "current") note positions"
                            + (positions.contains { $0.finger != nil } ? ", numbered with the finger to use" : ""))
    }

    private static func noteLetter(_ midi: Int) -> String {
        ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((midi % 12) + 12) % 12]
    }
}

/// Where the strings and frets are on the live fretboard. High E is at the top, as in tab.
private struct NeckLayout {
    let board: CGRect
    let frets: ClosedRange<Int>

    init(size: CGSize, frets: ClosedRange<Int>) {
        // Room for the string names on the left, and on top for the fret numbers clear of a note on
        // the high E string.
        board = CGRect(x: 24, y: 24, width: max(1, size.width - 34), height: max(1, size.height - 36))
        self.frets = frets
    }

    /// Row 0 is the high E string, row 5 the low E.
    func y(row: Int) -> CGFloat { board.minY + board.height * CGFloat(row) / 5 }

    /// The metal wire at the far end of a fret; 0 is the nut.
    func x(wire fret: Int) -> CGFloat {
        board.minX + board.width * CGFloat(fret - frets.lowerBound + 1) / CGFloat(frets.count)
    }

    /// Where the finger goes: between two wires, or at the left end for an open string.
    func x(pressing fret: Int) -> CGFloat {
        guard fret > 0 else { return board.minX + board.width * 0.012 }
        let shown = min(max(fret, frets.lowerBound), frets.upperBound)
        return x(wire: shown) - board.width * 0.5 / CGFloat(frets.count)
    }
}

/// The neck without any notes: wood, strings, frets and their labels. A view of its own because it
/// stays the same while a song plays: only the notes are drawn again when they change.
private struct BareNeck: View {
    let frets: ClosedRange<Int>
    let strings: [String]

    private var markers: [Int] { NeckWindow.markers.filter(frets.contains) }

    var body: some View {
        GeometryReader { geometry in
            let layout = NeckLayout(size: geometry.size, frets: frets)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(layout, in: &context) }

                ForEach(strings.indices, id: \.self) { index in
                    Text(strings[index])
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                        .position(x: 8, y: layout.y(row: index))
                }
                ForEach(markers, id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.tertiaryText)
                        .position(x: layout.x(pressing: fret), y: 7)
                }
            }
        }
    }

    private func draw(_ layout: NeckLayout, in context: inout GraphicsContext) {
        let board = layout.board
        context.fill(Path(roundedRect: board, cornerRadius: 8), with: .color(Color(red: 0.25, green: 0.15, blue: 0.10)))
        for row in 0..<6 {
            var path = Path()
            path.move(to: CGPoint(x: board.minX, y: layout.y(row: row)))
            path.addLine(to: CGPoint(x: board.maxX, y: layout.y(row: row)))
            context.stroke(path, with: .color(row < 3 ? Color(white: 0.82) : Color(red: 0.88, green: 0.72, blue: 0.50)),
                           lineWidth: row < 3 ? 1.4 : 2.2)
        }
        for fret in (frets.lowerBound - 1)...frets.upperBound {
            var path = Path()
            path.move(to: CGPoint(x: layout.x(wire: fret), y: board.minY))
            path.addLine(to: CGPoint(x: layout.x(wire: fret), y: board.maxY))
            context.stroke(path, with: .color(fret == 0 ? Color.white.opacity(0.9) : Color.white.opacity(0.30)),
                           lineWidth: fret == 0 ? 3 : 0.8)
        }
        for fret in markers {
            let radius: CGFloat = fret == 12 || fret == 24 ? 3.2 : 2.2
            context.fill(Path(ellipseIn: CGRect(x: layout.x(pressing: fret) - radius, y: board.midY - radius,
                                                width: radius * 2, height: radius * 2)),
                         with: .color(Color.white.opacity(0.35)))
        }
    }
}

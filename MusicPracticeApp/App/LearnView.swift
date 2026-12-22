import SwiftUI

extension LessonKind {
    var systemImage: String {
        switch self {
        case .technique: return "hand.point.up.left.fill"
        case .riff: return "bolt.fill"
        case .chords: return "square.grid.3x3.fill"
        case .song: return "music.note"
        }
    }
}

/// The guitar course, from the first open string to fast riffs: your level and progress, the
/// next lesson, today's challenge, the riff generator and every lesson in order.
struct LearnView: View {
    /// Only handed on to lessons; nothing here shows the player, so it isn't observed.
    let library: AudioLibrary
    @ObservedObject var store: LearningStore

    /// The lesson being previewed.
    @State private var detail: LessonSession?
    /// Started from the preview; opens once the preview has closed.
    @State private var pendingStart: LessonSession?
    /// The lesson being practised.
    @State private var practicing: LessonSession?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            progressCard
                            continueCard
                            challengeCard.id("challenge")
                            riffCard.id("riffs")
                            courseSection.id("course")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                    .onAppear { showDemo(proxy) }
                }
            }
            .navigationTitle("Learn")
        }
        .onAppear { store.refreshChallenge() }
        // The next challenge comes out at midnight: sleep until then instead of checking back.
        .task {
            while !Task.isCancelled {
                let wait = max(1, store.nextChallengeDate.timeIntervalSinceNow + 1)
                try? await Task.sleep(for: .seconds(wait))
                store.refreshChallenge()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            store.refreshChallenge()
        }
        .sheet(item: $detail, onDismiss: {
            if let pendingStart {
                practicing = pendingStart
                self.pendingStart = nil
            }
        }) { session in
            LessonDetailSheet(session: session, store: store) {
                pendingStart = session
                detail = nil
            }
        }
        .fullScreenCover(item: $practicing) { session in
            LessonPracticeView(library: library, store: store, initial: session)
        }
    }

    // MARK: - Progress

    private var progressCard: some View {
        let unit = store.currentUnit
        let completion = store.progress.completion(of: unit)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text("LEVEL")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(1)
                    Text("\(unit.level)")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Theme.accentGradient, in: Circle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Level \(unit.level) of \(store.units.count)")

                VStack(alignment: .leading, spacing: 3) {
                    Eyebrow(text: "Level \(unit.level) of \(store.units.count)")
                    Text(unit.title)
                        .font(.rounded(.title3, weight: .bold))
                    Text(unit.summary)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(completion.done), total: Double(max(completion.total, 1)))
                    .tint(Theme.accent)
                Text("\(completion.done) of \(completion.total) lessons in this level")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            HStack(spacing: 10) {
                stat(value: store.progress.points, label: "Points", systemImage: "bolt.fill", tint: Theme.accentGold)
                stat(value: store.streak, label: "Day streak", systemImage: "flame.fill", tint: Theme.accentPink)
                stat(value: store.progress.totalStars, label: "Stars", systemImage: "star.fill", tint: Theme.accentGold)
            }
        }
        .card()
    }

    private func stat(value: Int, label: String, systemImage: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Label("\(value)", systemImage: systemImage)
                .font(.rounded(.headline, weight: .heavy))
                .foregroundStyle(tint)
                .monospacedDigit()
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }

    // MARK: - Continue

    @ViewBuilder private var continueCard: some View {
        if let next = store.nextLesson {
            let session = store.session(for: next)
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: store.progress.lessonStars.isEmpty ? "Start here" : "Up next")
                Button {
                    detail = session
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: next.kind.systemImage)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 44, height: 44)
                            .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(next.title)
                                .font(.rounded(.headline, weight: .bold))
                            Text(next.summary)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(session.subtitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the steps")

                Button {
                    Haptics.tap()
                    practicing = session
                } label: {
                    Label(store.progress.lessonStars.isEmpty ? "Start your first lesson" : "Continue", systemImage: "play.fill")
                }
                .buttonStyle(GradientButtonStyle())
            }
            .card(tint: Theme.accent)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.accentGold)
                Text("You finished the course!")
                    .font(.rounded(.title3, weight: .bold))
                Text("Keep your hands busy with the daily challenge and new riffs. Lessons with fewer than three stars are waiting for a full-speed run.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .card(tint: Theme.accentGold)
        }
    }

    // MARK: - Daily challenge

    private var challengeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Today's challenge", systemImage: "calendar.badge.clock", tint: Theme.accentGold) {
                if store.streak > 0 {
                    Label("\(store.streak)", systemImage: "flame.fill")
                        .font(.rounded(.subheadline, weight: .heavy))
                        .foregroundStyle(Theme.accentPink)
                        .accessibilityLabel("\(store.streak) day streak")
                }
            }
            if let riff = store.challenge, let session = store.challengeSession {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(riff.lesson.title)
                            .font(.rounded(.headline, weight: .bold))
                        Text("Level \(riff.level) · \(riff.style.title) · \(riff.lesson.tempo) BPM")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 8)
                    StarsView(count: store.challengeStars, size: 12)
                }
                if let piece = try? riff.lesson.piece() {
                    TabPreview(piece: piece)
                }
                Button {
                    Haptics.tap()
                    practicing = session
                } label: {
                    Label(store.challengeStars > 0 ? "Play it again" : "Play today's challenge", systemImage: "play.fill")
                }
                .buttonStyle(GradientButtonStyle(compact: true))
                TimelineView(.everyMinute) { context in
                    Text(challengeFooter(now: context.date))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .card()
    }

    private func challengeFooter(now: Date) -> String {
        let seconds = max(0, Int(DailyChallenge.nextRelease(after: now).timeIntervalSince(now)))
        let hours = seconds / 3600, minutes = (seconds % 3600) / 60
        let wait = hours > 0 ? "\(hours) h \(minutes) min" : minutes > 0 ? "\(minutes) min" : "less than a minute"
        let streakNote = store.challengeStars > 0 ? "Done for today. " : "A new riff at your level every day. "
        return streakNote + "Next one in \(wait)."
    }

    // MARK: - Riff generator

    private var riffCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Riff generator", systemImage: "wand.and.stars", tint: Theme.violet)
            Text("New riffs to practice, using only what you've learned up to the level you choose.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                ForEach(RiffStyle.allCases) { style in styleChip(style) }
            }
            levelStepper

            if let riff = store.generatedRiff {
                VStack(alignment: .leading, spacing: 8) {
                    Text(riff.lesson.title)
                        .font(.rounded(.headline, weight: .bold))
                    Text("Level \(riff.level) · \(riff.style.title) · \(riff.lesson.tempo) BPM")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                    if let piece = try? riff.lesson.piece() {
                        TabPreview(piece: piece)
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        Haptics.tap()
                        practicing = store.session(for: riff)
                    } label: {
                        Label("Practise it", systemImage: "play.fill")
                    }
                    .buttonStyle(GradientButtonStyle(compact: true))
                    Button {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: 0.2)) { _ = store.generateRiff() }
                    } label: {
                        Label("Another", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(GlassButtonStyle(compact: true))
                }
            } else {
                Button {
                    Haptics.selection()
                    withAnimation(.easeInOut(duration: 0.2)) { _ = store.generateRiff() }
                } label: {
                    Label("Make a riff", systemImage: "wand.and.stars")
                }
                .buttonStyle(GradientButtonStyle(compact: true))
            }
        }
        .card()
    }

    private func styleChip(_ style: RiffStyle) -> some View {
        let isOn = store.riffStyle == style
        return Button {
            Haptics.selection()
            store.riffStyle = style
        } label: {
            Text(style.title)
                .font(.rounded(.subheadline, weight: .bold))
                .foregroundStyle(isOn ? .white : Theme.secondaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isOn ? AnyShapeStyle(Theme.violet.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(0.07)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var levelStepper: some View {
        let level = store.effectiveRiffLevel
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Level \(level)")
                    .font(.rounded(.subheadline, weight: .bold))
                Text(store.riffLevel == nil ? "Your level" : (Curriculum.units.first(where: { $0.level == level })?.title ?? ""))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            CircleIconButton(systemImage: "minus", size: 36, accessibilityLabel: "Easier") { setRiffLevel(level - 1) }
                .disabled(level <= RiffGenerator.levels.lowerBound)
                .opacity(level <= RiffGenerator.levels.lowerBound ? 0.4 : 1)
            CircleIconButton(systemImage: "plus", size: 36, accessibilityLabel: "Harder") { setRiffLevel(level + 1) }
                .disabled(level >= RiffGenerator.levels.upperBound)
                .opacity(level >= RiffGenerator.levels.upperBound ? 0.4 : 1)
        }
    }

    private func setRiffLevel(_ level: Int) {
        let clamped = min(max(level, RiffGenerator.levels.lowerBound), RiffGenerator.levels.upperBound)
        Haptics.selection()
        // Back at the player's own level, it follows them as they progress again.
        store.riffLevel = clamped == store.level ? nil : clamped
    }

    // MARK: - Course

    private var courseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The course")
                .font(.rounded(.title3, weight: .bold))
                .padding(.top, 6)
            ForEach(store.units) { unit in unitCard(unit) }
        }
    }

    private func unitCard(_ unit: LessonUnit) -> some View {
        let completion = store.progress.completion(of: unit)
        let isDone = completion.done == completion.total
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(isDone ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.08)))
                    if isDone {
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy))
                    } else {
                        Text("\(unit.level)").font(.system(size: 15, weight: .heavy, design: .rounded))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Level \(unit.level): \(unit.title)")
                        .font(.rounded(.headline, weight: .bold))
                    Text(unit.summary)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Text("\(completion.done)/\(completion.total)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            VStack(spacing: 2) {
                ForEach(unit.lessons) { lesson in lessonRow(lesson) }
            }
        }
        .card(tint: unit.level == store.level && store.nextLesson != nil ? Theme.accent : nil)
    }

    private func lessonRow(_ lesson: Lesson) -> some View {
        let stars = store.stars(lesson)
        let isUnlocked = store.isUnlocked(lesson)
        let isNext = store.nextLesson?.id == lesson.id
        let icon = stars > 0 ? "checkmark" : isNext ? "play.fill" : isUnlocked ? lesson.kind.systemImage : "lock.fill"
        let iconColor: Color
        if isNext {
            iconColor = .white
        } else if stars > 0 {
            iconColor = Theme.accent
        } else {
            iconColor = isUnlocked ? Theme.secondaryText : Theme.tertiaryText
        }
        let iconBackground = isNext ? AnyShapeStyle(Theme.accentGradient)
            : AnyShapeStyle(stars > 0 ? Theme.accent.opacity(0.16) : Color.white.opacity(0.06))
        return Button {
            Haptics.selection()
            detail = store.session(for: lesson)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(iconColor)
                    .frame(width: 30, height: 30)
                    .background(iconBackground, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(lesson.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isUnlocked ? Color.white : Theme.tertiaryText)
                    Text(lesson.kind.title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                Spacer(minLength: 4)
                if stars > 0 { StarsView(count: stars, size: 10, spacing: 1) }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(stars > 0 ? "\(stars) of 3 stars" : isUnlocked ? (isNext ? "Up next" : "Open") : "Locked")
    }

    // MARK: - Screenshots

    private func showDemo(_ proxy: ScrollViewProxy) {
        guard DemoContent.isActive else { return }
        let next = store.nextLesson.map { store.session(for: $0) }
        if let target = DemoContent.scrollTarget, ["challenge", "riffs", "course"].contains(target) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo(target, anchor: .top) }
        }
        if DemoContent.flag("screenshotLessonDetail") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { detail = next }
        }
        if DemoContent.flag("screenshotLesson") || DemoContent.flag("screenshotLessonFingers")
            || DemoContent.flag("screenshotLessonDone") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { practicing = next }
        }
    }
}

// MARK: - Lesson preview

/// A lesson before starting it: what it teaches, the chords or notes, the first bars and the
/// steps. A lesson that's still locked offers to skip ahead to it.
struct LessonDetailSheet: View {
    let session: LessonSession
    @ObservedObject var store: LearningStore
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var lesson: Lesson { session.lesson }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(text: session.subtitle)
                        Text(lesson.title)
                            .font(.rounded(.title2, weight: .heavy))
                        Text(lesson.summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Badge(text: lesson.kind.title)
                        Badge(text: "\(lesson.tempo) BPM", color: Theme.violet)
                        if lesson.beatsPerBar != 4 {
                            Badge(text: "\(lesson.beatsPerBar)/4 time", color: Theme.accentGold)
                        }
                        Spacer()
                        if store.stars(lesson) > 0 { StarsView(count: store.stars(lesson), size: 13) }
                    }
                    if let piece = try? lesson.piece() {
                        LessonDiagrams(piece: piece)
                        TabPreview(piece: piece)
                    }
                    LessonSteps(lesson: lesson)
                    starsNote
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) { actions }
            .background(AppBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var starsNote: some View {
        HStack(spacing: 14) {
            starRule(1, "Any speed")
            starRule(2, "From 0.75×")
            starRule(3, "Full speed")
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("One star for playing it through at any speed, two from 0.75 times, three at full speed")
    }

    private func starRule(_ count: Int, _ text: String) -> some View {
        VStack(spacing: 4) {
            StarsView(count: count, size: 10, spacing: 1)
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 8) {
            if store.isUnlocked(lesson) {
                Button(action: onStart) {
                    Label(store.stars(lesson) > 0 ? "Practise again" : "Start lesson", systemImage: "play.fill")
                }
                .buttonStyle(GradientButtonStyle())
            } else {
                Text("Finish the lessons before this one to open it, or skip ahead if you can already play them.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button {
                    Haptics.selection()
                    withAnimation { store.skipAhead(to: lesson) }
                } label: {
                    Label("Skip ahead to here", systemImage: "forward.fill")
                }
                .buttonStyle(GlassButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.backgroundBottom.opacity(0.92).ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - Practising a lesson

/// A lesson on the practice screen. Makes its audio the first time (it takes a moment), opens
/// the workspace in lesson mode, asks how it went at the end, and puts the song that was open
/// back the way it was when it closes.
struct LessonPracticeView: View {
    let library: AudioLibrary
    @ObservedObject var store: LearningStore
    let initial: LessonSession

    @Environment(\.dismiss) private var dismiss
    @State private var session: LessonSession?
    @State private var loading: LessonSession?
    @State private var failure: String?
    @State private var finished: FinishedRun?
    @State private var closeAfterSheet = false
    @State private var repeats = RepeatMode.off
    @State private var saved: SavedPlayback?
    @State private var loadTask: Task<Void, Never>?

    /// The song that was open before, and how it was set up.
    private struct SavedPlayback {
        let song: SongProject?
        let time: TimeInterval
        let rate: Float
        let muted: Set<InstrumentStem>
        let volumes: [InstrumentStem: Float]
        let source: PlaybackSource
    }

    /// One run through the lesson, for the finish sheet.
    private struct FinishedRun: Identifiable {
        let id = UUID()
        let speed: Double
    }

    var body: some View {
        ZStack {
            if let session {
                SheetMusicView(library: library, repeats: $repeats, lesson: session) { speed in
                    library.pause()
                    finished = FinishedRun(speed: speed)
                }
                .id(session.id)
            } else {
                loadingView
            }
        }
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .onAppear(perform: start)
        .onDisappear(perform: restore)
        .sheet(item: $finished, onDismiss: {
            if closeAfterSheet { dismiss() }
        }) { run in
            if let session {
                LessonCompletionSheet(
                    noun: noun(for: session),
                    speed: run.speed,
                    record: { store.recordPlay(session, speed: $0) },
                    nextTitle: { nextTitle(after: session) },
                    onNext: { goNext(after: session) },
                    onKeepPracticing: keepPracticing,
                    onClose: {
                        closeAfterSheet = true
                        finished = nil
                    }
                )
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            if let failure {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(failure)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button("Close") { dismiss() }
                    .buttonStyle(GlassButtonStyle())
                    .frame(maxWidth: 220)
            } else {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.accent)
                Text((loading ?? initial).lesson.title)
                    .font(.rounded(.title3, weight: .bold))
                Text("Getting your lesson ready…")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            CircleIconButton(systemImage: "xmark", size: 36, accessibilityLabel: "Close lesson") { dismiss() }
                .padding(.horizontal, 16)
                .padding(.top, 10)
        }
    }

    // MARK: - Opening and closing

    private func start() {
        guard saved == nil else { return }
        saved = SavedPlayback(song: library.currentSong, time: library.currentTime, rate: library.playbackRate,
                              muted: library.mutedStems, volumes: library.stemVolumes, source: library.playbackSource)
        library.pause()
        library.playbackRate = 1
        open(initial)
    }

    private func open(_ next: LessonSession) {
        session = nil
        failure = nil
        repeats = .off
        loading = next
        loadTask?.cancel()
        loadTask = Task {
            do {
                try await library.loadLesson(next.lesson)
                guard !Task.isCancelled else { return }
                loading = nil
                session = next
            } catch is CancellationError {
                // Closed while the audio was being made.
            } catch {
                failure = "Couldn't get “\(next.lesson.title)” ready. \(error.localizedDescription)"
            }
        }
    }

    /// Puts back the song that was open before the lesson.
    private func restore() {
        loadTask?.cancel()
        loadTask = nil
        guard let saved else { return }
        self.saved = nil
        library.stop()
        library.playbackRate = saved.rate
        guard let song = saved.song, let latest = library.songs.first(where: { $0.id == song.id }) else {
            library.unload()
            return
        }
        do {
            try library.load(latest)
            library.seek(to: saved.time)
            for stem in library.availableStems {
                library.setStemMuted(saved.muted.contains(stem), for: stem)
                if let volume = saved.volumes[stem] { library.setStemVolume(volume, for: stem) }
            }
            library.setPlaybackSource(saved.source)
        } catch {
            library.unload()
        }
    }

    // MARK: - After a run

    private func noun(for session: LessonSession) -> String {
        switch session.source {
        case .course: return "Lesson"
        case .daily: return "Challenge"
        case .riff: return "Riff"
        }
    }

    private func nextTitle(after session: LessonSession) -> String? {
        switch session.source {
        case .course: return store.lesson(after: session.lesson).map { "Next: \($0.title)" }
        case .daily: return nil
        case .riff: return "Make another riff"
        }
    }

    private func goNext(after session: LessonSession) {
        let next: LessonSession?
        switch session.source {
        case .course: next = store.lesson(after: session.lesson).map { store.session(for: $0) }
        case .daily: next = nil
        case .riff: next = store.session(for: store.generateRiff())
        }
        finished = nil
        guard let next else { return }
        open(next)
    }

    /// Plays the lesson over and over from the top. While it repeats it never ends, so it doesn't
    /// ask how it went each time; the Done button does.
    private func keepPracticing() {
        repeats = .song
        finished = nil
        library.seek(to: 0)
        // After the sheet has gone; the count-in gives time to get ready.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { library.play() }
    }
}

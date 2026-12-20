import SwiftUI

/// Guided, measure-by-measure practice built from the saved guitar transcription.
struct MeasurePracticeView: View {
    @ObservedObject var library: AudioLibrary
    @State private var measureIndex = 0
    @State private var repeatMeasure = false
    @State private var karplusPlayback = true
    @State private var lastPlaybackTime: Double?
    @State private var activeLessonNoteIDs: Set<Int> = []
    @State private var originalGuitarMuteState: Bool?
    @StateObject private var notePlayer = NotePlayer()

    private var transcription: GuitarTranscription? { library.guitarTranscription }
    // Cache the score instead of rebuilding it every time playback progress changes.
    // AudioLibrary publishes currentTime frequently, which otherwise made ScoreBuilder
    // run repeatedly while the user was simply viewing or playing the lesson.
    @State private var document: ScoreDocument?
    @State private var isBuildingLesson = false
    private var bars: [ScoreDocument.Bar] { document?.bars ?? [] }

    private struct ScorePlaybackNote {
        let id: Int
        let midi: Int
        let start: Double
        var end: Double
    }

    /// Playback is derived only from the generated score. Each written beat supplies
    /// its own timing; tied notes extend the prior event instead of being attacked again.
    private var scorePlaybackNotes: [ScorePlaybackNote] {
        var events: [(midi: Int, start: Double, end: Double)] = []
        for bar in bars {
            let beats = bar.beats.sorted { $0.time < $1.time }
            for (index, beat) in beats.enumerated() where !beat.rest {
                let beatEnd = index + 1 < beats.count ? beats[index + 1].time : bar.end
                guard beatEnd > beat.time else { continue }
                for note in beat.notes {
                    if note.tied,
                       let previous = events.indices.last(where: {
                           events[$0].midi == note.midi && events[$0].end >= beat.time - 0.08
                       }) {
                        events[previous].end = max(events[previous].end, beatEnd)
                    } else {
                        events.append((note.midi, beat.time, beatEnd))
                    }
                }
            }
        }
        return events.sorted { $0.start == $1.start ? $0.midi < $1.midi : $0.start < $1.start }
            .enumerated().map { ScorePlaybackNote(id: $0.offset, midi: $0.element.midi,
                                                  start: $0.element.start, end: $0.element.end) }
    }

    private func rebuildDocument() {
        guard let transcription, let song = library.currentSong else {
            document = nil
            return
        }
        isBuildingLesson = true
        let title = song.title
        let duration = library.duration
        DispatchQueue.global(qos: .userInitiated).async {
            let built = ScoreBuilder.build(transcription, title: title, songDuration: duration)
            DispatchQueue.main.async {
                document = built
                isBuildingLesson = false
                if let matching = built.bars.firstIndex(where: {
                    library.currentTime >= $0.start && library.currentTime < $0.end
                }) {
                    measureIndex = matching
                }
            }
        }
    }
    private var currentBar: ScoreDocument.Bar? {
        guard !bars.isEmpty else { return nil }
        return bars[min(max(measureIndex, 0), bars.count - 1)]
    }
    private var barNotes: [(time: Double, note: ScoreDocument.Note)] {
        guard let currentBar else { return [] }
        return currentBar.beats.flatMap { beat in
            beat.notes.filter { !$0.tied }.map { (beat.time, $0) }
        }.sorted { $0.time < $1.time }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let currentBar {
                    measureHeader(currentBar)
                    playbackControls(currentBar)
                    notesCard
                    Text("Fingering is estimated from the detected guitar notes. Automatic transcription can occasionally misidentify a pitch, so compare with the recording.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "guitars").font(.largeTitle).foregroundStyle(Theme.accent)
                        Text(isBuildingLesson ? "Preparing your lesson…" : "No guitar lesson yet").font(.headline)
                        Text(isBuildingLesson ? "Organizing the detected notes into measures." : "Detect the guitar part on the Practice screen to build a measure-by-measure lesson.")
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Theme.secondaryText)
                    }.frame(maxWidth: .infinity).padding(32)
                }
            }
            .padding(16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if originalGuitarMuteState == nil { originalGuitarMuteState = library.isStemMuted(.guitar) }
            if document == nil { rebuildDocument() }
            syncGuitarStemMute()
        }
        .onChange(of: library.currentSong?.id) { _ in
            document = nil
            measureIndex = 0
            rebuildDocument()
        }
        .onChange(of: library.guitarTranscription?.notes.count) { _ in
            rebuildDocument()
        }
        .onChange(of: library.isStemMixPlaying) { _ in syncGuitarStemMute() }
        .onChange(of: karplusPlayback) { _ in syncGuitarStemMute() }
        .onChange(of: library.currentTime) { time in handlePlaybackTime(time) }
        .onChange(of: library.isAnythingPlaying) { playing in
            if !playing {
                notePlayer.stopAll()
                activeLessonNoteIDs.removeAll()
            }
        }
        .onDisappear {
            notePlayer.stopAll()
            activeLessonNoteIDs.removeAll()
            lastPlaybackTime = nil
            if let originalGuitarMuteState, library.availableStems.contains(.guitar) {
                library.setStemMuted(originalGuitarMuteState, for: .guitar)
            }
        }
    }

    private func measureHeader(_ bar: ScoreDocument.Bar) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("GUITAR LESSON").font(.caption.weight(.heavy)).tracking(1.2).foregroundStyle(Theme.accent)
                Spacer()
                Text("\(measureIndex + 1) of \(bars.count)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.secondaryText)
            }
            Text("Measure \(measureIndex + 1)").font(.rounded(.largeTitle, weight: .bold))
            HStack(spacing: 8) {
                Label("\(transcription?.settings.beatsPerBar ?? 4)/4", systemImage: "metronome")
                Text("·")
                Text("\(Int((transcription?.tempoBPM ?? 0).rounded())) BPM")
                Text("·")
                Text("\(barNotes.count) notes")
            }.font(.subheadline.weight(.medium)).foregroundStyle(Theme.secondaryText)
        }.card()
    }

    private func playbackControls(_ bar: ScoreDocument.Bar) -> some View {
        VStack(spacing: 12) {
            Toggle(isOn: $repeatMeasure) { Label("Repeat this measure", systemImage: "repeat") }
                .tint(Theme.accent)
            Toggle(isOn: $karplusPlayback) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Play generated score notes", systemImage: "guitars")
                    Text("Play the pitches and note lengths shown in the generated sheet music.")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }.tint(Theme.accent)
            if karplusPlayback && !library.isStemMixPlaying {
                Text("Generated score notes play in Stem Mix mode, where the extracted guitar can be muted. Switch to Stem Mix to hear the generated guitar without doubling the original.")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            HStack(spacing: 12) {
                Button { goToMeasure(measureIndex - 1) } label: {
                    Label("Previous", systemImage: "chevron.left").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).disabled(measureIndex == 0)
                Button { goToMeasure(measureIndex + 1) } label: {
                    Label("Next", systemImage: "chevron.right").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(measureIndex >= bars.count - 1)
            }
            HStack {
                Text("Measure range").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                Spacer()
                Text("\(TimeFormat.clock(bar.start)) – \(TimeFormat.clock(bar.end))")
                    .font(.caption.monospacedDigit().weight(.semibold))
            }
        }.card()
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Notes from the generated score", systemImage: "music.note.list", tint: InstrumentStem.guitar.color) {
                Text("LOW E → HIGH E").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.secondaryText)
            }
            if barNotes.isEmpty {
                Text("No detected guitar notes in this measure.").font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(Array(barNotes.enumerated()), id: \.offset) { index, item in
                    HStack(spacing: 10) {
                        Text("\(index + 1)").font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.tertiaryText).frame(width: 22)
                        Text(noteName(item.note.midi)).font(.headline.weight(.bold))
                            .foregroundStyle(Theme.accent).frame(width: 38, alignment: .leading)
                        Text("\(stringName(item.note.string)) · \(item.note.fret == 0 ? "open" : "fret \(item.note.fret)")")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(TimeFormat.clock(item.time)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                    }
                    if index != barNotes.count - 1 { Divider().overlay(Color.white.opacity(0.06)) }
                }
            }
        }.card()
    }

    private func syncGuitarStemMute() {
        guard library.availableStems.contains(.guitar) else { return }
        if karplusPlayback && library.isStemMixPlaying {
            library.setStemMuted(true, for: .guitar)
        } else if let originalGuitarMuteState {
            library.setStemMuted(originalGuitarMuteState, for: .guitar)
        }
    }

    private func goToMeasure(_ index: Int) {
        guard index >= 0, index < bars.count else { return }
        // A user-requested jump is an intentional break in the phrase. Stop any
        // sustained notes before seeking; automatic measure changes do not do this.
        notePlayer.stopAll()
        activeLessonNoteIDs.removeAll()
        measureIndex = index
        library.seek(to: bars[index].start)
        lastPlaybackTime = bars[index].start
    }

    private func handlePlaybackTime(_ time: Double) {
        guard !bars.isEmpty else { return }

        // Repeat the currently selected measure before following the song into the
        // next one. The progress publisher can cross a boundary by a full tick.
        if repeatMeasure,
           library.isAnythingPlaying,
           let selectedBar = currentBar,
           time >= selectedBar.end - 0.04 {
            notePlayer.stopAll()
            activeLessonNoteIDs.removeAll()
            library.seek(to: selectedBar.start)
            lastPlaybackTime = selectedBar.start
            return
        }

        // Resolve the measure for this playback tick immediately. Previously this
        // branch changed measureIndex and returned, so note playback waited for a
        // second progress tick and the previous measure's notes were stopped by the
        // measureIndex observer. That produced a gap/cut at every bar line.
        if let matching = bars.firstIndex(where: { time >= $0.start && time < $0.end }),
           matching != measureIndex {
            measureIndex = matching
        }

        guard karplusPlayback, library.isStemMixPlaying, library.isAnythingPlaying else {
            notePlayer.stopAll()
            activeLessonNoteIDs.removeAll()
            lastPlaybackTime = time
            return
        }

        let previous = lastPlaybackTime ?? max((currentBar?.start ?? time) - 0.02, 0)
        if time < previous - 0.08 {
            // Seeking or restarting playback should not leave old notes sounding.
            notePlayer.stopAll()
            activeLessonNoteIDs.removeAll()
        }

        // Evaluate the complete score, not just the visible bar. This preserves a
        // tied/sustained note whose written duration crosses a measure boundary.
        let desired = Set(scorePlaybackNotes.compactMap { note -> Int? in
            note.start <= time && note.end > time ? note.id : nil
        })

        for note in scorePlaybackNotes where desired.contains(note.id) && !activeLessonNoteIDs.contains(note.id) {
            let frequency = 440 * pow(2, Double(note.midi - 69) / 12)
            notePlayer.start(frequency: frequency, key: note.id)
        }
        for index in activeLessonNoteIDs.subtracting(desired) {
            notePlayer.stop(key: index)
        }
        activeLessonNoteIDs = desired
        lastPlaybackTime = time
    }

    private func noteName(_ midi: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return "\(names[((midi % 12) + 12) % 12])\(midi / 12 - 1)"
    }

    private func stringName(_ string: Int) -> String {
        let names = ["Low E", "A", "D", "G", "B", "High E"]
        return names.indices.contains(string - 1) ? names[string - 1] : "String \(string)"
    }
}

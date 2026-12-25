import SwiftUI

/// Practice-screen card for the guitar part: writes it out from the song (isolating the guitar
/// first when needed), then opens it as notation and tab that follow the song.
struct SheetMusicCard: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var transcriber: GuitarTranscriber
    @ObservedObject var sixStemSeparator: HTDemucsSixStemService
    @ObservedObject var guitarSplitter: GuitarPartSplitService
    /// The four-track split is running; the guitar models wait so they don't compete for memory.
    var isSplitting: Bool
    let onOpen: () -> Void
    let onError: (String) -> Void

    private static let tint = Color(red: 1.0, green: 0.78, blue: 0.35)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Sheet music & tab", systemImage: "music.note.list", tint: Self.tint) {
                if library.sheetMusicSource == .guitarPart, library.guitarTranscription != nil, !transcriber.isBusy, library.guitarParts.isEmpty {
                    Badge(text: "Guitar", color: InstrumentStem.guitar.color)
                }
            }
            sourcePicker
            if library.sheetMusicSource == .guitarPart && !library.guitarParts.isEmpty { partPicker }
            content
        }
        .card()
        .onAppear {
            if DemoContent.flag("screenshotDetect"), !transcriber.isBusy, library.guitarStemURL != nil {
                detect()
            }
        }
    }

    /// Selects whether the score follows the isolated guitar or the full recording.
    private var sourcePicker: some View {
        Picker("Sheet music source", selection: $library.sheetMusicSource) {
            ForEach(SheetMusicSource.allCases) { source in
                Text(source.title).tag(source)
            }
        }
        .pickerStyle(.segmented)
        .disabled(transcriber.isBusy)
        .accessibilityLabel("Sheet music source")
    }

    /// Which guitar the tab is for, when the guitar track holds several.
    private var partPicker: some View {
        Menu {
            Picker("Guitar", selection: Binding(get: { library.tabPart }, set: { library.setTabPart($0) })) {
                ForEach(library.guitarParts) { part in
                    Text(library.title(for: part)).tag(part)
                }
                Text(library.title(for: .guitar)).tag(InstrumentStem.guitar)
            }
        } label: {
            HStack(spacing: 10) {
                InstrumentIcon(stem: library.tabPart, size: 13)
                    .frame(width: 28, height: 28)
                    .background(library.tabPart.color.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tab for")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                    Text(library.tabTitle)
                        .font(.rounded(.subheadline, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(transcriber.isBusy)
        .accessibilityLabel("Tab for \(library.tabTitle)")
        .accessibilityHint("Choose which guitar the sheet music follows")
    }

    /// What finding the notes will listen to.
    private var findExplanation: String {
        let rest = "then read them as notation or tab that follows the song as it plays."
        if library.guitarParts.isEmpty { return "Find the notes in the guitar track, \(rest)" }
        if library.tabPart == .guitar { return "Find the notes of all the guitars together, \(rest)" }
        return "Find the notes the \(library.tabTitle.lowercased()) plays, \(rest)"
    }

    @ViewBuilder private var content: some View {
        if transcriber.isBusy {
            ProgressRow(title: "Finding the notes", value: transcriber.progress, status: transcriber.status) {
                Button("Stop", role: .destructive) { transcriber.cancel() }
                    .font(.caption.weight(.bold))
            }
        } else if library.sheetMusicSource == .wholeSong {
            wholeSongContent
        } else if guitarSplitter.isBusy && library.guitarTranscription == nil {
            ProgressRow(title: "Finding each guitar", value: guitarSplitter.progress, status: guitarSplitter.status)
        } else if sixStemSeparator.isBusy && library.guitarTranscription == nil {
            ProgressRow(title: "Isolating the guitar", value: sixStemSeparator.progress, status: sixStemSeparator.status) {
                Button("Stop", role: .destructive) { sixStemSeparator.cancel() }
                    .font(.caption.weight(.bold))
            }
            Label("Keep Music Practice open; the notes are found right after this.", systemImage: "iphone")
                .font(.caption2)
                .foregroundStyle(Theme.tertiaryText)
        } else if let transcription = library.guitarTranscription {
            summary(transcription)
            if library.isGuitarTranscriptionOutdated {
                Label("The guitar track changed since these notes were found. Find them again to update the tab.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if transcription.isBasic, !library.isGuitarTranscriptionOutdated {
                Label("The app hears much more now: chord names, bends, slides, triplets, bar by bar time signatures. Find the notes again to add them.",
                      systemImage: "sparkles")
                    .font(.caption)
                    .foregroundStyle(Self.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onOpen) {
                Label("Open sheet music", systemImage: "music.note")
            }
            .buttonStyle(GradientButtonStyle())
            Button(action: detect) {
                Label("Find the notes again", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .disabled(isSplitting || sixStemSeparator.isBusy || guitarSplitter.isBusy || library.guitarStemURL == nil)
        } else if library.guitarStemURL != nil {
            explanation(findExplanation)
            Button(action: detect) {
                Label(library.guitarParts.isEmpty ? "Find the guitar notes" : "Find the notes", systemImage: "waveform.and.magnifyingglass")
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(isSplitting || sixStemSeparator.isBusy || guitarSplitter.isBusy)
            waitingNote
        } else {
            explanation("See exactly what the guitar plays, as tab and notation that follow the song. The app isolates the guitar, then finds its notes. It takes a few minutes and runs privately on this iPhone.")
            Button(action: writeOutGuitarPart) {
                Label("Write out the guitar part", systemImage: "wand.and.stars")
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(isSplitting || sixStemSeparator.isBusy || guitarSplitter.isBusy)
            waitingNote
        }
    }

    @ViewBuilder private var wholeSongContent: some View {
        if let transcription = library.wholeSongTranscription {
            explanation("A guitar arrangement detected from the original recording, including vocals and pitched instruments.")
            summary(transcription)
            Button(action: onOpen) { Label("Open whole-song sheet music", systemImage: "music.note") }
                .buttonStyle(GradientButtonStyle())
            Button(action: transcribeWholeSong) {
                Label("Generate again", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.plain)
        } else {
            explanation("Analyze the original recording—not just the isolated guitar—and turn the detected vocal melody and pitched instruments into one guitar part. Drums guide the rhythm rather than becoming notes.")
            Button(action: transcribeWholeSong) {
                Label("Create whole-song guitar arrangement", systemImage: "wand.and.stars")
            }.buttonStyle(GradientButtonStyle())
        }
    }

    private func transcribeWholeSong() {
        Task {
            do {
                try await library.transcribeWholeSong(using: transcriber)
                Haptics.success()
            } catch is CancellationError {
            } catch { onError(error.localizedDescription) }
        }
    }

    @ViewBuilder private var waitingNote: some View {
        if isSplitting {
            Text("Available when the split finishes.")
                .font(.caption)
                .foregroundStyle(Theme.tertiaryText)
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func summary(_ transcription: GuitarTranscription) -> some View {
        HStack(spacing: 8) {
            stat(title: transcription.keyConfidence < 0.25 && transcription.settings.keyOverride == nil ? "Key (guess)" : "Key",
                 value: transcription.key.shortName)
            stat(title: "Tempo", value: "\(Int(transcription.tempoBPM.rounded()))")
            stat(title: "Time", value: transcription.meterName)
            if transcription.tuning != .standard { stat(title: "Tuning", value: transcription.tuning.name) }
        }
    }

    private func stat(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.rounded(.title3, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title.uppercased())
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func detect() {
        Task {
            do {
                try await library.transcribeGuitar(using: transcriber)
                Haptics.success()
            } catch is CancellationError {
                // Stopped with the Stop button.
            } catch {
                onError(error.localizedDescription)
            }
            if DemoContent.flag("screenshotDetect") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { DemoContent.markReady() }
            }
        }
    }

    /// One tap from a plain song to its tab: isolate the guitar if needed (and give each guitar
    /// its own track, so the tab follows one guitar), then find the notes.
    private func writeOutGuitarPart() {
        Task {
            do {
                if library.guitarStemURL == nil {
                    try await library.separateCurrentSong(using: sixStemSeparator)
                    // If this fails or is stopped, the notes come from the whole guitar track.
                    _ = try? await library.splitGuitarParts(using: guitarSplitter)
                }
                try await library.transcribeGuitar(using: transcriber)
                Haptics.success()
            } catch is CancellationError {
                // Stopped with the Stop button or by leaving the app.
            } catch {
                onError(error.localizedDescription)
            }
        }
    }
}

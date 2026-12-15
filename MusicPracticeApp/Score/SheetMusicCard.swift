import SwiftUI

/// Practice-screen card: detects the notes in the guitar track, then opens them as notation,
/// tab or both.
struct SheetMusicCard: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var transcriber: GuitarTranscriber
    /// Another model is running; detection waits so the two don't compete for memory.
    var isSeparating: Bool
    let onOpen: () -> Void
    let onShowSeparation: () -> Void
    let onError: (String) -> Void

    private static let tint = Color(red: 1.0, green: 0.78, blue: 0.35)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Sheet music & tab", systemImage: "music.note.list", tint: Self.tint) {
                if library.guitarTranscription != nil, !transcriber.isBusy {
                    Badge(text: "Guitar", color: InstrumentStem.guitar.color)
                }
            }
            content
        }
        .card()
        .onAppear {
            if DemoContent.flag("screenshotDetect"), !transcriber.isBusy, library.guitarStemURL != nil {
                detect()
            }
        }
    }

    @ViewBuilder private var content: some View {
        if transcriber.isBusy {
            explanation("Listening to the guitar track for notes, the beat and the key. It runs privately on this iPhone and can take a minute or so.")
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: min(max(transcriber.progress, 0), 1))
                    .tint(Theme.accent)
                HStack(alignment: .firstTextBaseline) {
                    Text(transcriber.status)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                    Spacer()
                    Button("Stop", role: .destructive) { transcriber.cancel() }
                        .font(.caption.weight(.bold))
                }
            }
        } else if let transcription = library.guitarTranscription {
            summary(transcription)
            if library.isGuitarTranscriptionOutdated {
                Label("The guitar track changed since these notes were found. Detect again to update them.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onOpen) {
                Label("Open sheet music", systemImage: "music.note")
            }
            .buttonStyle(GradientButtonStyle())
            Button(action: detect) {
                Label("Detect again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .disabled(isSeparating || library.guitarStemURL == nil)
        } else if library.guitarStemURL != nil {
            explanation("Find the notes in the guitar track, then read them as notation or tab that follows the song as it plays.")
            Button(action: detect) {
                Label("Detect guitar notes", systemImage: "waveform.and.magnifyingglass")
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(isSeparating)
            if isSeparating {
                Text("Available when the split finishes.")
                    .font(.caption)
                    .foregroundStyle(Theme.tertiaryText)
            }
        } else {
            explanation("Sheet music is written from the guitar track. Isolate the guitar below, or add your own guitar track with + under Instruments.")
            Button(action: onShowSeparation) {
                Label("Isolate the guitar first", systemImage: "arrow.down")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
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
            stat(title: "Time", value: "\(transcription.settings.beatsPerBar)/4")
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
}

import AVFoundation
import SwiftUI

/// What the Fretboard tab does: look notes up, or follow the song's guitar part.
enum FretboardMode: String, CaseIterable, Identifiable {
    case explore, live
    var id: String { rawValue }
    var title: String { self == .explore ? "Explore" : "Live" }

    static let storageKey = "fretboardMode"
}

/// Interactive guitar neck drawn like a chord chart: nut at the top, low E on the left.
/// Explore: tap a string at any fret to see the note, how to fret it, and hear it.
/// Live: the neck plays the guitar part of the current song.
struct GuitarFretboardView: View {
    @ObservedObject var library: AudioLibrary
    @ObservedObject var transcriber: GuitarTranscriber
    /// Another model is running; note detection waits for it.
    var isSeparating: Bool
    @Binding var selectedTab: Int
    @Binding var errorMessage: String?

    private struct Position: Equatable {
        let string: Int  // 0 = low E ... 5 = high e
        let fret: Int    // 0 = open
    }

    private static let fretCount = NeckLayout.rows

    @AppStorage(FretboardMode.storageKey) private var mode: FretboardMode = .explore
    @State private var selection = Position(string: 1, fret: 3)   // C on the A string
    @State private var showAllNotes = DemoContent.flag("screenshotAllNotes")
    @State private var playsNotes = true
    @StateObject private var notePlayer = NotePlayer()

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .explore:
                    explore
                case .live:
                    LiveFretboardView(
                        library: library,
                        transcriber: transcriber,
                        notePlayer: notePlayer,
                        isSeparating: isSeparating,
                        isVisible: selectedTab == DemoContent.Tab.guitar.rawValue,
                        onShowLibrary: { selectedTab = DemoContent.Tab.library.rawValue },
                        onShowPractice: { selectedTab = DemoContent.Tab.practice.rawValue },
                        onError: { errorMessage = $0 }
                    )
                }
            }
            .background(AppBackground())
            .navigationTitle("Fretboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Fretboard mode", selection: Binding(get: { mode }, set: { show($0) })) {
                        ForEach(FretboardMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }
            }
        }
    }

    private func show(_ newMode: FretboardMode) {
        // The play button goes away with the live neck, so the music stops with it.
        if newMode == .explore { library.pause() }
        mode = newMode
    }

    private var explore: some View {
        ScrollView {
            VStack(spacing: 16) {
                noteCard
                neck
                    .card(padding: 14)
                optionsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Selected note

    private var selectedMIDI: Int { Fretboard.openMIDI[selection.string] + selection.fret }

    private var noteCard: some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text(Self.noteLetter(selectedMIDI))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text("\(Self.octave(selectedMIDI))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .frame(width: 78, height: 78)
            .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Theme.accent.opacity(0.4), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 5) {
                Text(Fretboard.title(string: selection.string, fret: selection.fret))
                    .font(.rounded(.headline, weight: .bold))
                Text(instruction)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: "%@%d · %.1f Hz", Self.noteLetter(selectedMIDI), Self.octave(selectedMIDI),
                            Fretboard.frequency(selectedMIDI)))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var instruction: String {
        switch selection.fret {
        case 0:
            return "Pluck the string without pressing any fret."
        case 1...4:
            let fingers = ["index", "middle", "ring", "little"]
            return "Press just behind fret \(selection.fret) with your \(fingers[selection.fret - 1]) finger, then pluck."
        default:
            return "Move your hand up so your index finger sits near fret \(selection.fret), then press just behind it."
        }
    }

    // MARK: - Neck

    private var neck: some View {
        GeometryReader { geometry in
            let layout = NeckLayout(size: geometry.size)
            ZStack(alignment: .topLeading) {
                FretboardNeck()

                // Tap targets and note bubbles.
                ForEach(0..<NeckLayout.strings, id: \.self) { string in
                    ForEach(0...Self.fretCount, id: \.self) { fret in
                        let position = Position(string: string, fret: fret)
                        let isSelected = position == selection
                        let midi = Fretboard.openMIDI[string] + fret
                        ZStack {
                            if isSelected {
                                Circle()
                                    .fill(Theme.accentGradient)
                                    .frame(width: 32, height: 32)
                                    .shadow(color: Theme.accent.opacity(0.9), radius: 10)
                                Text(Self.noteLetter(midi))
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            } else if showAllNotes {
                                Circle()
                                    .fill(Self.isNatural(midi) ? Color.white.opacity(0.88) : Color.white.opacity(0.35))
                                    .frame(width: 24, height: 24)
                                Text(Self.noteLetter(midi))
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.08))
                            } else if fret == 0 {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5)
                                    .frame(width: 20, height: 20)
                            }
                        }
                        .frame(width: layout.stringSpacing, height: fret == 0 ? layout.openRow : layout.row)
                        .contentShape(Rectangle())
                        .onTapGesture { select(position) }
                        .accessibilityElement()
                        .accessibilityLabel(fret == 0
                            ? "Open \(Fretboard.stringNames[string]) string, \(Self.noteLetter(midi))"
                            : "\(Fretboard.stringNames[string]) string, fret \(fret), \(Self.noteLetter(midi))")
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                        .position(layout.center(string: string, fret: fret))
                    }
                }
            }
        }
        .frame(height: 640)
    }

    private func select(_ position: Position) {
        Haptics.selection()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selection = position }
        if playsNotes {
            notePlayer.play(frequency: Fretboard.frequency(Fretboard.openMIDI[position.string] + position.fret))
        }
    }

    // MARK: - Options

    private var optionsCard: some View {
        VStack(spacing: 12) {
            Toggle(isOn: $showAllNotes.animation(.easeOut(duration: 0.2))) {
                Label("Show every note", systemImage: "character.textbox")
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Toggle(isOn: $playsNotes) {
                Label("Play notes when tapped", systemImage: "speaker.wave.2.fill")
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack {
                Label("Tuning", systemImage: "tuningfork")
                Spacer()
                Text("Standard · E A D G B E")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .font(.subheadline.weight(.semibold))
        .tint(Theme.accent)
        .card()
    }

    // MARK: - Music helpers

    private static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    private static func noteLetter(_ midi: Int) -> String { names[((midi % 12) + 12) % 12] }
    private static func octave(_ midi: Int) -> Int { midi / 12 - 1 }
    private static func isNatural(_ midi: Int) -> Bool { !noteLetter(midi).contains("♯") }
}

/// Sounds for single notes: a plucked-string synth (Karplus-Strong) so beginners can hear each
/// fretted note, and short clips of a recording.
@MainActor
final class NotePlayer: ObservableObject {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let clipPlayer = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    private var clipFormat: AVAudioFormat?

    init() {
        let output = engine.mainMixerNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1) else { return }
        engine.attach(player)
        engine.attach(clipPlayer)
        engine.connect(player, to: engine.mainMixerNode, format: mono)
        format = mono
    }

    func play(frequency: Double) {
        guard let format, let buffer = Self.pluck(frequency: frequency, format: format) else { return }
        do {
            if !engine.isRunning { try engine.start() }
            player.stop()
            player.scheduleBuffer(buffer, at: nil, options: [])
            player.play()
        } catch {
            // Sound is a nice-to-have; ignore audio session conflicts.
        }
    }

    /// Plays the part of an audio file between two times, in place of any clip still playing.
    func play(_ url: URL, from start: TimeInterval, to end: TimeInterval) {
        guard format != nil, let file = try? AVAudioFile(forReading: url) else { return }
        let fileFormat = file.processingFormat
        let first = min(max(0, AVAudioFramePosition(start * fileFormat.sampleRate)), file.length)
        let last = min(max(first, AVAudioFramePosition(end * fileFormat.sampleRate)), file.length)
        guard last > first,
              let buffer = AVAudioPCMBuffer(pcmFormat: fileFormat, frameCapacity: AVAudioFrameCount(last - first)) else { return }
        do {
            file.framePosition = first
            try file.read(into: buffer, frameCount: AVAudioFrameCount(last - first))
            Self.fadeEnds(of: buffer)
            clipPlayer.stop()
            if clipFormat != fileFormat {
                engine.connect(clipPlayer, to: engine.mainMixerNode, format: fileFormat)
                clipFormat = fileFormat
            }
            if !engine.isRunning { try engine.start() }
            clipPlayer.scheduleBuffer(buffer, at: nil, options: [])
            clipPlayer.play()
        } catch {
            // As above.
        }
    }

    func stopClip() {
        if clipFormat != nil { clipPlayer.stop() }
    }

    /// Ten milliseconds in and out, so that cutting a clip from the middle of a song doesn't click.
    private static func fadeEnds(of buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        let length = min(frames / 2, Int(buffer.format.sampleRate * 0.01))
        for channel in 0..<Int(buffer.format.channelCount) {
            for frame in 0..<length {
                let gain = Float(frame) / Float(length)
                channels[channel][frame] *= gain
                channels[channel][frames - 1 - frame] *= gain
            }
        }
    }

    private static func pluck(frequency: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let frames = Int(sampleRate * 1.6)
        guard frequency > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        let period = max(2, Int(sampleRate / frequency))
        var ring = (0..<period).map { _ in Float.random(in: -1...1) }
        var index = 0
        for frame in 0..<frames {
            let next = (index + 1) % period
            let sample = ring[index]
            ring[index] = 0.996 * 0.5 * (ring[index] + ring[next])
            let fadeIn = min(1, Float(frame) / 40)
            data[frame] = sample * 0.45 * fadeIn
            index = next
        }
        return buffer
    }
}

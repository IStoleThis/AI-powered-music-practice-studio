import AVFoundation
import SwiftUI

/// Interactive guitar neck drawn like a chord chart: nut at the top, low E on the left.
/// Tap a string at any fret to see the note, how to fret it, and hear it.
struct GuitarFretboardView: View {
    private struct Position: Equatable {
        let string: Int  // 0 = low E ... 5 = high e
        let fret: Int    // 0 = open
    }

    private static let openMIDI = [40, 45, 50, 55, 59, 64]   // E2 A2 D3 G3 B3 E4
    private static let stringNames = ["E", "A", "D", "G", "B", "e"]
    private static let fretCount = 12

    @State private var selection = Position(string: 1, fret: 3)   // C on the A string
    @State private var showAllNotes = DemoContent.flag("screenshotAllNotes")
    @State private var playsNotes = true
    @State private var sustainMode = false
    @State private var activeNotes: Set<Int> = []
    @StateObject private var notePlayer = NotePlayer()

    var body: some View {
        NavigationStack {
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
            .background(AppBackground())
            .navigationTitle("Fretboard")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { stopSustainedNotes() }
        }
    }

    // MARK: - Selected note

    private var selectedMIDI: Int { Self.openMIDI[selection.string] + selection.fret }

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
                Text(positionTitle)
                    .font(.rounded(.headline, weight: .bold))
                Text(instruction)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: "%@%d · %.1f Hz", Self.noteLetter(selectedMIDI), Self.octave(selectedMIDI),
                            Self.frequency(selectedMIDI)))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private var positionTitle: String {
        let name = selection.string == 5 ? "high E" : (selection.string == 0 ? "low E" : Self.stringNames[selection.string])
        return selection.fret == 0
            ? "Open \(name) string"
            : "\(name) string · \(Self.ordinal(selection.fret)) fret"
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
            let labelWidth: CGFloat = 26
            let width = geometry.size.width - labelWidth
            let stringSpacing = width / 6
            let openRow: CGFloat = 44
            let nut: CGFloat = 9
            let row = (geometry.size.height - openRow - nut) / CGFloat(Self.fretCount)

            ZStack(alignment: .topLeading) {
                // Fret numbers.
                ForEach(1...Self.fretCount, id: \.self) { fret in
                    Text("\(fret)")
                        .font(.system(size: 11, weight: [3, 5, 7, 9, 12].contains(fret) ? .heavy : .medium,
                                      design: .rounded))
                        .foregroundStyle([3, 5, 7, 9, 12].contains(fret) ? Theme.secondaryText : Theme.tertiaryText)
                        .frame(width: labelWidth, height: row)
                        .offset(y: openRow + nut + row * CGFloat(fret - 1))
                }

                Canvas { context, size in
                    drawNeck(in: &context, size: size, stringSpacing: stringSpacing,
                             openRow: openRow, nut: nut, row: row)
                }
                .frame(width: width)
                .offset(x: labelWidth)

                // Tap targets and note bubbles.
                ForEach(0..<6, id: \.self) { string in
                    ForEach(0...Self.fretCount, id: \.self) { fret in
                        let position = Position(string: string, fret: fret)
                        let isSelected = position == selection
                        let key = string * (Self.fretCount + 1) + fret
                        let isSustained = activeNotes.contains(key)
                        let isHighlighted = sustainMode ? isSustained : isSelected
                        let midi = Self.openMIDI[string] + fret
                        let center = CGPoint(
                            x: labelWidth + stringSpacing * (CGFloat(string) + 0.5),
                            y: fret == 0 ? openRow / 2 : openRow + nut + row * (CGFloat(fret) - 0.5)
                        )
                        ZStack {
                            if isHighlighted {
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
                        .frame(width: stringSpacing, height: fret == 0 ? openRow : row)
                        .contentShape(Rectangle())
                        .onTapGesture { select(position) }
                        .accessibilityElement()
                        .accessibilityLabel(fret == 0
                            ? "Open \(Self.stringNames[string]) string, \(Self.noteLetter(midi))"
                            : "\(Self.stringNames[string]) string, fret \(fret), \(Self.noteLetter(midi))")
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                        .position(center)
                    }
                }

                // String names under the open row.
                HStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { string in
                        Text(Self.stringNames[string])
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.tertiaryText)
                            .frame(width: stringSpacing)
                    }
                }
                .offset(x: labelWidth, y: geometry.size.height + 6)
            }
        }
        .frame(height: 620)
        .padding(.bottom, 20)
    }

    private func drawNeck(in context: inout GraphicsContext, size: CGSize, stringSpacing: CGFloat,
                          openRow: CGFloat, nut: CGFloat, row: CGFloat) {
        let woodTop = openRow
        let wood = CGRect(x: 2, y: woodTop, width: size.width - 4, height: size.height - woodTop)
        context.fill(
            Path(roundedRect: wood, cornerRadius: 10, style: .continuous),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.30, green: 0.18, blue: 0.11),
                                  Color(red: 0.20, green: 0.11, blue: 0.07),
                                  Color(red: 0.26, green: 0.15, blue: 0.09)]),
                startPoint: CGPoint(x: wood.minX, y: 0), endPoint: CGPoint(x: wood.maxX, y: 0))
        )

        // Nut.
        context.fill(Path(roundedRect: CGRect(x: 0, y: woodTop, width: size.width, height: nut), cornerRadius: 3),
                     with: .color(Color(red: 0.95, green: 0.91, blue: 0.82)))

        // Inlay dots.
        let inlay = Color(red: 0.93, green: 0.90, blue: 0.84).opacity(0.85)
        for fret in [3, 5, 7, 9, 12] {
            let y = woodTop + nut + row * (CGFloat(fret) - 0.5)
            let xs: [CGFloat] = fret == 12
                ? [stringSpacing * 1.5 + stringSpacing * 0.5, stringSpacing * 3.5 + stringSpacing * 0.5]
                : [size.width / 2]
            for x in xs {
                context.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(inlay))
            }
        }

        // Fret wires.
        for fret in 1...Self.fretCount {
            let y = woodTop + nut + row * CGFloat(fret)
            context.fill(Path(CGRect(x: 2, y: y - 1.5, width: size.width - 4, height: 3)),
                         with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.92), Color(white: 0.55)]),
                                               startPoint: CGPoint(x: 0, y: y - 1.5), endPoint: CGPoint(x: 0, y: y + 1.5)))
        }

        // Strings: wound bronze for E A D, plain steel for G B e.
        for string in 0..<6 {
            let x = stringSpacing * (CGFloat(string) + 0.5)
            let thickness = 3.2 - CGFloat(string) * 0.38
            let color = string < 3 ? Color(red: 0.86, green: 0.70, blue: 0.48) : Color(white: 0.86)
            context.fill(Path(CGRect(x: x - thickness / 2, y: 0, width: thickness, height: size.height)),
                         with: .color(color))
        }
    }

    private func select(_ position: Position) {
        Haptics.selection()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selection = position }
        let key = position.string * (Self.fretCount + 1) + position.fret
        let frequency = Self.frequency(Self.openMIDI[position.string] + position.fret)
        guard playsNotes else { return }
        if sustainMode {
            if activeNotes.contains(key) {
                activeNotes.remove(key)
                notePlayer.stop(key: key)
            } else {
                activeNotes.insert(key)
                notePlayer.start(frequency: frequency, key: key)
            }
        } else {
            notePlayer.play(frequency: frequency)
        }
    }

    private func stopSustainedNotes() {
        notePlayer.stopAll()
        activeNotes.removeAll()
    }

    // MARK: - Options

    private var optionsCard: some View {
        VStack(spacing: 12) {
            Toggle(isOn: $showAllNotes.animation(.easeOut(duration: 0.2))) {
                Label("Show every note", systemImage: "character.textbox")
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Toggle(isOn: Binding(
                get: { sustainMode },
                set: { enabled in
                    sustainMode = enabled
                    stopSustainedNotes()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Sustain notes", systemImage: "waveform")
                    Text(sustainMode ? "Tap notes to turn them on or off and build a chord." : "Each tap plays a short plucked note.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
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
    private static func frequency(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    private static func ordinal(_ number: Int) -> String {
        let suffix: String
        switch number % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch number % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(number)\(suffix)"
    }
}

/// Polyphonic guitar-like tone generator for plucked notes and sustained chord practice.
@MainActor
final class NotePlayer: ObservableObject {
    private let engine = AVAudioEngine()
    private var format: AVAudioFormat?
    private var sustainedPlayers: [Int: AVAudioPlayerNode] = [:]
    private var pluckPlayer: AVAudioPlayerNode?
    private var chordPlayers: [AVAudioPlayerNode] = []

    init() {
        let output = engine.mainMixerNode.outputFormat(forBus: 0)
        guard output.sampleRate > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1) else { return }
        format = mono
    }

    func start(frequency: Double, key: Int) {
        // Sustain mode loops a steady-state string resonance, not the pluck's
        // attack and decay, so the note rings continuously until stopped.
        guard let format, let buffer = Self.sustainedString(frequency: frequency, format: format) else { return }
        do {
            if !engine.isRunning { try engine.start() }
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            sustainedPlayers[key] = player
            player.scheduleBuffer(buffer, at: nil, options: [.loops])
            player.play()
        } catch { }
    }

    func stop(key: Int) {
        guard let player = sustainedPlayers.removeValue(forKey: key) else { return }
        player.stop()
        engine.detach(player)
    }

    func stopAll() {
        for player in sustainedPlayers.values { player.stop(); engine.detach(player) }
        sustainedPlayers.removeAll()
        pluckPlayer?.stop()
        for player in chordPlayers { player.stop(); engine.detach(player) }
        chordPlayers.removeAll()
    }

    /// Plays a detected chord with the fretboard's original Karplus-Strong pluck timbre.
    func playChord(frequencies: [Double]) {
        guard let format, !frequencies.isEmpty else { return }
        do {
            if !engine.isRunning { try engine.start() }
            pluckPlayer?.stop()
            for player in chordPlayers { player.stop(); engine.detach(player) }
            chordPlayers.removeAll()
            for frequency in frequencies {
                guard let buffer = Self.pluck(frequency: frequency, format: format) else { continue }
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                chordPlayers.append(player)
                player.scheduleBuffer(buffer, at: nil)
                player.play()
            }
        } catch { }
    }

    func play(frequency: Double) {
        guard let format, let buffer = Self.pluck(frequency: frequency, format: format) else { return }
        do {
            if !engine.isRunning { try engine.start() }
            if pluckPlayer == nil {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                pluckPlayer = player
            }
            pluckPlayer?.stop()
            pluckPlayer?.scheduleBuffer(buffer, at: nil)
            pluckPlayer?.play()
        } catch {
            // Sound is a nice-to-have; ignore audio session conflicts.
        }
    }

    /// Creates a steady-state Karplus-Strong string cycle without a repeated pluck attack.
    private static func sustainedString(frequency: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        guard frequency > 0 else { return nil }
        let period = max(2, Int((sampleRate / frequency).rounded()))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(period)),
              let data = buffer.floatChannelData?[0] else { return nil }

        // Use a deterministic excitation for a given pitch and sample rate. Random
        // noise here made the same sustained note have a different waveform every
        // time repeat mode restarted the measure.
        var state = frequency.bitPattern ^ sampleRate.bitPattern
        if state == 0 { state = 0x9E3779B97F4A7C15 }
        var ring = (0..<period).map { _ -> Float in
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            let bits = state &* 0x2545F4914F6CDD1D
            let unit = Double(bits >> 11) / Double(1 << 53)
            return Float(unit * 2 - 1)
        }
        var index = 0
        // Let the plucked-string model settle, then capture a single stable cycle.
        for _ in 0..<(period * 120) {
            let next = (index + 1) % period
            ring[index] = 0.9998 * 0.5 * (ring[index] + ring[next])
            index = next
        }
        for frame in 0..<period {
            let next = (index + 1) % period
            data[frame] = ring[index] * 0.42
            ring[index] = 0.9998 * 0.5 * (ring[index] + ring[next])
            index = next
        }
        buffer.frameLength = AVAudioFrameCount(period)
        return buffer
    }

    /// Original Karplus-Strong plucked-string sound used by the fretboard before chord mode.
    private static func pluck(frequency: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let frames = Int(sampleRate * 1.6)
        guard frequency > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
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

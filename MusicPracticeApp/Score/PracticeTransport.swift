import SwiftUI

/// The controls at the bottom of the practice screen: where the song is, playing and pausing, moving
/// bar by bar, what repeats, and the speed. With the phone on its side they share one slim row, so
/// the sheet music gets the screen.
struct PracticeTransport: View {
    enum ChoosingEnd {
        case cancel, done
        /// Play the chosen bars right away.
        case play
    }

    @ObservedObject var library: AudioLibrary
    let barIndex: Int
    let barCount: Int
    /// What the repeat menu calls all of it: "song", "lesson" or "riff".
    let wholeName: String
    let isCompact: Bool
    /// The speed goes up every time around.
    var getsFaster = false
    @Binding var repeats: RepeatMode
    /// Set while the player chooses which bars repeat.
    @Binding var picker: BarPicker?
    let onChooseBars: () -> Void
    let onFinishChoosing: (ChoosingEnd) -> Void
    let onStep: (_ previous: Bool) -> Void

    var body: some View {
        if isCompact { slimRow } else { fullControls }
    }

    private var fullControls: some View {
        VStack(spacing: 8) {
            if let picker { chooser(picker) } else { position }
            HStack(spacing: 0) {
                repeatMenu(size: 46)
                Spacer()
                stepButton(previous: true, size: 46)
                Spacer()
                playButton(size: 62)
                Spacer()
                stepButton(previous: false, size: 46)
                Spacer()
                PlaybackSpeedButton(rate: $library.playbackRate, size: 46)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Theme.backgroundBottom.opacity(0.85).ignoresSafeArea(edges: .bottom))
    }

    private var slimRow: some View {
        HStack(spacing: 10) {
            if let picker {
                chooser(picker)
                playButton(size: 40)
            } else {
                repeatMenu(size: 36)
                stepButton(previous: true, size: 36)
                playButton(size: 40)
                stepButton(previous: false, size: 36)
                position
                PlaybackSpeedButton(rate: $library.playbackRate, size: 36)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.cardStroke, lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        // One row of text has only so much room to grow.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: - Buttons

    private func playButton(size: CGFloat) -> some View {
        let isPlaying = library.isAnythingPlaying
        return Button {
            Haptics.tap()
            if picker == nil { library.togglePlayback() } else { onFinishChoosing(.play) }
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.39, weight: .bold))
                .foregroundStyle(.white)
                .offset(x: isPlaying ? 0 : size * 0.03)
                .frame(width: size, height: size)
                .background(Theme.accentGradient, in: Circle())
                .shadow(color: Theme.accent.opacity(isCompact ? 0 : 0.45), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause" : picker == nil ? "Play" : "Play these bars")
    }

    private func stepButton(previous: Bool, size: CGFloat) -> some View {
        CircleIconButton(systemImage: previous ? "backward.end.fill" : "forward.end.fill", size: size,
                         accessibilityLabel: previous ? "Previous bar" : "Next bar") { onStep(previous) }
    }

    // MARK: - Repeat

    private func repeatMenu(size: CGFloat) -> some View {
        let isOn = repeats != .off
        let isThisBar = if case .bar = repeats { true } else { false }
        let chosen: ClosedRange<Int>? = if case let .bars(range) = repeats { range } else { nil }
        let caption = chosen.map { Self.numbers($0) } ?? (repeats == .song ? "All" : nil)

        return Menu {
            Section("Repeat") {
                choice("Off", isOn: !isOn) { choose(.off) }
                choice("This bar", systemImage: "repeat.1", isOn: isThisBar) { choose(.bar(barIndex)) }
                choice(chosen.map { Self.name(of: $0) + "…" } ?? "Choose bars…",
                       systemImage: "selection.pin.in.out", isOn: chosen != nil, action: onChooseBars)
                choice("Whole \(wholeName)", systemImage: "repeat", isOn: repeats == .song) { choose(.song) }
            }
        } label: {
            VStack(spacing: 0) {
                Image(systemName: isThisBar ? "repeat.1" : "repeat")
                    .font(.system(size: size * (caption == nil ? 0.36 : 0.3), weight: .bold))
                if let caption {
                    Text(caption)
                        .font(.system(size: size * 0.21, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 3)
                }
            }
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(isOn ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.09)), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
        .menuOrder(.fixed)
        .disabled(barCount == 0)
        .opacity(barCount == 0 ? 0.4 : 1)
        .accessibilityLabel("Repeat")
        .accessibilityValue(isThisBar ? "This bar" : chosen.map { Self.name(of: $0) } ?? (isOn ? "Whole \(wholeName)" : "Off"))
    }

    private func choose(_ mode: RepeatMode) {
        picker = nil
        repeats = mode
    }

    /// A menu entry with a check mark when it is on.
    private func choice(_ title: String, systemImage: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in
            Haptics.selection()
            action()
        })) {
            if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
        }
    }

    private func chooser(_ picker: BarPicker) -> some View {
        BarChooser(picker: picker, isCompact: isCompact, onChange: { self.picker = $0 },
                   onCancel: { onFinishChoosing(.cancel) }, onDone: { onFinishChoosing(.done) })
    }

    /// "Bars 3–6", counted from 1 as in the score.
    static func name(of bars: ClosedRange<Int>) -> String {
        (bars.count == 1 ? "Bar " : "Bars ") + numbers(bars)
    }

    private static func numbers(_ bars: ClosedRange<Int>) -> String {
        bars.count == 1 ? "\(bars.lowerBound + 1)" : "\(bars.lowerBound + 1)–\(bars.upperBound + 1)"
    }

    // MARK: - Position

    private var position: some View {
        TransportPosition(clock: library.clock, duration: library.duration, label: positionLabel,
                          isRepeating: repeats != .off, isCompact: isCompact, onSeek: { library.seek(to: $0) })
    }

    private var positionLabel: String? {
        guard barCount > 0 else { return nil }
        let bar = "Bar \(barIndex + 1) of \(barCount)"
        switch repeats {
        case .off: return bar
        case .bar: return "Repeating bar \(barIndex + 1)"
        case let .bars(range): return "Repeating " + Self.name(of: range).lowercased()
        case .song: return isCompact ? bar : "\(bar) · \(getsFaster ? "getting faster" : "repeating")"
        }
    }
}

/// The song position: a slider, the time played and left, and the bar. A view of its own, so only
/// this small part is redrawn as the song moves on.
private struct TransportPosition: View {
    @ObservedObject var clock: PlaybackClock
    let duration: TimeInterval
    let label: String?
    let isRepeating: Bool
    let isCompact: Bool
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        Group {
            if isCompact {
                HStack(spacing: 8) {
                    played
                    slider
                    left
                    place
                }
            } else {
                VStack(spacing: 8) {
                    slider
                    HStack {
                        played
                        Spacer()
                        place
                        Spacer()
                        left
                    }
                }
            }
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(Theme.secondaryText)
        .lineLimit(1)
    }

    private var slider: some View {
        Slider(value: Binding(get: { clock.time }, set: { onSeek($0) }), in: 0...max(duration, 1))
            .tint(Theme.accent)
            .accessibilityLabel("Song position")
    }

    private var played: some View { Text(TimeFormat.clock(clock.time)) }

    private var left: some View { Text("-" + TimeFormat.clock(max(0, duration - clock.time))) }

    @ViewBuilder private var place: some View {
        if let label {
            Text(label).foregroundStyle(isRepeating ? Theme.accent : Theme.secondaryText)
        }
    }
}

/// Picks the bars to repeat, by tapping them on the score or with these buttons. Takes the place of
/// the song position while it is open.
private struct BarChooser: View {
    let picker: BarPicker
    let isCompact: Bool
    let onChange: (BarPicker) -> Void
    let onCancel: () -> Void
    let onDone: () -> Void

    var body: some View {
        if isCompact {
            HStack(spacing: 8) {
                cancelButton
                hint
                Spacer(minLength: 0)
                ends.fixedSize()
                doneButton
            }
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    cancelButton
                    hint
                    Spacer(minLength: 0)
                    doneButton
                }
                ends
            }
        }
    }

    private var hint: some View {
        Group {
            switch picker.step {
            case .first: Label("Tap the first bar", systemImage: "hand.tap.fill")
            case .last: Label("Now tap the last bar", systemImage: "hand.tap.fill")
            case .done: Label("\(PracticeTransport.name(of: picker.bars)) will repeat", systemImage: "repeat")
            }
        }
        .font(.rounded(.subheadline, weight: .bold))
        .foregroundStyle(picker.step == .done ? Theme.accent : Color.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var cancelButton: some View {
        CircleIconButton(systemImage: "xmark", size: 32, accessibilityLabel: "Cancel", action: onCancel)
    }

    private var doneButton: some View {
        Button {
            Haptics.tap()
            onDone()
        } label: {
            Text("Done")
                .font(.rounded(.subheadline, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Theme.accent.opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var ends: some View {
        HStack(spacing: isCompact ? 8 : 10) {
            end("From", accessibilityLabel: "First bar", bar: picker.bars.lowerBound) { bar in
                var changed = picker
                changed.setFirst(bar)
                onChange(changed)
            }
            end("To", accessibilityLabel: "Last bar", bar: picker.bars.upperBound) { bar in
                var changed = picker
                changed.setLast(bar)
                onChange(changed)
            }
        }
    }

    /// One end of the chosen bars, with buttons to move it bar by bar.
    private func end(_ title: String, accessibilityLabel: String, bar: Int, onMove: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 2)
            moveButton("minus", isEnabled: bar > 0) { onMove(bar - 1) }
            Text("\(bar + 1)")
                .font(.rounded(.headline, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: 28)
            moveButton("plus", isEnabled: bar < picker.count - 1) { onMove(bar + 1) }
        }
        .padding(.leading, isCompact ? 12 : 14)
        .padding(.trailing, 2)
        .background(Color.white.opacity(0.07), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(bar + 1) of \(picker.count)")
        .accessibilityAdjustableAction { direction in
            onMove(bar + (direction == .increment ? 1 : -1))
        }
    }

    private func moveButton(_ systemImage: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(isEnabled ? Color.white : Theme.tertiaryText)
                .frame(width: isCompact ? 32 : 36, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

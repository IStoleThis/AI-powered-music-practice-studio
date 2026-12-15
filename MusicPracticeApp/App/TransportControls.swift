import SwiftUI

/// Round play/pause button for screens that follow the song.
struct PlayPauseButton: View {
    let isPlaying: Bool
    var size: CGFloat = 60
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(.white)
                .offset(x: isPlaying ? 0 : 2)
                .frame(width: size, height: size)
                .background(Theme.accentGradient, in: Circle())
                .shadow(color: Theme.accent.opacity(0.45), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

/// Current speed; opens a menu of slower practice speeds.
struct SpeedMenu: View {
    @Binding var rate: Float

    var body: some View {
        SteadyMenu(value: rate) {
            Picker("Speed", selection: $rate) {
                ForEach([Float(0.5), 0.6, 0.75, 0.9, 1.0], id: \.self) { rate in
                    Text(String(format: "%g×", rate)).tag(rate)
                }
            }
        } label: {
            Text(String(format: "%g×", rate))
                .font(.rounded(.subheadline, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
        }
        .accessibilityLabel("Playback speed")
    }
}

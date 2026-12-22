import SwiftUI

/// Ways to make any piece harder once it goes well: faster every time around, without the click half
/// of the time, or without the notes.
struct HarderCard: View {
    @Binding var getsFaster: Bool
    @Binding var clickDropsOut: Bool
    @Binding var fromMemory: Bool
    /// Lessons have a click track; songs don't.
    let hasClick: Bool
    /// Playing from memory earns the crown of a course lesson.
    let hasCrown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Make it harder", systemImage: "flame.fill", tint: Theme.accentPink)
            option("Get faster", "Repeats, and speeds up by 5% every time around.", systemImage: "hare.fill", isOn: $getsFaster)
            if hasClick {
                option("Click drops out", "Two bars with the click, then two without. Keep the beat yourself.",
                       systemImage: "metronome", isOn: $clickDropsOut)
            }
            option("From memory", "Hides the notes." + (hasCrown ? " Play it like this at full speed for the crown." : " Hold to peek."),
                   systemImage: "eye.slash.fill", isOn: $fromMemory)
        }
        .card()
    }

    private func option(_ title: String, _ explanation: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn.animation(.easeInOut(duration: 0.2))) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn.wrappedValue ? Theme.accentPink : Theme.secondaryText)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.rounded(.subheadline, weight: .bold))
                    Text(explanation)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.accentPink)
        .onChange(of: isOn.wrappedValue) { _ in Haptics.selection() }
    }
}

/// Covers the score while playing from memory. Holding the button shows the notes for a moment.
struct MemoryCover: View {
    let bar: Int
    let barCount: Int
    let isCompact: Bool
    @Binding var isPeeking: Bool

    var body: some View {
        VStack(spacing: isCompact ? 8 : 16) {
            if !isCompact {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.accentPink)
                    .frame(width: 72, height: 72)
                    .background(Theme.accentPink.opacity(0.15), in: Circle())
            }
            VStack(spacing: 4) {
                Text("From memory")
                    .font(.rounded(.title3, weight: .bold))
                Text("Bar \(bar + 1) of \(barCount)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            Label("Hold to peek", systemImage: "eye.fill")
                .font(.rounded(.subheadline, weight: .bold))
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(Color.white.opacity(0.10), in: Capsule())
                .contentShape(Capsule())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !isPeeking { isPeeking = true } }
                    .onEnded { _ in isPeeking = false })
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { isPeeking.toggle() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Kept in place while peeking, so the finger stays on the button.
        .opacity(isPeeking ? 0.02 : 1)
    }
}

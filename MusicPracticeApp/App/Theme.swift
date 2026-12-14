import SwiftUI
import UIKit

/// Visual language for the app: a dark stage background, a warm orange-to-pink
/// accent taken from the app icon, rounded type, and soft glass cards.
enum Theme {
    static let accent = Color(red: 1.0, green: 0.47, blue: 0.27)
    static let accentPink = Color(red: 1.0, green: 0.24, blue: 0.50)
    static let accentGold = Color(red: 1.0, green: 0.70, blue: 0.30)
    static let violet = Color(red: 0.55, green: 0.42, blue: 1.0)

    static let accentGradient = LinearGradient(
        colors: [accentGold, accent, accentPink],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let accentGradientHorizontal = LinearGradient(
        colors: [accentGold, accent, accentPink],
        startPoint: .leading, endPoint: .trailing
    )

    static let backgroundTop = Color(red: 0.11, green: 0.08, blue: 0.22)
    static let backgroundBottom = Color(red: 0.03, green: 0.025, blue: 0.06)
    static let card = Color.white.opacity(0.06)
    static let cardStroke = Color.white.opacity(0.09)
    static let secondaryText = Color.white.opacity(0.64)
    static let tertiaryText = Color.white.opacity(0.42)

    static let cornerRadius: CGFloat = 22
}

extension Font {
    static func rounded(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

/// Full-screen backdrop shared by every tab.
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backgroundTop, Theme.backgroundBottom],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.accent.opacity(0.24), .clear],
                           center: UnitPoint(x: 0.9, y: -0.05), startRadius: 10, endRadius: 430)
            RadialGradient(colors: [Theme.violet.opacity(0.20), .clear],
                           center: UnitPoint(x: -0.05, y: 0.3), startRadius: 10, endRadius: 400)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Cards

struct CardModifier: ViewModifier {
    var padding: CGFloat
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(tint.map { $0.opacity(0.10) } ?? Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(tint.map { $0.opacity(0.25) } ?? Theme.cardStroke, lineWidth: 1)
            )
    }
}

extension View {
    /// Rounded glass card used for every content block.
    func card(padding: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(CardModifier(padding: padding, tint: tint))
    }
}

/// Title row at the top of a card: icon, title, optional trailing content.
struct CardHeader<Trailing: View>: View {
    let title: String
    let systemImage: String
    var tint: Color = Theme.accent
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title)
                .font(.rounded(.headline, weight: .bold))
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String, systemImage: String, tint: Color = Theme.accent) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.trailing = { EmptyView() }
    }
}

// MARK: - Buttons

struct GradientButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        GradientButtonBody(configuration: configuration, compact: compact)
    }

    private struct GradientButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.rounded(compact ? .subheadline : .headline, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.vertical, compact ? 10 : 15)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Theme.accent.opacity(isEnabled ? 0.35 : 0), radius: 14, y: 6)
                .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}

struct GlassButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, compact: compact)
    }

    private struct GlassButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.rounded(compact ? .subheadline : .headline, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.vertical, compact ? 10 : 15)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(configuration.isPressed ? 0.16 : 0.10),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}

/// Round icon button used around the play button and in the metronome.
struct CircleIconButton: View {
    let systemImage: String
    var size: CGFloat = 46
    var accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.09), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Small selectable capsule (speed presets, filters).
struct Chip: View {
    let title: String
    let isSelected: Bool
    var tint: Color = Theme.accent
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Text(title)
                .font(.rounded(.subheadline, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white : Theme.secondaryText)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    Capsule().fill(isSelected ? AnyShapeStyle(Theme.accentGradientHorizontal)
                                              : AnyShapeStyle(Color.white.opacity(0.07)))
                )
        }
        .buttonStyle(.plain)
    }
}

/// Small uppercase label such as "NOW PRACTICING" or "BETA".
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.accent

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(color)
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.accent

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .heavy, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
    }
}

// MARK: - Song artwork

/// Generated cover art: each song gets a stable gradient from its title.
struct SongArtwork: View {
    let title: String
    var size: CGFloat = 56

    var body: some View {
        let colors = Self.palette(for: title)
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                         startPoint: .top, endPoint: .center))
            )
            .overlay(
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.40, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
            )
            .frame(width: size, height: size)
            .shadow(color: (colors.last ?? .black).opacity(0.35), radius: size * 0.14, y: size * 0.06)
            .accessibilityHidden(true)
    }

    static func palette(for title: String) -> [Color] {
        let palettes: [[Color]] = [
            [Color(red: 1.00, green: 0.62, blue: 0.30), Color(red: 1.00, green: 0.24, blue: 0.50)],
            [Color(red: 0.45, green: 0.55, blue: 1.00), Color(red: 0.62, green: 0.30, blue: 0.95)],
            [Color(red: 0.20, green: 0.85, blue: 0.75), Color(red: 0.15, green: 0.45, blue: 0.95)],
            [Color(red: 1.00, green: 0.40, blue: 0.45), Color(red: 0.75, green: 0.20, blue: 0.75)],
            [Color(red: 0.98, green: 0.80, blue: 0.30), Color(red: 1.00, green: 0.45, blue: 0.25)],
            [Color(red: 0.40, green: 0.90, blue: 0.45), Color(red: 0.10, green: 0.60, blue: 0.55)]
        ]
        // A stable hash: Swift's hashValue changes between launches.
        let hash = title.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fff_ffff }
        return palettes[hash % palettes.count]
    }
}

// MARK: - Instruments

extension InstrumentStem {
    var color: Color {
        switch self {
        case .vocals: return Color(red: 1.00, green: 0.38, blue: 0.62)
        case .guitar: return Color(red: 1.00, green: 0.60, blue: 0.25)
        case .bass: return Color(red: 0.62, green: 0.47, blue: 1.00)
        case .drums: return Color(red: 0.26, green: 0.72, blue: 1.00)
        case .piano: return Color(red: 0.25, green: 0.86, blue: 0.70)
        case .other: return Color(red: 0.72, green: 0.76, blue: 0.86)
        }
    }

    var symbol: String {
        switch self {
        case .vocals: return "music.mic"
        case .guitar: return "guitars.fill"
        case .bass: return "guitars"
        case .drums: return "circle.circle.fill"
        case .piano: return "pianokeys"
        case .other: return "waveform"
        }
    }
}

// MARK: - Haptics

@MainActor
enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Formatting

enum TimeFormat {
    static func clock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(0, Int(time.rounded(.down)))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}

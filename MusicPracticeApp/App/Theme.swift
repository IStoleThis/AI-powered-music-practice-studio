import SwiftUI
import UIKit

/// Visual language for the app: a dark stage background, a warm orange-to-pink
/// accent taken from the app icon, rounded type, and soft glass cards.
enum AppearanceTheme: String, CaseIterable, Identifiable {
    case original = "Original"
    case ocean = "Ocean"
    case forest = "Forest"
    case sunset = "Sunset"

    var id: String { rawValue }

    var accent: Color {
        switch self {
        case .original: return Color(red: 1.0, green: 0.47, blue: 0.27)
        case .ocean: return Color(red: 0.30, green: 0.68, blue: 1.0)
        case .forest: return Color(red: 0.30, green: 0.78, blue: 0.56)
        case .sunset: return Color(red: 1.0, green: 0.43, blue: 0.48)
        }
    }

    var accentPink: Color {
        switch self {
        case .original: return Color(red: 1.0, green: 0.24, blue: 0.50)
        case .ocean: return Color(red: 0.40, green: 0.42, blue: 1.0)
        case .forest: return Color(red: 0.68, green: 0.78, blue: 0.35)
        case .sunset: return Color(red: 0.92, green: 0.28, blue: 0.65)
        }
    }

    var accentGold: Color {
        switch self {
        case .original: return Color(red: 1.0, green: 0.70, blue: 0.30)
        case .ocean: return Color(red: 0.35, green: 0.85, blue: 0.92)
        case .forest: return Color(red: 0.92, green: 0.78, blue: 0.36)
        case .sunset: return Color(red: 1.0, green: 0.68, blue: 0.32)
        }
    }

    var backgroundTop: Color {
        switch self {
        case .original: return Color(red: 0.11, green: 0.08, blue: 0.22)
        case .ocean: return Color(red: 0.035, green: 0.12, blue: 0.23)
        case .forest: return Color(red: 0.035, green: 0.15, blue: 0.13)
        case .sunset: return Color(red: 0.22, green: 0.075, blue: 0.12)
        }
    }

    var backgroundBottom: Color {
        switch self {
        case .original: return Color(red: 0.03, green: 0.025, blue: 0.06)
        case .ocean: return Color(red: 0.015, green: 0.035, blue: 0.085)
        case .forest: return Color(red: 0.012, green: 0.045, blue: 0.035)
        case .sunset: return Color(red: 0.07, green: 0.018, blue: 0.045)
        }
    }

    var violet: Color {
        switch self {
        case .original: return Color(red: 0.55, green: 0.42, blue: 1.0)
        case .ocean: return Color(red: 0.28, green: 0.50, blue: 1.0)
        case .forest: return Color(red: 0.30, green: 0.66, blue: 0.45)
        case .sunset: return Color(red: 0.85, green: 0.30, blue: 0.52)
        }
    }
}

/// Shared palette. The root view refreshes when the saved appearance changes.
enum Theme {
    private static var selected: AppearanceTheme {
        AppearanceTheme(rawValue: UserDefaults.standard.string(forKey: "appearanceTheme") ?? "") ?? .original
    }

    static var accent: Color { selected.accent }
    static var accentPink: Color { selected.accentPink }
    static var accentGold: Color { selected.accentGold }
    static var violet: Color { selected.violet }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accentGold, accent, accentPink], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var accentGradientHorizontal: LinearGradient {
        LinearGradient(colors: [accentGold, accent, accentPink], startPoint: .leading, endPoint: .trailing)
    }

    static var backgroundTop: Color { selected.backgroundTop }
    static var backgroundBottom: Color { selected.backgroundBottom }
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

/// Playback speed as a round button beside the play controls. Shows the current speed and
/// opens a short list of practice speeds. Used on every screen with a player, so it always
/// looks and works the same.
struct PlaybackSpeedButton: View {
    @Binding var rate: Float
    var size: CGFloat = 46

    private static let options: [Float] = [0.5, 0.6, 0.7, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5]

    var body: some View {
        Menu {
            Section {
                Picker("Speed", selection: Binding(get: { rate }, set: { value in
                    Haptics.selection()
                    rate = value
                })) {
                    ForEach(Self.options, id: \.self) { value in
                        Text(value == 1 ? "1× (normal)" : Self.label(value)).tag(value)
                    }
                }
            } header: {
                Text("Speed · the pitch stays the same")
            }
        } label: {
            Text(Self.label(rate))
                .font(.system(size: size * 0.31, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, size * 0.09)   // "1.15×" stays clear of the ring
                .foregroundStyle(abs(rate - 1) < 0.001 ? Color.white : Theme.accent)
                .frame(width: size, height: size)
                .background(Color.white.opacity(abs(rate - 1) < 0.001 ? 0.09 : 0.14), in: Circle())
                .overlay(Circle().strokeBorder(abs(rate - 1) < 0.001 ? Color.white.opacity(0.08) : Theme.accent.opacity(0.5),
                                               lineWidth: 1))
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(Self.label(rate))
    }

    static func label(_ value: Float) -> String { String(format: "%g×", value) }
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
        case .guitar, .guitarPart1: return Color(red: 1.00, green: 0.60, blue: 0.25)
        case .guitarPart2: return Color(red: 1.00, green: 0.82, blue: 0.30)
        case .guitarPart3: return Color(red: 1.00, green: 0.44, blue: 0.32)
        case .guitarPart4: return Color(red: 0.93, green: 0.72, blue: 0.54)
        case .bass: return Color(red: 0.62, green: 0.47, blue: 1.00)
        case .drums: return Color(red: 0.26, green: 0.72, blue: 1.00)
        case .piano: return Color(red: 0.25, green: 0.86, blue: 0.70)
        case .other: return Color(red: 0.72, green: 0.76, blue: 0.86)
        }
    }

    var symbol: String {
        switch self {
        case .vocals: return "music.mic"
        case .guitar, .guitarPart1, .guitarPart2, .guitarPart3, .guitarPart4: return "guitars.fill"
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

// MARK: - Instrument glyphs

/// Instrument icon: custom drawings for guitar (pick), bass (bass clef) and drums,
/// SF Symbols for the rest.
struct InstrumentIcon: View {
    let stem: InstrumentStem
    var size: CGFloat = 16
    var color: Color?

    var body: some View {
        let tint = color ?? stem.color
        switch stem {
        case .guitar, .guitarPart1, .guitarPart2, .guitarPart3, .guitarPart4:
            PickShape()
                .fill(tint)
                .frame(width: size * 0.86, height: size)
        case .bass:
            BassClefGlyph(color: tint)
                .frame(width: size * 1.1, height: size)
        case .drums:
            DrumGlyph(color: tint, lineWidth: max(1.4, size * 0.09))
                .frame(width: size * 1.1, height: size)
        default:
            Image(systemName: stem.symbol)
                .font(.system(size: size * 0.95, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}

/// Guitar pick outline, matching the app icon.
struct PickShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let cx = rect.midX
        let top = rect.minY + h * 0.04
        let tip = rect.maxY
        let left = rect.minX, right = rect.maxX
        var path = Path()
        path.move(to: CGPoint(x: cx, y: top))
        path.addCurve(to: CGPoint(x: right, y: top + h * 0.26),
                      control1: CGPoint(x: cx + w * 0.34, y: top), control2: CGPoint(x: right, y: top + h * 0.04))
        path.addCurve(to: CGPoint(x: cx, y: tip),
                      control1: CGPoint(x: right, y: top + h * 0.56), control2: CGPoint(x: cx + w * 0.14, y: tip))
        path.addCurve(to: CGPoint(x: left, y: top + h * 0.26),
                      control1: CGPoint(x: cx - w * 0.14, y: tip), control2: CGPoint(x: left, y: top + h * 0.56))
        path.addCurve(to: CGPoint(x: cx, y: top),
                      control1: CGPoint(x: left, y: top + h * 0.04), control2: CGPoint(x: cx - w * 0.34, y: top))
        path.closeSubpath()
        return path
    }
}

/// Simplified bass (F) clef.
struct BassClefGlyph: View {
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width, h = geometry.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0.20 * w, y: 0.30 * h))
                    path.addCurve(to: CGPoint(x: 0.66 * w, y: 0.40 * h),
                                  control1: CGPoint(x: 0.30 * w, y: 0.02 * h), control2: CGPoint(x: 0.70 * w, y: 0.06 * h))
                    path.addCurve(to: CGPoint(x: 0.14 * w, y: 0.94 * h),
                                  control1: CGPoint(x: 0.62 * w, y: 0.70 * h), control2: CGPoint(x: 0.40 * w, y: 0.86 * h))
                }
                .stroke(color, style: StrokeStyle(lineWidth: max(1.4, h * 0.10), lineCap: .round))
                Path { path in
                    let r = 0.105 * h
                    path.addEllipse(in: CGRect(x: 0.25 * w - r, y: 0.36 * h - r, width: 2 * r, height: 2 * r))
                    let d = 0.07 * h
                    path.addEllipse(in: CGRect(x: 0.87 * w - d, y: 0.25 * h - d, width: 2 * d, height: 2 * d))
                    path.addEllipse(in: CGRect(x: 0.87 * w - d, y: 0.53 * h - d, width: 2 * d, height: 2 * d))
                }
                .fill(color)
            }
        }
    }
}

/// Snare drum with two sticks.
struct DrumGlyph: View {
    let color: Color
    var lineWidth: CGFloat = 2

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width, h = geometry.size.height
            Path { path in
                path.addEllipse(in: CGRect(x: 0.08 * w, y: 0.33 * h, width: 0.84 * w, height: 0.30 * h))
                path.move(to: CGPoint(x: 0.08 * w, y: 0.48 * h))
                path.addLine(to: CGPoint(x: 0.08 * w, y: 0.80 * h))
                path.move(to: CGPoint(x: 0.92 * w, y: 0.48 * h))
                path.addLine(to: CGPoint(x: 0.92 * w, y: 0.80 * h))
                path.move(to: CGPoint(x: 0.08 * w, y: 0.80 * h))
                path.addQuadCurve(to: CGPoint(x: 0.92 * w, y: 0.80 * h), control: CGPoint(x: 0.5 * w, y: 1.08 * h))
                path.move(to: CGPoint(x: 0.22 * w, y: 0.04 * h))
                path.addLine(to: CGPoint(x: 0.46 * w, y: 0.36 * h))
                path.move(to: CGPoint(x: 0.80 * w, y: 0.04 * h))
                path.addLine(to: CGPoint(x: 0.56 * w, y: 0.36 * h))
            }
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

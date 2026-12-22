import SwiftUI

/// A metronome for practising on your own: tempo, beat lights, tempo names and tap tempo.
struct MetronomeView: View {
    /// A `StateObject`, so it is made once. With `State` a whole audio engine would be set up and
    /// thrown away every time the tab bar is rebuilt.
    @StateObject private var metronome = MetronomeEngine()
    @AppStorage("metronomeBPM") private var bpm = 80
    @State private var isRunning = false
    @State private var beat = -1
    @State private var tapTimes: [Date] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 22) {
                        Text(tempoName(bpm))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)

                        HStack {
                            CircleIconButton(systemImage: "minus", size: 56, accessibilityLabel: "Slower") {
                                bpm = max(30, bpm - 1)
                            }
                            Spacer()
                            VStack(spacing: 0) {
                                Text("\(bpm)")
                                    .font(.system(size: 76, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .animation(.easeOut(duration: 0.2), value: bpm)
                                Text("BPM")
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .tracking(2)
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                            .accessibilityElement(children: .combine)
                            Spacer()
                            CircleIconButton(systemImage: "plus", size: 56, accessibilityLabel: "Faster") {
                                bpm = min(240, bpm + 1)
                            }
                        }

                        HStack(spacing: 16) {
                            ForEach(0..<4, id: \.self) { index in
                                Circle()
                                    .fill(isRunning && beat == index
                                          ? AnyShapeStyle(Theme.accentGradient)
                                          : AnyShapeStyle(Color.white.opacity(0.12)))
                                    .frame(width: index == 0 ? 20 : 15, height: index == 0 ? 20 : 15)
                                    .scaleEffect(isRunning && beat == index ? 1.25 : 1)
                                    .animation(.easeOut(duration: 0.12), value: beat)
                            }
                        }
                        .frame(height: 26)
                        .accessibilityHidden(true)

                        Slider(value: Binding(get: { Double(bpm) }, set: { bpm = Int($0) }), in: 30...240, step: 1)
                            .tint(Theme.accent)
                            .accessibilityLabel("Tempo")

                        HStack(spacing: 8) {
                            ForEach([60, 80, 100, 120], id: \.self) { preset in
                                Chip(title: "\(preset)", isSelected: bpm == preset) { bpm = preset }
                            }
                        }

                        HStack(spacing: 12) {
                            Button(action: tapTempo) {
                                Label("Tap tempo", systemImage: "hand.tap.fill")
                            }
                            .buttonStyle(GlassButtonStyle())

                            Button(action: toggle) {
                                Label(isRunning ? "Stop" : "Start", systemImage: isRunning ? "stop.fill" : "play.fill")
                            }
                            .buttonStyle(GradientButtonStyle())
                        }
                    }
                    .card(padding: 22)

                    Label("Start slowly. When a part feels easy at this tempo, go up a few beats per minute.",
                          systemImage: "lightbulb")
                        .font(.footnote)
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
            .navigationTitle("Metronome")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: bpm) { newValue in metronome.bpm = newValue }
        .onAppear {
            metronome.bpm = bpm
            metronome.onBeat = { beat = (beat + 1) % 4 }
        }
    }

    private func toggle() {
        Haptics.tap()
        if isRunning {
            metronome.stop()
            beat = -1
        } else {
            metronome.bpm = bpm
            beat = -1
            metronome.start()
        }
        isRunning = metronome.isRunning
    }

    private func tapTempo() {
        Haptics.tap()
        let now = Date()
        tapTimes = Array((tapTimes + [now]).filter { now.timeIntervalSince($0) < 3 }.suffix(6))
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes.dropFirst(), tapTimes).map { $0.timeIntervalSince($1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0 else { return }
        bpm = min(240, max(30, Int((60 / average).rounded())))
    }

    private func tempoName(_ bpm: Int) -> String {
        switch bpm {
        case ..<60: return "Largo · very slow"
        case ..<76: return "Adagio · slow"
        case ..<108: return "Andante · walking"
        case ..<120: return "Moderato · medium"
        case ..<156: return "Allegro · fast"
        case ..<200: return "Presto · very fast"
        default: return "Prestissimo"
        }
    }
}

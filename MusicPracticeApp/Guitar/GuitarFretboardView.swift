import SwiftUI

struct GuitarFretboardView: View {
    private let strings = ["E", "A", "D", "G", "B", "e"]
    private let frets = Array(0...12)
    @State private var selectedString = 5
    @State private var selectedFret = 0

    var body: some View {
        GeometryReader { geometry in
            let sidePadding: CGFloat = 16
            let stringLabelWidth: CGFloat = 18
            let spacing: CGFloat = 3
            let cellWidth = max(19, min(30, (geometry.size.width - sidePadding * 2 - stringLabelWidth - spacing * 13) / 13))

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Tap a string and fret")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: spacing) {
                        Color.clear.frame(width: stringLabelWidth, height: 1)
                        ForEach(frets, id: \.self) { fret in
                            Text(fret == 0 ? "0" : "\(fret)")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(width: cellWidth)
                        }
                    }

                    ForEach(strings.indices.reversed(), id: \.self) { stringIndex in
                        HStack(spacing: spacing) {
                            Text(strings[stringIndex])
                                .font(.caption.bold())
                                .frame(width: stringLabelWidth)
                            ForEach(frets, id: \.self) { fret in
                                Button {
                                    selectedString = stringIndex
                                    selectedFret = fret
                                } label: {
                                    Circle()
                                        .fill(selectedString == stringIndex && selectedFret == fret ? Color.orange : Color.gray.opacity(0.35))
                                        .frame(width: cellWidth, height: cellWidth)
                                        .overlay {
                                            if selectedString == stringIndex && selectedFret == fret {
                                                Circle().stroke(.white, lineWidth: 1.5)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(fret == 0
                                    ? "Open \(strings[stringIndex]) string"
                                    : "\(strings[stringIndex]) string, fret \(fret)")
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(selectedFret == 0 ? "Open \(strings[selectedString]) string" : "\(strings[selectedString]) string · fret \(selectedFret)")
                            .font(.title3.bold())
                        Text(selectedFret == 0
                             ? "Play this string without pressing a fret."
                             : "Place a fingertip just behind fret \(selectedFret), then pluck the \(strings[selectedString]) string.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, sidePadding)
                .padding(.top, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

import SwiftUI

/// The chords every guitarist should know, a group at a time. Tapping one plays it and puts it on
/// the neck.
struct ChordLibraryCard: View {
    let selected: GuitarChord?
    let onSelect: (GuitarChord) -> Void
    let onSeeAll: () -> Void

    @State private var groupID = ChordLibrary.groups[0].id
    /// The card's own margin. The rows scroll out to its edges, which shows that they go on.
    private static let margin: CGFloat = 16

    private var group: ChordLibrary.Group { ChordLibrary.groups.first { $0.id == groupID } ?? ChordLibrary.groups[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Chords to know", systemImage: "square.grid.3x3.fill", tint: Theme.accentGold) {
                Button("See all \(ChordLibrary.chords.count)", action: onSeeAll)
                    .font(.rounded(.subheadline, weight: .bold))
                    .tint(Theme.accent)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ChordLibrary.groups) { group in groupChip(group) }
                }
                .padding(.horizontal, Self.margin)
            }
            .padding(.horizontal, -Self.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(group.chords) { chord in
                        ChordButton(chord: chord, isSelected: chord == selected) { onSelect(chord) }
                    }
                }
                .padding(.vertical, 1)
                .padding(.horizontal, Self.margin)
            }
            .padding(.horizontal, -Self.margin)
            // Another group starts at its first chord, not where the last one was scrolled to.
            .id(groupID)
        }
        .card()
    }

    private func groupChip(_ group: ChordLibrary.Group) -> some View {
        let isSelected = group.id == groupID
        return Button {
            Haptics.selection()
            groupID = group.id
        } label: {
            Text(group.title)
                .font(.rounded(.subheadline, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : Theme.secondaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? AnyShapeStyle(Theme.accentGradientHorizontal) : AnyShapeStyle(Color.white.opacity(0.07)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ChordButton: View {
    let chord: GuitarChord
    let isSelected: Bool
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChordDiagram(chord: chord, isSelected: isSelected, fillsWidth: fillsWidth) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint("Plays it and shows it on the neck")
    }
}

/// Every chord in the library on one page, with a search.
struct ChordLibrarySheet: View {
    let selected: GuitarChord?
    let onSelect: (GuitarChord) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    /// A group with the chords that match the search.
    private struct Entry: Identifiable {
        let group: ChordLibrary.Group
        let chords: [GuitarChord]
        var id: String { group.id }
    }

    private var entries: [Entry] {
        ChordLibrary.groups
            .map { Entry(group: $0, chords: ChordLibrary.matching(search, in: $0.chords)) }
            .filter { !$0.chords.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.group.title)
                                    .font(.rounded(.title3, weight: .bold))
                                Text(entry.group.summary)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], alignment: .leading, spacing: 10) {
                                ForEach(entry.chords) { chord in
                                    ChordButton(chord: chord, isSelected: chord == selected, fillsWidth: true) { onSelect(chord) }
                                }
                            }
                        }
                    }
                    if entries.isEmpty {
                        Text("No chord called “\(search)”. Try a name like Am7, or a root like F♯.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.top, 40)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(AppBackground())
            .navigationTitle("Chords")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Am7, F#, sus...")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

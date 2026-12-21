import SwiftUI

struct LibraryView: View {
    @ObservedObject var library: AudioLibrary
    let onImport: () -> Void
    let onDiscover: () -> Void
    let onSettings: () -> Void
    let onOpen: (SongProject) -> Void
    let onContinue: () -> Void

    @State private var pendingDeletion: SongProject?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                if library.songs.isEmpty {
                    emptyState
                } else {
                    songList
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(action: onImport) {
                            Label("Import from Files", systemImage: "folder")
                        }
                        Button(action: onDiscover) {
                            Label("Find with Spotify", systemImage: "magnifyingglass")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .accessibilityLabel("Add a song")
                }
            }
            .confirmationDialog(
                "Delete “\(pendingDeletion?.title ?? "")”?",
                isPresented: Binding(get: { pendingDeletion != nil },
                                     set: { if !$0 { pendingDeletion = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Song", role: .destructive) {
                    if let song = pendingDeletion {
                        withAnimation { library.delete(song) }
                    }
                    pendingDeletion = nil
                }
            } message: {
                Text("The song and its separated tracks are removed from this iPhone.")
            }
        }
    }

    // MARK: - List

    private var songList: some View {
        List {
            if let current = library.currentSong {
                continueCard(current)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 10, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            HStack {
                Eyebrow(text: "\(library.songs.count) \(library.songs.count == 1 ? "song" : "songs")",
                        color: Theme.secondaryText)
                Spacer()
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 2, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            ForEach(library.songs) { song in
                Button {
                    Haptics.tap()
                    onOpen(song)
                } label: {
                    SongRow(song: song, isCurrent: library.currentSong?.id == song.id,
                            isPlaying: library.currentSong?.id == song.id && library.isAnythingPlaying)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { pendingDeletion = song } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button { onOpen(song) } label: { Label("Practice", systemImage: "play.circle") }
                    Button(role: .destructive) { pendingDeletion = song } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func continueCard(_ song: SongProject) -> some View {
        Button {
            Haptics.tap()
            onContinue()
        } label: {
            HStack(spacing: 14) {
                SongArtwork(title: song.title, size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: library.isAnythingPlaying ? "Now playing" : "Continue practicing")
                    Text(song.title)
                        .font(.rounded(.headline, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(song.stems.isEmpty ? "Full song" : "\(song.stems.count) instrument tracks")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: library.isAnythingPlaying ? "waveform" : "play.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Theme.accentGradient, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.4), radius: 10, y: 4)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.22), Theme.violet.opacity(0.14)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.30), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Theme.accentGradient)
                        .frame(width: 150, height: 150)
                        .blur(radius: 48)
                        .opacity(0.55)
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 128, height: 128)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    Image(systemName: "music.note.list")
                        .font(.system(size: 50, weight: .semibold))
                        .foregroundStyle(Theme.accentGradient)
                }
                .padding(.top, 50)

                VStack(spacing: 10) {
                    Text("Start your practice library")
                        .font(.rounded(.title2, weight: .bold))
                        .multilineTextAlignment(.center)
                    Text("Add a song, split it into instruments, slow it down, and play along with the part you're learning.")
                        .font(.body)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 12) {
                    Button(action: onImport) {
                        Label("Import a song", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(GradientButtonStyle())
                    Button(action: onDiscover) {
                        Label("Find one with Spotify", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(GlassButtonStyle())
                }
                .padding(.top, 4)

                HStack(spacing: 18) {
                    feature("wand.and.stars", "Split instruments")
                    feature("speedometer", "Slow it down")
                    feature("music.note.list", "Read the tab")
                }
                .padding(.top, 8)

                Text("MP3 · WAV · M4A · AIFF")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func feature(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One song in the library list.
struct SongRow: View {
    let song: SongProject
    let isCurrent: Bool
    let isPlaying: Bool

    /// The tracks in the mixer: a guitar track split into separate guitars counts as those.
    private var instruments: [InstrumentStem] {
        let present = Set(song.stems.map(\.instrument))
        let hasGuitarParts = present.contains { $0.isGuitarPart }
        return InstrumentStem.allCases.filter { present.contains($0) && !(hasGuitarParts && $0 == .guitar) }
    }

    var body: some View {
        HStack(spacing: 14) {
            SongArtwork(title: song.title, size: 54)
            VStack(alignment: .leading, spacing: 6) {
                Text(song.title)
                    .font(.rounded(.headline, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if instruments.isEmpty {
                        Text("Not split yet")
                    } else {
                        HStack(spacing: 3) {
                            ForEach(instruments) { stem in
                                Circle().fill(stem.color).frame(width: 7, height: 7)
                            }
                        }
                        Text("\(instruments.count) tracks")
                    }
                    Text("·")
                    Text(song.importedAt, format: .dateTime.month(.abbreviated).day())
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            if isCurrent {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "music.note")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent.opacity(0.15), in: Circle())
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isCurrent ? Theme.accent.opacity(0.10) : Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isCurrent ? Theme.accent.opacity(0.35) : Theme.cardStroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

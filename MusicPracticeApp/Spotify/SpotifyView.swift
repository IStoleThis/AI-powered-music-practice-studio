import SwiftUI

/// Finds songs through the user's Spotify account. Opened from the Library's + menu.
struct SpotifyView: View {
    @ObservedObject var library: AudioLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var spotify = SpotifyService()
    @StateObject private var pythonRuntime = EmbeddedPythonRuntime.shared
    @State private var query = ""
    @State private var downloadingTrackID: String?
    @State private var downloadStatus: String?
    @State private var selectedSection = "Search"
    @State private var selectedPlaylist: SpotifyPlaylist?
    @State private var loadingPlaylistID: String?
    @State private var searchTask: Task<Void, Never>?

    private let spotifyGreen = Color(red: 0.12, green: 0.84, blue: 0.38)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero

                    if spotify.isConnected {
                        connectedHeader
                        Picker("Spotify section", selection: $selectedSection) {
                            Text("Search").tag("Search")
                            Text("Liked Songs").tag("Liked Songs")
                            Text("Playlists").tag("Playlists")
                        }
                        .pickerStyle(.segmented)

                        if selectedSection == "Search" {
                            searchField
                            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                section("Search results") {
                                    if spotify.isSearching {
                                        HStack(spacing: 8) {
                                            ProgressView()
                                            Text("Searching Spotify…")
                                                .font(.footnote)
                                                .foregroundStyle(Theme.secondaryText)
                                        }
                                    } else if spotify.searchResults.isEmpty {
                                        Text(spotify.statusMessage ?? "No matching songs found. Try another title or artist.")
                                            .font(.footnote)
                                            .foregroundStyle(Theme.secondaryText)
                                    } else {
                                        ForEach(spotify.searchResults) { track in trackRow(track) }
                                    }
                                }
                            }
                        } else if selectedSection == "Liked Songs" {
                            section("Your liked songs") {
                                if spotify.savedTracks.isEmpty {
                                    Text("No liked songs found.")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.secondaryText)
                                } else {
                                    ForEach(spotify.savedTracks) { track in trackRow(track) }
                                }
                            }
                        } else {
                            playlistsSection
                        }
                    } else {
                        connectCard
                    }

                    if let message = downloadStatus ?? spotify.statusMessage {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }

                    Label("Spotify is for discovery and playlists only. Protected Spotify audio can't be imported for practice — import a file you have the right to use instead.",
                          systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
            .navigationTitle("Find with Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedPlaylist) { playlist in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(playlist.itemCount ?? spotify.playlistTracks.count) songs")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                            if spotify.playlistTracks.isEmpty {
                                Text("No readable tracks were returned for this playlist. Spotify may restrict the contents of playlists you don't own or collaborate on.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                ForEach(spotify.playlistTracks) { track in trackRow(track) }
                            }
                        }
                        .padding(16)
                    }
                    .background(AppBackground())
                    .navigationTitle(playlist.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { selectedPlaylist = nil }
                        }
                    }
                }
            }
            .task {
                pythonRuntime.startIfNeeded()
                guard spotify.isConnected else { return }
                do {
                    try await spotify.loadInitialData()
                } catch {
                    spotify.statusMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Sections

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Spotify", color: spotifyGreen)
            Text("Find your next song to learn")
                .font(.rounded(.title2, weight: .bold))
            Text("Browse your playlists and liked songs for ideas, then import the audio you own to practice it.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(LinearGradient(colors: [spotifyGreen.opacity(0.28), Theme.violet.opacity(0.10)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(spotifyGreen.opacity(0.25), lineWidth: 1)
        )
    }

    private var connectCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(spotifyGreen)
            Text("Connect your Spotify account")
                .font(.rounded(.headline, weight: .bold))
            Text("Sign in with Spotify's own login page. Your password is never shared with this app.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Haptics.tap()
                spotify.connect()
            } label: {
                Label("Connect Spotify", systemImage: "link")
                    .font(.rounded(.headline, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(spotifyGreen, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 22)
    }

    private var connectedHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(spotifyGreen)
            Text(spotify.displayName ?? "Spotify connected")
                .font(.rounded(.subheadline, weight: .bold))
            Spacer()
            Button("Disconnect") { spotify.disconnect() }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .card(padding: 14)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryText)
            TextField("Search songs or artists", text: $query)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    searchTask?.cancel()
                    Task { await spotify.searchTracks(query) }
                }
                .onChange(of: query) { value in
                    searchTask?.cancel()
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        spotify.clearSearch()
                        return
                    }
                    searchTask = Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled else { return }
                        await spotify.searchTracks(trimmed)
                    }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    spotify.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your playlists")
                    .font(.rounded(.title3, weight: .bold))
                Spacer()
                Button {
                    Task { try? await spotify.loadInitialData() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                }
                .accessibilityLabel("Refresh playlists")
            }
            if spotify.playlists.isEmpty {
                Text("No playlists loaded yet. Tap refresh to try again.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(spotify.playlists) { playlist in
                    Button {
                        Task {
                            loadingPlaylistID = playlist.id
                            defer { loadingPlaylistID = nil }
                            do {
                                try await spotify.loadPlaylistTracks(playlist)
                                selectedPlaylist = playlist
                            } catch {
                                downloadStatus = "Couldn't load playlist: \(error.localizedDescription)"
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            artwork(playlist.images?.first?.url)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(playlist.name)
                                    .font(.rounded(.subheadline, weight: .semibold))
                                    .lineLimit(1)
                                Text("\(playlist.itemCount ?? 0) tracks")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            if loadingPlaylistID == playlist.id {
                                ProgressView()
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.rounded(.title3, weight: .bold))
            content()
        }
    }

    // MARK: - Rows

    private func trackRow(_ track: SpotifyTrack) -> some View {
        row(imageURL: track.album.images?.last?.url, title: track.name,
            subtitle: track.artistLine, link: track.external_urls?.spotify, downloadTrack: track)
    }

    private func row(imageURL: String?, title: String, subtitle: String, link: String?,
                     downloadTrack: SpotifyTrack? = nil) -> some View {
        HStack(spacing: 12) {
            artwork(imageURL)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.rounded(.subheadline, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let link, let url = URL(string: link) {
                Link(destination: url) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(spotifyGreen)
                        .frame(width: 32, height: 32)
                        .background(spotifyGreen.opacity(0.14), in: Circle())
                }
                .accessibilityLabel("Open in Spotify")
            }
            if let downloadTrack {
                Button {
                    Task { await download(downloadTrack) }
                } label: {
                    if downloadingTrackID == downloadTrack.id {
                        ProgressView().tint(spotifyGreen).frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(spotifyGreen)
                            .frame(width: 32, height: 32)
                            .background(spotifyGreen.opacity(0.14), in: Circle())
                    }
                }
                .buttonStyle(.plain)
                .disabled(downloadingTrackID != nil || !pythonRuntime.isReady)
                .accessibilityLabel("Find and download audio for this track")
            }
        }
        .padding(10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.cardStroke, lineWidth: 1))
    }


    private func download(_ track: SpotifyTrack) async {
        guard pythonRuntime.isReady else {
            downloadStatus = "The audio engine is still starting. Please try again shortly."
            return
        }
        guard downloadingTrackID == nil else { return }
        downloadingTrackID = track.id
        downloadStatus = "Finding a matching audio recording…"
        defer { downloadingTrackID = nil }

        let downloads = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        do {
            let fileURL = try await pythonRuntime.downloadSpotifyTrack(
                track,
                outputDirectory: downloads
            ) { message in
                downloadStatus = message
            }
            try library.importAudio(from: fileURL)
            downloadStatus = "Added \(track.name) to your practice library."
            Haptics.success()
        } catch {
            downloadStatus = "Audio match/download failed: \(error.localizedDescription)"
        }
    }

    @ViewBuilder private func artwork(_ urlString: String?) -> some View {
        let placeholder = RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(0.08))
            .overlay(Image(systemName: "music.note").foregroundStyle(Theme.secondaryText))
        if let urlString, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                placeholder
            }
            .frame(width: 50, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            placeholder.frame(width: 50, height: 50)
        }
    }
}

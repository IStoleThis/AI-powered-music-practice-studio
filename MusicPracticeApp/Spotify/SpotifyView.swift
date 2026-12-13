import SwiftUI

struct SpotifyView: View {
    @StateObject private var spotify = SpotifyService()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("SPOTIFY", systemImage: "waveform").font(.caption.bold()).tracking(1.5).foregroundStyle(.green)
                        Text("Find your next practice song").font(.title2.bold())
                        Text("Browse your playlists and find tracks. To analyze a song, import an audio file you have the right to use.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(LinearGradient(colors: [.green.opacity(0.18), .black.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))

                    if !spotify.isConnected {
                        VStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.checkmark").font(.system(size: 38)).foregroundStyle(.green)
                            Text("Connect your Spotify account").font(.headline)
                            Text("Sign in securely with Spotify. Your password is never shared with this app.")
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button { spotify.connect() } label: {
                                Label("Connect Spotify", systemImage: "link").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).tint(.green)
                        }
                        .padding(20).frame(maxWidth: .infinity)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                    } else {
                        HStack {
                            Label(spotify.displayName ?? "Spotify connected", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Disconnect") { spotify.disconnect() }.font(.caption)
                        }
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Search songs or artists", text: $query)
                                .submitLabel(.search)
                                .onSubmit { Task { await spotify.searchTracks(query) } }
                            if !query.isEmpty {
                                Button { query = ""; spotify.clearSearch() } label: { Image(systemName: "xmark.circle.fill") }
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(13).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
                        if !spotify.searchResults.isEmpty {
                            sectionTitle("Search results")
                            ForEach(spotify.searchResults) { track in trackRow(track) }
                        }
                        if !spotify.savedTracks.isEmpty {
                            sectionTitle("Your liked songs")
                            ForEach(spotify.savedTracks) { track in trackRow(track) }
                        }
                        HStack {
                            sectionTitle("Your playlists")
                            Spacer()
                            Button { Task { try? await spotify.loadInitialData() } } label: { Image(systemName: "arrow.clockwise") }
                        }
                        if spotify.playlists.isEmpty {
                            Text("No playlists loaded yet. Use refresh to try again.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ForEach(spotify.playlists) { playlist in
                                HStack(spacing: 12) {
                                    artwork(playlist.images?.first?.url)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(playlist.name).font(.subheadline.weight(.semibold))
                                        Text("\(playlist.tracks?.total ?? 0) tracks").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let url = playlist.external_urls?.spotify, let link = URL(string: url) {
                                        Link(destination: link) { Image(systemName: "arrow.up.right.square") }
                                    }
                                }
                                .padding(10).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                            }
                        }
                    }
                    if let message = spotify.statusMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Spotify is used for discovery and playlist browsing only. Protected Spotify audio cannot be imported into the practice engine.")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.035, green: 0.045, blue: 0.065))
            .navigationTitle("Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard spotify.isConnected else { return }
                do {
                    try await spotify.loadInitialData()
                } catch {
                    spotify.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func artwork(_ urlString: String?) -> some View {
        if let urlString, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)).overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
            }
            .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08))
                .frame(width: 48, height: 48).overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
        }
    }

    private func trackRow(_ track: SpotifyTrack) -> some View {
        HStack(spacing: 12) {
            artwork(track.album.images?.last?.url)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(track.artistLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let url = track.external_urls?.spotify, let link = URL(string: url) {
                Link(destination: link) { Image(systemName: "arrow.up.right.square") }
            }
        }
        .padding(10).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
    }
}

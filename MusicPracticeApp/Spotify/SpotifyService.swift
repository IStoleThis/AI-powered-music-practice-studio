import Foundation
import Combine
import UIKit
import AuthenticationServices
import CryptoKit
import Security

@MainActor
final class SpotifyService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let clientID = "f2bbfc497fa24d79a1a09dd5af4e7755"
    static let redirectURI = "musicpracticestudio://spotify-callback"
    private let tokenKey = "spotify.refresh-token"

    @Published private(set) var isConnected = false
    @Published private(set) var displayName: String?
    @Published private(set) var playlists: [SpotifyPlaylist] = []
    @Published private(set) var savedTracks: [SpotifyTrack] = []
    @Published private(set) var searchResults: [SpotifyTrack] = []
    @Published private(set) var playlistTracks: [SpotifyTrack] = []
    @Published var statusMessage: String?
    @Published var isLoading = false
    @Published private(set) var isSearching = false

    private var authSession: ASWebAuthenticationSession?
    private var verifier: String?
    private var state: String?

    override init() {
        super.init()
        isConnected = Keychain.read(tokenKey) != nil
    }

    func connect() {
        do {
            let verifier = Self.randomURLSafeString(byteCount: 64)
            let state = Self.randomURLSafeString(byteCount: 24)
            self.verifier = verifier
            self.state = state
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8)))
                .base64URLEncodedString()
            var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
            components.queryItems = [
                .init(name: "client_id", value: Self.clientID),
                .init(name: "response_type", value: "code"),
                .init(name: "redirect_uri", value: Self.redirectURI),
                .init(name: "state", value: state),
                .init(name: "scope", value: "playlist-read-private playlist-read-collaborative user-library-read user-read-private"),
                .init(name: "code_challenge_method", value: "S256"),
                .init(name: "code_challenge", value: challenge)
            ]
            guard let url = components.url else { throw SpotifyError.invalidAuthorizationURL }
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "musicpracticestudio") { [weak self] callback, error in
                guard let self else { return }
                Task { @MainActor in
                    if let error {
                        self.statusMessage = "Spotify sign-in cancelled or failed: \(error.localizedDescription)"
                        return
                    }
                    guard let callback,
                          let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
                          let returnedState = parts.queryItems?.first(where: { $0.name == "state" })?.value,
                          returnedState == self.state,
                          let code = parts.queryItems?.first(where: { $0.name == "code" })?.value,
                          let verifier = self.verifier else {
                        self.statusMessage = "Spotify returned an invalid sign-in response. Please try again."
                        return
                    }
                    do {
                        try await self.exchangeCode(code, verifier: verifier)
                        try await self.loadAccount()
                        try await self.loadPlaylists()
                    } catch {
                        self.statusMessage = error.localizedDescription
                    }
                    self.verifier = nil
                    self.state = nil
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            if !session.start() { throw SpotifyError.couldNotStartSignIn }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func clearSearch() { searchResults = [] }

    func loadPlaylistTracks(_ playlist: SpotifyPlaylist) async throws {
        playlistTracks = []
        var nextURL = URL(string: "https://api.spotify.com/v1/playlists/\(playlist.id)/items?limit=50")
        var loadedTracks: [SpotifyTrack] = []

        // Spotify's current API uses /items and the "item" response key.
        // Follow pagination so larger playlists are not silently truncated.
        while let url = nextURL {
            let data = try await authorizedRequest(url: url)
            let page = try JSONDecoder().decode(SpotifyPlaylistItemsPage.self, from: data)
            loadedTracks.append(contentsOf: page.items.compactMap(\.track))
            nextURL = page.next.flatMap(URL.init(string:))
        }

        playlistTracks = loadedTracks
    }

    func loadInitialData() async throws {
        try await loadAccount()
        try await loadPlaylists()
        try await loadSavedTracks()
    }

    func disconnect() {
        Keychain.delete(tokenKey)
        isConnected = false
        displayName = nil
        playlists = []
        savedTracks = []
        searchResults = []
        statusMessage = "Spotify disconnected."
    }

    func loadPlaylists() async throws {
        let data = try await apiData(path: "/me/playlists?limit=50")
        playlists = try JSONDecoder().decode(SpotifyPlaylistPage.self, from: data).items
    }

    func loadSavedTracks() async throws {
        let data = try await apiData(path: "/me/tracks?limit=50")
        savedTracks = try JSONDecoder().decode(SpotifySavedTrackPage.self, from: data).items.map(\.track)
    }

    func searchTracks(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }

        isSearching = true
        statusMessage = nil
        defer { isSearching = false }

        do {
            var components = URLComponents(string: "https://api.spotify.com/v1/search")!
            components.queryItems = [
                .init(name: "q", value: trimmed),
                .init(name: "type", value: "track"),
                // Spotify reduced the Search endpoint's maximum limit to 10 in 2026.
                .init(name: "limit", value: "10")
            ]
            guard let url = components.url else { throw SpotifyError.invalidResponse }
            let data = try await authorizedRequest(url: url)
            let response = try JSONDecoder().decode(SpotifyTrackPageEnvelope.self, from: data)
            searchResults = response.tracks.items
            if searchResults.isEmpty {
                statusMessage = "Spotify didn't find any matching tracks."
            }
        } catch {
            searchResults = []
            statusMessage = error.localizedDescription
        }
    }

    private func loadAccount() async throws {
        let data = try await apiData(path: "/me")
        displayName = try JSONDecoder().decode(SpotifyProfile.self, from: data).display_name
    }

    private func exchangeCode(_ code: String, verifier: String) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "code", value: code),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "client_id", value: Self.clientID),
            .init(name: "code_verifier", value: verifier)
        ]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
        let token = try JSONDecoder().decode(SpotifyToken.self, from: data)
        guard let refreshToken = token.refresh_token, !refreshToken.isEmpty else {
            throw SpotifyError.missingRefreshToken
        }
        Keychain.save(refreshToken, for: tokenKey)
        isConnected = true
    }

    private func refreshAccessToken() async throws -> String {
        guard let refreshToken = Keychain.read(tokenKey) else { throw SpotifyError.notConnected }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "refresh_token"),
            .init(name: "refresh_token", value: refreshToken),
            .init(name: "client_id", value: Self.clientID)
        ]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
        let token = try JSONDecoder().decode(SpotifyToken.self, from: data)
        if let rotated = token.refresh_token { Keychain.save(rotated, for: tokenKey) }
        return token.access_token
    }

    private func apiData(path: String) async throws -> Data {
        guard let url = URL(string: "https://api.spotify.com/v1\(path)") else { throw SpotifyError.invalidResponse }
        return try await authorizedRequest(url: url)
    }

    private func authorizedRequest(url: URL) async throws -> Data {
        let accessToken = try await refreshAccessToken()
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.validate(response, data: data)
        return data
    }

    private static func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(SpotifyAPIError.self, from: data).error.message)
                ?? "Spotify request failed (HTTP \(http.statusCode)). Check your developer app access and try again."
            throw SpotifyError.api(message)
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    private static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64URLEncodedString()
    }
}

private enum SpotifyError: LocalizedError {
    case invalidAuthorizationURL, couldNotStartSignIn, notConnected, invalidResponse, missingRefreshToken, api(String)
    var errorDescription: String? {
        switch self {
        case .invalidAuthorizationURL: return "Could not create the Spotify sign-in URL."
        case .couldNotStartSignIn: return "Could not open Spotify sign-in. Please try again."
        case .notConnected: return "Connect your Spotify account first."
        case .invalidResponse: return "Spotify returned an invalid response."
        case .missingRefreshToken: return "Spotify did not provide a refresh token. Disconnect the account and connect again."
        case .api(let message): return message
        }
    }
}

private enum Keychain {
    static func save(_ value: String, for key: String) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8)
        ]
        SecItemAdd(query as CFDictionary, nil)
    }
    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key] as CFDictionary)
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct SpotifyToken: Decodable {
    let access_token: String
    let refresh_token: String?
}
struct SpotifyProfile: Decodable { let display_name: String? }
struct SpotifyPlaylistPage: Decodable { let items: [SpotifyPlaylist] }
struct SpotifyPlaylist: Decodable, Identifiable {
    let id: String
    let name: String
    let images: [SpotifyImage]?
    let items: SpotifyPlaylistTrackCount?
    let tracks: SpotifyPlaylistTrackCount?
    let external_urls: SpotifyExternalURLs?

    var itemCount: Int? { items?.total ?? tracks?.total }
}
struct SpotifyPlaylistTrackCount: Decodable { let total: Int? }
struct SpotifyPlaylistItemsPage: Decodable {
    let items: [SpotifyPlaylistItem]
    let next: String?
}
struct SpotifyPlaylistItem: Decodable {
    let track: SpotifyTrack?

    private enum CodingKeys: String, CodingKey { case item, track }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // New Spotify responses use "item"; older responses used "track".
        track = (try? container.decodeIfPresent(SpotifyTrack.self, forKey: .item))
            ?? (try? container.decodeIfPresent(SpotifyTrack.self, forKey: .track))
    }
}
struct SpotifySavedTrackPage: Decodable { let items: [SpotifySavedTrack] }
struct SpotifySavedTrack: Decodable { let track: SpotifyTrack }
struct SpotifyTrackPageEnvelope: Decodable { let tracks: SpotifyTrackPage }
struct SpotifyTrackPage: Decodable { let items: [SpotifyTrack] }
struct SpotifyTrack: Decodable, Identifiable {
    let id: String
    let name: String
    let artists: [SpotifyArtist]
    let duration_ms: Int
    let album: SpotifyAlbum
    let external_urls: SpotifyExternalURLs?
    var artistLine: String { artists.map(\.name).joined(separator: ", ") }
}
struct SpotifyArtist: Decodable { let name: String }
struct SpotifyAlbum: Decodable { let name: String; let images: [SpotifyImage]? }
struct SpotifyImage: Decodable { let url: String }
struct SpotifyExternalURLs: Decodable { let spotify: String? }
private struct SpotifyAPIError: Decodable { let error: SpotifyAPIErrorDetail }
private struct SpotifyAPIErrorDetail: Decodable { let message: String }

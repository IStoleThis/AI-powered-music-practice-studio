import SwiftUI
import WebKit

/// Which staves the score shows.
enum ScoreLayout: String, CaseIterable, Identifiable {
    case notation, tab, both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notation: return "Notation"
        case .tab: return "Tab"
        case .both: return "Both"
        }
    }
}

/// The playback clock as the score page needs it.
struct ScorePlayback: Equatable {
    var time: TimeInterval
    var isPlaying: Bool
    var rate: Float
}

/// Shows the bundled score page (ScoreWeb/score.html), which draws the score with alphaTab
/// and lights up the notes as the song plays. Playback stays in the app: this view reports the
/// app's clock to the page and turns taps on notes into seeks.
struct ScoreWebView: UIViewRepresentable {
    var document: ScoreDocument
    var layout: ScoreLayout
    var zoom: Double
    var playback: ScorePlayback
    var onSeek: (TimeInterval) -> Void
    var onRendered: () -> Void = {}
    var onError: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(ScriptMessageProxy(context.coordinator), name: "score")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.allowsLinkPreview = false
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        context.coordinator.parent = self
        context.coordinator.webView = webView
        if let page = Bundle.main.url(forResource: "score", withExtension: "html", subdirectory: "ScoreWeb") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            let onError = onError
            DispatchQueue.main.async { onError("The score viewer is missing from the app. Reinstall the app and try again.") }
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "score")
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: ScoreWebView?
        weak var webView: WKWebView?
        private var pageReady = false
        private var shownDocument: ScoreDocument?
        private var shownLayout: ScoreLayout?
        private var shownZoom: Double?
        private var lastSync: ScorePlayback?
        private var lastSyncDate = Date.distantPast

        func receive(_ body: Any) {
            guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
            switch type {
            case "ready":
                pageReady = true
                apply()
            case "rendered":
                parent?.onRendered()
            case "seek":
                if let time = (message["time"] as? NSNumber)?.doubleValue { parent?.onSeek(time) }
            case "error":
                parent?.onError(message["message"] as? String ?? "The score couldn't be drawn.")
            default:
                break
            }
        }

        func apply() {
            guard pageReady, let parent, let webView else { return }
            if shownDocument != parent.document {
                shownDocument = parent.document
                shownLayout = parent.layout
                shownZoom = parent.zoom
                lastSync = nil
                webView.evaluateJavaScript(
                    "ScoreBridge.load(\(parent.document.json), {view: '\(parent.layout.rawValue)', zoom: \(parent.zoom)})",
                    completionHandler: nil)
            } else {
                if shownLayout != parent.layout {
                    shownLayout = parent.layout
                    evaluate("ScoreBridge.setView('\(parent.layout.rawValue)')")
                }
                if shownZoom != parent.zoom {
                    shownZoom = parent.zoom
                    evaluate("ScoreBridge.setZoom(\(parent.zoom))")
                }
            }
            sync(parent.playback)
        }

        /// The page keeps its own clock running between reports, so the app only reports
        /// play/pause, speed changes and jumps, plus a correction twice a second while playing.
        private func sync(_ playback: ScorePlayback) {
            let now = Date()
            if let last = lastSync {
                let elapsed = now.timeIntervalSince(lastSyncDate)
                let expected = last.time + (last.isPlaying ? elapsed * Double(last.rate) : 0)
                let jumped = abs(expected - playback.time) > 0.3
                let changed = last.isPlaying != playback.isPlaying || last.rate != playback.rate
                guard changed || jumped || (playback.isPlaying && elapsed >= 0.5) else { return }
            }
            lastSync = playback
            lastSyncDate = now
            let time = playback.time.isFinite ? playback.time : 0
            let rate = playback.rate.isFinite && playback.rate > 0 ? playback.rate : 1
            evaluate("ScoreBridge.sync({time: \(time), playing: \(playback.isPlaying), rate: \(rate)})")
        }

        private func evaluate(_ script: String) {
            webView?.evaluateJavaScript(script, completionHandler: nil)
        }
    }
}

/// WebKit holds message handlers strongly; this proxy keeps the coordinator out of that cycle.
private final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: ScoreWebView.Coordinator?

    init(_ target: ScoreWebView.Coordinator) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        MainActor.assumeIsolated { target?.receive(body) }
    }
}

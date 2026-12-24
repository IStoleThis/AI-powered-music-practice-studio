import Combine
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

/// How the line that shows the place in the music travels over the notes.
enum CursorMotion: String {
    /// Smoothly.
    case glide
    /// Nearly as smoothly, with far fewer redraws: in Low Power Mode, or on a hot phone.
    case calm
    /// From note to note: when the notes are hidden anyway.
    case step
}

/// Shows the bundled score page (ScoreWeb/score.html), which draws the score with alphaTab
/// and lights up the notes as the song plays. Playback stays in the app: this view reports the
/// app's clock to the page and turns taps on notes into seeks.
struct ScoreWebView: UIViewRepresentable {
    var document: ScoreDocument
    var layout: ScoreLayout
    var zoom: Double
    /// Not observed: the page keeps its own time between reports, so the moving song position
    /// doesn't have to pass through SwiftUI.
    let library: AudioLibrary
    var isPlaying: Bool
    var rate: Float
    var motion = CursorMotion.glide
    /// Draw the music larger while it plays.
    var zoomsWhilePlaying = false
    /// Bars to frame on the score, because they repeat (counted from 0).
    var markedBars: ClosedRange<Int>?
    /// The part of the song that plays over and over, so the page knows where the music goes next.
    var repeating: RepeatSpan?
    /// A tap picks a bar instead of moving the song.
    var isPickingBars = false
    var onSeek: (TimeInterval) -> Void
    var onPickBar: (Int) -> Void = { _ in }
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
        context.coordinator.follow(library.clock)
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
        private var shownMotion = CursorMotion.glide
        private var shownZooming = false
        private var shownMarks: ClosedRange<Int>?
        private var shownRepeat: RepeatSpan?
        private var shownPicking = false
        private var lastReport: Report?
        private var clockWatch: AnyCancellable?

        /// What the page was last told: `time` was (or will be) heard at `heardAt` on the host clock.
        private struct Report {
            var time: TimeInterval
            var heardAt: TimeInterval
            var isPlaying: Bool
            var rate: Float

            /// The position the page shows by now, if it was told nothing since.
            func position(at now: TimeInterval) -> TimeInterval {
                isPlaying ? time + max(0, now - heardAt) * Double(rate) : time
            }
        }

        /// Reports jumps as they happen; every tick checks that the page is still in step.
        func follow(_ clock: PlaybackClock) {
            clockWatch = clock.changes.sink { [weak self] _ in self?.sync() }
        }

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
            case "bar":
                if let bar = (message["index"] as? NSNumber)?.intValue { parent?.onPickBar(bar) }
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
                shownMarks = nil
                shownRepeat = nil
                lastReport = nil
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
            if shownMotion != parent.motion {
                shownMotion = parent.motion
                evaluate("ScoreBridge.setMotion('\(parent.motion.rawValue)')")
            }
            if shownZooming != parent.zoomsWhilePlaying {
                shownZooming = parent.zoomsWhilePlaying
                evaluate("ScoreBridge.setCloseUp(\(parent.zoomsWhilePlaying))")
            }
            if shownPicking != parent.isPickingBars {
                shownPicking = parent.isPickingBars
                evaluate("ScoreBridge.setPicking(\(parent.isPickingBars))")
            }
            if shownMarks != parent.markedBars {
                shownMarks = parent.markedBars
                let marks = parent.markedBars.map { "{first: \($0.lowerBound), last: \($0.upperBound)}" }
                evaluate("ScoreBridge.setMarks(\(marks ?? "null"))")
            }
            if shownRepeat != parent.repeating {
                shownRepeat = parent.repeating
                let span = parent.repeating.map { "{from: \($0.start), to: \($0.end)}" }
                evaluate("ScoreBridge.setRepeat(\(span ?? "null"))")
            }
            sync()
        }

        /// The page keeps its own clock running between reports, so the app only reports play and
        /// pause, speed changes and jumps, plus a check-in every few seconds.
        private func sync() {
            guard pageReady, shownDocument != nil, let library = parent?.library else { return }
            let now = HostClock.now
            let time = library.livePlaybackTime
            let report = Report(time: time, heardAt: library.hostTime(atSongTime: time) ?? now,
                                isPlaying: library.isAnythingPlaying, rate: library.playbackRate)
            if let last = lastReport, last.isPlaying == report.isPlaying, last.rate == report.rate,
               abs(last.position(at: now) - report.position(at: now)) < 0.05,
               !report.isPlaying || now - last.heardAt < 5 {
                return
            }
            lastReport = report
            let safeTime = report.time.isFinite ? report.time : 0
            let safeRate = report.rate.isFinite && report.rate > 0 ? report.rate : 1
            // The page and the app share the wall clock; the page works out how long the report took.
            let heardAt = (Date().timeIntervalSince1970 + (report.heardAt - now)) * 1000
            evaluate("ScoreBridge.sync({time: \(safeTime), playing: \(report.isPlaying), rate: \(safeRate), at: \(heardAt)})")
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

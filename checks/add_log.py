"""Checking only: makes the app write down what it plays, so the robot test can compare."""
import sys
root = sys.argv[1]
def edit(path, old, new):
    text = open(f"{root}/{path}").read()
    assert text.count(old) == 1, (path, text.count(old), old[:80])
    open(f"{root}/{path}", "w").write(text.replace(old, new))
edit("MusicPracticeApp/Score/SheetMusicView.swift", """                guitarPart.stop()
                library.seek(to: span.start)
                return
""", """                let due = library.hostTime(atSongTime: span.end) ?? 0
                guitarPart.stop()
                library.seek(to: span.start)
                let heard = library.hostTime(atSongTime: span.start) ?? 0
                CheckLog.write(String(format: "TURN from %.3f to %.3f, next beat %.1f ms late", span.end, span.start, (heard - due) * 1000))
                return
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """        let time = library.livePlaybackTime
        updateBar(for: time)
        loopAlarm.cancel()
""", """        let time = library.livePlaybackTime
        updateBar(for: time)
        CheckLog.write(String(format: "AT %.2f playing=%@ bar=%d repeats=%@", time, library.isAnythingPlaying ? "yes" : "no", barIndex + 1, "\\(repeats)"))
        loopAlarm.cancel()
""")
with open(f"{root}/MusicPracticeApp/App/DemoContent.swift", "a") as f:
    f.write("""

/// Checking only.
@MainActor enum CheckLog {
    private static let handle: FileHandle? = {
        guard let path = UserDefaults.standard.string(forKey: "checkLog") else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }()
    static func write(_ line: String) {
        handle?.write(Data((String(format: "%.3f ", Date().timeIntervalSince1970) + line + "\\n").utf8))
    }
}
""")
# For the film: the app plays and pauses by itself, a while after the score is there.
edit("MusicPracticeApp/Score/SheetMusicView.swift", """                            withAnimation(.easeOut(duration: 0.2)) { isRendered = true }
""", """                            if !isRendered, DemoContent.flag("checkFilm") {
                                for (second, plays) in [(4.0, true), (9.0, false), (13.0, true), (18.0, false)] {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + second) {
                                        if plays { library.play() } else { library.pause() }
                                    }
                                }
                            }
                            withAnimation(.easeOut(duration: 0.2)) { isRendered = true }
""")
edit("MusicPracticeApp/ScoreWeb/score.js", "{ duration: 380,", "{ duration: window.__zoomTime || 380,")
# What the score page shows, frame by frame, as the page itself sees it.
edit("MusicPracticeApp/Score/ScoreWebView.swift", """                pageReady = true
                apply()
""", """                pageReady = true
                apply()
                watchPage()
""")
edit("MusicPracticeApp/Score/ScoreWebView.swift", """        private func evaluate(_ script: String) {
""", """        private var watcher: Timer?
        private func watchPage() {
            guard UserDefaults.standard.string(forKey: "checkLog") != nil else { return }
            evaluate(Self.markScript)
            if UserDefaults.standard.bool(forKey: "checkSlow") { evaluate("window.__zoomTime = 2400") }
            if !UserDefaults.standard.bool(forKey: "checkNoFrames") { evaluate(Self.watchScript) }
            watcher = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.webView?.evaluateJavaScript("(() => { const s = JSON.stringify(window.__seen || []); window.__seen = []; return s; })()") { result, _ in
                        if let text = result as? String, text.count > 2 { CheckLog.write("SEEN " + text) }
                    }
                }
            }
        }

        // When the score is drawn, when a new size shows, and when the page hears from the app.
        private static let markScript = #\"\"\"
        (() => { window.__seen = window.__seen || []; const now = () => Math.round(performance.timeOrigin + performance.now()); const mark = what => window.__seen.push({mark: what, at: now()});
          const wait = () => { const api = ScoreBridge.debugApi(); if (!api) return setTimeout(wait, 20);
            api.renderStarted.on(() => mark('drawing')); api.postRenderFinished.on(() => { mark('drawn at ' + ScoreBridge.debugState().scale); requestAnimationFrame(() => requestAnimationFrame(() => mark('on the screen'))); }); }; wait();
          const sync = ScoreBridge.sync; let was = null; ScoreBridge.sync = info => { if (info.playing !== was) mark(info.playing ? 'playing' : 'paused'); was = info.playing; sync(info); };
        })()
        \"\"\"#

        private static let watchScript = #\"\"\"
        (() => { const look = () => { try {
          const api = ScoreBridge.debugApi(), s = ScoreBridge.debugState(), l = api && s.rendered && api.renderer.boundsLookup;
          if (l && l.staffSystems.length) {
            const box = api.canvasElement.element.getBoundingClientRect(), cur = document.querySelector('.at-cursor-bar').getBoundingClientRect(); let on = -1; const lines = [];
            l.staffSystems.forEach(line => { const y = box.top + line.visualBounds.y, h = line.visualBounds.h; const seen = Math.max(0, Math.min(y + h, innerHeight) - Math.max(y, 0)) / h;
              line.bars.forEach(b => { if (Math.abs(box.left + b.visualBounds.x - cur.left) < 2 && Math.abs(box.top + b.visualBounds.y - cur.top) < 2) on = b.index; });
              if (seen > 0) lines.push([line.bars[0].index, line.bars[line.bars.length - 1].index, Math.round(seen * 100) / 100]); });
            window.__seen.push([Math.round(s.time * 1000) / 1000, Math.round(performance.timeOrigin + performance.now()), s.playing ? 1 : 0, s.bar, on, Math.round(scrollY), innerHeight, lines, s.scale]);
          } } catch (e) {} requestAnimationFrame(look); }; look(); })()
        \"\"\"#

        private func evaluate(_ script: String) {
""")
print("log added")

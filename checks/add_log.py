"""Checking only: makes the app write down what it plays, so the robot test can compare."""
import sys
root = sys.argv[1]
def edit(path, old, new):
    text = open(f"{root}/{path}").read()
    assert text.count(old) == 1, (path, text.count(old), old[:80])
    open(f"{root}/{path}", "w").write(text.replace(old, new))
edit("MusicPracticeApp/Score/SheetMusicView.swift", """                guitarPart.stop()
                startNextRound()
                library.seek(to: span.start)
                return
""", """                let due = library.hostTime(atSongTime: span.end) ?? 0
                guitarPart.stop()
                startNextRound()
                library.seek(to: span.start)
                let heard = library.hostTime(atSongTime: span.start) ?? 0
                CheckLog.write(String(format: "TURN from %.3f to %.3f, next beat %.1f ms late", span.end, span.start, (heard - due) * 1000))
                return
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """        let time = library.livePlaybackTime
        updateBar(for: time)
        gateClick(at: time)
""", """        let time = library.livePlaybackTime
        updateBar(for: time)
        CheckLog.write(String(format: "AT %.2f playing=%@ bar=%d repeats=%@", time, library.isAnythingPlaying ? "yes" : "no", barIndex + 1, "\\(repeats)"))
        gateClick(at: time)
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """        library.playbackRate = min(((library.playbackRate + 0.05) * 20).rounded() / 20, 1.5)
""", """        library.playbackRate = min(((library.playbackRate + 0.05) * 20).rounded() / 20, 1.5)
        CheckLog.write(String(format: "ROUND %d speed %.2f", roundsPlayed, library.playbackRate))
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """        library.duckStem(.drums, isSilent(time < turn ? count : count + 1))
""", """        library.duckStem(.drums, isSilent(time < turn ? count : count + 1))
        CheckLog.write(String(format: "CLICK %@ time=%.3f bar=%d start=%.3f end=%.3f last=%.3f round=%d", isSilent(time < turn ? count : count + 1) ? "off" : "on",
                              time, barIndex + 1, bar.start, bar.end, bar.lastCount, roundsPlayed))
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """        .onChange(of: isPeeking) { peeking in if peeking { hasPeeked = true } }
""", """        .onChange(of: isPeeking) { peeking in if peeking { hasPeeked = true }; CheckLog.write("PEEK \\(peeking)") }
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
print("log added")

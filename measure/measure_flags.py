"""Adds the same start-playing-by-itself flags to both versions of the app, for measuring only."""
import sys
root = sys.argv[1]

def edit(path, old, new):
    text = open(f"{root}/{path}").read()
    assert text.count(old) == 1, (path, text.count(old), old[:70])
    open(f"{root}/{path}", "w").write(text.replace(old, new))

edit("MusicPracticeApp/App/ContentView.swift", """                library.seek(to: library.duration * 0.36)
            }
""", """                library.seek(to: library.duration * 0.36)
                if DemoContent.flag("measurePlay"), !DemoContent.flag("screenshotLesson") {
                    library.seek(to: 0)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { library.play() }
                }
                if DemoContent.flag("measureLog") { MeasureLog.start(library) }
            }
""")
edit("MusicPracticeApp/Score/SheetMusicView.swift", """            for stem in bandStems { library.setStemMuted(false, for: stem) }
            applyGuitarSound()
            return
""", """            for stem in bandStems { library.setStemMuted(false, for: stem) }
            applyGuitarSound()
            if DemoContent.flag("measurePlay") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { library.play() }
            }
            return
""")
if "@Binding var repeats" in open(f"{root}/MusicPracticeApp/Score/SheetMusicView.swift").read():
    edit("MusicPracticeApp/Score/SheetMusicView.swift", """                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { library.play() }
            }
            return
""", """                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    if DemoContent.flag("measureRepeat"), bars.count > 1 {
                        repeats = .bar(1)
                        library.seek(to: bars[1].start)
                    }
                    library.play()
                }
            }
            return
""")
with open(f"{root}/MusicPracticeApp/App/DemoContent.swift", "a") as f:
    f.write("""

/// Measuring only: notes once a second whether the song is really playing.
@MainActor
enum MeasureLog {
    static func start(_ library: AudioLibrary) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("measure-state.txt")
        try? Data().write(to: url)
        for second in 1...40 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(second)) {
                let line = "\\(second) playing=\\(library.isAnythingPlaying) time=\\(String(format: "%.2f", library.livePlaybackTime))\\n"
                guard let handle = try? FileHandle(forWritingTo: url) else { return }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
                try? handle.close()
            }
        }
    }
}
""")
import os
if os.path.exists(f"{root}/MusicPracticeApp/App/PowerState.swift"):
    edit("MusicPracticeApp/App/PowerState.swift", "let wanted = isHot || ProcessInfo.processInfo.isLowPowerModeEnabled",
         "let wanted = isHot || ProcessInfo.processInfo.isLowPowerModeEnabled || DemoContent.flag(\"measureCalm\")")
print("flags added to", root)

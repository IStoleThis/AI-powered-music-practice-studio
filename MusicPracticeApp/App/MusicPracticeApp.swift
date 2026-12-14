import SwiftUI

@main
struct MusicPracticeApp: App {
    init() {
        // Debug-only sample library for the CI screenshot workflow; no-op otherwise.
        DemoContent.prepareIfRequested()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

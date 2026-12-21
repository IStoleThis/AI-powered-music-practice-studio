import Combine
import Foundation

/// Tells the app when to go easy on the battery: Low Power Mode is on, or the phone is hot.
@MainActor
final class PowerState: ObservableObject {
    static let shared = PowerState()

    @Published private(set) var shouldSaveEnergy = false

    private var isHot = false
    private var watch: AnyCancellable?

    private init() {
        update()
        let center = NotificationCenter.default
        watch = center.publisher(for: .NSProcessInfoPowerStateDidChange)
            .merge(with: center.publisher(for: ProcessInfo.thermalStateDidChangeNotification))
            .receive(on: DispatchQueue.main)   // both can arrive on any thread
            .sink { [weak self] _ in self?.update() }
    }

    private func update() {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: isHot = true
        case .nominal: isHot = false
        default: break   // warm: stay as we are, so the screen doesn't flip back and forth
        }
        let wanted = isHot || ProcessInfo.processInfo.isLowPowerModeEnabled
        if wanted != shouldSaveEnergy { shouldSaveEnergy = wanted }
    }
}

/// Short breaks between the steps of a long model run.
enum CoolDown {
    /// Returns at once while the phone is at a normal temperature. When iOS reports that it is hot,
    /// waits for it to cool, but only for a limited time so the run always gets on. Call between
    /// model windows, off the main thread.
    static func pauseIfHot(isCancelled: () -> Bool, onPause: () -> Void) {
        guard let limit = longestPause else { return }
        onPause()
        let start = Date()
        while Date().timeIntervalSince(start) < limit, !isCancelled(), longestPause != nil {
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    private static var longestPause: TimeInterval? {
        switch ProcessInfo.processInfo.thermalState {
        case .serious: return 5
        case .critical: return 20
        default: return nil
        }
    }
}

import Foundation
import UIKit

/// Seam over "the app has reached the foreground", so startup policy stays unit-testable without a
/// real `UIApplication` lifecycle.
///
/// Anything that starts a `CLBackgroundActivitySession`, requests authorization, or shows a system
/// prompt waits behind this gate. A background relaunch for a region event has no scene and no UI,
/// and none of those are allowed or sensible then (overview section 8).
protocol ForegroundGate: AnyObject {
    /// Runs `action` once, the first time the app is active. If it already is, `action` runs
    /// immediately. Never runs more than once per call.
    func onFirstForeground(_ action: @escaping @MainActor () -> Void)
}

/// Default `ForegroundGate`, released by the first `UIApplication.didBecomeActiveNotification`.
///
/// A background relaunch never posts that notification, which is exactly why gated work does not run
/// there.
final class UIApplicationForegroundGate: ForegroundGate {
    private let notificationCenter: NotificationCenter
    private let isApplicationActive: @MainActor () -> Bool
    private var pending: [@MainActor () -> Void] = []
    private var hasReachedForeground = false
    private var observer: (any NSObjectProtocol)?

    init(
        notificationCenter: NotificationCenter = .default,
        isApplicationActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active }
    ) {
        self.notificationCenter = notificationCenter
        self.isApplicationActive = isApplicationActive
    }

    func onFirstForeground(_ action: @escaping @MainActor () -> Void) {
        if hasReachedForeground {
            action()
            return
        }
        pending.append(action)
        guard observer == nil else { return }
        if isApplicationActive() {
            release()
            return
        }
        // `queue: .main` guarantees delivery on the main thread, which is what `assumeIsolated`
        // asserts. The block holds `self` weakly, so a gate that is dropped early leaks nothing.
        observer = notificationCenter.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }
    }

    private func release() {
        guard !hasReachedForeground else { return }
        hasReachedForeground = true
        if let observer {
            notificationCenter.removeObserver(observer)
            self.observer = nil
        }
        let actions = pending
        pending.removeAll()
        actions.forEach { $0() }
    }
}

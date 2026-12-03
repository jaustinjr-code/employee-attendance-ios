import OSLog
import Combine
import Foundation
import UIKit

/// Seam over "protected data became available" (the first unlock after boot), so repositories that
/// started degraded because their file was unreadable can re-seed, and tests can trigger it.
///
/// A background relaunch for a region event can run while the device is still locked from boot, when
/// files protected `completeUntilFirstUserAuthentication` cannot be read. The repositories seed
/// empty and refuse to write over the real data (ADR 0002). This signal is how they recover.
protocol ProtectedDataSignal: AnyObject {
    /// Emits once each time protected data becomes available, on the main thread. No replay.
    var protectedDataAvailable: AnyPublisher<Void, Never> { get }
}

/// `ProtectedDataSignal` over `UIApplication.protectedDataDidBecomeAvailableNotification`.
final class UIApplicationProtectedDataSignal: ProtectedDataSignal {
    private let notificationCenter: NotificationCenter

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
    }

    var protectedDataAvailable: AnyPublisher<Void, Never> {
        notificationCenter
            .publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)
            .map { _ in () }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}

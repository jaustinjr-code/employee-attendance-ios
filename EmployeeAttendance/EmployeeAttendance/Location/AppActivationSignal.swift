import Combine
import Foundation
import UIKit

/// Seam over "the app became active", so `LocationFeatureCoordinator` can re-check state that only
/// settles after activation (an Always grant can arrive while the app is `.inactive`) without
/// touching `UIApplication`.
protocol AppActivationSignal: AnyObject {
    /// Emits each time the app becomes active, on the main thread. No replay.
    var didBecomeActive: AnyPublisher<Void, Never> { get }
}

/// `AppActivationSignal` over `UIApplication.didBecomeActiveNotification`.
final class UIApplicationActivationSignal: AppActivationSignal {
    private let notificationCenter: NotificationCenter

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
    }

    var didBecomeActive: AnyPublisher<Void, Never> {
        notificationCenter
            .publisher(for: UIApplication.didBecomeActiveNotification)
            .map { _ in () }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}

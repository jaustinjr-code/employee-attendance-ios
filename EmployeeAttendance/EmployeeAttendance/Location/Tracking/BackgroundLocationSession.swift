import OSLog
import CoreLocation
import Foundation
import UIKit

/// Seam over `CLBackgroundActivitySession`, so `LocationTrackingController` policy is testable and
/// the controller never has to claim a background state the OS did not confirm (parity T5).
///
/// The session is what lets a While Using or Always app keep receiving updates in the background and
/// what puts the system's blue status-bar indicator on screen (parity T4).
protocol BackgroundLocationSession: AnyObject {
    /// Called on the main actor with `true` when the OS confirms the session is active, and `false`
    /// when it is suspended or ends. The implementation holds this strongly, so a handler must
    /// capture its owner weakly. Never called with `true` by `start()` unless the OS confirmed.
    var onActiveChange: (@MainActor (Bool) -> Void)? { get set }

    /// Creates the session. Does nothing if one is already running. Must be called only while the
    /// app is in the foreground (overview section 8). Creation always yields a session object, but
    /// the OS may leave it inactive, so confirmation arrives through `onActiveChange`.
    func start()

    /// Invalidates the session, ending the indicator. Safe to call when none is running.
    func stop()
}

/// `BackgroundLocationSession` over `CLBackgroundActivitySession`.
///
/// - iOS 18 and later: confirmation comes from the session's `diagnostics` stream. A diagnostic with
///   no blocking condition means active; any blocking condition means inactive.
/// - iOS 17: the OS offers no signal. The session activates when it is created while the app is in
///   direct use, which `start()`'s foreground-only contract guarantees, so the app not being in the
///   background at creation is the confirmation. This path cannot be verified in the simulator.
final class CoreLocationBackgroundSession: BackgroundLocationSession {
    var onActiveChange: (@MainActor (Bool) -> Void)?

    private var session: CLBackgroundActivitySession?
    private var diagnosticsTask: Task<Void, Never>?
    private let isApplicationActive: @MainActor () -> Bool
    private let logger = AppLog.logger("BackgroundSession")

    /// - Parameter isApplicationActive: whether the app counts as a foreground origin for a new session.
    ///   Defaults to `applicationState != .background`, so `.inactive` (an upgrade alert, returning
    ///   from Settings) still counts.
    init(isApplicationActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState != .background }) {
        self.isApplicationActive = isApplicationActive
    }

    deinit {
        diagnosticsTask?.cancel()
        session?.invalidate()
    }

    func start() {
        guard session == nil else { return }
        let newSession = CLBackgroundActivitySession()
        session = newSession
        logger.debug("background activity session created")
        if #available(iOS 18.0, *) {
            diagnosticsTask = Task { [weak self] in
                do {
                    for try await diagnostic in newSession.diagnostics {
                        let blocked = diagnostic.authorizationDenied
                            || diagnostic.authorizationDeniedGlobally
                            || diagnostic.authorizationRestricted
                            || diagnostic.insufficientlyInUse
                        guard !Task.isCancelled else { return }
                        self?.onActiveChange?(!blocked)
                    }
                } catch is CancellationError {
                    self?.logger.debug("session diagnostics cancelled")
                } catch {
                    self?.logger.error("session diagnostics ended: \(error.localizedDescription, privacy: .public)")
                }
            }
        } else {
            onActiveChange?(isApplicationActive())
        }
    }

    func stop() {
        guard let session else { return }
        diagnosticsTask?.cancel()
        diagnosticsTask = nil
        session.invalidate()
        self.session = nil
        logger.debug("background activity session invalidated")
    }
}

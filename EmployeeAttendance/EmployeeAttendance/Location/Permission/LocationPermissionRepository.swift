import Combine
import Foundation
import OSLog

/// What a request call did, so the caller (a view model) can route to Settings when the system will not.
nonisolated enum LocationPermissionRequestOutcome: Sendable, Equatable {
    /// The request went to the system; the result arrives through `permission`.
    case requested
    /// The system will ignore a request. Send the user to Settings.
    case requiresSettings
    /// Nothing to ask for (already granted at this level, or not at the level needed to upgrade).
    case notApplicable
}

/// Single source of truth for the location authorization and the prompt flow around it.
///
/// iOS pushes authorization changes through the `LocationAuthorizer` seam; `refresh()` re-reads it
/// when the app returns to the foreground (parity P8). Nothing here requests authorization on its
/// own: requests happen only when a `request` method is called from user intent (overview section 8).
protocol LocationPermissionRepository: AnyObject {
    /// Current authorization. Replays the current value.
    var permission: AnyPublisher<LocationPermissionState, Never> { get }
    var currentPermission: LocationPermissionState { get }

    /// Persisted prompt state. Replays the current value.
    var promptState: AnyPublisher<LocationPermissionPromptState, Never> { get }
    var currentPromptState: LocationPermissionPromptState { get }

    /// Whether the action for `prompt` can only be completed in Settings, because the system will
    /// ignore another request. The single owner of that rule (parity P4, P5); views and view models
    /// ask here instead of re-deriving it.
    ///
    /// - `enableForeground`: access is denied or restricted.
    /// - `upgradeToAlways`: the Always request was already made once and access is still While Using.
    func requiresSettings(for prompt: LocationPermissionPrompt) -> Bool

    /// Re-reads the authorization from the system. Call on `scenePhase == .active`.
    func refresh()

    /// Shows the "While Using" system prompt, unless the user has already decided.
    @discardableResult func requestWhenInUse() -> LocationPermissionRequestOutcome

    /// Asks for the upgrade to Always, once. Afterwards returns `.requiresSettings` without asking.
    @discardableResult func requestAlways() -> LocationPermissionRequestOutcome

    /// Asks for notification permission (parity P7), alongside the first location request. Returns
    /// whether notifications are allowed. Safe to call repeatedly: the system prompts once.
    func requestNotificationAuthorization() async -> Bool

    /// Records "Maybe Later" for a prompt, persisted across relaunch.
    func dismissPrompt(_ prompt: LocationPermissionPrompt)

    /// Forgets every "Maybe Later", so an explicit setup request shows the right prompt again.
    func clearDismissedPrompts()

    /// Forgets dismissals. Backs "delete all data". Keeps
    /// `hasRequestedAlways`: that is a fact about the operating system, which will not show the Always
    /// prompt again however much app data is deleted.
    func clearAll()
}

/// `LocationPermissionRepository` over the two platform seams and a `SecureStore`.
///
/// Main-actor isolated. Every mutation is a synchronous read-modify-write with no `await`, so
/// callers cannot interleave.
final class DefaultLocationPermissionRepository: LocationPermissionRepository {
    /// On-disk shape. Carries a schema version from day one (ADR 0002).
    private struct Stored: Codable {
        var schemaVersion = 1
        var dismissedPrompts: [LocationPermissionPrompt]
        var hasRequestedAlways: Bool
    }

    static let storeKey = "location_permission"

    var permission: AnyPublisher<LocationPermissionState, Never> { permissionSubject.eraseToAnyPublisher() }
    var currentPermission: LocationPermissionState { permissionSubject.value }
    var promptState: AnyPublisher<LocationPermissionPromptState, Never> { promptSubject.eraseToAnyPublisher() }
    var currentPromptState: LocationPermissionPromptState { promptSubject.value }

    private let authorizer: any LocationAuthorizer
    private let notifications: any NotificationAuthorizer
    private let store: any SecureStore
    private let permissionSubject: CurrentValueSubject<LocationPermissionState, Never>
    private let promptSubject: CurrentValueSubject<LocationPermissionPromptState, Never>
    private let logger = AppLog.logger("LocationPermissionRepository")
    /// False when the stored prompt state could not be read. Writing then would overwrite real data,
    /// so the repository degrades to in-memory only.
    private var canPersist = true
    private let protectedData: any ProtectedDataSignal
    /// Held only while degraded. Cancelled once a re-seed succeeds.
    private var reseedSubscription: AnyCancellable?

    /// Seeds from the store and READS the current authorization. It never requests anything.
    init(
        authorizer: any LocationAuthorizer,
        notifications: any NotificationAuthorizer,
        store: any SecureStore,
        protectedData: any ProtectedDataSignal = UIApplicationProtectedDataSignal()
    ) {
        self.authorizer = authorizer
        self.notifications = notifications
        self.store = store
        self.protectedData = protectedData

        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: Self.storeKey)
        } catch {
            logger.error("stored permission prompts unavailable; running in memory without persisting")
            stored = nil
            canPersist = false
        }
        promptSubject = CurrentValueSubject(LocationPermissionPromptState(
            dismissedPrompts: Set(stored?.dismissedPrompts ?? []),
            hasRequestedAlways: stored?.hasRequestedAlways ?? false
        ))
        permissionSubject = CurrentValueSubject(authorizer.currentState)
        // The handler lives in the authorizer, which this object owns, so it must not own us back.
        authorizer.onChange = { [weak self] state in self?.apply(state) }
        logger.debug("init: access=\(self.permissionSubject.value.accessLevel.rawValue, privacy: .public)")
        if !canPersist {
            reseedSubscription = protectedData.protectedDataAvailable.sink { [weak self] in self?.reseed() }
        }
    }

    /// Re-reads the store after it was unreadable at construction, and merges.
    ///
    /// **Merge rule:** dismissals are the union of stored and in-memory ones, and `hasRequestedAlways`
    /// is true if either is. Both only ever move toward "already asked" and "already dismissed", so
    /// nothing the user did while degraded is lost. The cost: a "Maybe Later" cleared while degraded
    /// comes back after the re-seed. Then persistence is re-enabled and the merged state written.
    /// Does nothing when not degraded or when the store is still unreadable. Synchronous end to end.
    func reseed() {
        guard !canPersist else { return }
        let stored: Stored?
        do {
            stored = try store.load(Stored.self, forKey: Self.storeKey)
        } catch {
            logger.debug("reseed: stored permission prompts still unavailable")
            return
        }
        var merged = promptSubject.value
        merged.dismissedPrompts.formUnion(stored?.dismissedPrompts ?? [])
        merged.hasRequestedAlways = merged.hasRequestedAlways || (stored?.hasRequestedAlways ?? false)
        canPersist = true
        reseedSubscription = nil
        logger.debug("reseed: merged prompt state")
        commit(merged)
    }

    func refresh() {
        apply(authorizer.currentState)
    }

    @discardableResult
    func requestWhenInUse() -> LocationPermissionRequestOutcome {
        let state = permissionSubject.value
        if state.isGranted { return .notApplicable }
        if requiresSettings(for: .enableForeground) { return .requiresSettings }
        authorizer.requestWhenInUse()
        return .requested
    }

    @discardableResult
    func requestAlways() -> LocationPermissionRequestOutcome {
        // The upgrade is only offered from "While Using". From none the system flow starts with
        // `requestWhenInUse`; from always there is nothing to ask.
        guard permissionSubject.value.isDegraded else { return .notApplicable }
        guard !requiresSettings(for: .upgradeToAlways) else { return .requiresSettings }
        var prompt = promptSubject.value
        prompt.hasRequestedAlways = true
        commit(prompt)
        authorizer.requestAlways()
        return .requested
    }

    func requiresSettings(for prompt: LocationPermissionPrompt) -> Bool {
        LocationPermissionPrompt.requiresSettings(
            for: prompt,
            permission: permissionSubject.value,
            promptState: promptSubject.value
        )
    }

    func requestNotificationAuthorization() async -> Bool {
        await notifications.requestAuthorization()
    }

    func dismissPrompt(_ prompt: LocationPermissionPrompt) {
        var state = promptSubject.value
        guard state.dismissedPrompts.insert(prompt).inserted else { return }
        commit(state)
    }

    func clearDismissedPrompts() {
        var state = promptSubject.value
        guard !state.dismissedPrompts.isEmpty else { return }
        state.dismissedPrompts = []
        commit(state)
    }

    /// Unlike the other repositories this never removes an unreadable entry while degraded: it holds
    /// `hasRequestedAlways`, an operating-system fact that survives "delete all data", so deleting the
    /// file could lose it. Dismissals are cleared in memory and persisted after a re-seed.
    func clearAll() {
        var state = promptSubject.value
        state.dismissedPrompts = []
        commit(state)
    }

    /// Commits a new authorization (from `refresh()` or the delegate push).
    private func apply(_ state: LocationPermissionState) {
        guard state != permissionSubject.value else { return }
        logger.debug("permission: \(self.permissionSubject.value.accessLevel.rawValue, privacy: .public) -> \(state.accessLevel.rawValue, privacy: .public)")
        permissionSubject.send(state)
    }

    private func commit(_ state: LocationPermissionPromptState) {
        promptSubject.send(state)
        guard canPersist else { return }
        store.save(
            Stored(
                dismissedPrompts: state.dismissedPrompts.sorted { $0.rawValue < $1.rawValue },
                hasRequestedAlways: state.hasRequestedAlways
            ),
            forKey: Self.storeKey
        )
    }
}

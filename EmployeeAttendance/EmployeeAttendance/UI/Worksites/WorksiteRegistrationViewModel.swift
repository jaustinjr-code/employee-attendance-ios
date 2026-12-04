import Combine
import Foundation
import Observation
import OSLog

/// Drives the "Add Worksite" form. Two capture modes obtain the coordinates (W3): the device's
/// position now, or an address through `AddressGeocoder` and `AddressAutocomplete`. The result is
/// registered as a `WorkLocation` through `WorkLocationRepository`.
///
/// Validation is the model's: `save()` builds a `WorkLocation` and shows whatever its throwing init
/// rejects as a field error. It does not re-check the fields itself, apart from the two things the
/// model cannot see: that coordinates were captured at all, and that address mode has an address.
///
/// Every network or location request runs in `captureTask`, which this view model owns, replaces on a
/// new request, and cancels in `onDisappear()` and `deinit`. A request that finishes after it was
/// replaced writes nothing.
@Observable
final class WorksiteRegistrationViewModel {
    private(set) var uiState: WorksiteRegistrationUiState

    @ObservationIgnored private let workLocationRepository: any WorkLocationRepository
    @ObservationIgnored private let permissionRepository: any LocationPermissionRepository
    @ObservationIgnored private let locationState: any LocationStateRepository
    @ObservationIgnored private let tracker: any LocationTracker
    @ObservationIgnored private let geocoder: any AddressGeocoder
    @ObservationIgnored private let autocomplete: any AddressAutocomplete
    @ObservationIgnored private let privacy: any PrivacySettingsStore
    @ObservationIgnored private let makeId: () -> String
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let captureTimeout: Duration
    @ObservationIgnored private let logger = AppLog.logger("WorksiteRegistration")
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    /// The one-shot fix that biases autocomplete when no producer is running (the first registration
    /// has no worksite, so none is). Owned here, cancelled in `onDisappear()` and `deinit`.
    @ObservationIgnored private var biasTask: Task<Void, Never>?
    @ObservationIgnored private var cachedBias: LocationSample?
    @ObservationIgnored private var biasRequested = false
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    /// How long a current-location capture waits for a fix. Bounds how long the request stays open.
    static let defaultCaptureTimeout: Duration = .seconds(15)

    static func make(_ container: AppContainer) -> WorksiteRegistrationViewModel {
        WorksiteRegistrationViewModel(
            workLocationRepository: container.workLocationRepository,
            permissionRepository: container.locationPermissionRepository,
            locationState: container.locationStateRepository,
            tracker: container.locationTracker,
            geocoder: container.addressGeocoder,
            autocomplete: container.addressAutocomplete,
            privacy: container.privacySettingsStore
        )
    }

    /// - Parameters:
    ///   - makeId: the new worksite's id. Tests pass a fixed one.
    ///   - sleep: waits out the capture timeout. Tests pass one that returns at once (to time out) or
    ///     never (to wait for the fix).
    init(
        workLocationRepository: any WorkLocationRepository,
        permissionRepository: any LocationPermissionRepository,
        locationState: any LocationStateRepository,
        tracker: any LocationTracker,
        geocoder: any AddressGeocoder,
        autocomplete: any AddressAutocomplete,
        privacy: any PrivacySettingsStore,
        makeId: @escaping () -> String = { UUID().uuidString },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        captureTimeout: Duration = WorksiteRegistrationViewModel.defaultCaptureTimeout
    ) {
        self.workLocationRepository = workLocationRepository
        self.permissionRepository = permissionRepository
        self.locationState = locationState
        self.tracker = tracker
        self.geocoder = geocoder
        self.autocomplete = autocomplete
        self.privacy = privacy
        self.makeId = makeId
        self.sleep = sleep
        self.captureTimeout = captureTimeout
        // Without location access, current-location capture cannot work, so start on address mode: a
        // user who granted nothing can still register a worksite.
        uiState = WorksiteRegistrationUiState(
            captureMode: permissionRepository.currentPermission.isGranted ? .current : .address
        )
        autocomplete.suggestions
            .sink { [weak self] suggestions in
                guard let self, uiState.suggestions != suggestions else { return }
                uiState.suggestions = suggestions
            }
            .store(in: &cancellables)
    }

    isolated deinit {
        captureTask?.cancel()
        biasTask?.cancel()
        autocomplete.clear()
    }

    // MARK: Edits

    func onNameChange(_ value: String) {
        uiState.name = value
        uiState.fieldErrors.remove(.name)
    }

    func onRadiusOptionChange(_ option: RadiusOption) {
        uiState.radiusOption = option
    }

    func onCaptureModeChange(_ mode: CaptureMode) {
        guard mode != uiState.captureMode else { return }
        cancelCapture()
        // A bias fix cancelled before it cached anything must be asked for again by a later query.
        if biasTask != nil, cachedBias == nil { biasRequested = false }
        biasTask?.cancel()
        biasTask = nil
        autocomplete.clear()
        // Switching modes clears the captured point, so the two modes can never disagree.
        uiState.captureMode = mode
        uiState.address = ""
        uiState.latitude = nil
        uiState.longitude = nil
        uiState.resolvedAddress = nil
        uiState.capturedAccuracyMeters = nil
        uiState.suggestions = []
        uiState.fieldErrors.subtract([.address, .location])
    }

    /// The user edited the address text. That invalidates any resolved point: they must find the address
    /// again or pick a suggestion.
    func onAddressChange(_ value: String) {
        cancelCapture()
        uiState.address = value
        uiState.latitude = nil
        uiState.longitude = nil
        uiState.resolvedAddress = nil
        uiState.capturedAccuracyMeters = nil
        uiState.fieldErrors.subtract([.address, .location])
        if autocomplete.isEnabled {
            autocomplete.updateQuery(value, near: biasFromKnownFix())
            requestBiasFixIfNeeded(for: value)
        }
    }

    // MARK: Capture

    /// Captures the device's current position as the worksite's center (needs location access).
    func onCaptureCurrent() {
        permissionRepository.refresh()
        guard permissionRepository.currentPermission.isGranted else {
            uiState.status = .failed(.needsPermission)
            return
        }
        beginCapture { [weak self] in await self?.captureCurrent() }
    }

    /// Resolves the typed address to a point.
    func onFindAddress() {
        let query = uiState.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        beginCapture { [weak self] in await self?.geocode(query) }
    }

    /// Applies a chosen autocomplete suggestion: resolves it to a point and fills the address.
    func onSuggestionSelected(_ suggestion: AddressSuggestion) {
        beginCapture { [weak self] in await self?.resolve(suggestion) }
    }

    /// The screen left the stack: cancel any request in flight and empty the suggestions. A request
    /// holds this view model while it runs, so waiting for `deinit` alone would leave a location stream
    /// open until the timeout.
    func onDisappear() {
        cancelCapture()
        biasTask?.cancel()
        biasTask = nil
        autocomplete.clear()
    }

    // MARK: Save

    /// Registers the worksite. When the form is incomplete or the model rejects it, nothing is
    /// registered and the failing fields show their errors.
    func onSave() {
        let state = uiState
        var errors: Set<RegistrationField> = []
        if state.captureMode == .address, state.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.insert(.address)
        }
        guard let latitude = state.latitude, let longitude = state.longitude else {
            errors.insert(.location)
            // The name is the model's to judge, but it cannot be asked without coordinates, so a blank
            // name is flagged here too rather than letting the user fix one error at a time.
            if state.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.insert(.name) }
            uiState.fieldErrors = errors
            return
        }
        let typedAddress = state.address.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let worksite = try WorkLocation(
                id: makeId(),
                name: state.name.trimmingCharacters(in: .whitespacesAndNewlines),
                address: state.resolvedAddress ?? (typedAddress.isEmpty ? nil : typedAddress),
                latitude: latitude,
                longitude: longitude,
                radiusMeters: state.radiusMeters
            )
            guard errors.isEmpty else {
                uiState.fieldErrors = errors
                return
            }
            workLocationRepository.registerWorkLocation(worksite)
            logger.debug("registered a worksite")
            uiState.fieldErrors = []
            uiState.saved = true
        } catch let error as WorkLocationError {
            switch error {
            case .blankName: errors.insert(.name)
            case .invalidGeometry: errors.insert(.location)
            }
            uiState.fieldErrors = errors
        } catch {
            // `WorkLocation.init` throws only `WorkLocationError`. Treat anything else as no usable point.
            uiState.fieldErrors = errors.union([.location])
        }
    }

    // MARK: Private

    /// Replaces any request in flight with `work`, and shows the spinner until it finishes.
    private func beginCapture(_ work: @escaping @MainActor () async -> Void) {
        cancelCapture()
        uiState.status = .working
        captureTask = Task { await work() }
    }

    private func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
        if uiState.status == .working { uiState.status = .idle }
    }

    private func captureCurrent() async {
        let fix: LocationSample?
        do {
            fix = try await firstFix()
        } catch is CaptureTimeout {
            finish(.failed(.captureTimeout))
            return
        } catch {
            return // Cancelled: the request that replaced this one owns the status.
        }
        guard !Task.isCancelled else { return }
        guard let fix else {
            finish(.failed(.captureFailed))
            return
        }
        // Reverse geocoding is a network lookup, so it runs only when privacy settings allow it (W6).
        // A failure is not an error: the worksite is registered with coordinates alone.
        var nearestAddress: String?
        if privacy.currentReverseGeocodeEnabled {
            nearestAddress = try? await geocoder.reverseGeocode(latitude: fix.latitude, longitude: fix.longitude)
        }
        guard !Task.isCancelled else { return }
        uiState.latitude = fix.latitude
        uiState.longitude = fix.longitude
        uiState.resolvedAddress = nearestAddress
        uiState.capturedAccuracyMeters = fix.horizontalAccuracyMeters
        uiState.fieldErrors.remove(.location)
        finish(.idle)
    }

    private func geocode(_ query: String) async {
        do throws(AddressLookupError) {
            let point = try await geocoder.geocode(query)
            guard !Task.isCancelled else { return }
            apply(point, label: point.formattedAddress ?? query)
            autocomplete.clear()
        } catch {
            fail(error)
        }
    }

    private func resolve(_ suggestion: AddressSuggestion) async {
        do throws(AddressLookupError) {
            let point = try await autocomplete.resolve(suggestion)
            guard !Task.isCancelled else { return }
            let line = suggestion.subtitle.isEmpty ? suggestion.title : "\(suggestion.title), \(suggestion.subtitle)"
            uiState.address = line
            apply(point, label: point.formattedAddress ?? line)
            autocomplete.clear()
        } catch {
            fail(error)
        }
    }

    private func apply(_ point: GeocodedPoint, label: String) {
        uiState.latitude = point.latitude
        uiState.longitude = point.longitude
        uiState.resolvedAddress = label
        uiState.capturedAccuracyMeters = nil
        uiState.fieldErrors.subtract([.address, .location])
        finish(.idle)
    }

    private func fail(_ error: AddressLookupError) {
        // A request that was replaced writes nothing: the one that replaced it owns the status.
        guard !Task.isCancelled else { return }
        switch error {
        case .cancelled:
            finish(.idle) // Never an error to show. The lookup was cancelled without this task being.
        case .noResult:
            finish(.failed(.addressNotFound))
        case .network:
            finish(.failed(.addressLookupFailed))
        }
    }

    private func finish(_ status: CaptureStatus) {
        uiState.status = status
        captureTask = nil
    }

    private nonisolated struct CaptureTimeout: Error, Sendable {}

    /// The first fix a new balanced stream delivers, or `CaptureTimeout` if none arrives in time. The
    /// stream closes as soon as this returns, so the request does not outlive the capture.
    private func firstFix() async throws -> LocationSample? {
        let stream = tracker.locationUpdates(config: .preset(.balanced, intervalSeconds: 0))
        let sleep = sleep
        let timeout = captureTimeout
        return try await withThrowingTaskGroup(of: LocationSample?.self) { group in
            group.addTask {
                for await sample in stream { return sample }
                return nil // The stream ended without a fix.
            }
            group.addTask {
                try await sleep(timeout)
                throw CaptureTimeout()
            }
            defer { group.cancelAll() }
            return try await group.next() ?? nil
        }
    }

    /// The latest fix from whichever producer runs, else the one-shot fix taken for this form.
    private func biasFromKnownFix() -> AddressSearchBias? {
        (locationState.currentLatestLocation ?? cachedBias).map {
            AddressSearchBias(latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    /// With no producer running there is no fix to bias by, so take one, once, on the first query of
    /// three or more characters, and only with access. Later queries use it.
    private func requestBiasFixIfNeeded(for query: String) {
        guard !biasRequested,
              locationState.currentLatestLocation == nil,
              permissionRepository.currentPermission.isGranted,
              query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return }
        biasRequested = true
        biasTask = Task { [weak self] in
            let fix = try? await self?.firstFix()
            guard !Task.isCancelled, let self else { return }
            cachedBias = fix
            biasTask = nil
        }
    }
}

import Foundation

/// How the registration form obtains the worksite's coordinates (W3).
enum CaptureMode: Equatable, CaseIterable {
    /// The device's position now.
    case current
    /// A typed address, or a suggestion picked from autocomplete.
    case address
}

/// Why a capture or lookup failed, mapped to copy by the view.
enum CaptureError: Equatable {
    /// Current-location capture needs location access first.
    case needsPermission
    /// No fix could be obtained.
    case captureFailed
    /// No fix arrived in time.
    case captureTimeout
    /// The address resolved to nothing.
    case addressNotFound
    /// The address lookup could not complete (offline or throttled).
    case addressLookupFailed
}

/// Transient status of a capture or lookup, driving the spinner and the error text.
enum CaptureStatus: Equatable {
    case idle
    case working
    case failed(CaptureError)
}

/// A form field that can show an error after a save attempt.
enum RegistrationField: Equatable {
    case name
    case address
    /// No coordinates yet, or coordinates the model rejected.
    case location
}

/// Form state for registering a worksite. Raw fields plus derived rules, so the view re-derives
/// nothing. Whether the fields make a valid `WorkLocation` is decided only by `WorkLocation.init`
/// (coding guidelines, Errors): `fieldErrors` is filled from what that init throws.
struct WorksiteRegistrationUiState: Equatable {
    var name = ""
    var radiusOption = RadiusOption.default
    var captureMode = CaptureMode.current
    var address = ""
    var latitude: Double?
    var longitude: Double?
    /// The human-readable address of the captured point, when known.
    var resolvedAddress: String?
    /// Horizontal accuracy of a current-location capture, so the user can judge it and retry.
    var capturedAccuracyMeters: Double?
    var suggestions: [AddressSuggestion] = []
    var status = CaptureStatus.idle
    /// Errors shown after a save attempt. An edit to a field clears that field's error.
    var fieldErrors: Set<RegistrationField> = []
    /// Set once the worksite is registered, so the container can leave the screen.
    var saved = false

    var hasCoordinates: Bool { latitude != nil && longitude != nil }
    var isWorking: Bool { status == .working }
    var radiusMeters: Double { radiusOption.meters }

    var nameError: Bool { fieldErrors.contains(.name) }
    var addressError: Bool { fieldErrors.contains(.address) }
    var locationError: Bool { fieldErrors.contains(.location) }

    /// In address mode, typed text that no lookup has resolved yet: the user must tap "Find address"
    /// or pick a suggestion.
    var addressNeedsLookup: Bool {
        captureMode == .address && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasCoordinates
    }
}

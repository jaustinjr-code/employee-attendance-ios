import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct WorksiteRegistrationViewModelTests {
    private static let noon = Date(timeIntervalSince1970: 1_716_552_000)

    @MainActor private final class Rig {
        let viewModel: WorksiteRegistrationViewModel
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        let permission: FakeLocationPermissionRepository
        let locationState = FakeLocationStateRepository()
        let tracker = FakeLocationTracker()
        let geocoder = FakeAddressGeocoder()
        let autocomplete = FakeAddressAutocomplete()
        let privacy: FakePrivacySettingsStore

        @MainActor
        init(
            access: LocationAccessLevel = .whenInUse,
            reverseGeocode: Bool = true,
            sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in try await Task.sleep(for: .seconds(3_600)) }
        ) {
            permission = FakeLocationPermissionRepository(permission: LocationPermissionState(accessLevel: access, isPrecise: true))
            privacy = FakePrivacySettingsStore(reverseGeocodeEnabled: reverseGeocode)
            viewModel = WorksiteRegistrationViewModel(
                workLocationRepository: workLocations,
                permissionRepository: permission,
                locationState: locationState,
                tracker: tracker,
                geocoder: geocoder,
                autocomplete: autocomplete,
                privacy: privacy,
                makeId: { "new-site" },
                sleep: sleep
            )
        }

        var state: WorksiteRegistrationUiState { viewModel.uiState }
    }

    private func sample(accuracy: Double = 12) -> LocationSample {
        LocationSample(latitude: 37.7749, longitude: -122.4194, horizontalAccuracyMeters: accuracy, timestamp: WorksiteRegistrationViewModelTests.noon)
    }

    /// Starts a current-location capture and delivers `sample` to its stream.
    private func capture(_ rig: Rig, fix: LocationSample? = nil) async {
        rig.viewModel.onCaptureCurrent()
        await settle { rig.tracker.requestedConfigs.count == 1 }
        rig.tracker.emit(fix ?? sample())
        await settle { rig.state.status != .working }
    }

    // MARK: mode

    @Test func startsOnCurrentLocationWhenAccessIsGranted() {
        #expect(Rig(access: .whenInUse).state.captureMode == .current)
        #expect(Rig(access: .always).state.captureMode == .current)
    }

    @Test func startsOnAddressWhenNoAccessSoAWorksiteCanStillBeRegistered() {
        #expect(Rig(access: .none).state.captureMode == .address)
    }

    @Test func switchingModeClearsTheCapturedPoint() async {
        let rig = Rig()
        await capture(rig)
        #expect(rig.state.hasCoordinates)
        rig.viewModel.onCaptureModeChange(.address)
        #expect(rig.state.captureMode == .address)
        #expect(!rig.state.hasCoordinates)
        #expect(rig.state.resolvedAddress == nil)
        #expect(rig.state.capturedAccuracyMeters == nil)
        #expect(rig.autocomplete.clearCount >= 1)
    }

    // MARK: current location (W3)

    @Test func captureShowsThePointAndItsAccuracy() async {
        let rig = Rig(reverseGeocode: false)
        await capture(rig, fix: sample(accuracy: 35))
        #expect(rig.state.latitude == 37.7749)
        #expect(rig.state.longitude == -122.4194)
        #expect(rig.state.capturedAccuracyMeters == 35)
        #expect(rig.state.status == .idle)
    }

    @Test func captureOpensOneBalancedStreamAndClosesItAfterTheFix() async {
        let rig = Rig()
        await capture(rig)
        #expect(rig.tracker.requestedConfigs.map(\.priority) == [.balanced])
        await settle { rig.tracker.openStreamCount == 0 }
        #expect(rig.tracker.openStreamCount == 0)
    }

    @Test func captureWithoutAccessAsksForNothingAndReportsWhyWithoutOpeningAStream() async {
        let rig = Rig(access: .none)
        rig.viewModel.onCaptureCurrent()
        #expect(rig.state.status == .failed(.needsPermission))
        #expect(rig.permission.refreshCount >= 1)
        #expect(rig.permission.whenInUseRequestCount == 0)
        #expect(rig.tracker.requestedConfigs.isEmpty)
    }

    @Test func captureTimesOutWhenNoFixArrives() async {
        let rig = Rig(sleep: { _ in })
        rig.viewModel.onCaptureCurrent()
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .failed(.captureTimeout))
        #expect(!rig.state.hasCoordinates)
        await settle { rig.tracker.openStreamCount == 0 }
        #expect(rig.tracker.openStreamCount == 0)
    }

    @Test func captureFailsWhenTheStreamEndsWithoutAFix() async {
        let rig = Rig()
        rig.viewModel.onCaptureCurrent()
        await settle { rig.tracker.requestedConfigs.count == 1 }
        rig.tracker.finish()
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .failed(.captureFailed))
    }

    // MARK: reverse geocoding (W5, W6)

    @Test func reverseGeocodesTheCaptureWhenTheSettingIsOn() async {
        let rig = Rig(reverseGeocode: true)
        rig.geocoder.addresses[FakeAddressGeocoder.key(latitude: 37.7749, longitude: -122.4194)] = "1 Main St"
        await capture(rig)
        #expect(rig.state.resolvedAddress == "1 Main St")
        #expect(rig.geocoder.reverseRequests.count == 1)
    }

    @Test func neverReverseGeocodesWhenTheSettingIsOff() async {
        let rig = Rig(reverseGeocode: false)
        rig.geocoder.addresses[FakeAddressGeocoder.key(latitude: 37.7749, longitude: -122.4194)] = "1 Main St"
        await capture(rig)
        #expect(rig.geocoder.reverseRequests.isEmpty)
        #expect(rig.state.resolvedAddress == nil)
        #expect(rig.state.hasCoordinates)
    }

    @Test func theSettingIsReadAtCaptureTimeNotAtConstruction() async {
        let rig = Rig(reverseGeocode: true)
        rig.privacy.setReverseGeocodeEnabled(false)
        await capture(rig)
        #expect(rig.geocoder.reverseRequests.isEmpty)
    }

    @Test func aFailedReverseLookupStillCapturesTheCoordinates() async {
        let rig = Rig(reverseGeocode: true)
        rig.geocoder.failure = .network
        await capture(rig)
        #expect(rig.state.status == .idle)
        #expect(rig.state.hasCoordinates)
        #expect(rig.state.resolvedAddress == nil)
    }

    // MARK: address (W5, W7)

    @Test func findAddressResolvesTheTypedAddress() async {
        let rig = Rig(access: .none)
        rig.geocoder.points["1 Main St"] = GeocodedPoint(latitude: 40, longitude: -74, formattedAddress: "1 Main Street, Springfield")
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        await settle { rig.state.status != .working }
        #expect(rig.state.latitude == 40)
        #expect(rig.state.longitude == -74)
        #expect(rig.state.resolvedAddress == "1 Main Street, Springfield")
        #expect(rig.state.capturedAccuracyMeters == nil)
        #expect(rig.geocoder.geocodeQueries == ["1 Main St"])
    }

    @Test func findAddressWithNothingTypedDoesNothing() {
        let rig = Rig(access: .none)
        rig.viewModel.onFindAddress()
        #expect(rig.state.status == .idle)
        #expect(rig.geocoder.geocodeQueries.isEmpty)
    }

    @Test func anAddressThatIsNotFoundShowsAnErrorAndKeepsNoPoint() async {
        let rig = Rig(access: .none)
        rig.viewModel.onAddressChange("Nowhere Lane")
        rig.viewModel.onFindAddress()
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .failed(.addressNotFound))
        #expect(!rig.state.hasCoordinates)
    }

    @Test func aNetworkFailureIsReportedDistinctlyFromNotFound() async {
        let rig = Rig(access: .none)
        rig.geocoder.failure = .network
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .failed(.addressLookupFailed))
    }

    @Test func aCancelledLookupIsNeverShownAsAnError() async {
        let rig = Rig(access: .none)
        rig.geocoder.failure = .cancelled
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .idle)
    }

    @Test func editingTheAddressInvalidatesTheResolvedPoint() async {
        let rig = Rig(access: .none)
        rig.geocoder.points["1 Main St"] = GeocodedPoint(latitude: 40, longitude: -74, formattedAddress: nil)
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        await settle { rig.state.hasCoordinates }
        rig.viewModel.onAddressChange("1 Main St, Apt 2")
        #expect(!rig.state.hasCoordinates)
        #expect(rig.state.resolvedAddress == nil)
    }

    @Test func aLateGeocodeResultForAnEditedAddressIsDropped() async {
        let rig = Rig(access: .none)
        rig.geocoder.points["1 Main St"] = GeocodedPoint(latitude: 40, longitude: -74, formattedAddress: nil)
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        rig.viewModel.onAddressChange("2 Main St") // Replaces the lookup before it runs.
        await quiesce()
        #expect(!rig.state.hasCoordinates)
        #expect(rig.state.status == .idle)
    }

    // MARK: autocomplete (W7)

    @Test func typingAsksAutocompleteBiasedNearTheLatestFix() {
        let rig = Rig(access: .none)
        rig.locationState.publishLocation(sample())
        rig.viewModel.onAddressChange("1 Ma")
        #expect(rig.autocomplete.queries.count == 1)
        #expect(rig.autocomplete.queries[0].query == "1 Ma")
        #expect(rig.autocomplete.queries[0].near == AddressSearchBias(latitude: 37.7749, longitude: -122.4194))
    }

    @Test func typingWithNoFixSearchesWithoutABias() {
        let rig = Rig(access: .none)
        rig.viewModel.onAddressChange("1 Ma")
        #expect(rig.autocomplete.queries[0].near == nil)
    }

    @Test func withNoFixTheFirstLongQueryTakesOneShotFixAndLaterQueriesUseIt() async {
        let rig = Rig(access: .always)
        rig.viewModel.onAddressChange("1 Ma")
        #expect(rig.autocomplete.queries.last?.near == nil) // Not held up waiting for the fix.
        await settle { rig.tracker.requestedConfigs.count == 1 }
        rig.tracker.emit(sample())
        await settle { rig.tracker.openStreamCount == 0 }
        rig.viewModel.onAddressChange("1 Main")
        #expect(rig.autocomplete.queries.last?.near == AddressSearchBias(latitude: 37.7749, longitude: -122.4194))
        #expect(rig.tracker.requestedConfigs.count == 1) // Asked once, not per query.
    }

    @Test func noOneShotFixForShortQueriesWithoutAccessOrWithAKnownFix() async {
        let short = Rig(access: .always)
        short.viewModel.onAddressChange("1 ")
        let noAccess = Rig(access: .none)
        noAccess.viewModel.onAddressChange("1 Main")
        let known = Rig(access: .always)
        known.locationState.publishLocation(sample())
        known.viewModel.onAddressChange("1 Main")
        await quiesce()
        #expect(short.tracker.requestedConfigs.isEmpty)
        #expect(noAccess.tracker.requestedConfigs.isEmpty)
        #expect(known.tracker.requestedConfigs.isEmpty)
    }

    @Test func leavingTheScreenCancelsTheOneShotBiasFix() async {
        let rig = Rig(access: .always)
        rig.viewModel.onAddressChange("1 Main")
        await settle { rig.tracker.openStreamCount == 1 }
        rig.viewModel.onDisappear()
        await settle { rig.tracker.openStreamCount == 0 }
        #expect(rig.tracker.openStreamCount == 0)
    }

    @Test func switchingModeCancelsTheOneShotBiasFix() async {
        let rig = Rig(access: .always)
        rig.viewModel.onAddressChange("1 Main")
        await settle { rig.tracker.openStreamCount == 1 }
        rig.viewModel.onCaptureModeChange(.address)
        await settle { rig.tracker.openStreamCount == 0 }
        #expect(rig.tracker.openStreamCount == 0)
    }

    @Test func aBiasFixCancelledByAModeChangeIsAskedForAgainByALaterQuery() async {
        let rig = Rig(access: .always)
        rig.viewModel.onAddressChange("1 Main")
        await settle { rig.tracker.requestedConfigs.count == 1 }
        rig.viewModel.onCaptureModeChange(.current)
        rig.viewModel.onCaptureModeChange(.address)
        await settle { rig.tracker.openStreamCount == 0 }
        rig.viewModel.onAddressChange("2 Main")
        await settle { rig.tracker.requestedConfigs.count == 2 }
        #expect(rig.tracker.requestedConfigs.count == 2)
    }

    @Test func aDisabledAutocompleteIsNeverAsked() {
        let rig = Rig(access: .none)
        rig.autocomplete.isEnabled = false
        rig.viewModel.onAddressChange("1 Main")
        #expect(rig.autocomplete.queries.isEmpty)
    }

    @Test func suggestionsFlowIntoTheState() {
        let rig = Rig(access: .none)
        let suggestion = AddressSuggestion(id: "s1", title: "1 Main St", subtitle: "Springfield")
        rig.autocomplete.emit([suggestion])
        #expect(rig.state.suggestions == [suggestion])
    }

    @Test func pickingASuggestionFillsTheAddressAndThePoint() async {
        let rig = Rig(access: .none)
        let suggestion = AddressSuggestion(id: "s1", title: "1 Main St", subtitle: "Springfield")
        rig.autocomplete.points["s1"] = GeocodedPoint(latitude: 40, longitude: -74, formattedAddress: "1 Main St, Springfield, USA")
        rig.autocomplete.emit([suggestion])
        rig.viewModel.onSuggestionSelected(suggestion)
        await settle { rig.state.hasCoordinates }
        #expect(rig.state.address == "1 Main St, Springfield")
        #expect(rig.state.resolvedAddress == "1 Main St, Springfield, USA")
        #expect(rig.state.latitude == 40)
        #expect(rig.state.suggestions.isEmpty)
        #expect(rig.state.status == .idle)
    }

    @Test func aSuggestionThatNoLongerResolvesShowsNotFound() async {
        let rig = Rig(access: .none)
        let suggestion = AddressSuggestion(id: "stale", title: "1 Main St", subtitle: "")
        rig.viewModel.onSuggestionSelected(suggestion)
        await settle { rig.state.status != .working }
        #expect(rig.state.status == .failed(.addressNotFound))
    }

    // MARK: save (W3, validation errors from the model)

    @Test func savingRegistersTheWorksiteThroughTheRepository() async {
        let rig = Rig(reverseGeocode: true)
        rig.geocoder.addresses[FakeAddressGeocoder.key(latitude: 37.7749, longitude: -122.4194)] = "1 Main St"
        await capture(rig)
        rig.viewModel.onNameChange("  HQ  ")
        rig.viewModel.onRadiusOptionChange(.distant)
        rig.viewModel.onSave()
        #expect(rig.state.saved)
        #expect(rig.state.fieldErrors.isEmpty)
        let saved = rig.workLocations.currentWorkLocations
        #expect(saved.count == 1)
        #expect(saved.first?.id == "new-site")
        #expect(saved.first?.name == "HQ")
        #expect(saved.first?.address == "1 Main St")
        #expect(saved.first?.latitude == 37.7749)
        #expect(saved.first?.radiusMeters == 600)
        #expect(rig.workLocations.currentActiveWorkLocation?.id == "new-site")
    }

    @Test func savingByAddressFallsBackToTheTypedTextWhenNoDisplayAddressExists() async {
        let rig = Rig(access: .none)
        rig.geocoder.points["1 Main St"] = GeocodedPoint(latitude: 40, longitude: -74, formattedAddress: nil)
        rig.viewModel.onNameChange("HQ")
        rig.viewModel.onAddressChange("1 Main St")
        rig.viewModel.onFindAddress()
        await settle { rig.state.hasCoordinates }
        rig.viewModel.onSave()
        // The point resolved with no display address, so the typed text is the fallback label.
        #expect(rig.workLocations.currentWorkLocations.first?.address == "1 Main St")
    }

    @Test func aBlankNameIsReportedFromTheModelAndNothingIsRegistered() async {
        let rig = Rig(reverseGeocode: false)
        await capture(rig)
        rig.viewModel.onNameChange("   ")
        rig.viewModel.onSave()
        #expect(rig.state.nameError)
        #expect(!rig.state.locationError)
        #expect(!rig.state.saved)
        #expect(rig.workLocations.currentWorkLocations.isEmpty)
    }

    @Test func coordinatesTheModelRejectsShowAsALocationError() async {
        let rig = Rig(access: .none)
        rig.geocoder.points["Atlantis"] = GeocodedPoint(latitude: 200, longitude: 0, formattedAddress: nil)
        rig.viewModel.onNameChange("HQ")
        rig.viewModel.onAddressChange("Atlantis")
        rig.viewModel.onFindAddress()
        await settle { rig.state.hasCoordinates }
        rig.viewModel.onSave()
        #expect(rig.state.locationError)
        #expect(!rig.state.nameError)
        #expect(rig.workLocations.currentWorkLocations.isEmpty)
    }

    @Test func savingWithNoPointShowsEveryMissingFieldError() {
        let rig = Rig(access: .none)
        rig.viewModel.onSave()
        #expect(rig.state.nameError)
        #expect(rig.state.addressError)
        #expect(rig.state.locationError)
        #expect(!rig.state.saved)
        #expect(rig.workLocations.currentWorkLocations.isEmpty)
    }

    @Test func savingInCurrentModeWithNoPointDoesNotDemandAnAddress() {
        let rig = Rig(access: .whenInUse)
        rig.viewModel.onNameChange("HQ")
        rig.viewModel.onSave()
        #expect(rig.state.locationError)
        #expect(!rig.state.addressError)
        #expect(!rig.state.nameError)
    }

    @Test func editingAFieldClearsItsError() {
        let rig = Rig(access: .none)
        rig.viewModel.onSave()
        rig.viewModel.onNameChange("HQ")
        #expect(!rig.state.nameError)
        rig.viewModel.onAddressChange("1 Main")
        #expect(!rig.state.addressError)
        #expect(!rig.state.locationError)
    }

    // MARK: lifetime

    @Test func leavingTheScreenCancelsAnInFlightCaptureAndClosesItsStream() async {
        let rig = Rig()
        rig.viewModel.onCaptureCurrent()
        await settle { rig.tracker.requestedConfigs.count == 1 }
        #expect(rig.tracker.openStreamCount == 1)
        rig.viewModel.onDisappear()
        await settle { rig.tracker.openStreamCount == 0 }
        #expect(rig.tracker.openStreamCount == 0)
        #expect(rig.state.status == .idle)
        #expect(!rig.state.hasCoordinates)
        #expect(rig.autocomplete.clearCount >= 1)
    }

    @Test func aViewModelWithAnInFlightCaptureIsReleasedOnceItIsCancelled() async {
        weak var weakViewModel: WorksiteRegistrationViewModel?
        let tracker: FakeLocationTracker
        do {
            let rig = Rig()
            tracker = rig.tracker
            weakViewModel = rig.viewModel
            rig.viewModel.onCaptureCurrent()
            await settle { tracker.requestedConfigs.count == 1 }
            rig.viewModel.onDisappear()
        }
        await settle { weakViewModel == nil }
        #expect(weakViewModel == nil)
        #expect(tracker.openStreamCount == 0)
    }

    @Test func releasesViewModelWhenDropped() {
        weak var weakViewModel: WorksiteRegistrationViewModel?
        do {
            weakViewModel = Rig().viewModel
        }
        #expect(weakViewModel == nil)
    }
}

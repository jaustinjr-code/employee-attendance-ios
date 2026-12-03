import CoreLocation
import Testing
@testable import EmployeeAttendance

struct LocationAccessLevelTests {
    @Test func noneIsNotGranted() {
        #expect(!LocationAccessLevel.none.isGranted)
        #expect(!LocationAccessLevel.none.supportsBackgroundTracking)
        #expect(!LocationAccessLevel.none.isDegraded)
    }

    @Test func whenInUseIsGrantedButDegradedWithNoBackground() {
        #expect(LocationAccessLevel.whenInUse.isGranted)
        #expect(LocationAccessLevel.whenInUse.isDegraded)
        #expect(!LocationAccessLevel.whenInUse.supportsBackgroundTracking)
    }

    @Test func alwaysIsGrantedWithBackgroundAndNotDegraded() {
        #expect(LocationAccessLevel.always.isGranted)
        #expect(LocationAccessLevel.always.supportsBackgroundTracking)
        #expect(!LocationAccessLevel.always.isDegraded)
    }

    @Test func stateMirrorsAccessLevelFlags() {
        let state = LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)
        #expect(state.isGranted)
        #expect(state.isDegraded)
        #expect(!state.supportsBackgroundTracking)
        #expect(state.accessLevel == .whenInUse)
    }

    @Test func notDeterminedIsNoneAndCanStillShowThePrompt() {
        let state = LocationPermissionState.notDetermined
        #expect(state.accessLevel == .none)
        #expect(!state.isGranted)
        #expect(!state.requiresSettings)
        #expect(state.canShowSystemPrompt)
    }

    @Test(arguments: [
        (CLAuthorizationStatus.notDetermined, CLAccuracyAuthorization.fullAccuracy, LocationPermissionState(accessLevel: .none)),
        (.denied, .fullAccuracy, LocationPermissionState(accessLevel: .none, requiresSettings: true)),
        (.restricted, .fullAccuracy, LocationPermissionState(accessLevel: .none, requiresSettings: true)),
        (.authorizedWhenInUse, .fullAccuracy, LocationPermissionState(accessLevel: .whenInUse, isPrecise: true)),
        (.authorizedWhenInUse, .reducedAccuracy, LocationPermissionState(accessLevel: .whenInUse, isPrecise: false)),
        (.authorizedAlways, .fullAccuracy, LocationPermissionState(accessLevel: .always, isPrecise: true)),
        (.authorizedAlways, .reducedAccuracy, LocationPermissionState(accessLevel: .always, isPrecise: false)),
    ])
    func mapsCoreLocationStatus(
        status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization, expected: LocationPermissionState
    ) {
        #expect(LocationPermissionState(status: status, accuracy: accuracy) == expected)
    }

    @Test func deniedAndRestrictedNeedSettingsAndCannotPrompt() {
        for status in [CLAuthorizationStatus.denied, .restricted] {
            let state = LocationPermissionState(status: status, accuracy: .fullAccuracy)
            #expect(state.requiresSettings)
            #expect(!state.canShowSystemPrompt)
        }
    }

    @Test func aGrantNeverRequiresSettings() {
        for status in [CLAuthorizationStatus.authorizedWhenInUse, .authorizedAlways] {
            let state = LocationPermissionState(status: status, accuracy: .reducedAccuracy)
            #expect(!state.requiresSettings)
            #expect(!state.canShowSystemPrompt)
        }
    }
}

# Location Permissions

The permission flow reads the app's location authorization, shows a rationale sheet before any
system prompt, and asks the system only when the user taps that sheet's confirm button. It
delivers parity rows P1 to P5, P7, P8, N9, and F5, with P4 and P6 built but divergent. The grant
is read by `LocationViewModel`, which picks the home screen's location control and runs the
foreground producer ([attendance-home.md](attendance-home.md#the-location-control)), and by
`LocationFeatureCoordinator` and `TrackingLaunchTask`, which pick the background producer, and the
coordinator registers the region from it ([location-tracking.md](location-tracking.md)).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `Location/Permission/LocationAccessLevel.swift` | `none`, `whenInUse`, `always`, with `isGranted`, `isDegraded`, `supportsBackgroundTracking` |
| `Location/Permission/LocationPermissionState.swift` | access level plus `isPrecise` and `requiresSettings`. `init(status:accuracy:)` is the only `CLAuthorizationStatus` mapping in the app |
| `Location/Permission/LocationPermissionPrompt.swift` | `LocationPermissionPrompt` (`enableForeground`, `upgradeToAlways`) and the stored `LocationPermissionPromptState` (`dismissedPrompts`, `hasRequestedAlways`). The static `LocationPermissionPrompt.requiresSettings(for:permission:promptState:)` is the one copy of the Settings-only rule |
| `Location/Permission/LocationAuthorizer.swift` | seam over `CLLocationManager`, with `CoreLocationAuthorizer`. Its delegate pushes changes through `onChange` |
| `Location/Permission/NotificationAuthorizer.swift` | seam over `UNUserNotificationCenter`, with `UserNotificationAuthorizer`. `requestAuthorization()` is called only from the permission flow (P7). `isAuthorized()` is read-only, and the settings screen uses it |
| `Location/Permission/LocationPermissionRepository.swift` | `LocationPermissionRepository` and `DefaultLocationPermissionRepository`, the single source of truth. `requiresSettings(for:)` and `requestWhenInUse()` apply the shared rule from `LocationPermissionPrompt.swift`, and `FakeLocationPermissionRepository` calls the same function |
| `UI/Location/LocationPermissionUiState.swift` | `computePrompt`, the dialog choice, and `LocationPermissionConfirmOutcome` |
| `UI/Location/LocationPermissionViewModel.swift` | turns taps into repository calls. Created once in `RootView`, with a `hasActiveWorksite` publisher mapped from `WorkLocationRepository.activeWorkLocation` |
| `UI/Location/LocationPermissionHost.swift` | view modifier applied once in `RootView`. Presents the sheet, refreshes on `.active`, and is the only caller of the Settings URL |
| `UI/Location/LocationPermissionDialogs.swift`, `LocationPermissionDialogView.swift`, `LocationPermissionDialogContent.swift` | the sheet, its stateless body, and the copy chosen for each prompt and the Settings path |
| `UI/Location/LocationSetupChip.swift` | the chip the home screen shows while access is not granted (F5). It is one of three controls in that slot. Its `.whenInUse` and `.always` branches are kept for component parity with Android and are not reachable from the home screen ([details](attendance-home.md#the-location-control)) |
| `App/UITestAuthorizers.swift` | `UITestAccess` and the fake authorizers used under `-uiTesting` |
| `Resources/PrivacyInfo.xcprivacy` | privacy manifest (N9) |

The repository is wired in `DI/AppContainer.swift` through the `makeLocationAuthorizer` and
`makeNotificationAuthorizer` factory parameters, which is how `UITestAppContainer` substitutes the
fakes. `ProtectedDataReseeder` re-seeds it after a locked launch. The purpose strings are build settings in `project.pbxproj`, see
[Changing the purpose strings](#changing-the-purpose-strings).

---

## Which dialog shows

`LocationPermissionUiState.computePrompt(permission:dismissed:hasActiveWorksite:)` picks the prompt.
The sheet appears on its own whenever this returns a prompt. Showing it requests nothing.

| Access | Active worksite | `enableForeground` dismissed | `upgradeToAlways` dismissed | Prompt |
| --- | --- | --- | --- | --- |
| `none` | any | no | any | `enableForeground` |
| `none` | any | yes | any | none |
| `whenInUse` | yes | any | no | `upgradeToAlways` |
| `whenInUse` | no | any | any | none |
| `whenInUse` | yes | any | yes | none |
| `always` | any | any | any | none |

The Always upgrade waits for an active worksite because Always serves only auto clock at a
worksite. Asking before there is one asks for access the app has no use for yet, which App Review
5.1.5 discourages. Registering the first worksite surfaces the upgrade sheet, and removing the last
withdraws it. Android offers the upgrade as soon as While Using is granted (parity P4 diverges).
The view model's `init` takes the publisher with a default of `Just(true)`, so a caller that cares
only about the first prompt need not pass it. `RootView` reads `uiState.dialog` at launch to skip
the intro when a sheet is due.

The copy then depends on `requiresSettings(for:)`, which the view model copies into
`requiresSettingsForForeground` and `requiresSettingsForUpgrade`. When it is true the confirm
button reads "Open Settings" instead of "Enable Location Services" or "Allow All the Time", and
`enableForeground` swaps its body for the blocked text.

---

## What a tap does

Authorization is requested only from `LocationPermissionViewModel.onPromptConfirmed`, which only
the confirm button calls. Creating the repository, `refresh()`, and the delegate push read the
state and never request it. This is the permission form of the rule in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on).

```mermaid
sequenceDiagram
    participant LPH as LocationPermissionHost
    participant LPVM as LocationPermissionViewModel
    participant LPR as DefaultLocationPermissionRepository
    participant LA as LocationAuthorizer
    LPH->>LPVM: onPromptConfirmed(prompt)
    LPVM->>LPR: dismissPrompt(prompt)
    LPVM->>LPR: requestWhenInUse() or requestAlways()
    LPR->>LA: requestWhenInUse() or requestAlways()
    LPR-->>LPVM: LocationPermissionRequestOutcome
    LPVM-->>LPH: .handled or .openSettings
    LA-->>LPR: onChange(LocationPermissionState)
    LPR-->>LPVM: permission publisher
```

The diagram leaves out the notification request. After `requestWhenInUse()` returns `.requested`,
the view model asks `requestNotificationAuthorization()` in a task it cancels on `deinit` (P7).
When the outcome is `.openSettings`, `LocationPermissionHost` opens
`UIApplication.openSettingsURLString`.

Confirming also dismisses the prompt, so a denial at the system prompt does not bring the sheet
straight back. After a confirm from `none` that grants While Using, `upgradeToAlways` is not
dismissed, so the upgrade sheet follows once a worksite is active.

---

## Dismissals and what persists

"Maybe Later" calls `dismissPrompt(_:)`. The VoiceOver escape gesture (a two-finger Z) does the
same, through `.accessibilityAction(.escape, onDismiss)` on `LocationPermissionDialogView`. The repository stores `dismissedPrompts` and
`hasRequestedAlways` in `SecureStore` under the key `location_permission`
(`schemaVersion`, `dismissedPrompts`, `hasRequestedAlways`). Nothing else persists.

| Call | Effect on stored state |
| --- | --- |
| `dismissPrompt(_:)` | adds the prompt to `dismissedPrompts` |
| `clearDismissedPrompts()` | empties `dismissedPrompts`. Called by `onSetupRequested()` when the user taps the setup chip, so the right prompt surfaces again |
| `requestAlways()` | sets `hasRequestedAlways` before asking |
| `clearAll()` | empties `dismissedPrompts` and keeps `hasRequestedAlways`, because the system will not show the Always prompt again however much app data is deleted |

Denial is not stored. The repository reads it from `CLLocationManager` at launch, so a grant made in
Settings while the app was terminated shows correctly on the next launch. A stored blob from an
earlier development build that still carries a denial field decodes, and the field is ignored. This
is the partial divergence on parity P6.

When the stored value cannot be read, the repository runs in memory and stops writing that key,
through `DegradedPersistence` as every persisted store does
([storage-and-proximity.md](storage-and-proximity.md#adding-a-persisted-repository)).
When protected data becomes available it re-seeds: dismissals are merged as a union and
`hasRequestedAlways` is kept if either side has it
([ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-re-seeding-when-protected-data-becomes-available)).
`clearAll()` while degraded clears dismissals in memory but does not remove the stored entry,
because that entry holds `hasRequestedAlways`. The union then brings the stored dismissals back,
so a clear made while degraded does not survive the re-seed.

---

## Asking for Always once

iOS shows the Always prompt at most once per install. `requestAlways()` acts only from
`whenInUse`. The first call sets `hasRequestedAlways` and asks. Every later call returns
`.requiresSettings` without asking, and `requiresSettings(for: .upgradeToAlways)` turns true, so
the upgrade sheet offers Open Settings.

---

## Denied, restricted, and the Settings path

`.denied` and `.restricted` map to `accessLevel: .none, requiresSettings: true`. iOS ignores
further requests in that state, so `requestWhenInUse()` returns `.requiresSettings` and the sheet
offers Open Settings. When the user comes back, `LocationPermissionHost` sees `scenePhase` become
`.active` and calls `onSceneBecameActive()`, which runs `refresh()` (P8). Changes made while the app
is active arrive through the delegate push.

`.restricted` (MDM or Screen Time) shows the same Open Settings copy as `.denied`, although the user
cannot lift a restriction there. This is a known limitation, recorded as parity row P5a.

---

## Testing the flow

Unit tests drive the repository with `FakeLocationAuthorizer`, `FakeNotificationAuthorizer`, and
`InMemorySecureStore`, and the view model with `FakeLocationPermissionRepository`.

UI tests pick the starting authorization with `-uiTestingAccess`:

| Value | Starting state | A confirm tap |
| --- | --- | --- |
| `none` | not determined | grants While Using |
| `whenInUse` | While Using, precise | grants Always. The upgrade sheet needs an active worksite, so pass `-uiTestingWorksite 1` |
| `always` (default when absent) | Always, precise | no sheet appears |
| `denied` | `requiresSettings` | is ignored. The sheet offers Open Settings |

The argument and the container wiring are described in
[testing.md](../playbooks/testing.md#ui-tests). The rationale is a sheet and not an `.alert`: it
carries an icon, a header, and a message in a `ScrollView`, so long copy scrolls at accessibility
text sizes, and `interactiveDismissDisabled` leaves its two buttons as the only exits. The other
reason first given for the sheet, since removed from the `LocationPermissionDialogView` doc
comment, was that XCUITest cannot see accessibility identifiers on alert buttons. That is wrong: XCUITest finds
identifiers on SwiftUI `.alert` buttons, and `WorksitesUITests` and `SettingsUITests` query
`app.alerts.buttons[...]` by identifier and pass. Query `location.permission.confirm`,
`location.permission.dismiss`, `location.setupChip`, and `location.addWorksiteChip`. Once access is
granted with no worksite the home screen shows `AddWorksiteChip`, so the suite reads the granted
states from that chip, and tells While Using from Always by the detail screen's map
(`location.detail.map`) or locked notice (`location.detail.mapLocked`) with `-uiTestingWorksite 1`.
Do not tap Open Settings in a UI test: it leaves the app.

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/Location/Permission/LocationAccessLevelTests.swift` | the access ladder, the `CLAuthorizationStatus` mapping, denied and restricted needing Settings |
| `EmployeeAttendanceTests/Location/Permission/DefaultLocationPermissionRepositoryTests.swift` | no request on init, refresh, or push. Asking Always once across relaunch. Dismissal persistence. The shared Settings-only rule, as a parameterized test, and `requestWhenInUse()` going through it. `clearAll()`, including while degraded. Old blobs. Unavailable and corrupt stores. The re-seed merge |
| `EmployeeAttendanceTests/UI/LocationPermissionViewModelTests.swift` | `computePrompt`, the upgrade offered only once a worksite is active and withdrawn when it is removed, the Settings path, confirm outcomes, the notification request, refresh on active, release of the view model |
| `EmployeeAttendanceUITests/LocationPermissionUITests.swift` | the home control per access level (Set Up Location at `none`, Add Worksite once granted), Maybe Later, chip tap resurfacing the sheet, enable then upgrade once a worksite exists (checked through the detail screen's map), no upgrade sheet under While Using with no worksite, the denied path |

---

## Changing the purpose strings

The two strings Core Location shows are `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription` and
`INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription` in `project.pbxproj`, in both the Debug
and Release configurations of the `EmployeeAttendance` target. Edit both. They name the app as
"Employee Attendance", the `INFOPLIST_KEY_CFBundleDisplayName`, so a new display name changes them
too. The rule and its reason
are in [coding-guidelines.md](../coding-guidelines.md#strings-and-localization).

`Resources/PrivacyInfo.xcprivacy` declares no tracking, no required-reason APIs
(`NSPrivacyAccessedAPITypes` is empty), and no collected data (`NSPrivacyCollectedDataTypes` is
empty, Data Not Collected), because no location leaves the device for the developer. A change that
calls a required-reason API, or sends data off the device, declares it in the same change
([app-store-readiness.md](../playbooks/app-store-readiness.md#privacy-manifest-and-the-app-privacy-label)).

---

## Known issues and follow-ups

| Severity | Issue | Fix |
| --- | --- | --- |
| Minor | Light-mode `Theme.Palette.accentText` (brand deep, `#2E5E8C`) is about 4.9:1 on the 15% bordered fill behind "Maybe Later". That figure is computed by formula, not measured. The settings screen's selected-preference icon, delete-result icon, and Contact Support row also use `accentText` | check the contrast on a rendered screen |

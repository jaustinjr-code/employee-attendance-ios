# Worksites

The worksite screens list the registered worksites, let the user pick the active one or remove
one, and register a new worksite from the device's current position or from an address. They
deliver parity rows W1, W2, W3, W5, W6, and W7, on top of the worksite model and repository (W4,
W8, W9) described in
[storage-and-proximity.md](storage-and-proximity.md).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `UI/Worksites/WorksitesView.swift`, `WorksitesContentView.swift`, `WorksiteRowView.swift` | the list: container, stateless body with the remove and switch confirmation alerts, and one row |
| `UI/Worksites/WorksitesViewModel.swift`, `WorksitesUiState.swift` | list state, set active, the pending removal, and the pending switch (W1, W2) |
| `UI/Worksites/WorksiteRegistrationView.swift`, `WorksiteRegistrationContentView.swift` | the Add Worksite form: container with the VoiceOver announcements, and stateless body |
| `UI/Worksites/WorksiteRegistrationViewModel.swift`, `WorksiteRegistrationUiState.swift` | capture, lookups, validation, and save (W3). The UI state file also holds `CaptureMode`, `CaptureError`, `CaptureStatus`, and `RegistrationField` |
| `UI/Worksites/RegistrationField+Presentation.swift`, `CaptureError+Presentation.swift`, `RadiusOption+Presentation.swift` | the copy for each field error, capture error, and radius preset |
| `Location/Registration/AddressGeocoder.swift` | `AddressGeocoder` and `PlatformAddressGeocoder` (W5), `GeocodedPoint`, `AddressLookupError`, `AddressLookupFormatting`, `CancellableLookup` |
| `Location/Registration/AddressAutocomplete.swift` | `AddressAutocomplete` and `MapKitAddressAutocomplete` (W7), `AddressSearchBias`, `AddressSuggestion` |
| `Settings/PrivacySettingsStore.swift` | `PrivacySettingsStore`, `PrivacySettingsDefaults`, and `DefaultPrivacySettingsStore` (W6). The settings screen writes it ([settings-and-notifications.md](settings-and-notifications.md#the-settings-screen)) |
| `App/LazyViewModelHost.swift` | builds one view model per pushed screen |
| `App/UITestAddressSeams.swift` | `UITestAddressGeocoder` and `UITestAddressAutocomplete` |

`RootView` pushes the list for `Route.worksites` (the toolbar's Manage Worksites button and the
detail screen's Manage Worksites button) and the form for `Route.worksiteRegistration` (the list's
add button and the home screen's `AddWorksiteChip`). The form pops itself once the worksite is
saved.

---

## Managing the list

`WorksitesViewModel` combines `WorkLocationRepository.workLocations`, `activeWorkLocation`, and
`AttendanceRepository.attendance` into `WorksitesUiState`. Each row shows the name, the address,
the radius in the user's measurement system, and a Remove button. The active row carries a
checkmark icon and the word Active, so the state is never conveyed by color alone. Every other row
has a Set Active button. The row and the registration form's capture line lay out through
`AdaptiveStack`, side by side at standard text sizes and stacked at accessibility sizes, so nothing
truncates at AX5. A pending removal is kept across list updates only while that worksite still
exists.

| Action | Effect |
| --- | --- |
| Set Active on an inactive row, not clocked in | `setActiveWorkLocation(id:)` at once |
| Set Active on an inactive row, clocked in at the active worksite | parks the request in `uiState.pendingSwitch` and shows the confirmation alert |
| Remove | `onRemove(id:)` parks the worksite in `uiState.pendingRemoval` and shows an alert naming it, with Cancel (`worksites.remove.cancel`) and Remove (`worksites.remove.confirm`). Nothing is removed until `onConfirmRemove(id:)` calls `removeWorkLocation(id:)`. Removing the active worksite falls back to the first remaining one (W8). Android removes at once. iOS asks because removal cannot be undone (WCAG 3.3.4, parity W1) |

Changing the active worksite moves the region with it. After a switch, the first fix or region
event for the new worksite clears the proximity state to `unknown` with no event. Removing the last
worksite leaves none active, which resets proximity and emits `departed` if the user was inside
([change-impact-map.md](../playbooks/change-impact-map.md#the-hubs)).

---

## Confirming a switch while clocked in

Switching the active worksite while clocked in clocks the user out of the one they leave, so the
list asks first (W2). The alert names both worksites.

1. `onSetActive(id:)` sees `uiState.activeClockedIn` and stores a `PendingSwitch` with the target id
   and both names.
2. Confirm calls `onConfirmSwitchActive(id:)`. If the current active worksite is still clocked in,
   it records `recordClockOut(locationId:source: .manual)` for it, queues a "Clocked out at X"
   notification for that worksite, then calls `setActiveWorkLocation(id:)`. The record and the
   switch are synchronous, so nothing interleaves.
3. Cancel calls `onDismissSwitch()` and nothing changes.

The pending switch is dropped on its own when the user is no longer clocked in, when the target is
removed, or when the target became active by another path.

The notification matches Android: `ClockNotifier.post` with `.recorded(withUndo: false)`, so it
carries no action, and a payload with source `manual`. The post runs in `notifyTask`, which captures
no `self` and is deliberately not cancelled when the screen goes away, so closing the list does not
drop the notification for a clock-out that was recorded. The notifier never requests authorization. When notifications are off
it posts nothing and the clock-out stands
([settings-and-notifications.md](settings-and-notifications.md#notification-categories-and-actions)).

---

## Registering a worksite

The form takes a name, a radius preset (W4), and a center from one of two capture modes (W3). It
starts in `.current` when location access is granted and in `.address` otherwise, so a user who
granted nothing can still register a worksite. Switching modes clears the captured point, the
address, the suggestions, and the address and location errors.

| Mode | How the center is found | What the form shows |
| --- | --- | --- |
| `.current` | `onCaptureCurrent()` opens one balanced stream from `LocationTracker` and takes its first fix. It fails with `captureTimeout` after 15 s (`defaultCaptureTimeout`) and with `captureFailed` if the stream ends first. Without access it reports `needsPermission` and opens nothing | the captured accuracy, and the nearest address when reverse geocoding is on and succeeds |
| `.address` | typing feeds autocomplete. Picking a suggestion resolves it through `AddressAutocomplete.resolve(_:)`. Find Address resolves the typed text through `AddressGeocoder.geocode(_:)`. Editing the text discards a resolved point | the resolved address. `addressNotFound` and `addressLookupFailed` are reported separately |

A current-location capture, from tap to save:

```mermaid
sequenceDiagram
    participant WRV as WorksiteRegistrationView
    participant VM as WorksiteRegistrationViewModel
    participant LT as LocationTracker
    participant PSS as PrivacySettingsStore
    participant AG as AddressGeocoder
    participant WLR as WorkLocationRepository
    WRV->>VM: onCaptureCurrent()
    VM->>LT: locationUpdates(config: balanced, interval 0)
    LT-->>VM: first LocationSample, or 15 s timeout
    VM->>PSS: currentReverseGeocodeEnabled
    VM->>AG: reverseGeocode(latitude:longitude:) when enabled
    AG-->>VM: address line, or AddressLookupError
    WRV->>VM: onSave()
    VM->>WLR: registerWorkLocation(WorkLocation)
```

The diagram leaves out the permission check before the stream opens, the status and error
updates, and the address mode, which replaces the fix and the reverse lookup with
`AddressAutocomplete.resolve(_:)` or `AddressGeocoder.geocode(_:)`.

Every lookup runs in one `captureTask`, which a new request replaces and `onDisappear()` and
`deinit` cancel. A result that arrives after its task was replaced writes nothing, and a cancelled
lookup is never shown as an error.

The capture stream is separate from the producer that `LocationViewModel` or the background
controller runs. It is short (first fix or 15 s) and closes when the screen disappears. This is an
accepted divergence from the one-stream rule in parity N2.

`WorksiteRegistrationView` posts VoiceOver announcements for changes a VoiceOver user cannot see:
the capture status (capturing, looking up, or the failure), the field errors that newly appeared,
joined into one announcement because VoiceOver reads only the last of several posted together, and
the number of suggestions when there are some.

### Validation

`WorkLocation`'s throwing `init` decides whether the form is valid. `onSave()` builds a
`WorkLocation` and maps what it throws onto field errors: `WorkLocationError.blankName` onto the
name field and `.invalidGeometry` onto the location field. The view model checks only the two
things the model cannot see: that coordinates were captured, and that address mode has an address.
With no coordinates it also flags a blank name, so the user sees every missing field at once. Do
not add a second copy of the model's rules to the view model
([coding-guidelines.md](../coding-guidelines.md#errors)).

---

## Geocoding and the iOS 26 split

`AddressGeocoder` has two calls, `geocode(_:)` and `reverseGeocode(latitude:longitude:)`. Both
throw only `AddressLookupError` (`noResult`, `network`, `cancelled`). A blank query throws
`noResult` without a lookup.

`PlatformAddressGeocoder` uses `MKGeocodingRequest` and `MKReverseGeocodingRequest` on iOS 26 and
later, and `CLGeocoder` on iOS 17 to 25. `CLGeocoder` is deprecated in the iOS 26 SDK, and warnings
fail the build, so it appears only inside the `if #available(iOS 26, *)` else branch.
`scripts/validate.sh` picks the newest installed iOS runtime, which is iOS 26 under the required
Xcode, so the `CLGeocoder` branch never runs in the gate.

`CancellableLookup.run` wraps each callback-based request (both geocoder paths and
`MapKitAddressAutocomplete.resolve`) as an async call. Cancelling the calling task cancels the
platform request, and the result is delivered exactly once even if the platform never calls back
after a cancel.

Reverse geocoding is a network lookup, so it runs only when
`PrivacySettingsStore.currentReverseGeocodeEnabled` is true (W6). The view model reads it at
capture time, not at construction. A failed reverse lookup is not an error: the worksite keeps its
coordinates with no address. `DefaultPrivacySettingsStore` stores the flag through `SecureStore`
under `privacy_settings`, defaulting to `true` as on Android. Its re-seed rule after a locked
launch is in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting).
The settings screen's toggle (S2) writes the flag, and the next capture reads it.

---

## Autocomplete and its bias

`MapKitAddressAutocomplete` wraps `MKLocalSearchCompleter` with result types `.address` and
`.pointOfInterest`. A query shorter than `minimumQueryLength` (3 characters after trimming) clears
the suggestions without searching. A longer one is debounced by `defaultDebounce` (250 ms), and only
the top 3 results are published. A lookup failure publishes an empty list and is logged, because
the user can still type a full address and use Find Address.

The bias is an `AddressSearchBias` circle of 25 km (`defaultRadiusMeters`) around a known
position:

1. The latest fix in `LocationStateRepository`, from whichever producer runs.
2. Otherwise a one-shot fix that `WorksiteRegistrationViewModel` takes once, on the first query of
   3 or more characters, when access is granted and no fix is known. The first registration has no
   active worksite, so no producer runs and this is the usual path. Later queries reuse it.
3. Otherwise no bias.

The one-shot fix uses the same first-fix stream and 15 s timeout as current-location capture. It
is cancelled on a mode change and when the screen disappears. A mode change that cancels it before
it cached a fix also resets `biasRequested`, so the next query asks for the fix again.

---

## Testing the worksite screens

Unit tests drive both view models with fakes: `FakeAddressGeocoder`, `FakeAddressAutocomplete`,
`FakePrivacySettingsStore`, `FakeLocationTracker`, `FakeLocationPermissionRepository`,
`FakeLocationStateRepository`, `FakeAttendanceRepository`, and a `DefaultWorkLocationRepository`
over `InMemorySecureStore`. `WorksiteRegistrationViewModel` takes `makeId`, `sleep`, and
`captureTimeout` parameters, so a test fixes the id and decides whether the timeout fires without
waiting.

UI tests launch with `UITestSupport.launch` and script the graph with launch arguments, described
in [testing.md](../playbooks/testing.md#ui-tests). The ones this feature uses:

| Argument | Effect here |
| --- | --- |
| `-uiTestingWorksite 1` or `2` | seeds Test HQ (active) and, with `2`, Test Annex, both at 37.7749, -122.4194. With the default fix the user arrives at Test HQ at launch and is clocked in automatically, so the list and switch tests launch with `withFix: false` and drive the clock by hand |
| `-uiTestingLocation 37.7749,-122.4194` | every location stream yields that fix, so a current-location capture succeeds at once. `UITestSupport.launch` passes it unless `withFix: false` |
| `-uiTestingAccess none` | the form starts in address mode |

`UITestAddressGeocoder` resolves any non-blank address to the fixed point, except a query
containing "nowhere", which finds nothing, and reverse-geocodes every point to "100 Test Street".
`UITestAddressAutocomplete` publishes one suggestion, "Test Plaza", for any query of 3 or more
characters.

The tests find the registration form's mode picker by its identifier, `worksite.registration.mode`
(`app.segmentedControls[ID.modePicker]`), and tap its second segment for address mode, so they do
not depend on the segment's visible text. The switch and remove alerts' buttons are queried by
identifier too (`app.alerts.buttons[ID.switchConfirm]`).

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/UI/WorksitesViewModelTests.swift` | the list and active marker, set active, remove asking first, cancelling it, an unknown id asking nothing, confirming it and the fallback, the switch confirmation and its "Clocked out at X" notification, its cancellation, and when a pending switch is dropped, release of the view model |
| `EmployeeAttendanceTests/UI/WorksiteRegistrationViewModelTests.swift` | the starting mode, capture with its single stream, timeout, and failure, the reverse-geocode setting, find address, lookup errors, stale and cancelled results, the autocomplete bias and one-shot fix (including one cancelled by a mode change and asked for again), suggestions, save and validation, cancellation on disappear, release |
| `EmployeeAttendanceTests/Location/Registration/AddressLookupTests.swift` | address line formatting, error mapping, blank queries, the bias region, the 3-character minimum, `clear()`, unknown suggestions, no leak with a pending search |
| `EmployeeAttendanceTests/Location/Registration/CancellableLookupTests.swift` | exactly-once delivery, failures, cancellation before and during a lookup, a callback after cancel |
| `EmployeeAttendanceTests/Settings/PrivacySettingsStoreTests.swift` | the default, persistence, `clearAll()`, the degraded and re-seed paths |
| `EmployeeAttendanceUITests/WorksitesUITests.swift` | the empty list, the active marker and set active, remove after confirming, cancelling a removal, the switch confirmation and its cancellation, registering by suggestion, by find address, and by current location, an address that is not found, starting in address mode without access, the empty-form errors |

---

## What the simulator cannot verify

A green `scripts/validate.sh` does not cover these. Check them by hand before calling a change to
them validated.

| Behavior | Why automation misses it |
| --- | --- |
| Map rendering on the detail screen (`WorkLocationMapView`) | UI tests check only that the map element exists. No screenshot tool is chosen |
| Real geocoding, reverse geocoding, and autocomplete results | every test uses `FakeAddressGeocoder`, `FakeAddressAutocomplete`, or the UI-test seams. `PlatformAddressGeocoder` and `MapKitAddressAutocomplete` are tested only for formatting, error mapping, and the paths that need no network |
| A current-location capture from a real fix, and its accuracy | UI tests use the fixed `-uiTestingLocation` fix |
| The `CLGeocoder` fallback for iOS 17 to 25 | the gate runs on an iOS 26 simulator, where the MapKit branch is taken. Test it on an iOS 17 or 18 simulator runtime or device |

---

## Known issues and follow-ups

| Id | Severity | Issue | Fix |
| --- | --- | --- | --- |
| W8 | Divergence, undecided | Re-registering an existing id replaces it in place, where Android moves it to the end of the list, so after a re-registration the two platforms can fall back to a different worksite ([parity W8](../architecture/android-parity.md#worksites-registration-and-management)) | decide whether to match Android or keep the iOS behavior |
| N11 | Open | Instruments Leaks and the Memory Graph Debugger have not been run on these screens. The leak checks are weak-reference release tests in the unit suites | run the [leak checks](../playbooks/testing.md#leak-checks) on the list and the form |
| Appearance | Open | Component appearance and the previews are unverified by automation | decide the screenshot tool ([testing.md](../playbooks/testing.md#open-decision-screenshot-tests)) |

The light-mode `Theme.Palette.accentText` contrast check, which also covers the Set Active button
here, is tracked in [location-permissions.md](location-permissions.md#known-issues-and-follow-ups).

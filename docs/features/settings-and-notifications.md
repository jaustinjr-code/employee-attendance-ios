# Auto Clock, Clock Notifications, and Settings

Auto clock turns each arrival at or departure from a registered worksite into an attendance record,
with the visibility the user chose: silent, a notification with Undo, or a notification that asks
for confirmation first. The settings screen holds that choice, the reverse-geocode privacy toggle,
"Delete all data", and the Legal section. This delivers parity rows A2 (the Undo action), A3, A4,
A5 (diverges), A6, S1, S2, S3, and the notification half of W2 and N4. The Legal section (S4) is
described in [legal.md](legal.md). The proximity events it consumes come from
[location-tracking.md](location-tracking.md), and the worksite switch notification is described in
[worksites.md](worksites.md#confirming-a-switch-while-clocked-in).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `Settings/ClockNotificationPreference.swift` | `silent`, `notifyUndo` (the default), `confirm`. The raw values are persisted |
| `Settings/ClockNotificationSettingsStore.swift` | `ClockNotificationSettingsStore` and `DefaultClockNotificationSettingsStore`, key `clock_notification_settings`, over `DegradedSetting` |
| `Settings/PrivacySettingsStore.swift` | `PrivacySettingsStore`, `PrivacySettingsDefaults`, and `DefaultPrivacySettingsStore`, key `privacy_settings`, over `DegradedSetting` |
| `Settings/AppDataEraser.swift` | `AppDataEraser` and `DefaultAppDataEraser` (S3), `EraseGeneration`, and `CacheCleaner` with `SystemCacheCleaner` |
| `Storage/DegradedSetting.swift` | one persisted setting with a default, stored as `{"schemaVersion": 1, "value": ...}` ([ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting)) |
| `Attendance/ClockNotificationStrategy.swift` | maps a preference to "record now or not" and "which notification", as a value |
| `Attendance/AttendanceAutoClockController.swift` | the launch task that records each `ProximityEvent` and queues its notification |
| `Attendance/ClockNotifier.swift` | `ClockNotifier` and `UserNotificationClockNotifier`, plus `ClockNotificationPayload`, `ClockNotificationRequest`, `ClockNotificationIdentifiers`, and `ClockNotificationCatalog` |
| `Attendance/ClockNotificationContent.swift` | every notification string |
| `Attendance/ClockActionHandler.swift` | `ClockActionHandler` (Undo and Confirm) and `ClockNotificationDelegate`, the `UNUserNotificationCenterDelegate` |
| `UI/Settings/SettingsView.swift`, `SettingsContentView.swift` | container (announcement, authorization refresh) and stateless body |
| `UI/Settings/SettingsViewModel.swift`, `SettingsUiState.swift` | settings state, the two-step delete |
| `UI/Settings/ClockNotificationPreference+Presentation.swift` | each preference's title, explanation, and accessibility identifier |
| `App/UITestAddressSeams.swift` | `UITestClockNotifier`, which posts nothing, and `UITestCacheCleaner`, which removes nothing |

`DefaultAppContainer` builds the controller, the delegate, and the reseeder as `private lazy var`s,
and exposes `clockNotificationSettingsStore`, `clockNotifier`, `notificationAuthorizer`,
`appDataEraser`, and `installNotificationHandling()` on `AppContainer`
([overview.md section 4](../architecture/overview.md#4-dependency-injection)).

---

## Choosing what auto clock does

`AttendanceAutoClockController` reads `ClockNotificationSettingsStore.currentPreference` on every
event and maps it with `ClockNotificationStrategy.forPreference(_:)`. A change in Settings applies to
the next event with no restart. Arriving and leaving behave the same.

| Preference | Settings label | Records at the event | Notification |
| --- | --- | --- | --- |
| `silent` | Clock in silently | yes | none |
| `notifyUndo` (default) | Notify me (with undo) | yes, then posts | "Clocked in at X" or "Clocked out at X", with Undo |
| `confirm` | Ask me to confirm | no | "Arrived at X. Clock in?" or "Left X. Clock out?", with Confirm and Dismiss. Nothing is recorded until Confirm is tapped |

With `confirm` and notifications turned off, no clock event is recorded at all, because there is no
card to confirm. The settings screen says so under the Ask me to confirm row.

---

## How auto clock runs

```mermaid
sequenceDiagram
    participant GER as GeofenceEventRelay
    participant PR as ProximityRepository
    participant AAC as AttendanceAutoClockController
    participant WLR as WorkLocationRepository
    participant CNS as ClockNotificationSettingsStore
    participant AR as AttendanceRepository
    participant CN as ClockNotifier
    GER->>PR: onGeofenceTransition(targetId:state:)
    PR-->>AAC: ProximityEvent (arrived or departed)
    AAC->>WLR: currentWorkLocations (resolve targetId)
    AAC->>CNS: currentPreference
    AAC->>AR: recordClockIn or recordClockOut, source auto
    AAC-)CN: post(ClockNotificationRequest), queued
```

The diagram shows a region event. A fix from `LocationFeatureCoordinator`'s proximity pipeline
reaches `ProximityRepository.onLocation(_:target:)` and produces the same events. It also leaves
out the `confirm` path, which posts and records nothing.

The rules, each covered by `AttendanceAutoClockControllerTests`:

- An event whose target id is not a registered worksite is ignored and logged. A registered
  worksite that is not the active one is still recorded.
- There is no duplicate filter, as on Android. `ProximityRepository` already emits only on a state
  change.
- Everything from the preference read to the record is synchronous, so nothing interleaves. The
  timestamp comes from the container's `now`.
- The post is queued in order on the controller's own `BestEffortMirror`, so a slow or failing post
  never delays or loses the record.
- The queued post captures `EraseGeneration.current` and checks it again before posting. If Delete
  All Data ran in between, the post is dropped, so no notification arrives about erased data. The
  controller and `DefaultAppDataEraser` share one `EraseGeneration`, a private property of
  `DefaultAppContainer` that neither initializer defaults.
- The controller posts but never requests authorization.

### After a relaunch with no scene

A region exit can relaunch a terminated app in the background. `AppDelegate` then runs, in order,
`installNotificationHandling()`, `makeAppStartup()` (which builds `ProtectedDataReseeder`), and
`AppStartup.run()`. `run()` calls `prepare()` on both launch tasks, so the controller subscribes to
`ProximityRepository.events` before `GeofenceEventRelay` starts. The relay opens the monitor, the
exit becomes `departed`, and the controller records the clock-out with no scene. If the preference posts, the card is queued
as usual. The rule is in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on), and
`AppGraphStartupPlacementTests` covers it through the real container.

### After a locked launch

When the relaunch happens before the first unlock after boot, every store is unreadable. The exit
moves proximity from `unknown` to `outside` with no event, so nothing is recorded yet. At the first
unlock `ProtectedDataReseeder` re-seeds the worksites, the clock settings, attendance, the
permission state, and the privacy settings, then proximity last. Proximity's re-seed emits the
missed `departed`, and the controller records the clock-out with the worksite resolved and the
stored preference applied. The order and its reason are in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on) and
[location-tracking.md](location-tracking.md#recovering-after-a-locked-launch).

---

## Notification categories and actions

`UserNotificationClockNotifier.registerCategories()` registers three categories. The identifiers
live in `ClockNotificationIdentifiers` and appear in notifications that outlive the process, so
they never change.

| Category | Used for | Actions |
| --- | --- | --- |
| `clock.category.undo` | `.recorded(withUndo: true)`, the `notifyUndo` card | Undo (`clock.action.undo`) |
| `clock.category.confirm` | `.confirm`, the `confirm` card | Confirm (`clock.action.confirm`), Dismiss (`clock.action.dismiss`) |
| `clock.category.recorded` | `.recorded(withUndo: false)`, the W2 switch card | none |

Undo and Confirm carry `.authenticationRequired`, because they change the attendance record: on a
locked device iOS asks the user to unlock first. Dismiss does not. Every category sets
`hiddenPreviewsBodyPlaceholder` to `ClockNotificationContent.hiddenPreviewPlaceholder` ("Attendance
update"), so with previews hidden on the lock screen the worksite name stays private. The privacy
policy states both ([legal.md](legal.md#keeping-the-privacy-policy-true)).

Each request's identifier is `clock.<type>.<locationId>`, so a later card for the same worksite and
type replaces the earlier one. The thread identifier is the worksite id. The default interruption
level is kept, because time-sensitive needs an entitlement. While the app is in the foreground,
`ClockNotificationDelegate` shows the card as a banner and in the list.

The notifier never requests authorization. The permission flow asks for it with the first location
request (P7, [location-permissions.md](location-permissions.md#what-a-tap-does)). `post(_:)` reads
the authorization status, and when it is not `authorized`, `provisional`, or `ephemeral` it logs and
returns. A post that fails is logged too. The record is unaffected in both cases (N4).

The payload travels in `userInfo` as `ClockNotificationPayload`: the worksite id, the type, the
event timestamp, and the source. A payload with a missing, mistyped, blank, or non-finite field
reads as `nil`.

The strings are in `ClockNotificationContent.swift` and `Localizable.xcstrings`, and `%@` is the
worksite name:

| Key | English |
| --- | --- |
| `attendance.notification.clockedIn.title` | Clocked in at %@ |
| `attendance.notification.clockedOut.title` | Clocked out at %@ |
| `attendance.notification.confirmIn.title` | Arrived at %@. Clock in? |
| `attendance.notification.confirmOut.title` | Left %@. Clock out? |
| `attendance.notification.action.undo` | Undo |
| `attendance.notification.action.confirm` | Confirm |
| `attendance.notification.action.dismiss` | Dismiss |
| `attendance.notification.hiddenPreview` | Attendance update |

The worksite name is personal data. It appears in the notification the user asked for, and is
logged only with `privacy: .private`.

---

## What an action tap does

```mermaid
sequenceDiagram
    participant UNC as UNUserNotificationCenter
    participant CND as ClockNotificationDelegate
    participant CAH as ClockActionHandler
    participant AR as AttendanceRepository
    participant WLR as WorkLocationRepository
    UNC->>CND: didReceive response (off the main actor)
    CND->>CND: ClockNotificationPayload(userInfo:)
    CND->>CAH: handle(actionIdentifier:payload:) on the main actor
    CAH->>AR: Undo: currentAttendance, then undoLast(locationId:)
    CAH->>WLR: Confirm: currentWorkLocations
    CAH->>AR: Confirm: recordClockIn or recordClockOut at now, source auto
```

`ClockNotificationDelegate` is `nonisolated` because the system calls it off the main actor. It
builds the `Sendable` payload and awaits the main-actor handler. `ClockActionHandler` has no
`UserNotifications` types in its interface, so it is unit-tested directly.

| Action | Effect |
| --- | --- |
| Undo | `undoLast(locationId:)`, only when the worksite's `latestEvent` has the payload's type and a timestamp within 2 ms (`timestampToleranceSeconds`) of the payload's. Otherwise a logged no-op |
| Confirm | records the payload's type for the worksite at the tap time, with source `auto`, as Android does. A logged no-op when the worksite no longer exists |
| Dismiss, the default tap, any other identifier | nothing |
| Any action with a missing or malformed payload | nothing, logged |

The 2 ms tolerance exists because events are stored to the millisecond, so a reloaded event can
differ from the payload by that much. The Undo check and the removed-worksite check are deliberate
improvements over Android, which undoes and confirms unconditionally. Without the Undo check, a user
who clocked by hand after the notification would undo that newer event. These two checks are why
parity A5 is marked Diverges.

### Installing the delegate at launch

`AppDelegate` calls `installNotificationHandling()` in
`application(_:didFinishLaunchingWithOptions:)`, after the hosted-unit-test guard and before
`makeAppStartup()`. It sets the delegate and registers the categories, and requests nothing. The
delegate must be set before launching finishes, or a tap that launches a terminated app is not
delivered. The rule is in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on). The
center holds its delegate weakly, so `DefaultAppContainer` keeps `clockNotificationDelegate` for the
process. Under `-uiTesting` the same call installs the real delegate over `UITestClockNotifier`.

---

## The settings screen

The settings button pushes `Route.settings`, and `RootView` builds `SettingsViewModel` through
`LazyViewModelHost`. `SettingsView` passes `SettingsUiState` and closures to `SettingsContentView`.
The stores are the source of truth, so a change in either section applies at once to the code that
reads it.

| Section | Control | Identifier | Effect |
| --- | --- | --- | --- |
| Auto clock-in behavior (S1) | one row per preference | `settings.preference.silent`, `settings.preference.notifyUndo`, `settings.preference.confirm` | `onPreferenceSelected(_:)` writes `ClockNotificationSettingsStore`. The selected row shows a filled dot and carries the selected trait, so selection is never color alone |
| Auto clock-in behavior | a note under the confirm row | `settings.confirmNeedsNotificationsNote` | shown while notifications are not authorized |
| Privacy (S2) | Look up address from location | `settings.reverseGeocodeToggle` | `onReverseGeocodeChanged(_:)` writes `PrivacySettingsStore`. The next capture on the registration form reads it ([worksites.md](worksites.md#geocoding-and-the-ios-26-split)) |
| Your data (S3) | Delete All Data | `settings.deleteAll` | asks for confirmation, see the next section |
| Legal (S4) | one row per `LegalDocument` | `settings.legal.privacy-policy`, `settings.legal.support` | pushes `Route.legalDocument(id:)` through `onOpenLegalDocument` ([legal.md](legal.md#settings-rows)) |
| Legal | Contact Support | `settings.contactSupport` | opens `SupportContact.mailtoURL` in the mail app. Hidden when the URL is `nil` |

The note reads `NotificationAuthorizer.isAuthorized()`, which is read-only. `SettingsView` calls
`refreshNotificationAuthorization()` when it appears and whenever the scene becomes active, so a
change made in the system Settings app shows on return. `notificationsAuthorized` starts `true`, so
the note does not flash before the first read.

---

## Deleting all data

Delete All Data takes two taps. `onDeleteTapped()` shows an alert with Cancel
(`settings.deleteCancel`) and Delete All Data (`settings.deleteConfirm`), and erases nothing.
`onDeleteConfirmed()` does nothing unless that alert is showing, so it cannot run twice or without
being asked. While the eraser runs the button is disabled and the result row
(`settings.deleteResult`) reads "Deleting…". When it finishes the row reads "All data deleted",
and `SettingsView` posts the same text as a VoiceOver announcement, because at large text sizes
the row can sit below the fold. The erase runs in `deleteTask`, which is not cancelled when the
screen goes away, so a confirmed delete always completes.

`DefaultAppDataEraser.eraseAll()` runs in this order:

1. `EraseGeneration.advance()`, before anything suspends, so a clock notification already queued
   sees a stale generation and is dropped.
2. `GeofenceRegistrar.clear()`, so no region event arrives for a worksite about to vanish.
3. `ClockNotifier.removeAll()`, which removes every pending and delivered notification whose
   identifier starts with `clock.`.
4. Every store's `clearAll()`, synchronously with no suspension between them: proximity, attendance,
   worksites, the permission state, the privacy settings, the clock settings, then the latest fix.
5. `CacheCleaner.clearAll()`: `URLCache.shared` and the contents of the app's Caches directory,
   which can hold map tiles and geocoding responses.

| Store | `clearAll()` |
| --- | --- |
| `ProximityRepository` | sets `unknown` and emits no event, not even `departed`, so clearing while inside records no clock-out. Removes the entry even while degraded |
| `DefaultAttendanceRepository`, `DefaultWorkLocationRepository`, both settings stores | remove the entry and resume persisting, even while degraded |
| `DefaultLocationPermissionRepository` | clears dismissed prompts and keeps `hasRequestedAlways`, because iOS will not show the Always prompt again whatever the app deletes. While degraded it keeps the stored entry |
| `DefaultLocationStateRepository` | forgets the latest fix and leaves `TrackingStatus` to the tracking controller |

What this removes and keeps is stated in the privacy policy. A change to the list updates
`Resources/Legal/privacy_policy.md` in the same change
([legal.md](legal.md#keeping-the-privacy-policy-true)).

After the erase the settings screen shows the defaults again. With location access granted, the
home screen shows the Add Worksite chip in place of the pill, because no worksite is left.

---

## Testing auto clock and settings

Unit tests drive every class here through fakes listed in
[testing.md](../playbooks/testing.md#fakes-for-auto-clock-and-settings). Paths are relative to
`EmployeeAttendance/`.

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/Attendance/ClockNotificationStrategyTests.swift` | each preference's strategy and the default |
| `EmployeeAttendanceTests/Attendance/AttendanceAutoClockControllerTests.swift` | each preference, the preference read per event, unknown and inactive targets, no duplicate filter, cancellation, a post queued before an erase dropped and one after it posted, `prepare()` before `run()`, a relaunch with no scene, no leak |
| `EmployeeAttendanceTests/Attendance/ClockActionHandlerTests.swift` | Undo and its match rule and tolerance, Confirm at the tap time and for a removed worksite, ignored actions, malformed payloads, the payload round trip, the categories and their actions with `.authenticationRequired` and the hidden-preview placeholder, content, request identifiers, which statuses can post |
| `EmployeeAttendanceTests/UI/NotificationStringsTests.swift` | the English titles and action titles |
| `EmployeeAttendanceTests/Settings/ClockNotificationSettingsStoreTests.swift`, `EmployeeAttendanceTests/Storage/DegradedSettingTests.swift` | the default, persistence, an unknown stored value, the degraded and re-seed paths |
| `EmployeeAttendanceTests/Settings/AppDataEraserTests.swift` | everything cleared, no `departed` on erase, `hasRequestedAlways` kept, the generation advanced, `SystemCacheCleaner` emptying the cache and a temporary caches directory, idempotence, degraded stores |
| `EmployeeAttendanceTests/UI/AppContainerEraseTests.swift` | through the real container: an arrival posting when nothing is erased, and a post queued before Delete All Data dropped |
| `EmployeeAttendanceTests/UI/SettingsViewModelTests.swift` | the stored values, selection, the note and its read-only authorization check, the toggle, the two-step delete, the defaults after erase, release |
| `EmployeeAttendanceTests/Coordination/AppGraphStartupPlacementTests.swift` | the launch order and the re-seed order through the real container ([testing.md](../playbooks/testing.md#rules-for-tests-in-this-repository)) |
| `EmployeeAttendanceUITests/SettingsUITests.swift` | the default selection, choosing a preference and seeing it after reopening, the note only with `-uiTestingNotifications denied`, the toggle and its effect on a capture, cancelling and confirming Delete All Data, the Legal rows and Contact Support |
| `EmployeeAttendanceUITests/LocationHomeUITests.swift` | arriving at the worksite clocking the user in automatically |

UI tests never post a real notification. `UITestAppContainer` passes `UITestClockNotifier`, which
posts nothing, and `UITestCacheCleaner`, which removes nothing, and `-uiTestingNotifications denied` makes `UITestNotificationAuthorizer`
report notifications as off. A seeded worksite with the default fix auto clocks the user in at
launch, so tests that drive the clock button launch with `withFix: false`. Both arguments are
described in [testing.md](../playbooks/testing.md#ui-tests).

---

## What the simulator cannot verify

A green `scripts/validate.sh` does not cover these. Check them on a device before calling a change
to them validated.

| Behavior | Why automation misses it |
| --- | --- |
| Real notification delivery, the banner, and the list | every test uses `FakeClockNotifier` or `UITestClockNotifier` |
| The Undo, Confirm, and Dismiss buttons on a delivered card, including the unlock prompt for Undo and Confirm and the hidden-preview text | no UI test taps a notification, and no card is posted under `-uiTesting` |
| A tap that launches a terminated app and reaches `ClockNotificationDelegate` | no test terminates the app and taps a notification |
| A real background relaunch for a region event, recorded with no scene (A6, N3) | no test terminates and relaunches the app. The path is unit-tested through the real container |
| A real locked-boot recovery, and the departure it clocks out | the simulator has no locked-boot state. The order is unit-tested with `FakeProtectedDataSignal` |
| The appearance of the settings screen and its previews | no screenshot tool is chosen ([testing.md](../playbooks/testing.md#open-decision-screenshot-tests)) |

---

## Known issues and follow-ups

| Id | Severity | Issue | Fix |
| --- | --- | --- | --- |
| Late fix after erase | Minor | A location fix delivered between `eraseAll()` and the coordinator's next reconcile (which stops monitoring once no worksite is left) can put a latest fix back in `DefaultLocationStateRepository`. It is in memory only, and with no worksite it changes no proximity or attendance | none planned |
| N11 | Open | Instruments Leaks has not been run on the settings screen or the auto clock path. The leak checks are weak-reference release tests | run the [leak checks](../playbooks/testing.md#leak-checks) |
| Appearance | Open | Component appearance is unverified by automation | decide the screenshot tool |

The earlier erase race for a queued clock notification is closed by `EraseGeneration`. The
reseeder guard is `everyStoreRecoversAndPersistsAfterUnlock` in
`Coordination/AppGraphStartupPlacementTests.swift`. The stale comments in `ProximityStateStore` and
`AppGraphStartupPlacementTests` are corrected.

Related items tracked elsewhere:

- The light-mode `Theme.Palette.accentText` contrast check, which also covers the settings screen's
  selection and result icons and the Contact Support row, is in
  [location-permissions.md](location-permissions.md#known-issues-and-follow-ups).
- The `TrackingLaunchTask` test follow-up is in
  [location-tracking.md](location-tracking.md#known-issues-and-follow-ups).
- An in-app path back to the Always upgrade is an open option in
  [attendance-home.md](attendance-home.md#known-issues-and-follow-ups).
- W8, which is undecided and diverges, is in [worksites.md](worksites.md#known-issues-and-follow-ups).

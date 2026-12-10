# Testing and Validating a Change

You run `scripts/validate.sh` from the repository root before you propose a pull request, and you
report its actual result. CI runs the same script in `.github/workflows/ios-tests.yml`.

---

## The gate

| Layer | Command | What it proves |
| --- | --- | --- |
| Build | `scripts/validate.sh build` | compiles under Swift 6 strict concurrency with warnings as errors |
| Unit | `scripts/validate.sh unit` | `EmployeeAttendanceTests` (Swift Testing) pass in the simulator-hosted app |
| UI | `scripts/validate.sh ui` | `EmployeeAttendanceUITests` (XCUITest) pass |
| All | `scripts/validate.sh` | the three above, in order |

```bash
scripts/validate.sh
```

The script picks the first iPhone of the newest available iOS runtime. Pin one with `SIMULATOR`,
which takes a device name or a simulator UDID:

```bash
SIMULATOR="iPhone 17 Pro" scripts/validate.sh unit
```

Result bundles land in `<results>/<target>.xcresult`, and the script prints the directory as
`Results:`. The directory is chosen in this order:

| Set | Results directory |
| --- | --- |
| `RESULTS_DIR` | that directory |
| `DERIVED_DATA` only | `$DERIVED_DATA/results` |
| neither (the default run and CI) | `build/results` |

Open a bundle in Xcode to see failures, attachments, and screenshots:

```bash
open build/results/EmployeeAttendanceUITests.xcresult
```

If a layer could not run (no simulator runtime installed, for example), say which layer and why.
## Time limits and retries

`scripts/validate.sh` boots the simulator first and fails within `BOOT_TIMEOUT` seconds (default 180)
if it will not boot. Tests run with a 60 s default and 120 s hard per-test limit, and a failed test is
retried once (`-retry-tests-on-failure -test-iterations 2`); a test that only passes on retry is
flaky and should be fixed. In CI each step has its own timeout (build 15, unit 10, UI 20 minutes) inside a
35 minute job limit.

A green unit run alone does not validate a change that touches UI or Core Location.

Run the gate alone, or give every concurrent run its own simulator and its own derived data. When
two `xcodebuild` runs share one simulator, the UI layer can fail with "signal term" and a test
runner that never bootstraps, which is not a test failure. For a single run, shut every simulator
down first, then run the gate with nothing else building:

```bash
xcrun simctl shutdown all
```

```bash
scripts/validate.sh
```

When two implementers validate at once, each passes a different simulator UDID from
`xcrun simctl list devices available` and a different `DERIVED_DATA`, so neither the simulator nor
the result bundles collide:

```bash
SIMULATOR=<udid> DERIVED_DATA=build/DerivedData-impl-a scripts/validate.sh
```

---

## Which test goes where

| Work | Test | Target |
| --- | --- | --- |
| Domain model, validation, pure policy (`ProximityCalculator`, `LocationPowerPolicy`, prompt policy) | Swift Testing `@Test` | `EmployeeAttendanceTests` |
| Repository | Swift Testing with `InMemorySecureStore` and fake seams | `EmployeeAttendanceTests` |
| View model | Swift Testing, `@MainActor` suite, fake repositories | `EmployeeAttendanceTests` |
| Coordination (`LocationFeatureCoordinator`, `LocationTrackingController`, `GeofenceEventRelay`, `TrackingLaunchTask`) | Swift Testing, `@MainActor` suite, fake seams, `settle` and `quiesce` instead of sleeps | `EmployeeAttendanceTests` |
| Launch versus foreground placement of startup tasks, launch order, and re-seed order | Swift Testing over a real `DefaultAppContainer` with fake seams passed through its `make<Seam>` parameters and a `FakeForegroundGate` (`Coordination/AppGraphStartupPlacementTests.swift`) | `EmployeeAttendanceTests` |
| `StartupTask.prepare()` ordering | Swift Testing over `AppStartup` with recording tasks (`Startup/AppStartupPrepareTests.swift`) | `EmployeeAttendanceTests` |
| Notification categories, payloads, and action handling | Swift Testing over `ClockNotificationCatalog`, `ClockNotificationPayload`, and `ClockActionHandler` (`Attendance/ClockActionHandlerTests.swift`). Real delivery is checked by hand ([settings-and-notifications.md](../features/settings-and-notifications.md#what-the-simulator-cannot-verify)) | `EmployeeAttendanceTests` |
| `ProtectedFileStore` persistence and file protection attributes | Swift Testing against a temporary directory. `onDiskFileHasTheProtectionClass` runs only on a device and shows as skipped on the simulator, which does not report a protection class. The simulator-safe guard is the `writeOptions` and `directoryAttributes` constant tests | `EmployeeAttendanceTests` |
| Geocoding and autocomplete platform edges (`PlatformAddressGeocoder`, `MapKitAddressAutocomplete`) | Swift Testing for the pure helpers (`AddressLookupFormatting`, `CancellableLookup`) and the paths that need no network. Real results are checked by hand ([worksites.md](../features/worksites.md#what-the-simulator-cannot-verify)) | `EmployeeAttendanceTests` |
| A screen's behavior (what shows, what a tap does, navigation) | XCUITest through `UITestSupport.launch` | `EmployeeAttendanceUITests` |
| A screen's appearance | screenshot test, **tool not chosen yet** (see open decision below) | |
| Live content (the ticking clock) | behavior only, never a screenshot | `EmployeeAttendanceUITests` |
| Bug fix | a failing regression test first, then the fix, then revert the fix to confirm the test fails, then restore | wherever the bug lives |

Unit tests run inside the app on a simulator, so real framework behavior works: `CLLocation`
distance math, `FileManager`, `Date.FormatStyle`. This is the opposite of the Android JVM layer,
where framework calls return defaults. What does **not** work in a unit test is anything that needs
a user decision or a real OS service: location authorization, region events, notification
authorization and delivery. Put those behind a seam and fake them.

---

## Rules for tests in this repository

- Use Swift Testing (`import Testing`, `@Test`, `#expect`, `#require`) for unit tests. XCTest is
  for UI tests only.
- Mark suites that touch view models or repositories `@MainActor`.
- Fakes live in `EmployeeAttendanceTests/Fakes/` and are named `Fake<Protocol>`. Reuse an existing
  fake before writing one.
- Never sleep for time. Inject a clock (`any Clock<Duration>`) or a `now: () -> Date` closure.
  To wait for asynchronous work, use the helpers in `EmployeeAttendanceTests/Coordination/Settle.swift`.
  `settle { condition }` yields to the main actor until the condition holds and returns whether it
  did, so you write `#expect(await settle { registrar.registered?.id == "office" })`. `quiesce()`
  lets already-queued work run before you assert that something did not happen. Both are bounded
  by a yield count, never by time.
- `InMemorySecureStore`'s test hooks (`setUnavailable(_:forKey:)`, `setRawData(_:forKey:)`,
  `rawData(forKey:)`) are compiled only under `#if DEBUG`. Tests build in Debug, so they work
  there. Do not call them from app code.
- Each repository that can start degraded tests its own unreadable-store and re-seed paths in its
  own test file, using `setUnavailable(_:forKey:)` and `FakeProtectedDataSignal`. Call
  `signal.drive(store)` to put the store behind a real `ProtectedDataReseeder`, then `signal.fire()`.
  Stores no longer subscribe themselves, so firing a signal that drives nothing re-seeds nothing.
- Two regression tests in `Coordination/AppGraphStartupPlacementTests.swift` guard the auto clock
  path through the real graph. Keep them green.
  `anExitDeliveredAtTheRelaysFirstOpportunityIsClockedOutBecauseTheControllerSubscribesFirst`
  delivers an exit inside the relay's first `events()` call and expects a clock-out, which fails if
  the controller subscribes too late.
  `aDepartureRecoveredByTheReseedAfterUnlockIsClockedOutWithTheStoredPreference` locks the
  worksite, proximity, and clock settings keys, commits an exit, unlocks, fires the signal, and
  expects a clock-out handled with the stored Silent preference, which fails if proximity re-seeds
  before the worksites or the clock settings.
- The same file guards the reseeder list and the launch-time tracking rule.
  `everyStoreRecoversAndPersistsAfterUnlock` marks every key unreadable, fires the signal, writes
  every store through the real graph, and expects every key on disk, which fails if a store that
  can degrade is missing from `protectedDataReseeder`.
  `significantChangeMonitoringStartsAtLaunchWithTheGateNeverReleased` and the degraded-store tests
  check `TrackingLaunchTask`. Two of those wait with `quiesce()` rather than a condition, a known
  issue ([location-tracking.md](../features/location-tracking.md#known-issues-and-follow-ups)).
  `aNotificationQueuedBeforeDeleteAllDataIsNeverPosted` checks the shared `EraseGeneration`.
- `Startup/AppStartupPrepareTests.swift` checks that `AppStartup` prepares every launch task before
  any runs, prepares foreground tasks when the gate releases and before they run, and still runs a
  task with no `prepare()`.
- Two concurrency tests guard `ProximityRepository`: concurrent identical transitions settle on
  that state, and interleaved transitions never corrupt state. Keep them green.
- `ProximityRepository` has a relaunch test: seed `inside` in the store, construct the repository,
  deliver `outside`, expect `departed`. Do not delete it.

### Fakes for location tracking

| Fake | Path under `EmployeeAttendanceTests/` | Lets a test |
| --- | --- | --- |
| `FakeLocationTracker` | `Fakes/` | push fixes with `emit(_:)`, end a stream with `finish()`, and read `requestedConfigs`, `openStreamCount`, and `maxOpenStreamCount` |
| `FakeSignificantLocationMonitor` | `Fakes/` | deliver a fix with `deliver(_:)` (only while running), model an unsupported device with `canStart = false`, and read `isRunning`, `startCalls`, and `stopCalls` |
| `FakeLocationStateRepository` | `Fakes/` | record published fixes and status changes |
| `FakeForegroundLocationCollector` | `Fakes/` | stand in for the collector in `LocationViewModelTests`, and read `startCount`, `stopCount`, and `isCollecting` |
| `FakeProtectedDataSignal` | `Fakes/` | put stores behind a real `ProtectedDataReseeder` with `drive(_:)`, trigger the re-seed with `fire()`, and read `activeSubscriptionCount` (one while a reseeder is driven) |
| `FakeProximityStateStore` | `Fakes/` | seed `state` and `targetId`, offer a `recoverable` value to the re-seed, read `saveCount`, and set `isDegraded` before building the repository |
| `FakeGeofenceRegistrar` | `Fakes/` | record `register` and `clear` calls, emit transitions, fail with `registerError`, and park a registration with `suspendsRegister` and `releaseRegister()` |
| `FakeProximityUpdater` | `Fakes/` | record `onLocation(_:target:)` and `reset()` calls |

### Fakes for worksites and settings

| Fake | Lets a test |
| --- | --- |
| `FakeAddressGeocoder` | answer from `points` (by trimmed query) and `addresses` (by `key(latitude:longitude:)`), fail every call with `failure`, and read `geocodeQueries` and `reverseRequests` |
| `FakeAddressAutocomplete` | publish suggestions with `emit(_:)`, resolve from `points` or fail with `resolveFailure`, toggle `isEnabled`, and read `queries` (with their bias), `clearCount`, and `resolved` |
| `FakePrivacySettingsStore` | start with a chosen `reverseGeocodeEnabled`, and read `clearAllCount` |

All three live in `Fakes/`.

### Fakes for auto clock and settings

| Fake | Lets a test |
| --- | --- |
| `FakeClockNotifier` | read `posted` requests, `registerCategoriesCount`, and `removeAllCount` |
| `FakeCacheCleaner` | read `clearCount`, so a test never deletes the host app's real caches |
| `FakeLegalDocumentSource` | answer from a dictionary keyed by document id, and throw `unavailable` for any other document |
| `FakeClockNotificationSettingsStore` | start with a chosen preference, change it between events with `setPreference(_:)`, and read `clearAllCount` |
| `FakeAppDataEraser` | read `eraseCount` |
| `FakeNotificationAuthorizer` | set `authorized` (what `isAuthorized()` returns) and `grantsOnRequest`, and read `requestCount` to check that nothing requested authorization |

All six live in `Fakes/`.

---

## UI tests

UI tests launch the app with `-uiTesting`. `AppDelegate` then builds `UITestAppContainer`, which
wires the production graph over an `InMemorySecureStore`, so every launch starts empty unless a
launch argument seeds it. Launch through `UITestSupport.launch` in
`EmployeeAttendanceUITests/UITestSupport.swift`. It always passes `-uiTesting`, the access level,
and an English, US locale (`-AppleLanguages (en)`, `-AppleLocale en_US`), because the tests assert
English labels and US units. Its parameters add the other arguments:

```swift
let app = UITestSupport.launch(worksites: 2)
```

```swift
return UITestSupport.launch(access: access, worksites: worksites, withFix: false)
```

| Argument | `UITestSupport.launch` parameter | Effect |
| --- | --- | --- |
| `-uiTesting` | always passed | builds `UITestAppContainer` over an in-memory store. Startup runs the production launch and foreground tasks over the UI-test seams |
| `-uiTestingAccess <none\|whenInUse\|always\|denied>` | `access`, default `"always"` | sets the authorization `UITestLocationAuthorizer` starts with. The app defaults to `always` when absent, so a test that is not about permission never meets a rationale dialog. `denied` ignores requests, as iOS does |
| `-uiTestingLocation <lat>,<lon>` | `withFix`, default `true`, passes `37.7749,-122.4194` | every location stream yields that one fix as soon as it opens, then stays open |
| `-uiTestingWorksite <1\|2>` | `worksites`, default `0` (omitted) | seeds Test HQ (active) and, with `2`, Test Annex, both at the fixed fix |
| `-uiTestingAttendance autoClockOut` | `attendance`, default `nil` | seeds an automatic clock-in an hour before launch and an automatic clock-out 30 minutes after it, for the active worksite or the general timeclock |
| `-uiTestingNotifications denied` | `notificationsDenied`, default `false` | `UITestNotificationAuthorizer` reports notifications as not authorized, so the settings screen shows the note under "Ask me to confirm" |
| `-uiTestingIntro` | `intro`, default `false` | plays the launch intro, which `-uiTesting` otherwise skips. The overlay holds its finished frame for 5 s and is exposed to accessibility as `intro.overlay` ([brand-and-launch.md](../features/brand-and-launch.md#the-launch-intro)) |

A seeded worksite plus the default fix auto clocks the user in at launch. The fix sits on the
worksite's center, so the first fix is an arrival, and `AttendanceAutoClockController` records a
clock-in with the default `notifyUndo` preference. A test that drives the clock button by hand
launches with `withFix: false`, as `WorksitesUITests` and the manual clock-out tests in
`LocationHomeUITests` do.

`App/UITestLaunchOptions.swift` parses every argument except `-uiTesting` and `-uiTestingIntro`
(which `IntroPolicy.Context.current` in `App/IntroContext.swift` reads), through
`UITestLaunchOptions.value(after:in:)`, into `UITestAccess`, `UITestFix`, `UITestWorksiteSeed`, and
`UITestAttendanceSeed`. `UITestAppContainer`'s initializer reads them as default parameter values.
Add a new argument there, document it in the table in that file's doc comment, and add a parameter
to `UITestSupport.launch`.

The fake authorizers (`UITestLocationAuthorizer`, `UITestNotificationAuthorizer`, in
`App/UITestAuthorizers.swift`) answer a request synchronously the way a user who taps Allow would,
so no system prompt ever appears. `LocationPermissionUITests` is the reference for permission
flows.

The location seams are UI-test fakes too, in `App/UITestLocationSeams.swift`:
`UITestLocationTracker`, `UITestSignificantLocationMonitor`, `UITestGeofenceRegistrar`, and
`UITestProtectedDataSignal`. They never deliver a region event or a signal, so a UI run never opens
a `CLMonitor` or starts a Core Location service. `UITestLocationTracker` and
`UITestSignificantLocationMonitor` deliver a fix only under `-uiTestingLocation`: the monitor
delivers the one fixed fix right after `start()`, so the Always producer is deterministic too.
`App/UITestAddressSeams.swift` holds `UITestAddressGeocoder` and `UITestAddressAutocomplete`, which
answer from fixed values and never touch the network
([worksites.md](../features/worksites.md#testing-the-worksite-screens)), `UITestClockNotifier`,
which posts nothing, so no notification reaches the system, and `UITestCacheCleaner`, which removes
nothing, so Delete All Data never empties the simulator app's real Caches directory.
`legalDocumentSource` is not faked: UI tests read the real bundled documents.
`UITestAppContainer.makeAppStartup()` forwards to the production one, so `GeofenceEventRelay`
starts at launch and `LocationFeatureCoordinator` starts once the app is active, with production
placement. The same goes for `AttendanceAutoClockController` and for
`installNotificationHandling()`, which installs the real `ClockNotificationDelegate`. A UI test that
needs a region event changes these fakes first. No UI test can tap a notification action.

| Suite | Reference for |
| --- | --- |
| `AttendanceHomeUITests` | the home screen and clock button |
| `IntroUITests` | the intro absent by default, playing under `-uiTestingIntro`, and a tap skipping it |
| `LocationPermissionUITests` | permission sheets and the setup chip |
| `LocationHomeUITests` | the location control, the pill, and the detail screen |
| `WorksitesUITests` | the worksite list, the remove and switch alerts, and registration |
| `SettingsUITests` | the preference picker, the notifications note, the reverse-geocode toggle, delete all data, and the Legal section |

Query elements by accessibility identifier (`attendance.clockButton`), never by visible text,
because text is localized. Identifiers are defined once in `AccessibilityID.swift` in the app
target and mirrored as string literals in the UI tests.

---

## Simulating location by hand

```bash
xcrun simctl location booted set 37.7749,-122.4194
```

```bash
xcrun simctl location booted clear
```

Grant permissions without the dialog:

```bash
xcrun simctl privacy booted grant location-always jaustinjr.EmployeeAttendance
```

Region events on the simulator fire from simulated location changes but can lag by tens of
seconds. Test region-driven auto clock on a device before you call it validated.

---

## Leak checks

After a change that holds a closure, task, delegate, or observer across a view lifetime:

1. Run the app from Xcode and exercise the flow twice (open and close the screen).
2. Open the Memory Graph Debugger and filter for the view model and repository types. A view
   model that outlives its screen is a leak.
3. For a background flow, profile with Instruments, Leaks template.

Report what you checked. "No leaks" without naming the flow is not a result.

---

## Open decision: screenshot tests

The Android app keeps golden images for components whose appearance carries meaning (the setup
chip variants, the pill, the detail screen). iOS has no screenshot tool yet. Options:

- `ImageRenderer` in a unit test with a small in-house comparator (no dependency).
- `swift-snapshot-testing` (a third-party package, needs approval per ADR 0004).

<!-- TODO(developer): choose the screenshot approach and record it as the next ADR (0006 or later). -->

Until this is decided, do not add a screenshot test, and say in the pull request that the
appearance of new components is unverified by automation.

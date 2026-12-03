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

The script picks the newest available iPhone simulator. Pin one with `SIMULATOR`:

```bash
SIMULATOR="iPhone 17 Pro" scripts/validate.sh unit
```

Result bundles land in `build/results/<target>.xcresult`. Open one in Xcode to see failures,
attachments, and screenshots:

```bash
open build/results/EmployeeAttendanceUITests.xcresult
```

If a layer could not run (no simulator runtime installed, for example), say which layer and why.
A green unit run alone does not validate a change that touches UI or Core Location.

---

## Which test goes where

| Work | Test | Target |
| --- | --- | --- |
| Domain model, validation, pure policy (`ProximityCalculator`, `LocationPowerPolicy`, prompt policy) | Swift Testing `@Test` | `EmployeeAttendanceTests` |
| Repository | Swift Testing with `InMemorySecureStore` and fake seams | `EmployeeAttendanceTests` |
| View model | Swift Testing, `@MainActor` suite, fake repositories | `EmployeeAttendanceTests` |
| `ProtectedFileStore` persistence and file protection attributes | Swift Testing against a temporary directory. `onDiskFileHasTheProtectionClass` runs only on a device and shows as skipped on the simulator, which does not report a protection class. The simulator-safe guard is the `writeOptions` and `directoryAttributes` constant tests | `EmployeeAttendanceTests` |
| A screen's behavior (what shows, what a tap does, navigation) | XCUITest with `-uiTesting` | `EmployeeAttendanceUITests` |
| A screen's appearance | screenshot test, **tool not chosen yet** (see open decision below) | |
| Live content (the ticking clock) | behavior only, never a screenshot | `EmployeeAttendanceUITests` |
| Bug fix | a failing regression test first, then the fix, then revert the fix to confirm the test fails, then restore | wherever the bug lives |

Unit tests run inside the app on a simulator, so real framework behavior works: `CLLocation`
distance math, `FileManager`, `Date.FormatStyle`. This is the opposite of the Android JVM layer,
where framework calls return defaults. What does **not** work in a unit test is anything that needs
a user decision or a real OS service: location authorization, region events, notification
authorization. Put those behind a seam and fake them.

---

## Rules for tests in this repository

- Use Swift Testing (`import Testing`, `@Test`, `#expect`, `#require`) for unit tests. XCTest is
  for UI tests only.
- Mark suites that touch view models or repositories `@MainActor`.
- Fakes live in `EmployeeAttendanceTests/Fakes/` and are named `Fake<Protocol>`. Reuse an existing
  fake before writing one.
- Never sleep for time. Inject a clock (`any Clock<Duration>`) or a `now: () -> Date` closure.
- Two concurrency tests guard `ProximityRepository`: concurrent identical transitions settle on
  that state, and interleaved transitions never corrupt state. Keep them green.
- `ProximityRepository` has a relaunch test: seed `inside` in the store, construct the repository,
  deliver `outside`, expect `departed`. Do not delete it.

---

## UI tests

UI tests launch the app with `-uiTesting`. `AppDelegate` then builds `UITestAppContainer`, which
wires the production graph over an `InMemorySecureStore`, so every launch starts with no worksites
and no attendance. `AttendanceHomeUITests` is the reference suite.

```swift
let app = XCUIApplication()
app.launchArguments = ["-uiTesting"]
app.launch()
```

| Argument | Effect | Status |
| --- | --- | --- |
| `-uiTesting` | builds `UITestAppContainer` over an in-memory store, with no startup tasks | Built |
| `-uiTestingAccess <none\|whenInUse\|always\|denied>` | sets the authorization `UITestLocationAuthorizer` starts with. Defaults to `always` when absent, so a test that is not about permission never meets a rationale dialog. `denied` ignores requests, as iOS does | Built |

`UITestAppContainer` reads `-uiTestingAccess` through `UITestAccess.fromLaunchArguments()` and
passes `UITestLocationAuthorizer` and `UITestNotificationAuthorizer` (in
`App/UITestAuthorizers.swift`) into `DefaultAppContainer`. The fake authorizer answers a request
synchronously the way a user who taps Allow would, so no system prompt ever appears.
`LocationPermissionUITests` is the reference for permission flows:

```swift
app.launchArguments = ["-uiTesting", "-uiTestingAccess", "denied"]
```

Fake location, region, and notification-delivery seams join `UITestAppContainer` the same way as
those features land.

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

<!-- TODO(developer): choose the screenshot approach and record it as ADR 0005. -->

Until this is decided, do not add a screenshot test, and say in the pull request that the
appearance of new components is unverified by automation.

# Change Impact Map

Before you edit one of the files below, read its row. It lists what else moves with it and which
invariant you can break. The four hubs carry most of the coupling. Rows describe the target design
in [overview.md](../architecture/overview.md). Keep a row in step with the code once its file
exists.

---

## The hubs

| File | Consumers | Break it and |
| --- | --- | --- |
| `Location/Proximity/ProximityRepository.swift` | `LocationFeatureCoordinator` (writes from fixes), `RegionMonitor` (writes from region events), `AttendanceAutoClockController` (reads events), `LocationViewModel`, `LocationPowerPolicy` input. Built today, it has no producer or consumer yet, only `DefaultAppContainer` and its tests | auto clock records the wrong events, or misses a departure after relaunch |
| `Location/Tracking/LocationStateRepository.swift` | background session (writes), `LocationViewModel` collector (writes), coordinator pipeline 2 (reads), registration "use current location" (reads) | two location streams run at once and battery cost doubles |
| `Location/Permission/LocationAccessLevel.swift` and `Location/Permission/LocationPermissionState.swift` | Built today: `DefaultLocationPermissionRepository`, `LocationPermissionUiState.computePrompt`, `LocationPermissionViewModel`, `LocationSetupChip` through `AttendanceContentView`, `UITestAccess`. Planned: `LocationTrackingController`, coordinator reconcile, `LocationViewModel` gating, `LocationUiState` | the wrong producer runs, or a prompt nags after denial. `LocationPermissionState.init(status:accuracy:)` is the only `CLAuthorizationStatus` mapping, so a second one drifts from it |
| `Location/Registration/WorkLocationRepository.swift` | `AttendanceViewModel` (active worksite picks the manual clock record), coordinator pipelines 1 and 2, `LocationViewModel`, `WorksitesViewModel`, `AttendanceAutoClockController` (resolves target ids) | changing the active worksite to `nil` clears regions and fires `departed`. That is intended, so a bug here looks like a clock-out. Re-registering an id replaces it in place (parity W8 `Diverges`) |

---

## Other files

| File | Also touch | Invariant |
| --- | --- | --- |
| `Location/LocationFeatureCoordinator.swift` | its tests, overview section 8 | runs behind `ForegroundGate`. A rapid input change cancels the in-flight reconcile before the next one starts |
| `Location/Geofence/RegionMonitor.swift` | `GeofenceRegistrar` fakes | reopens the `CLMonitor` by the same name at launch. Registers at most one condition |
| `Location/Proximity/ProximityCalculator.swift` | `ProximityCalculatorTests` | exit buffer 50 m by default. Hold state inside the buffer |
| `Location/Tracking/LocationPowerPolicy.swift` | `LocationPowerPolicyTests` | unknown uses high accuracy. Inside and outside step down |
| `Startup/AppStartup.swift` | `AppDelegate`, `AppStartupTests`, overview section 8 | launch tasks versus foreground tasks. Not run under unit tests. A thrown error is logged and never stops sibling tasks |
| `Startup/ForegroundGate.swift` | `AppStartup`, `FakeForegroundGate`, `AppStartupTests` | `UIApplicationForegroundGate` releases once, on the first `didBecomeActiveNotification`, or at once if the app is already active. A background relaunch never releases it |
| `Startup/AppLog.swift` | every `Logger` in the app | the subsystem string. Changing it splits the log stream in Console and in saved `log` filters |
| `Storage/SecureStore.swift` (`SecureStore`, `SecureStoreError`, `SecureStoreCoding`, `ProtectedFileStore`) | ADR 0002, `InMemorySecureStore`, `ProtectedFileStoreTests`, every repository's `init` | `completeUntilFirstUserAuthentication`, excluded from backup, atomic writes. An unreadable file throws `unavailable`, only file-not-found reads as absent. `SecureStoreCoding` sets the date format of every stored file, so changing it breaks existing data |
| `Storage/InMemorySecureStore.swift` | `UITestAppContainer`, every repository test | round-trips through JSON with `SecureStoreCoding` so decode bugs match the file store. `setUnavailable(_:forKey:)` is how tests reach the `unavailable` path |
| `Storage/BestEffortMirror.swift` | `DefaultWorkLocationRepository`, `DefaultAttendanceRepository`, their `waitForRemoteSync()` tests | runs remote operations in order and logs and swallows failures. A change here affects both repositories' remote stubs at once |
| `Location/Permission/LocationPermissionRepository.swift` (`LocationPermissionRepository`, `DefaultLocationPermissionRepository`) | `LocationPermissionViewModel`, `FakeLocationPermissionRepository`, `DefaultLocationPermissionRepositoryTests`, `SecureStore` key `location_permission` | requests only from a `request` call, never from `init`, `refresh()`, or the delegate push (overview section 8). `requiresSettings(for:)` is the single owner of the Settings-only rule, but `FakeLocationPermissionRepository` copies it, so change both until the follow-up in [location-permissions.md](../features/location-permissions.md#known-issues-and-follow-ups) lands. `requestAlways()` asks once. `clearAll()` keeps `hasRequestedAlways`. Renaming the key or the `Stored` shape loses dismissals and the asked-once fact |
| `Location/Permission/LocationPermissionPrompt.swift` (`LocationPermissionPrompt`, `LocationPermissionPromptState`) | the repository's `Stored` shape, `LocationPermissionUiState`, `LocationPermissionDialogContent` | the raw values are persisted in `location_permission`. Renaming a case drops stored dismissals |
| `Location/Permission/LocationAuthorizer.swift` and `Location/Permission/NotificationAuthorizer.swift` | `DefaultAppContainer` factories, `UITestLocationAuthorizer` and `UITestNotificationAuthorizer`, `FakeLocationAuthorizer`, `FakeNotificationAuthorizer` | an implementation never requests on its own. `onChange` is held strongly, so a handler captures its owner weakly |
| `UI/Location/LocationPermissionViewModel.swift` and `UI/Location/LocationPermissionUiState.swift` | `RootView`, `AttendanceView`, `LocationPermissionHost`, `LocationPermissionViewModelTests` | created once in `RootView`. Requests only from `onPromptConfirmed`. Copies `requiresSettings(for:)` into UI state instead of deriving it |
| `UI/Location/LocationPermissionHost.swift` | `RootView`, `LocationPermissionDialogs`, `LocationPermissionUITests` | the only caller of `UIApplication.openSettingsURLString`. Calls `onSceneBecameActive()` when `scenePhase` becomes `.active` (parity P8) |
| `UI/Location/LocationSetupChip.swift` | `AttendanceContentView`, `AccessibilityID.Location.setupChip`, `LocationPermissionUITests` | label and icon vary by access level (F5). Static text at `always`, a button otherwise |
| `App/UITestAuthorizers.swift` (`UITestAccess`, `UITestLocationAuthorizer`, `UITestNotificationAuthorizer`) | `UITestAppContainer`, `LocationPermissionUITests` | `-uiTestingAccess` defaults to `always`, so suites that are not about permission never see a dialog. Changing the default breaks them |
| `Location/Proximity/ProximityStateStore.swift` (`ProximityStateStore`, `SecureProximityStateStore`) | `ProximityRepository` seeding, `FakeProximityStateStore`, `SecureStore` key `proximity_state` | renaming the key or the `Stored` shape loses the persisted `inside` and the departure after relaunch (parity G4). Saves are skipped while the key is unavailable |
| `Attendance/AttendanceAutoClockController.swift` | strategies, `ClockActionHandler` | chooses the strategy from the current preference on every event. Subscribes at launch |
| `Attendance/ClockNotifier.swift` | `ClockActionHandler`, notification category ids | category and action ids are stable strings. Renaming one breaks delivered notifications |
| `DI/AppContainer.swift` | `DefaultAppContainer`, `UITestAppContainer`, the consuming `make(_:)` | the four-place edit. `DefaultAppContainer` hands one `secureStore` to `DefaultAttendanceRepository`, `DefaultWorkLocationRepository`, `SecureProximityStateStore` (inside `ProximityRepository`), and `DefaultLocationPermissionRepository`, so swapping the store changes persistence for all four. `makeLocationAuthorizer` and `makeNotificationAuthorizer` are the injection points for the permission seams |
| `App/AppDelegate.swift` | `EmployeeAttendanceApp`, `UITestAppContainer`, overview section 8 | picks `UITestAppContainer` for `-uiTesting` or `XCTestConfigurationFilePath`, and skips `AppStartup` under hosted unit tests |
| `App/UITestAppContainer.swift` | `AppContainer`, `AppDelegate`, `UITestAuthorizers.swift`, `AttendanceHomeUITests`, `LocationPermissionUITests`, hosted unit tests | forwards every property to a `DefaultAppContainer` over `InMemorySecureStore`, passing the UI-test authorizers. A property added to `AppContainer` must be forwarded here or the build fails |
| `App/RootView.swift` | `Route`, `AccessibilityID.Main`, `AttendanceHomeUITests`, `LocationPermissionUITests` | view models are created once, lazily, in the `ViewModels` holder kept in `@State`. Owns the toolbar, the `navigationDestination(for:)` switch, and the one `locationPermissionHost(viewModel:)` |
| `App/Route.swift` | `RootView` `navigationDestination(for:)`, `AttendanceHomeUITests` | the switch over `Route` is exhaustive, so a new case without a `RootView` branch fails to compile |
| `AccessibilityID.swift` | every view that sets `.accessibilityIdentifier`, the `ID` literals in `EmployeeAttendanceUITests/AttendanceHomeUITests.swift` and `EmployeeAttendanceUITests/LocationPermissionUITests.swift` | the UI test target cannot import the app, so the identifiers are copied as strings. Renaming one side fails a UI test at run time, not at compile time |
| `EmployeeAttendance.xcodeproj/project.pbxproj` | `scripts/validate.sh`, `.github/workflows/ios-tests.yml`, ADR 0003 | deployment target 17.0, Swift 6, main-actor default isolation. Changing any of these is an ADR-level change. The location purpose strings (`INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`, `INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription`) live here, in both the Debug and Release configurations of the app target. Without them Core Location ignores the request |

---

## Reverse index: "I changed X, what reads it?"

| Changed | Read by |
| --- | --- |
| `ProximityEvent` | `AttendanceAutoClockController`, `ProximityRepository` tests |
| `ProximityState` | `LocationPowerPolicy`, `LocationUiState`, `ProximityStateStore` encoding |
| `TrackingStatus` | `LocationTrackingController`, `LocationUiState`, every `switch` over it |
| `WorkLocation` | registration form, worksite list, detail screen, `geofenceTarget()`, stored JSON schema |
| `AttendanceEvent` | `DefaultAttendanceRepository` derivation into `LocationAttendance`, `AttendanceUiState`, stored JSON schema, and `LocationUiState` clock fields once that is built |
| `ClockNotificationPreference` | `ClockNotificationStrategy.forPreference`, `SettingsView`, stored JSON |
| `SecureStoreCoding` | every stored file (`work_locations`, `attendance_events`, `proximity_state`, `location_permission`) |
| Any stored `Codable` type | bump `schemaVersion` and add a decoding test for the previous version |

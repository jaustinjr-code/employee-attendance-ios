# Change Impact Map

Before you edit one of the files below, read its row. It lists what else moves with it and which
invariant you can break. The four hubs carry most of the coupling. Rows describe the target design
in [overview.md](../architecture/overview.md). Keep a row in step with the code once its file
exists.

---

## The hubs

| File | Consumers | Break it and |
| --- | --- | --- |
| `Location/Proximity/ProximityRepository.swift` | `LocationFeatureCoordinator` (writes from fixes), `RegionMonitor` (writes from region events), `AttendanceAutoClockController` (reads events), `LocationViewModel`, `LocationPowerPolicy` input | auto clock records the wrong events, or misses a departure after relaunch |
| `Location/Tracking/LocationStateRepository.swift` | background session (writes), `LocationViewModel` collector (writes), coordinator pipeline 2 (reads), registration "use current location" (reads) | two location streams run at once and battery cost doubles |
| `Location/Permission/LocationPermission.swift` (`LocationAccessLevel`, `LocationPermissionState`) | `LocationTrackingController`, coordinator reconcile, `LocationViewModel` gating, `LocationPermissionViewModel` prompt policy, `LocationUiState`, `LocationSetupChip` | the wrong producer runs, or a prompt nags after denial |
| `Location/Registration/WorkLocationRepository.swift` | coordinator pipelines 1 and 2, `LocationViewModel`, `WorksitesViewModel`, `AttendanceAutoClockController` (resolves target ids) | changing the active worksite to `nil` clears regions and fires `departed`. That is intended, so a bug here looks like a clock-out |

---

## Other files

| File | Also touch | Invariant |
| --- | --- | --- |
| `Location/LocationFeatureCoordinator.swift` | its tests, overview section 8 | runs behind `ForegroundGate`. A rapid input change cancels the in-flight reconcile before the next one starts |
| `Location/Geofence/RegionMonitor.swift` | `GeofenceRegistrar` fakes | reopens the `CLMonitor` by the same name at launch. Registers at most one condition |
| `Location/Proximity/ProximityCalculator.swift` | `ProximityCalculatorTests` | exit buffer 50 m by default. Hold state inside the buffer |
| `Location/Tracking/LocationPowerPolicy.swift` | `LocationPowerPolicyTests` | unknown uses high accuracy. Inside and outside step down |
| `Startup/AppStartup.swift` | `AppDelegate`, overview section 8 | launch tasks versus foreground tasks. Not run under unit tests |
| `Storage/ProtectedFileStore.swift` | ADR 0002 | `completeUntilFirstUserAuthentication`, excluded from backup, atomic writes |
| `Attendance/AttendanceAutoClockController.swift` | strategies, `ClockActionHandler` | chooses the strategy from the current preference on every event. Subscribes at launch |
| `Attendance/ClockNotifier.swift` | `ClockActionHandler`, notification category ids | category and action ids are stable strings. Renaming one breaks delivered notifications |
| `DI/AppContainer.swift` | `DefaultAppContainer`, `UITestAppContainer`, the consuming `make(_:)` | the four-place edit |
| `App/RootView.swift` | `Route`, UI tests | shared view models are created once here |
| `EmployeeAttendance.xcodeproj/project.pbxproj` | `scripts/validate.sh`, `.github/workflows/ios-tests.yml`, ADR 0003 | deployment target 17.0, Swift 6, main-actor default isolation. Changing any of these is an ADR-level change |

---

## Reverse index: "I changed X, what reads it?"

| Changed | Read by |
| --- | --- |
| `ProximityEvent` | `AttendanceAutoClockController`, `ProximityRepository` tests |
| `ProximityState` | `LocationPowerPolicy`, `LocationUiState`, `ProximityStateStore` encoding |
| `TrackingStatus` | `LocationTrackingController`, `LocationUiState`, every `switch` over it |
| `WorkLocation` | registration form, worksite list, detail screen, `geofenceTarget()`, stored JSON schema |
| `AttendanceEvent` | `AttendanceRepository` derivations, stored JSON schema, `LocationUiState` clock fields |
| `ClockNotificationPreference` | `ClockNotificationStrategy.forPreference`, `SettingsView`, stored JSON |
| Any stored `Codable` type | bump `schemaVersion` and add a decoding test for the previous version |

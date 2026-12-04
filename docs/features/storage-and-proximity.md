# Storage, Proximity, and Startup Foundations

These are the app-scoped pieces the location and auto clock features build on. The attendance
home screen reads them, and the location tracking work feeds `ProximityRepository` and runs the
first `AppStartup` tasks ([location-tracking.md](location-tracking.md)). They deliver parity rows
N1, G1 to G4, G9, W4, W8, W9, A1, and A2, and the store behind W6.

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## How persistence is wired

`DefaultAppContainer` creates one `SecureStore` and hands it to every repository.

```mermaid
flowchart LR
    DAC["DefaultAppContainer"]
    PFS["ProtectedFileStore"]
    DAR["DefaultAttendanceRepository"]
    DWLR["DefaultWorkLocationRepository"]
    PR["ProximityRepository"]
    SPSS["SecureProximityStateStore"]
    BEM["BestEffortMirror"]
    DAC -->|secureStore| DAR & DWLR & SPSS
    DAC -->|store| PR
    PR -->|state, targetId| SPSS
    DAR & DWLR & SPSS -->|Codable values by key| PFS
    DAR & DWLR -->|remote push and delete| BEM
```

Under `-uiTesting` and in hosted unit tests, `UITestAppContainer` builds the same graph over
`InMemorySecureStore` instead of `ProtectedFileStore`. The diagram leaves out the remote data
source stubs (`StubAttendanceRemoteDataSource`, `StubWorkLocationRemoteDataSource`), which
`BestEffortMirror` calls and which do nothing. It also leaves out
`DefaultLocationPermissionRepository` and `DefaultPrivacySettingsStore`, which get the same
`secureStore`, and the one `ProtectedDataSignal` that `DefaultAppContainer` passes to all five
stores so each can re-seed after a locked launch.

| Key | Written by | Shape |
| --- | --- | --- |
| `attendance_events` | `DefaultAttendanceRepository` | `schemaVersion`, `events` |
| `work_locations` | `DefaultWorkLocationRepository` | `schemaVersion`, `locations`, `activeId` |
| `proximity_state` | `SecureProximityStateStore` | `schemaVersion`, `state`, `targetId` |
| `location_permission` | `DefaultLocationPermissionRepository` | `schemaVersion`, `dismissedPrompts`, `hasRequestedAlways` |
| `privacy_settings` | `DefaultPrivacySettingsStore` | `schemaVersion`, `reverseGeocodeEnabled` |

`ProtectedFileStore` writes one `<key>.json` file per key under
`Application Support/EmployeeAttendance/SecureStore`. The protection class, backup exclusion, and
what a repository does when a file exists but cannot be read are recorded in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md).

---

## Adding a persisted repository

1. Define a private `Stored: Codable` struct with `var schemaVersion = 1`.
2. Take a `protectedData: any ProtectedDataSignal` parameter and hold a
   `DegradedPersistence(protectedData:)`. Seed state in `init` with
   `degraded.load(Stored.self, forKey:from:logger:)`. It returns `nil` for a missing entry and for
   an unreadable one, and latches `canPersist` to false only for an unreadable one. Seed empty or
   default state on `nil`.
3. Call `degraded.watchIfDegraded { [weak self] in self?.reseed() }` as the last line of `init`.
   It subscribes only when `load` latched. Write a synchronous `reseed()` that returns unless
   `degraded.isDegraded`, reloads the entry with `store.load`, returns if it still throws, merges
   it with what was committed in memory, calls `degraded.recover()`, and writes the merged value.
   Document the merge rule in the `reseed()` doc comment and add it to ADR 0002 as a dated
   amendment ([the latest one](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-one-degraded-persistence-helper-and-a-fifth-store)).
4. Check `degraded.canPersist` before every write. Decide what `clearAll()` does while degraded.
   `DefaultAttendanceRepository`, `DefaultWorkLocationRepository`, and
   `DefaultPrivacySettingsStore` remove the unreadable entry and call `degraded.recover()`.
   `DefaultLocationPermissionRepository` keeps it, because it holds an OS fact.
5. Write back with `store.save(_:forKey:)` after each mutation, with no `await` in between.
6. Mirror to a remote data source with a `BestEffortMirror(label:)` owned by the repository, and
   expose `waitForRemoteSync()` for tests.
7. Wire it through the four-place edit in
   [overview.md section 4](../architecture/overview.md#4-dependency-injection), passing the
   container's `protectedDataSignal`.

`DegradedPersistence` owns the latch and the subscription and nothing else. Its full API and the
reason each store keeps its own merge are in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-one-degraded-persistence-helper-and-a-fifth-store).
`ProximityRepository` is the exception: its write-skip latch lives in `SecureProximityStateStore`,
so it calls only `watch(onRecover:)`, and only when `SecureProximityStateStore.isDegraded` is true
after seeding.

In the repository's own test file, `InMemorySecureStore.setUnavailable(_:forKey:)` drives the
unreadable path, `setRawData(_:forKey:)` plants corrupt bytes, and `FakeProtectedDataSignal.fire()`
triggers the re-seed. `FakeProtectedDataSignal.activeSubscriptionCount` shows whether the store
holds a subscription. The `InMemorySecureStore` hooks compile only under `#if DEBUG`.

---

## Feeding proximity

`ProximityRepository` has two entry points, one way to clear, and a re-seed:

| Call | Caller | Effect |
| --- | --- | --- |
| `onGeofenceTransition(targetId:state:)` | `GeofenceEventRelay`, for each `RegionMonitor` transition | commits the OS-reported state |
| `onLocation(_:target:)` | the `LocationFeatureCoordinator` proximity pipeline, for each `LocationSample` in `LocationStateRepository.latestLocation` while a worksite is active. The fixes come from the background producer or from the foreground collector that `LocationViewModel` runs | computes the next state with `ProximityCalculator.evaluate` and a 50 m exit buffer |
| `reset()` | the same pipeline when there is no active worksite | sets `unknown`, emits `departed` if the state was `inside` |
| `reseed()` | `ProtectedDataSignal` | merges the persisted state after a locked launch, see [ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-re-seeding-when-protected-data-becomes-available) |

A call for a different target id than the last one clears the old state to `unknown` first, with
no event. `currentProximityTargetId` reads that last target id, or `nil` when no state has been
committed or seeded. `LocationFeatureCoordinator` seeds a region registration with
`currentProximity` only when this id equals the target it registers
([location-tracking.md](location-tracking.md#region-monitoring-and-the-launch-relay)). The
single-active-target invariant that makes one global state safe is in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on).
Read it before you add a producer.

`ProximityUpdater` is the narrow seam (`onLocation`, `reset`) for code that drives proximity and
needs a fake in tests.

---

## Adding startup work

`DefaultAppContainer.makeAppStartup()` returns an `AppStartup` with `launchTasks:
[geofenceEventRelay]` and `foregroundTasks: [locationFeatureCoordinator]`. Wrap new app-lifetime
work in a `StartupTask` (or `ClosureStartupTask`) and add it to the list that matches overview
section 8: launch tasks for work that must observe events with no scene, foreground tasks for work
that requests authorization or starts a background session. `UITestAppContainer.makeAppStartup()`
forwards to this one, so a task you add also runs under `-uiTesting`, over the UI-test seams. Give
any platform seam the task needs a UI-test fake first. `Coordination/AppGraphStartupPlacementTests.swift`
checks the placement.

---

## Tests

| Suite | Covers |
| --- | --- |
| `Storage/ProtectedFileStoreTests.swift` | round trip, relaunch, backup exclusion, protection constants, the device-only on-disk protection check, unreadable entries |
| `Location/ProximityRepositoryTests.swift` | events and dedupe, relaunch seeded `inside`, target switch, concurrency, an unreadable store, the re-seed merge cases |
| `Location/ProximityCalculatorTests.swift` | hysteresis and real `CLLocation` distances |
| `Location/GeofenceTargetTests.swift`, `Location/WorkLocationTests.swift` | validation, decode validation, radius presets |
| `Location/DefaultWorkLocationRepositoryTests.swift` | register, set active, remove, fallback, persistence, remote mirroring, an unreadable store, the re-seed merge, `clearAll()` while degraded |
| `Attendance/DefaultAttendanceRepositoryTests.swift` | the event log, undo, persistence, remote mirroring, an unreadable store, the re-seed merge, `clearAll()` while degraded |
| `Storage/DegradedPersistenceTests.swift` | the latch, `watch` versus `watchIfDegraded`, `recover()`, release, and that the attendance, worksite, permission, and proximity repositories each subscribe only while degraded. `ProximityRepository.currentProximityTargetId` |
| `Settings/PrivacySettingsStoreTests.swift` | the default, persistence, `clearAll()`, a corrupt or unreadable entry, the re-seed merge, `clearAll()` while degraded, no leak |
| `Startup/AppStartupTests.swift` | launch versus foreground tasks, error containment, `UIApplicationForegroundGate` |
| `Units/DistanceFormatterTests.swift` | metric and imperial rendering of the radius presets |

Paths are relative to `EmployeeAttendance/EmployeeAttendanceTests/`.

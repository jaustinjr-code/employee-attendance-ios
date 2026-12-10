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
`DefaultLocationPermissionRepository`, `DefaultPrivacySettingsStore`, and
`DefaultClockNotificationSettingsStore`, which get the same `secureStore`, and
`ProtectedDataReseeder`, which re-seeds all six degraded-capable stores after a locked launch
([location-tracking.md](location-tracking.md#recovering-after-a-locked-launch)).

| Key | Written by | Shape |
| --- | --- | --- |
| `attendance_events` | `DefaultAttendanceRepository` | `schemaVersion`, `events` |
| `work_locations` | `DefaultWorkLocationRepository` | `schemaVersion`, `locations`, `activeId` |
| `proximity_state` | `SecureProximityStateStore` | `schemaVersion`, `state`, `targetId` |
| `location_permission` | `DefaultLocationPermissionRepository` | `schemaVersion`, `dismissedPrompts`, `hasRequestedAlways` |
| `privacy_settings` | `DefaultPrivacySettingsStore`, through `DegradedSetting<Bool>` | `schemaVersion`, `value` |
| `clock_notification_settings` | `DefaultClockNotificationSettingsStore`, through `DegradedSetting<ClockNotificationPreference>` | `schemaVersion`, `value` (the raw value: `silent`, `notifyUndo`, or `confirm`) |

`ProtectedFileStore` writes one `<key>.json` file per key under
`Application Support/EmployeeAttendance/SecureStore`. The protection class, backup exclusion, and
what a repository does when a file exists but cannot be read are recorded in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md).

---

## Adding a persisted repository

A new `SecureStore`-backed store must conform to `Reseedable` **and** be added to the reseeder list
in `DefaultAppContainer`, before `ProximityRepository`. A store left off the list never recovers
from a locked launch. `everyStoreRecoversAndPersistsAfterUnlock` in
`Coordination/AppGraphStartupPlacementTests.swift` marks every key unreadable, fires the signal, and
expects every store to write again, so it fails for a store left off the list. Add the new key to
that test.

A single setting with a default skips steps 1 to 6: wrap a `DegradedSetting<Value>` as
`DefaultPrivacySettingsStore` and `DefaultClockNotificationSettingsStore` do, forward `reseed()` and
`clearAll()` to it, add the merge rule to ADR 0002, call its `clearAll()` from
`DefaultAppDataEraser.eraseAll()`, and do step 7. Anything else follows every step.

1. Define a private `Stored: Codable` struct with `var schemaVersion = 1`.
2. Hold a `private let degraded = DegradedPersistence()`. Seed state in `init` with
   `degraded.load(Stored.self, forKey:from:logger:)`. It returns `nil` for a missing entry, a corrupt
   one, and an unreadable one, and latches `canPersist` to false only for an unreadable one. Seed
   empty or default state on `nil`. Do not subscribe to anything.
3. Conform to `Reseedable` and write a synchronous `reseed()` that returns unless
   `degraded.isDegraded`, reloads the entry with `store.load`, returns if it still throws, merges
   it with what was committed in memory, calls `degraded.recover()`, and writes the merged value.
   Document the merge rule in the `reseed()` doc comment and add it to ADR 0002 as a dated
   amendment ([the latest one](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting)).
4. Check `degraded.canPersist` before every write. Decide what `clearAll()` does while degraded.
   `DefaultAttendanceRepository`, `DefaultWorkLocationRepository`, and both settings stores remove
   the unreadable entry and call `degraded.recover()`. `DefaultLocationPermissionRepository` keeps
   it, because it holds an OS fact. Add the `clearAll()` call to `DefaultAppDataEraser.eraseAll()`
   ([delete all data](settings-and-notifications.md#deleting-all-data)).
5. Write back with `store.save(_:forKey:)` after each mutation, with no `await` in between.
6. Mirror to a remote data source with a `BestEffortMirror(label:)` owned by the repository, and
   expose `waitForRemoteSync()` for tests.
7. Wire it through the four-place edit in
   [overview.md section 4](../architecture/overview.md#4-dependency-injection). Hold the concrete
   instance in a `private lazy var` and list it in `protectedDataReseeder`'s `reseedables`, before
   `proximityRepository`.

`DegradedPersistence` owns the latch and nothing else: no subscription and no merge rule. Its API
and the reason for the fixed order are in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting).
`ProximityRepository` holds no `DegradedPersistence`: its write-skip latch lives in
`SecureProximityStateStore`, and its `reseed()` acts only when
`SecureProximityStateStore.recoverIfDegraded()` returns a value.

In the repository's own test file, `InMemorySecureStore.setUnavailable(_:forKey:)` drives the
unreadable path, `setRawData(_:forKey:)` plants corrupt bytes, and
`FakeProtectedDataSignal.drive(_:)` followed by `fire()` triggers the re-seed through a real
`ProtectedDataReseeder`. The `InMemorySecureStore` hooks compile only under `#if DEBUG`.

---

## Feeding proximity

`ProximityRepository` has two entry points, a reset, a re-seed, and an erase:

| Call | Caller | Effect |
| --- | --- | --- |
| `onGeofenceTransition(targetId:state:)` | `GeofenceEventRelay`, for each `RegionMonitor` transition | commits the OS-reported state |
| `onLocation(_:target:)` | the `LocationFeatureCoordinator` proximity pipeline, for each `LocationSample` in `LocationStateRepository.latestLocation` while a worksite is active. The fixes come from the background producer or from the foreground collector that `LocationViewModel` runs | computes the next state with `ProximityCalculator.evaluate` and a 50 m exit buffer |
| `reset()` | the same pipeline when there is no active worksite | sets `unknown`, emits `departed` if the state was `inside` |
| `reseed()` | `ProtectedDataReseeder`, last in its list | merges the persisted state after a locked launch, see [ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-re-seeding-when-protected-data-becomes-available) |
| `clearAll()` | `DefaultAppDataEraser` | sets `unknown`, forgets the target, removes the stored entry even while degraded, and emits no event, not even `departed` |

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

`DefaultAppContainer.makeAppStartup()` builds `ProtectedDataReseeder` and returns an `AppStartup`
with `launchTasks: [attendanceAutoClockController, geofenceEventRelay, trackingLaunchTask]` and
`foregroundTasks: [locationFeatureCoordinator]`. Wrap new app-lifetime work in a `StartupTask` (or
`ClosureStartupTask`) and add it to the list that matches overview section 8: launch tasks for work
that must observe or re-arm something with no scene, foreground tasks for work that must not run
before the first unlock, such as the region reconcile. No startup task requests authorization.

If the task subscribes to a stream that does not replay, such as `ProximityRepository.events`,
subscribe in `prepare()` and keep it synchronous and idempotent, as
`AttendanceAutoClockController.prepare()` does. `AppStartup` calls `prepare()` on every task of a
group before it starts any of them, so a sibling's first event cannot arrive before the
subscription exists. `prepare()` defaults to doing nothing. `UITestAppContainer.makeAppStartup()`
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
| `Location/GeofenceTargetTests.swift`, `Location/WorkLocationTests.swift` | validation, decode validation, radius presets, `geofenceTarget()` returning `nil` instead of crashing |
| `Location/DefaultWorkLocationRepositoryTests.swift` | register, set active, remove, fallback, persistence, remote mirroring, an unreadable store, the re-seed merge, `clearAll()` while degraded |
| `Attendance/DefaultAttendanceRepositoryTests.swift` | the event log, undo, persistence, remote mirroring, an unreadable store, the re-seed merge, `clearAll()` while degraded |
| `Storage/DegradedPersistenceTests.swift` | the latch, a corrupt versus an unreadable load, `recover()`, a degraded repository recovering through the reseeder and then persisting, `ProximityRepository.currentProximityTargetId` |
| `Storage/DegradedSettingTests.swift` | the default, publish on change, persistence, an undecodable value, an unreadable entry never overwritten, the re-seed merge, `clearAll()` while degraded |
| `Storage/ProtectedDataReseederTests.swift` | the re-seed order on each signal, exactly one subscription, release, weak targets, no-op for healthy stores |
| `Settings/PrivacySettingsStoreTests.swift`, `Settings/ClockNotificationSettingsStoreTests.swift` | each store's default, persistence, `clearAll()`, a corrupt or unreadable entry, the re-seed merge, `clearAll()` while degraded |
| `Startup/AppStartupTests.swift` | launch versus foreground tasks, error containment, `UIApplicationForegroundGate` |
| `Coordination/AppGraphStartupPlacementTests.swift` | `everyStoreRecoversAndPersistsAfterUnlock`, the reseeder list guard, through the real container |
| `Startup/AppStartupPrepareTests.swift` | `prepare()` on every launch task before any runs, foreground tasks prepared when the gate releases, a task with no `prepare()` |
| `Units/DistanceFormatterTests.swift` | metric and imperial rendering of the radius presets |

Paths are relative to `EmployeeAttendance/EmployeeAttendanceTests/`.

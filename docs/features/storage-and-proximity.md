# Storage, Proximity, and Startup Foundations

These are the app-scoped pieces the location and auto clock features build on. They are built and
tested, but only the attendance home screen consumes them so far: nothing feeds
`ProximityRepository`, and `AppStartup` runs with no tasks. They deliver parity rows N1, G1 to G4,
G9, W4, W8, W9, A1, and A2.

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
`BestEffortMirror` calls and which do nothing.

| Key | Written by | Shape |
| --- | --- | --- |
| `attendance_events` | `DefaultAttendanceRepository` | `schemaVersion`, `events` |
| `work_locations` | `DefaultWorkLocationRepository` | `schemaVersion`, `locations`, `activeId` |
| `proximity_state` | `SecureProximityStateStore` | `schemaVersion`, `state`, `targetId` |

`ProtectedFileStore` writes one `<key>.json` file per key under
`Application Support/EmployeeAttendance/SecureStore`. The protection class, backup exclusion, and
what a repository does when a file exists but cannot be read are recorded in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md).

---

## Adding a persisted repository

1. Define a private `Stored: Codable` struct with `var schemaVersion = 1`.
2. Seed state in `init` with `try store.load(Stored.self, forKey:)`. On a throw, seed empty and
   set a `canPersist = false` flag that every write checks, as `DefaultAttendanceRepository` does.
3. Write back with `store.save(_:forKey:)` after each mutation, with no `await` in between.
4. Mirror to a remote data source with a `BestEffortMirror(label:)` owned by the repository, and
   expose `waitForRemoteSync()` for tests.
5. Wire it through the four-place edit in
   [overview.md section 4](../architecture/overview.md#4-dependency-injection).

In tests, `InMemorySecureStore.setUnavailable(_:forKey:)` drives the unreadable path and
`setRawData(_:forKey:)` plants corrupt bytes.

---

## Feeding proximity

`ProximityRepository` has two entry points and one way to clear:

| Call | Producer | Effect |
| --- | --- | --- |
| `onGeofenceTransition(targetId:state:)` | `RegionMonitor` (Planned) | commits the OS-reported state |
| `onLocation(_:target:)` | the foreground fix pipeline (Planned) | computes the next state with `ProximityCalculator.evaluate` and a 50 m exit buffer |
| `reset()` | the coordinator when no target is registered (Planned) | sets `unknown`, emits `departed` if the state was `inside` |

A call for a different target id than the last one clears the old state to `unknown` first, with
no event. The single-active-target invariant that makes one global state safe is in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on).
Read it before you add a producer.

`ProximityUpdater` is the narrow seam (`onLocation`, `reset`) for code that drives proximity and
needs a fake in tests.

---

## Adding startup work

`DefaultAppContainer.makeAppStartup()` returns an `AppStartup` with empty `launchTasks` and
`foregroundTasks`. Wrap new app-lifetime work in a `StartupTask` (or `ClosureStartupTask`) and add
it to the list that matches overview section 8: launch tasks for work that must observe events with
no scene, foreground tasks for work that requests authorization or starts a background session.
`UITestAppContainer.makeAppStartup()` stays empty.

---

## Tests

| Suite | Covers |
| --- | --- |
| `Storage/ProtectedFileStoreTests.swift` | round trip, relaunch, backup exclusion, protection constants, the device-only on-disk protection check, unreadable entries, repositories refusing to overwrite |
| `Location/ProximityRepositoryTests.swift` | events and dedupe, relaunch seeded `inside`, target switch, concurrency |
| `Location/ProximityCalculatorTests.swift` | hysteresis and real `CLLocation` distances |
| `Location/GeofenceTargetTests.swift`, `Location/WorkLocationTests.swift` | validation, decode validation, radius presets |
| `Location/DefaultWorkLocationRepositoryTests.swift` | register, set active, remove, fallback, persistence, remote mirroring |
| `Attendance/DefaultAttendanceRepositoryTests.swift` | the event log, undo, persistence, remote mirroring |
| `Startup/AppStartupTests.swift` | launch versus foreground tasks, error containment, `UIApplicationForegroundGate` |
| `Units/DistanceFormatterTests.swift` | metric and imperial rendering of the radius presets |

Paths are relative to `EmployeeAttendance/EmployeeAttendanceTests/`.

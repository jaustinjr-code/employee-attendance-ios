# Location Tracking and Region Monitoring

Location tracking picks the producers of fixes for the current grant, active worksite, and scene
state, runs significant-change monitoring under Always, registers one OS region for the active
worksite, and feeds fixes and region events into `ProximityRepository`. It delivers parity rows T1
to T6 (T1, T3, T4, and T5 diverge), G4 to G8, N2, and N4, and builds part of A6 and N3.
`LocationViewModel` reads it for the home pill and the detail screen and runs the foreground
producer ([attendance-home.md](attendance-home.md#the-location-control)). The auto clock controller
that turns proximity events into attendance is in
[settings-and-notifications.md](settings-and-notifications.md#how-auto-clock-runs). Why there is no
background stream is in
[ADR 0005](../architecture/decisions/0005-significant-change-background-producer.md).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `Location/Tracking/LocationSample.swift` | one fix, decoupled from `CLLocation`. A negative or NaN accuracy becomes `.greatestFiniteMagnitude` (T6) |
| `Location/Tracking/LocationRequestConfig.swift` | `LocationPriority`, `LocationRequestConfig` (priority plus `minimumIntervalSeconds`), `MinimumIntervalFilter` |
| `Location/Tracking/LocationPowerPolicy.swift` | the foreground cadence for each `ProximityState` (T2) |
| `Location/Tracking/LocationProducer.swift` | `LocationProducer`, `select(access:hasActiveWorksite:)`, the one place that picks a producer, and `shouldRunForegroundCollector(sceneIsActive:)`, the one rule for the collector |
| `Location/Tracking/LocationTracker.swift` | seam over `CLLocationUpdate.liveUpdates`, with `CoreLocationTracker` |
| `Location/Tracking/LocationStateRepository.swift` | `TrackingStatus`, `LocationStateRepository`, `DefaultLocationStateRepository`: the latest fix and the status |
| `Location/Tracking/SignificantLocationMonitor.swift` | seam over `startMonitoringSignificantLocationChanges()`, with `CoreLocationSignificantMonitor` |
| `Location/Tracking/LocationTrackingController.swift` | runs significant-change monitoring and publishes `TrackingStatus` |
| `Location/Tracking/TrackingLaunchTask.swift` | the launch task that re-arms significant-change monitoring with no scene |
| `Location/Tracking/ForegroundLocationCollector.swift` | `ForegroundLocationCollector` and `DefaultForegroundLocationCollector`, the high-cadence producer. Started and stopped by `LocationViewModel` |
| `Location/Geofence/GeofenceRegistrar.swift` | `GeofenceRegistrar`, `RegionMonitor` over `CLMonitor`, `RegionRegistrationPlan`, `GeofenceTransition`, `GeofenceRegistrationError` |
| `Location/Geofence/GeofenceEventRelay.swift` | the launch task that commits region events into `ProximityRepository` |
| `Location/LocationFeatureCoordinator.swift` | the foreground task that reconciles tracking and the region with permission and worksite, and feeds fixes to proximity |
| `Storage/ProtectedDataSignal.swift` | seam over `UIApplication.protectedDataDidBecomeAvailableNotification`, which triggers the re-seed |
| `Storage/ProtectedDataReseeder.swift` | `Reseedable` and `ProtectedDataReseeder`, the one subscriber to that signal, which re-seeds the stores in a fixed order |
| `App/RootView.swift` | turns `scenePhase` into `LocationViewModel.onSceneBecameActive()` and `onSceneBecameInactive()` |
| `App/UITestLocationSeams.swift` | the UI-test fakes for every seam above |

`Info.plist` declares no `UIBackgroundModes`. Significant-change monitoring and `CLMonitor` relaunch
a terminated app without one.

`DefaultAppContainer` wires all of it. `geofenceRegistrar`, `locationTrackingController`, and
`trackingLaunchTask` are private there, so only the coordinator, the relay, and the launch task can
reach them. The factory parameters and the startup placement are in
[overview.md section 4](../architecture/overview.md#4-dependency-injection).

```mermaid
flowchart LR
    subgraph launchTasks
        GER["GeofenceEventRelay"]
        TLT["TrackingLaunchTask"]
    end
    subgraph foregroundTasks
        LFC["LocationFeatureCoordinator"]
    end
    LPR["LocationPermissionRepository"]
    WLR["WorkLocationRepository"]
    LTC["LocationTrackingController"]
    SLM["SignificantLocationMonitor"]
    LSR["LocationStateRepository"]
    GR["GeofenceRegistrar"]
    PR["ProximityRepository"]
    LPR -->|permission| TLT & LFC
    WLR -->|"activeWorkLocation, isDegraded"| TLT
    WLR -->|activeWorkLocation| LFC
    TLT -->|"sync(permission:hasActiveWorksite:)"| LTC
    LFC -->|"sync(permission:hasActiveWorksite:)"| LTC
    LTC -->|"start / stop"| SLM
    SLM -->|onLocation| LTC
    LTC -->|"publishLocation / updateStatus"| LSR
    LSR -->|latestLocation| LFC
    LFC -->|"register / clear"| GR
    LFC -->|"onLocation / reset"| PR
    GR -->|"events()"| GER
    GER -->|onGeofenceTransition| PR
```

The diagram leaves out the foreground producer, which the view layer owns. `LocationViewModel`
holds one `DefaultForegroundLocationCollector` from `AppContainer.makeForegroundLocationCollector()`.
The collector reads `ProximityRepository.proximity` and writes into `LocationStateRepository`
through its own `LocationTracker` stream. The diagram also leaves out `ProtectedDataReseeder` and
`AttendanceAutoClockController`, the third launch task, which consumes `ProximityRepository.events`.

---

## Choosing the producer

`LocationProducer.select(access:hasActiveWorksite:)` picks one producer, and
`LocationTrackingController.sync(permission:hasActiveWorksite:)` applies it and returns it.

| Access | Active worksite | Producer | What runs | `TrackingStatus` |
| --- | --- | --- | --- | --- |
| `always` | yes | `.background` | significant-change monitoring, plus the foreground collector while a scene is active | `backgroundActive` when `start()` returns true, `foregroundOnly` on a device that cannot monitor |
| `whenInUse` | yes | `.foreground` | the foreground collector while a scene is active | `foregroundOnly` |
| `none` | any | `.none` | nothing | `stopped` |
| any | no | `.none` | nothing | `stopped` |

The last row diverges from Android, which picks its producer by access level alone and reports
foreground-only under When In Use with no worksite. With no worksite there is nothing to measure
against, so iOS runs nothing and saves the battery (parity T1, T5). Under Always it also means a
move of 500 m never relaunches the app for a user who has no worksite.

`LocationViewModel` owns the foreground collector and asks
`LocationProducer.shouldRunForegroundCollector(sceneIsActive:)`, with the producer from
`LocationUiState.producer`. The rule is true for `.foreground` and `.background` while the scene is
active, and false otherwise. Under Always the collector runs beside significant-change monitoring
because significant-change fixes arrive only every 500 m or so, and the on-screen distance and
proximity need precise fixes. Significant-change costs almost nothing, so this is not a second
expensive stream (N2). `RootView` reports scene-phase changes with `onSceneBecameActive()` and
`onSceneBecameInactive()`, wherever the user is in the navigation stack, so the collector stops when
the app leaves the foreground. It also stops in `deinit`. Becoming active again reopens a stream
that ended on its own. Fixes and proximity changes alone do not restart it.

`sync` returns the producer for the caller to act on. The coordinator and `TrackingLaunchTask`
ignore it.

The UI does not read `TrackingStatus`. `LocationUiState.trackingDisplay` is derived from the
producer: `.none` reads as off, `.foreground` as tracking while the app is open, and `.background`
as on. A fix that `CoreLocationSignificantMonitor` delivers after the producer has left
`.background` is dropped by the controller.

---

## Cadence and what it costs

Two kinds of location work exist. Significant-change monitoring has no cadence to set: the system
wakes the app when the device has moved a significant distance, about 500 m or more, usually on a
cell tower change. It needs no `CLBackgroundActivitySession` and no background mode.

The foreground collector uses `CLLocationUpdate.liveUpdates`, which takes a `LiveConfiguration` and
nothing else. It has no accuracy or interval setting. The interval in `LocationRequestConfig` is
applied by `MinimumIntervalFilter`, which drops a fix that arrives sooner than the interval after
the last accepted one. It reduces downstream work and saves no radio or GPS power, because Core
Location keeps producing fixes at its own rate.

| Foreground proximity | `LocationPriority` | `LiveConfiguration` | Filter interval |
| --- | --- | --- | --- |
| `unknown` | `highAccuracy` | `.otherNavigation` | 5 s |
| `inside` | `balanced` | `.default` | 30 s |
| `outside` | `lowPower` | `.default` | 60 s |

Only the step from `unknown` to a known state changes what the radio does. `inside` and `outside`
differ only by filter interval. The collector runs only while a scene is active, so this cost is
paid only while the user is looking at the app.

`DefaultForegroundLocationCollector` reopens its stream only when the live configuration changes.
A change that only alters the interval swaps its filter in place, so it never holds two streams.
It asks the tracker for an interval of 0 and filters itself.

---

## Re-arming monitoring at launch

`TrackingLaunchTask` is a launch task, beside `AttendanceAutoClockController` and
`GeofenceEventRelay`. iOS relaunches a terminated app for a significant-change fix, but delivers the
fix only if the app starts monitoring again during that launch. The coordinator waits for the
foreground gate, which a relaunch with no scene never releases, so this task syncs the controller
on its own.

| Step | What it does |
| --- | --- |
| `prepare()` | calls `sync` once, synchronously, from `currentPermission` and `currentActiveWorkLocation`, before any task's `run()` |
| `run()` | subscribes to `CombineLatest(permission, activeWorkLocation)` and re-applies the rule on every change, until the task is cancelled |

The rule is `hasActiveWorksite = activeWorkLocation != nil || workLocationRepository.isDegraded`.
Before the first unlock after boot the worksite store is unreadable, so an empty list proves
nothing, and the task assumes a worksite exists. When `ProtectedDataReseeder` re-seeds the store
after the first unlock, `activeWorkLocation` publishes the real value, and the subscription stops
monitoring if there is no worksite.

The task never touches the region or proximity, and never requests authorization. The coordinator
does the region work behind the gate, because a reconcile before the first unlock would see no
worksite, clear the region, and reset proximity. The coordinator calls `sync` without the degraded
rule, which is safe because a scene becomes active only after the device is unlocked. `sync` acts
only on transitions, so the two callers do not fight. The rule is in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on).

---

## Reconciling permission and worksite

`LocationFeatureCoordinator.run()` starts two things and keeps them until its task is cancelled. A
second call returns at once.

1. **The reconcile loop.** `permission` and `activeWorkLocation` are combined into an input that
   compares equal when the `accessLevel` and the `geofenceTarget()` match, so a rename or a change
   in precision does not reconcile. Each new input cancels the reconcile in flight and awaits it
   before starting the next, as Kotlin's `collectLatest` does, so `clear()` and `register` never
   interleave. A reconcile calls `sync`. It then registers the active worksite's target when
   `supportsBackgroundTracking` holds and a worksite is active (G5), and calls `clear()`
   otherwise. A thrown registration error is logged and the feature degrades to the proximity
   pipeline (G7, N4).
2. **The proximity pipeline.** The latest `LocationSample` and the active worksite go to
   `ProximityUpdater.onLocation(_:target:)`. With no active worksite it calls `reset()`, which
   emits `departed` if the user was inside. The pipeline is synchronous, so a commit never
   suspends.

`WorkLocation.geofenceTarget()` returns `nil` when the geometry cannot project, which cannot happen
for a worksite built through its validating `init`. The failure is logged with `privacy: .private`,
and both pipelines, the reconcile, and `LocationUiState.distanceMeters` skip that worksite rather
than crash.

The coordinator is a `foregroundTasks` entry because of its region reconcile
([overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on)).

---

## Region monitoring and the launch relay

`RegionMonitor` keeps one `CLMonitor`, named `RegionMonitor.monitorName` (`"work_location_region"`).
It opens the monitor lazily on the first `register`, `clear`, or `events()` call and shares that
instance, because a second open under the same name would invalidate the first. Region events are
the source of arrival and departure. Significant-change fixes only keep proximity fresh while the
app is alive.

`register(_:proximity:)` is idempotent:

1. When `CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)` is false it throws
   `GeofenceRegistrationError.monitoringUnavailable`.
2. It reads every persisted condition under the monitor name, including ones from earlier
   launches. A record that is not a `CircularGeographicCondition` gets NaN geometry, so it never
   matches.
3. `RegionRegistrationPlan.plan(existing:target:)` removes every other identifier, and removes the
   target's own condition if its center or radius changed or its last event state is
   `.unmonitored`. Geometry matches within 1e-7 degrees and 0.01 m.
4. A live condition with the same id and geometry is left untouched. Re-adding it would reset what
   the OS believes and could swallow a pending departure.
5. A new condition is added `assuming: .satisfied` when the known proximity is `inside`, and
   `.unsatisfied` otherwise. If that is wrong, the monitor corrects it with an event (G6).

The coordinator passes `currentProximity` as the known proximity only when
`ProximityRepository.currentProximityTargetId` equals the target being registered, and `.unknown`
otherwise. That covers a switch to a different target and a first registration whose persisted
state belongs to a worksite that is no longer active. `DefaultAppContainer` wires both closures,
and the coordinator's initializer has no default for either.

`GeofenceEventRelay` is a launch task. Its `run()` iterates `events()`, which maps `.satisfied`
to `entered` and `.unsatisfied` to `exited`, logs `.unmonitored`, and ignores `.unknown`. It
commits each transition with `ProximityRepository.onGeofenceTransition(targetId:state:)`. It runs
at launch so that a region event that relaunches the app with no scene still reaches proximity
(A6, N3). `AttendanceAutoClockController`, another launch task, subscribes to
`ProximityRepository.events` in `prepare()` before the relay's `run()` starts, so the resulting
event is recorded. If the monitor's stream ends on its own, the relay logs a warning and no
region event arrives until the next launch. The registration design is in
[ADR 0003](../architecture/decisions/0003-clmonitor-region-monitoring.md#amendment-2026-12-03-idempotent-registration-and-the-event-relay).

---

## Recovering after a locked launch

A region event or a significant-change fix can relaunch the app before the first unlock after boot,
when the protected files cannot be read. `DefaultWorkLocationRepository`,
`DefaultClockNotificationSettingsStore`, `DefaultAttendanceRepository`,
`DefaultLocationPermissionRepository`, `DefaultPrivacySettingsStore`, and `ProximityRepository` then
seed empty or default state and refuse to write over the real data
([storage-and-proximity.md](storage-and-proximity.md#adding-a-persisted-repository)). None of them
subscribes to anything. `ProtectedDataReseeder`, built in `makeAppStartup()`, holds the one
subscription to `ProtectedDataSignal`. When it fires, the reseeder calls each store's `reseed()`
synchronously in that order, which reads the entry, merges it with what was committed in memory,
and resumes writing.

Proximity is last on purpose. A stored `inside` with an in-memory `outside` for the same target
emits the `departed` that was missed, and `AttendanceAutoClockController` clocks it out at once. By
then the worksite and the clock preference are back, so the controller resolves the worksite and
uses the stored preference
([overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on)).
The worksite re-seed also republishes `activeWorkLocation`, which `TrackingLaunchTask` uses to stop
monitoring when there is no worksite. The merge rule for each key is in
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-03-re-seeding-when-protected-data-becomes-available),
and the settings keys and the order are in its
[2026-12-04 amendment](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting).

---

## Testing with fakes

Unit tests drive every class here through fakes. The fakes and what each one lets a test do are
listed in [testing.md](../playbooks/testing.md#fakes-for-location-tracking). Coordination tests
wait with `settle` and `quiesce`, never with a sleep.

| Test | Covers |
| --- | --- |
| `Location/Tracking/LocationSampleTests.swift` | accuracy normalization, building from a `CLLocation` |
| `Location/Tracking/LocationRequestConfigTests.swift` | interval validation, the priority mapping, `MinimumIntervalFilter` |
| `Location/Tracking/LocationPowerPolicyTests.swift` | the cadence for each proximity state |
| `Location/Tracking/LocationProducerTests.swift` | every access and worksite combination, and `shouldRunForegroundCollector(sceneIsActive:)` for every producer |
| `Location/Tracking/LocationStateRepositoryTests.swift` | replay and status dedupe |
| `Location/Tracking/LocationTrackingControllerTests.swift` | monitoring and `backgroundActive` under Always with a worksite, `foregroundOnly` on a device that cannot monitor, published fixes, acting only on transitions, no monitoring without Always and a worksite, downgrade and worksite removal, a late fix ignored, `stop()`, restart, no leak |
| `Location/Tracking/ForegroundLocationCollectorTests.swift` | one stream per accuracy tier, filter swaps, reopening, `stop()`, no leak |
| `Location/WorkLocationTests.swift` | validation, decoding, and `geofenceTarget()` returning `nil` instead of crashing |
| `UI/LocationViewModelTests.swift` | the collector for `.foreground`, alongside significant-change under Always while the scene is active, stopping and restarting with the scene, no start while inactive, loss of access, release, and the tracking display ignoring `TrackingStatus` |
| `Geofence/RegionRegistrationPlanTests.swift` | the idempotence rule, the geometry tolerance, replacing an `.unmonitored` record |
| `Geofence/GeofenceEventRelayTests.swift` | transitions reaching proximity, target switches, cancellation |
| `Coordination/LocationFeatureCoordinatorTests.swift` | the reconcile for each input, cancellation of a reconcile in flight, registration failure, the proximity pipeline, seeding by `currentProximityTargetId` (including the first registration of a run and no recorded target) |
| `Coordination/AppGraphStartupPlacementTests.swift` | through the real `DefaultAppContainer`: the relay and `TrackingLaunchTask` running at launch with no foreground, the coordinator waiting for the gate, monitoring started with the gate never released, no monitoring for Always with no worksite or without Always, a degraded store starting monitoring and then stopping or keeping it after the re-seed, the launch order, and the re-seed order |

Paths are relative to `EmployeeAttendance/EmployeeAttendanceTests/`. The re-seed tests live in each
repository's own test file ([storage-and-proximity.md](storage-and-proximity.md#tests)).

`RegionMonitor`, `CoreLocationTracker`, `CoreLocationSignificantMonitor`, and
`UIApplicationProtectedDataSignal` have no unit tests. They are the platform edges that the fakes
replace.

---

## What the simulator cannot verify

A green `scripts/validate.sh` does not cover these. Check them on a device before calling a
change to them validated. The pre-submission list is in
[app-store-readiness.md](../playbooks/app-store-readiness.md#device-checks-before-submission).

| Behavior | Why automation misses it |
| --- | --- |
| Real `CLMonitor` events, including the initial event that corrects the `assuming:` seed (G6) | unit and UI tests use fake registrars, and simulator region events lag by tens of seconds |
| Background relaunch for a region event, and the relay receiving it with no scene (A6, N3) | no test terminates and relaunches the app |
| Significant-change fixes, their spacing, and a relaunch for one with no scene (T3, A6) | every test uses `FakeSignificantLocationMonitor` or `UITestSignificantLocationMonitor`, and the simulator has no cell-tower changes |
| A relaunch before the first unlock starting monitoring, and the re-seed stopping it when there is no worksite | the simulator has no locked-boot state. The rule is unit-tested with `FakeProtectedDataSignal` |
| `CLLocationUpdate.liveUpdates` delivery, cadence, and battery cost (T2, N2) | every test uses `FakeLocationTracker` or `UITestLocationTracker` |
| The re-seed after a locked boot, and the departure it recovers being clocked out | the order is unit-tested with `FakeProtectedDataSignal` |

---

## Known issues and follow-ups

| Id | Severity | Issue | Fix |
| --- | --- | --- | --- |
| Launch-task test wait | Minor, **first follow-up for the next work item** | The two degraded-store tests in `Coordination/AppGraphStartupPlacementTests.swift`, `aDegradedStoreStartsMonitoringThenStopsWhenTheReseedFindsNoWorksite` and `aDegradedStoreKeepsMonitoringWhenTheReseedFindsAWorksite`, wait for `TrackingLaunchTask.run()` to create its subscription with `quiesce()`, a fixed 200 yields, not a condition. The "keeps monitoring" assertion would also pass with no subscription at all, because nothing stops the monitor | create the `CombineLatest` subscription in `prepare()`, as `AttendanceAutoClockController` does, let `run()` only hold and cancel it, drop the `quiesce()`, and strengthen the test with `monitor.stopCalls` |

M4 (the iOS 18 session diagnostic), Minor 3 (`awaitingFirstDiagnostic`), and M9 (the continuous
background stream) are resolved: the session they concerned no longer exists
([ADR 0005](../architecture/decisions/0005-significant-change-background-producer.md),
[legacy.md](../architecture/legacy.md)). M8 and Minors 1, 2, 4, 5, 6, and 7 were resolved earlier,
in this guide, [storage-and-proximity.md](storage-and-proximity.md), and the amendments to
[ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting)
and [ADR 0003](../architecture/decisions/0003-clmonitor-region-monitoring.md#amendment-2026-12-03-geometry-tolerance-and-unmonitored-records).

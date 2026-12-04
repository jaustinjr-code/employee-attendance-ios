# Location Tracking and Region Monitoring

Location tracking picks one producer of fixes for the current grant and active worksite, runs the
background producer under Always, registers one OS region for the active worksite, and feeds fixes
and region events into `ProximityRepository`. It delivers parity rows T1 to T6 (T1, T4, and T5
diverge), G4 to G8, and N4, completes N9 with coarse location, and builds part of A6, N2, and
N3. `LocationViewModel` reads it for the home pill and the detail screen and runs the foreground
producer ([attendance-home.md](attendance-home.md#the-location-control)). The auto clock controller
that turns proximity events into attendance is in
[settings-and-notifications.md](settings-and-notifications.md#how-auto-clock-runs).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `Location/Tracking/LocationSample.swift` | one fix, decoupled from `CLLocation`. A negative or NaN accuracy becomes `.greatestFiniteMagnitude` (T6) |
| `Location/Tracking/LocationRequestConfig.swift` | `LocationPriority`, `LocationRequestConfig` (priority plus `minimumIntervalSeconds`), `MinimumIntervalFilter` |
| `Location/Tracking/LocationPowerPolicy.swift` | the foreground cadence for each `ProximityState` (T2) |
| `Location/Tracking/LocationProducer.swift` | `LocationProducer` and `select(access:hasActiveWorksite:)`, the one place that picks a producer |
| `Location/Tracking/LocationTracker.swift` | seam over `CLLocationUpdate.liveUpdates`, with `CoreLocationTracker` |
| `Location/Tracking/LocationStateRepository.swift` | `TrackingStatus`, `LocationStateRepository`, `DefaultLocationStateRepository`: the latest fix and the status |
| `Location/Tracking/BackgroundLocationSession.swift` | seam over `CLBackgroundActivitySession`, with `CoreLocationBackgroundSession` |
| `Location/Tracking/LocationTrackingController.swift` | runs the background producer and publishes `TrackingStatus` |
| `Location/Tracking/ForegroundLocationCollector.swift` | `ForegroundLocationCollector` and `DefaultForegroundLocationCollector`, the When In Use producer. Started and stopped by `LocationViewModel` |
| `Location/Geofence/GeofenceRegistrar.swift` | `GeofenceRegistrar`, `RegionMonitor` over `CLMonitor`, `RegionRegistrationPlan`, `GeofenceTransition`, `GeofenceRegistrationError` |
| `Location/Geofence/GeofenceEventRelay.swift` | the launch task that commits region events into `ProximityRepository` |
| `Location/AppActivationSignal.swift` | seam over `UIApplication.didBecomeActiveNotification`, with `UIApplicationActivationSignal` |
| `Location/LocationFeatureCoordinator.swift` | the foreground task that reconciles tracking and the region with permission and worksite, and feeds fixes to proximity |
| `Storage/ProtectedDataSignal.swift` | seam over `UIApplication.protectedDataDidBecomeAvailableNotification`, which triggers the re-seed |
| `Storage/ProtectedDataReseeder.swift` | `Reseedable` and `ProtectedDataReseeder`, the one subscriber to that signal, which re-seeds the stores in a fixed order |
| `Info.plist` | `UIBackgroundModes` = `location` |
| `App/UITestLocationSeams.swift` | the UI-test fakes for every seam above |

`DefaultAppContainer` wires all of it. `geofenceRegistrar` and `locationTrackingController` are
private there, so only the coordinator and the relay can reach them. The factory parameters and
the startup placement are in [overview.md section 4](../architecture/overview.md#4-dependency-injection).

```mermaid
flowchart LR
    subgraph launchTasks
        GER["GeofenceEventRelay"]
    end
    subgraph foregroundTasks
        LFC["LocationFeatureCoordinator"]
    end
    LPR["LocationPermissionRepository"]
    WLR["WorkLocationRepository"]
    AAS["AppActivationSignal"]
    LTC["LocationTrackingController"]
    BLS["BackgroundLocationSession"]
    LT["LocationTracker"]
    LSR["LocationStateRepository"]
    GR["GeofenceRegistrar"]
    PR["ProximityRepository"]
    LPR -->|permission| LFC
    WLR -->|activeWorkLocation| LFC
    AAS -->|didBecomeActive| LFC
    LFC -->|"sync / revalidate()"| LTC
    LTC -->|"start / stop"| BLS
    BLS -->|onActiveChange| LTC
    LTC -->|"locationUpdates(config:)"| LT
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
`AttendanceAutoClockController`, the other launch task, which consumes `ProximityRepository.events`.

---

## Choosing the producer

`LocationProducer.select(access:hasActiveWorksite:)` picks at most one producer, and
`LocationTrackingController.sync(permission:hasActiveWorksite:)` applies it and returns it.

| Access | Active worksite | Producer | `TrackingStatus` |
| --- | --- | --- | --- |
| `always` | yes | `.background`: the controller's session and stream | `foregroundOnly` until the session confirms, then `backgroundActive` |
| `whenInUse` | yes | `.foreground`: the caller's `ForegroundLocationCollector` | `foregroundOnly` |
| `none` | any | `.none` | `stopped` |
| any | no | `.none` | `stopped` |

The last row diverges from Android, which picks its producer by access level alone and reports
foreground-only under When In Use with no worksite. With no worksite there is nothing to measure
against, so iOS runs no stream and saves the battery (parity T1, T5).

`sync` returns `.foreground` for the caller to act on. The coordinator ignores it, as the Android
coordinator does. `LocationViewModel` asks `LocationProducer.select` itself, through
`LocationUiState.producer`. It starts its collector when the producer becomes `.foreground`, stops
it for `.background` and `.none` and in `deinit`, and re-checks when the scene becomes active, so
an ended stream reopens. Fixes and proximity changes alone do not restart it.

The UI does not read `TrackingStatus`. `LocationUiState.trackingDisplay` is derived from the
producer: `.none` reads as off, `.foreground` as tracking while the app is open, and `.background`
as on. An Always user whose session never confirms `backgroundActive` (M4) still sees tracking as
on, which is correct because region monitoring runs either way.

Only the session can produce `backgroundActive`. `BackgroundLocationSession.onActiveChange(true)`
is the only path to it, and a callback that arrives after the producer left `.background` is
ignored. `CoreLocationBackgroundSession` confirms differently by OS version:

| OS | Confirmation |
| --- | --- |
| iOS 18 and later | each value of `CLBackgroundActivitySession.diagnostics`. A diagnostic with none of `authorizationDenied`, `authorizationDeniedGlobally`, `authorizationRestricted`, or `insufficientlyInUse` confirms, and one with any of them reports inactive |
| iOS 17 | no signal exists. `start()` reports `UIApplication.shared.applicationState != .background` at creation, so `.inactive` (a system alert, the return from Settings) counts as a foreground origin |

The indicator in the status bar while tracking in the background comes from the
`CLBackgroundActivitySession`. There is no `CLLocationManager` in tracking, so
`showsBackgroundLocationIndicator` plays no part (parity T4).

---

## Cadence and what it costs

`CLLocationUpdate.liveUpdates` takes a `LiveConfiguration` and nothing else. It has no accuracy or
interval setting. The interval in `LocationRequestConfig` is applied by `MinimumIntervalFilter`,
which drops a fix that arrives sooner than the interval after the last accepted one. It reduces
downstream work and saves no radio or GPS power, because Core Location keeps producing fixes at
its own rate.

| Use | `LocationPriority` | `LiveConfiguration` | Filter interval |
| --- | --- | --- | --- |
| foreground, `unknown` | `highAccuracy` | `.otherNavigation` | 5 s |
| foreground, `inside` | `balanced` | `.default` | 30 s |
| foreground, `outside` | `lowPower` | `.default` | 60 s |
| background (`LocationRequestConfig.background`) | `lowPower` | `.default` | 120 s |

Only the step from `unknown` to a known state changes what the radio does. `inside` and `outside`
differ only by filter interval, and the background stream is a continuous `.default` stream. The
Android design meant this row as a low-power stream. Moving it to significant-change monitoring is
follow-up M9.

`DefaultForegroundLocationCollector` reopens its stream only when the live configuration changes.
A change that only alters the interval swaps its filter in place, so it never holds two streams.
It asks the tracker for an interval of 0 and filters itself. `LocationTrackingController` passes
`.background` to the tracker, which filters at 120 s.

---

## Reconciling permission and worksite

`LocationFeatureCoordinator.run()` starts three things and keeps them until its task is
cancelled. A second call returns at once.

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
3. **The activation subscription.** Every `AppActivationSignal.didBecomeActive` recomputes
   `LocationProducer.select` from the current permission and active worksite, and calls
   `LocationTrackingController.revalidate()` only when the result is `.background`. A permission or
   worksite change can land before the reconcile that acts on it, so the producer from the last
   `sync` can be stale.

`revalidate()` exists because an Always grant often lands while a system alert is up and the app
is `.inactive`. A session created then can stay inactive for good, and only a new one can qualify.
When the producer is `.background` and the session is unconfirmed, `revalidate()` stops it and
starts a new one. It also reopens a background stream that ended on its own. It does nothing for
the other producers.

The coordinator is a `foregroundTasks` entry because `sync` and `revalidate()` create a
`CLBackgroundActivitySession` ([overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on)).

---

## Region monitoring and the launch relay

`RegionMonitor` keeps one `CLMonitor`, named `RegionMonitor.monitorName` (`"work_location_region"`).
It opens the monitor lazily on the first `register`, `clear`, or `events()` call and shares that
instance, because a second open under the same name would invalidate the first.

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

`GeofenceEventRelay` is the launch task. Its `run()` iterates `events()`, which maps `.satisfied`
to `entered` and `.unsatisfied` to `exited`, logs `.unmonitored`, and ignores `.unknown`. It
commits each transition with `ProximityRepository.onGeofenceTransition(targetId:state:)`. It runs
at launch so that a region event that relaunches the app with no scene still reaches proximity
(A6, N3). `AttendanceAutoClockController`, the other launch task, subscribes to
`ProximityRepository.events` in `prepare()` before the relay's `run()` starts, so the resulting
event is recorded. If the monitor's stream ends on its own, the relay logs a warning and no
region event arrives until the next launch. The rule and its reason are in
[overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on), and
the registration design is in
[ADR 0003](../architecture/decisions/0003-clmonitor-region-monitoring.md#amendment-2026-12-03-idempotent-registration-and-the-event-relay).

---

## Recovering after a locked launch

A region event can relaunch the app before the first unlock after boot, when the protected files
cannot be read. `DefaultWorkLocationRepository`, `DefaultClockNotificationSettingsStore`,
`DefaultAttendanceRepository`, `DefaultLocationPermissionRepository`,
`DefaultPrivacySettingsStore`, and `ProximityRepository` then seed empty or default state and
refuse to write over the real data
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
The merge rule for each key is in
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
| `Location/Tracking/LocationRequestConfigTests.swift` | interval validation, the priority mapping, `MinimumIntervalFilter`, background versus foreground cost |
| `Location/Tracking/LocationPowerPolicyTests.swift` | the cadence for each proximity state |
| `Location/Tracking/LocationProducerTests.swift` | every access and worksite combination |
| `Location/Tracking/LocationStateRepositoryTests.swift` | replay and status dedupe |
| `Location/Tracking/LocationTrackingControllerTests.swift` | the session confirming `backgroundActive`, one stream, downgrade, stale confirmations, `stop()`, `revalidate()`, reopening an ended stream by the next `sync` or `revalidate()`, no leak |
| `Location/Tracking/ForegroundLocationCollectorTests.swift` | one stream per accuracy tier, filter swaps, reopening, `stop()`, no leak |
| `UI/LocationViewModelTests.swift` | starting the collector only for the `.foreground` producer, stopping it on upgrade, loss of access, and release, reopening on activation, and the tracking display ignoring `TrackingStatus` |
| `Geofence/RegionRegistrationPlanTests.swift` | the idempotence rule, the geometry tolerance, replacing an `.unmonitored` record |
| `Geofence/GeofenceEventRelayTests.swift` | transitions reaching proximity, target switches, cancellation |
| `Coordination/LocationFeatureCoordinatorTests.swift` | the reconcile for each input, cancellation of a reconcile in flight, registration failure, the proximity pipeline, seeding by `currentProximityTargetId` (including the first registration of a run and no recorded target), activation revalidating the session, and an activation after a permission drop doing no work |
| `Coordination/AppGraphStartupPlacementTests.swift` | the relay running at launch with no foreground, the coordinator waiting for the gate, an exit delivered at the relay's first opportunity being clocked out (the launch order), and a departure recovered by the re-seed after unlock being clocked out with the stored preference (the re-seed order), through the real `DefaultAppContainer` |

Paths are relative to `EmployeeAttendance/EmployeeAttendanceTests/`. The re-seed tests live in each
repository's own test file ([storage-and-proximity.md](storage-and-proximity.md#tests)).

`RegionMonitor`, `CoreLocationTracker`, `CoreLocationBackgroundSession`,
`UIApplicationActivationSignal`, and `UIApplicationProtectedDataSignal` have no unit tests. They
are the platform edges that the fakes replace.

---

## What the simulator cannot verify

A green `scripts/validate.sh` does not cover these. Check them on a device before calling a
change to them validated.

| Behavior | Why automation misses it |
| --- | --- |
| Real `CLMonitor` events, including the initial event that corrects the `assuming:` seed (G6) | unit and UI tests use fake registrars, and simulator region events lag by tens of seconds |
| Background relaunch for a region event, and the relay receiving it with no scene (A6, N3) | no test terminates and relaunches the app |
| The status bar indicator from `CLBackgroundActivitySession` (T4) | no test inspects the status bar, and UI tests never create a session |
| `CLLocationUpdate.liveUpdates` delivery, cadence, and battery cost (T2, T3) | every test uses `FakeLocationTracker` or `UITestLocationTracker` |
| iOS 18 session diagnostics confirming a healthy session, and the iOS 17 fallback (T5) | `CoreLocationBackgroundSession` has no unit test, and the iOS 17 path cannot be reached in the simulator |
| The re-seed after a locked boot, and the departure it recovers being clocked out | the simulator has no locked-boot state. The order is unit-tested with `FakeProtectedDataSignal` |

---

## Known issues and follow-ups

| Id | Severity | Issue | Fix |
| --- | --- | --- | --- |
| M4 | Medium | Nobody has confirmed that a healthy `CLBackgroundActivitySession` emits a diagnostic on iOS 18. If it does not, `TrackingStatus` never reaches `backgroundActive`. The UI no longer depends on it, because the tracking display comes from `LocationProducer.select` | verify on an iOS 18 device. Still unverified |
| M9 | Medium | The background producer (T3) is a continuous `liveUpdates(.default)` stream. The 120 s interval only filters | redesign it on significant-change monitoring |
| Minor 3 | Minor | If M4 fails, every activation recreates the session | track an `awaitingFirstDiagnostic` flag. Blocked on M4 |

M8 (one `DegradedPersistence` helper) and Minors 1, 2, 4, 5, 6, and 7 are resolved. Since then the
per-store subscriptions M8 consolidated have been replaced by `ProtectedDataReseeder`. The fixes
are described in this guide, in [storage-and-proximity.md](storage-and-proximity.md), and in the
amendments to [ADR 0002](../architecture/decisions/0002-protected-file-storage.md#amendment-2026-12-04-one-reseeder-in-a-fixed-order-and-settings-over-degradedsetting)
and [ADR 0003](../architecture/decisions/0003-clmonitor-region-monitoring.md#amendment-2026-12-03-geometry-tolerance-and-unmonitored-records).

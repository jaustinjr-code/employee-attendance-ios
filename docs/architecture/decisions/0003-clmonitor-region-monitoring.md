# 0003: CLMonitor for region monitoring and iOS 17 minimum

Status: Accepted (2026-12-02)

## Context

Android registers an OS geofence through Play Services and receives transitions in a
`BroadcastReceiver`, including after a cold start of the process. iOS offers two APIs: the
delegate-based `CLLocationManager.startMonitoring(for:)` with `CLCircularRegion`, and `CLMonitor`
(iOS 17), an actor whose conditions persist across launches and whose events arrive as an async
sequence. The project template targeted iOS 26.4, above the Xcode 26.0 SDK on the development
machine.

## Decision

Set the deployment target to iOS 17.0 and use `CLMonitor` behind the `GeofenceRegistrar` seam.
`RegionMonitor` opens the monitor by a fixed name during launch, starts awaiting `events`, and
adds or removes one `CircularGeographicCondition` keyed by the worksite id. Live tracking uses
`CLLocationUpdate.liveUpdates`, and background tracking uses `CLBackgroundActivitySession`, both
also iOS 17.

## Consequences

- Region events after a background relaunch are delivered only if the monitor is reopened with the
  same name during launch. This is a load-bearing launch task (overview section 8).
- iOS allows at most 20 monitored conditions per app. The single-active-target invariant keeps
  the app at one.
- Region events are coarse for small radii. The 50 m `near` preset may fire late or not at all on
  some devices. Foreground proximity still uses exact distance with hysteresis.
- iOS 16 devices are not supported.

## Alternatives considered

- `CLCircularRegion` with delegate callbacks: deprecated in favor of `CLMonitor` and harder to
  bridge into structured concurrency.
- Keeping iOS 26.4: does not build with the installed toolchain and excludes most devices.

## Amendment (2026-12-03): idempotent registration and the event relay

The decision (`CLMonitor` behind `GeofenceRegistrar`, iOS 17 minimum) is unchanged. Building it
changed two details of how `RegionMonitor` is used.

- **Events are awaited by a separate launch task.** `RegionMonitor` does not start its own event
  loop. It opens the monitor named `work_location_region` lazily, on the first `events()` or
  `register(_:proximity:)` call, and shares that one instance between them. `GeofenceEventRelay`,
  a `launchTasks` entry, iterates `events()` and commits each transition into
  `ProximityRepository`. `LocationFeatureCoordinator`, a foreground task, only registers and
  clears. Overview section 8 states the launch rule.
- **Registration is idempotent instead of remove-then-add.** `register(_:proximity:)` reads the
  conditions persisted under the monitor name and asks the pure `RegionRegistrationPlan.plan` what
  to change. Every other identifier is removed. A condition with the same id and the same center
  and radius is left untouched, because re-adding it resets what the OS believes about inside and
  outside and can swallow a pending departure. A changed center or radius is removed and re-added.
  A new condition is added `assuming: .satisfied` only when the app's proximity is `inside`, else
  `.unsatisfied`, and the monitor corrects a wrong assumption with an event.

Consequences:

- Delivering a relaunch event does not depend on the coordinator, which waits for the foreground
  gate.
- Registration that finds the same condition reads the monitor's records but makes no `add` or
  `remove` call for it, so the reconcile after every launch does not disturb the OS state.
- Geometry equality is exact `Double` comparison, and a same-geometry record in `.unmonitored`
  state is left untouched. Both are carried follow-ups
  ([Minor 2 and Minor 5](../../features/location-tracking.md#known-issues-and-follow-ups)).

## Amendment (2026-12-03): geometry tolerance and unmonitored records

The decision is unchanged. This resolves the two carried follow-ups named in the previous
amendment's consequences (Minor 2 and Minor 5).

- `RegionRegistrationPlan` compares geometry within a tolerance:
  `coordinateEpsilonDegrees` (1e-7) for latitude and longitude, and `radiusEpsilonMeters` (0.01)
  for the radius. A `CLMonitor` record can round-trip a `Double` with a small error, and a
  needless replace resets what the OS believes about inside and outside.
- `RegionRegistrationPlan.Existing` carries the state of the record's last event. A record with the
  same id and geometry whose state is `.unmonitored` counts as changed, so it is removed and
  re-added. `.unmonitored` exists from iOS 17.2, so on 17.0 and 17.1 no record is treated as
  unmonitored.

## Amendment (2026-12-05): background tracking no longer uses `CLBackgroundActivitySession`

The decision (`CLMonitor` behind `GeofenceRegistrar`, iOS 17 minimum) is unchanged. The last sentence
of the decision, "background tracking uses `CLBackgroundActivitySession`", is superseded by
[ADR 0005](0005-significant-change-background-producer.md): the background producer is
significant-change monitoring through `CLLocationManager`, and the app declares no
`UIBackgroundModes`. Live tracking still uses `CLLocationUpdate.liveUpdates`, now only in the
foreground collector and the registration form's capture stream.

Consequences for region monitoring:

- `CLMonitor` region events remain the only source of arrival and departure. Without
  `UIBackgroundModes` = `location` the system still relaunches a terminated app for a region event,
  and `GeofenceEventRelay` still receives it at launch.
- `LocationFeatureCoordinator` stays a foreground task. The region reconcile is now the only reason
  it waits for the foreground gate: a reconcile before the first unlock would see no worksite and
  clear the region. Significant-change monitoring is re-armed at launch by `TrackingLaunchTask`, which never
  touches the region (overview section 8).
- The iOS 17 minimum rests on `CLMonitor`, `CLLocationUpdate`, and Observation.
  `CLBackgroundActivitySession` is no longer a reason for it.

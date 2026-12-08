# 0005: Significant-change background producer and no background location mode

Status: Accepted (2026-12-05)

## Context

The background producer (parity T3) was a `CLBackgroundActivitySession` plus a
`CLLocationUpdate.liveUpdates(.default)` stream, filtered to one fix every 120 s
(`LocationRequestConfig.background`). It ran whenever the user granted Always and a worksite was
active, which for a working user is all day.

- **Battery.** `liveUpdates` has no low-power live configuration. The 120 s interval was a
  client-side filter, so the radio and GPS ran at the system cadence the whole time (follow-up
  M9). The fixes it produced were for display only. Arrival and departure already came from
  `CLMonitor` region events, which need no stream.
- **App Review 2.5.4.** The stream needed `UIBackgroundModes` = `location`. Guideline 2.5.4 allows
  a background mode only for its intended purpose, and an attendance app that already gets its
  events from region monitoring has a weak case for continuous background location.
- **An unverifiable status.** `backgroundActive` depended on the session confirming itself: a
  diagnostic on iOS 18 that nobody had seen on a device (M4), and `applicationState` at creation on
  iOS 17. A session created while a system alert was up could stay unconfirmed, which needed
  `AppActivationSignal`, `revalidate()`, and an open follow-up (Minor 3).

## Decision

- The background producer is significant-change monitoring, behind the `SignificantLocationMonitor`
  seam. `CoreLocationSignificantMonitor` calls
  `CLLocationManager.startMonitoringSignificantLocationChanges()`. `CLLocationUpdate` has no
  equivalent configuration: every `LiveConfiguration` streams continuously.
- `LocationTrackingController(monitor:locationState:)` starts the monitor only when
  `LocationProducer.select` returns `.background` (Always and an active worksite), and stops it
  otherwise. `TrackingStatus` is `backgroundActive` when `start()` returns true, `foregroundOnly`
  under While Using or on a device that cannot monitor, and `stopped` otherwise. Nothing
  asynchronous confirms it.
- `TrackingLaunchTask`, a launch task, syncs the controller at launch, so a relaunch the system
  makes for a significant-change fix finds monitoring running. While the worksite store is degraded
  it treats the worksite as present (overview section 8).
- `CLMonitor` region events stay the source of arrival and departure, unchanged
  ([ADR 0003](0003-clmonitor-region-monitoring.md)).
- While a scene is active the foreground collector runs under both producers, so the screen shows
  precise distance.
- Removed: `BackgroundLocationSession` and `CoreLocationBackgroundSession`, `AppActivationSignal`
  and `UIApplicationActivationSignal`, `LocationTrackingController.revalidate()`,
  `LocationRequestConfig.background`, and `UIBackgroundModes` = `location` in `Info.plist`.
  Significant-change monitoring and `CLMonitor` relaunch a terminated app without that mode.

## Consequences

- Parity T3, T4, and T5 diverge from Android. There is no background stream, no tracking
  notification, and no status bar indicator. `backgroundActive` reports that monitoring started,
  not that the OS confirmed a session.
- Background fixes are coarse. The system wakes the app only after a move of about 500 m, so
  proximity computed from them in the background can lag a region event. Region monitoring still
  decides arrival and departure.
- A terminated app can be relaunched with no scene for a significant-change fix as well as for a
  region event. The fix is delivered only if monitoring is started again during that launch, which
  is why `TrackingLaunchTask` is a launch task.
- While the worksite store is unreadable before the first unlock, monitoring starts even when the
  user has no worksite, and stops when the reseeder publishes an empty list. Until then a move of
  500 m or more can relaunch the app for nothing.
- The premise of M4 and Minor 3 is gone: no session exists to confirm. Both are closed.
- Significant-change delivery, relaunch with no scene, and relaunch before the first unlock can only
  be verified on a device. The simulator does not produce cell-tower changes, and no test
  terminates the app.

## Alternatives considered

- **Keep the session and stream.** Rejected for the battery cost, the background mode, and the
  unverifiable confirmation described above.
- **`CLLocationManager` standard updates with `allowsBackgroundLocationUpdates` and a large
  `distanceFilter`.** Still needs `UIBackgroundModes` = `location`, and the GPS stays on.
- **Visit monitoring (`startMonitoringVisits()`).** Reports places the system decides are visits,
  often minutes late, with no tie to the registered worksite.
- **Region monitoring alone, no background fixes.** Possible, and the cheapest. Rejected for now
  because significant-change also keeps `latestLocation` and proximity fresh while the app is alive
  in the background, at a cost close to zero.
- **Move `LocationFeatureCoordinator` to launch, so it re-arms monitoring itself.** Rejected: a
  launch-time reconcile on a locked boot sees no worksite and clears the monitored region and
  proximity. `TrackingLaunchTask` re-arms only the monitor.

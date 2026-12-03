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

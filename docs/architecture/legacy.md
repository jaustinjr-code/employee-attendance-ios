# Legacy Architecture

Superseded designs, why they changed, and what still depends on them. Append new entries at the
end. Do not rewrite an entry.

---

## Background session and live stream (replaced 2026-12-05)

**What it was.** Under Always with an active worksite, `LocationTrackingController` started a
`CLBackgroundActivitySession` (behind the `BackgroundLocationSession` seam, implemented by
`CoreLocationBackgroundSession`) and a `CLLocationUpdate.liveUpdates(.default)` stream through
`LocationTracker`, filtered to one fix every 120 s by `LocationRequestConfig.background`.
`Info.plist` declared `UIBackgroundModes` = `location`. `TrackingStatus.backgroundActive` came only
from the session's `onActiveChange(true)`: the first diagnostic with no blocking condition on
iOS 18, and `applicationState != .background` at creation on iOS 17. `LocationFeatureCoordinator`
subscribed to `AppActivationSignal` (`UIApplicationActivationSignal`) and called
`LocationTrackingController.revalidate()` on each activation, which replaced an unconfirmed
session and reopened an ended stream. The coordinator was a foreground task because creating the
session needed a foreground origin. The foreground collector never ran beside the background
stream.

```mermaid
flowchart LR
    LFC["LocationFeatureCoordinator"]
    AAS["AppActivationSignal"]
    LTC["LocationTrackingController"]
    BLS["BackgroundLocationSession"]
    LT["LocationTracker"]
    LSR["LocationStateRepository"]
    AAS -->|didBecomeActive| LFC
    LFC -->|"sync / revalidate()"| LTC
    LTC -->|"start / stop"| BLS
    BLS -->|onActiveChange| LTC
    LTC -->|"locationUpdates(config: .background)"| LT
    LTC -->|"publishLocation / updateStatus"| LSR
```

**Why it changed.** The stream ran the radio all day for fixes used only for display, the
background mode was hard to justify under App Review 2.5.4, and the iOS 18 confirmation was never
seen on a device (follow-ups M4, M9, Minor 3). The decision and its alternatives are in
[ADR 0005](decisions/0005-significant-change-background-producer.md).

**What still depends on it.** Nothing in the code. `LocationTracker` and `CoreLocationTracker`
remain, used by the foreground collector and the registration form. `LocationPriority.lowPower` and
`MinimumIntervalFilter` remain for the foreground cadence. The design survives only in the git
history before this change and in the dated text of ADR 0003, which an amendment now supersedes.

**What removing it took.** Deleting the session seam, the activation signal, `revalidate()`, and
`LocationRequestConfig.background` with their fakes (`FakeBackgroundLocationSession`,
`FakeAppActivationSignal`, `UITestBackgroundLocationSession`, `UITestActivationSignal`), removing
`UIBackgroundModes`, and adding `TrackingLaunchTask` so a relaunch for a significant-change fix is
delivered.

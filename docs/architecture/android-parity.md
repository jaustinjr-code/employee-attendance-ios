# Android Parity Matrix

This is the requirements list for the iOS app. Every row is something the Android app
(`employee-attendance-android`, `main`) does today, with the iOS mechanism that delivers it and a
status. A change that delivers a row flips its status to `Built` in the same pull request.

Brand assets (colors, typography, app icon) arrive later. Until then, use system semantic colors
and Dynamic Type text styles through `UI/Theme/`, so a brand swap touches one folder.

| Status | Meaning |
| --- | --- |
| `Planned` | agreed, not started |
| `In progress` | on a branch, not merged into `v2` |
| `Built` | merged into `v2` with tests |
| `Diverges` | iOS deliberately behaves differently. The row says why |

---

## Functional requirements

### Attendance (home screen)

| # | Requirement (Android behavior) | iOS mechanism | Status |
| --- | --- | --- | --- |
| F1 | Greeting with today's date name | `AttendanceViewModel.todayDateName` via `Date.FormatStyle` | Built |
| F2 | Live clock that ticks once per second | `TimelineView(.periodic(from:by: 1))` in `LiveClockView` | Built |
| F3 | Manual clock in and clock out, recorded with `ClockSource.manual` | `AttendanceRepository.recordClockIn/recordClockOut`, against the active worksite or `AttendanceLocationID.generalTimeclock` when none is active | Built |
| F4 | Exactly one location control: setup chip when not set up, location pill when set up (`isSetUp = isGranted && activeWorkLocation != nil`) | `LocationUiState.isSetUp` | Planned |
| F5 | Setup chip label varies by access level: Set Up Location, Limited Location Access, Location On | `LocationSetupChip` | Planned |
| F6 | Tapping the pill opens the location detail screen | `Route.locationDetail` | Planned |
| F7 | App bar with profile and settings buttons. Settings opens the settings screen | `.toolbar` on `RootView`, `Route.settings` | Built. The profile button is a no-op, as on Android. `SettingsView` is a placeholder screen until S1 to S3 land |
| F8 | A manual clock-out shows on the attendance screen, an automatic one does not | `LocationUiState.attendanceClockOutMillis` | Planned |

### Location permissions

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| P1 | Access ladder `none`, `whenInUse`, `always`, with derived `isGranted`, `isDegraded`, `supportsBackgroundTracking` | map `CLAuthorizationStatus` to `LocationAccessLevel` | Planned |
| P2 | Precise versus approximate (`isPrecise`) | `CLAccuracyAuthorization.fullAccuracy` | Planned |
| P3 | Rationale dialog before the first system prompt, with Maybe Later | `LocationPermissionHost` alert, then `requestWhenInUseAuthorization()` | Planned |
| P4 | Upgrade prompt from While Using to Always | `requestAlwaysAuthorization()` once. After that, Settings only | Planned |
| P5 | Permanent denial swaps the dialog to an Open Settings path | `.denied` or `.restricted` sets `requiresSettingsForForeground` | Planned |
| P6 | Dismissed prompts and permanent-denial flag survive relaunch | persisted through `SecureStore` (Android uses `SavedStateHandle`) | Planned |
| P7 | Notification permission requested with the first location request | `UNUserNotificationCenter.requestAuthorization` in the same flow | Planned |
| P8 | Permission state refreshes when the app returns from Settings | `locationManagerDidChangeAuthorization` (push) plus refresh on `scenePhase == .active` | Diverges: iOS pushes changes, Android polls |

### Location tracking

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| T1 | Two mutually exclusive producers into one `LocationStateRepository` | background session under `always`, view-model collector under `whenInUse` | Planned |
| T2 | Adaptive foreground cadence by proximity: unknown is high accuracy, inside is balanced, outside is low power | `LocationPowerPolicy` maps to `CLLocationUpdate.LiveConfiguration` plus a minimum interval filter | Planned |
| T3 | Low-power background stream for display only | `CLBackgroundActivitySession` plus `CLLocationUpdate.liveUpdates(.default)` throttled, or significant-change monitoring | Planned |
| T4 | Visible transparency signal while tracking in the background (Android: foreground-service notification) | `showsBackgroundLocationIndicator = true` and the session's status bar indicator | Diverges: iOS shows the system indicator, not a notification |
| T5 | `TrackingStatus` of `stopped`, `foregroundOnly`, `backgroundActive`. The controller never claims `backgroundActive`, the session confirms it | `LocationTrackingController` and the session callback | Planned |
| T6 | Missing horizontal accuracy is treated as worst case | `horizontalAccuracy < 0` maps to `.greatestFiniteMagnitude` | Planned |

### Proximity and geofencing

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| G1 | `ProximityState` of `unknown`, `inside`, `outside`. Events `arrived(targetId)` and `departed(targetId)` | `ProximityRepository` | Built |
| G2 | Hysteresis: inside at `distance <= radius`, outside at `distance > radius + 50 m`, hold in between | `ProximityCalculator` using `CLLocation.distance(from:)` | Built |
| G3 | Dedupe: unchanged state emits nothing. `unknown` to `outside` emits nothing. `reset()` while inside emits `departed` | `ProximityRepository.setState` | Built |
| G4 | State persisted and re-seeded at construction, so a departure after relaunch is delivered | `SecureProximityStateStore` (a `ProximityStateStore`) over `SecureStore` | Built. Re-seeding when protected data becomes available after a locked relaunch is a follow-up, see [ADR 0002](decisions/0002-protected-file-storage.md#amendment-2026-12-02-consequences-of-unreadable-entries) |
| G5 | OS geofence registered only with Always access and an active worksite. Cleared otherwise | `RegionMonitor` with `CLMonitor.CircularGeographicCondition` | Planned |
| G6 | Initial trigger: already inside at registration reports inside | `CLMonitor` initial `.satisfied` event | Planned |
| G7 | Failure to register degrades to foreground proximity, never crashes | `do/catch` in the reconcile loop | Planned |
| G8 | Single active target invariant | see [overview.md section 8](overview.md#8-constraints-the-architecture-depends-on) | Planned |
| G9 | Validation: non-empty id, latitude in -90...90, longitude in -180...180, radius in (0, 100_000], rejects NaN and infinity | throwing `init` on `GeofenceTarget` and `WorkLocation` (also run on decode) | Built |

### Worksites (registration and management)

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| W1 | Worksite list with active marker, set active, remove | `WorksitesView`, `WorksitesViewModel` | Planned |
| W2 | Switching active while clocked in asks for confirmation | `onConfirmSwitchActive` | Planned |
| W3 | Register by current location (shows captured accuracy) or by address | `CaptureMode.current` / `.address` | Planned |
| W4 | Radius presets near 50 m, default 150 m, distant 600 m, shown in the user's measurement system | `RadiusOption`, `DistanceFormatter` | Built. The measurement system comes from the locale region until the units setting exists (`TODO(#5)` in `MeasurementSystem.swift`) |
| W5 | Forward geocoding of an address and optional reverse geocoding of a capture | `AddressGeocoder` over `CLGeocoder` (MapKit geocoding requests on iOS 26+) | Planned |
| W6 | Reverse geocoding can be turned off in privacy settings | `PrivacySettingsStore.reverseGeocodeEnabled` | Planned |
| W7 | Address autocomplete biased near the user | `MKLocalSearchCompleter` | Diverges: real on iOS, stub on Android (no key needed) |
| W8 | Worksites and active id persisted. Register replaces same id and activates if none active. Unknown id in set active is a no-op. Removing active falls back, removing last clears | `DefaultWorkLocationRepository` over `SecureStore` | Diverges: re-registering an existing id replaces it in place, where Android removes it and appends it to the end of the list. Removing the active worksite falls back to the first remaining one on both platforms, so after a re-registration the two can pick a different worksite (and list the worksites in a different order) |
| W9 | Remote data source seam for provisioned worksites (stub) | `WorkLocationRemoteDataSource` with `StubWorkLocationRemoteDataSource`, mirrored through `BestEffortMirror` | Built |
| W10 | Map of the worksite on the detail screen, shown only with Always access and an active worksite (`canShowMap`). Locked notice otherwise | SwiftUI `Map` with `MapCircle` for the radius | Diverges: real map on iOS, placeholder on Android |

### Automatic attendance and notifications

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| A1 | Append-only attendance event log (`locationId`, `type`, `timestamp`, `source`) is the source of truth. Per-site last in and last out are derived | `DefaultAttendanceRepository` over `SecureStore` | Built |
| A2 | Undo the last event for a worksite | `AttendanceRepository.undoLast(locationId:)` | Built (repository only. The Undo notification action arrives with A5) |
| A3 | Auto clock on `arrived` and `departed`, choosing a strategy from the current preference on every event | `AttendanceAutoClockController`, `ClockNotificationStrategy` | Planned |
| A4 | Preference `silent`, `notifyUndo` (default), `confirm` | `ClockNotificationPreference` | Planned |
| A5 | Notify with Undo action. Confirm notification records only when the user taps Confirm | `UNNotificationCategory` with actions, handled by `ClockActionHandler` | Planned |
| A6 | Auto clock works after a background relaunch with no UI | launch-time `StartupTask`, see overview section 8 | Planned |

### Settings and data

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| S1 | Clock notification preference picker | `SettingsView` | Planned |
| S2 | Reverse geocoding toggle | `SettingsView` | Planned |
| S3 | Delete all data: worksites, attendance, proximity state, region monitors | `SettingsViewModel.onDeleteAllData()` calling each repository's `clearAll()` | Planned |

---

## Non-functional requirements

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| N1 | Sensitive data (coordinates, attendance, proximity) encrypted at rest and not extractable from backups | `ProtectedFileStore`, [ADR 0002](decisions/0002-protected-file-storage.md) | Built. The protection class is unit-tested through the `writeOptions` and `directoryAttributes` constants. The on-disk check runs only on a device and is skipped on the simulator |
| N2 | Battery: no duplicate location streams. Adaptive cadence. Region monitoring for precise arrival | T1, T2, G5 | Planned |
| N3 | Survives termination and background relaunch without losing a departure | G4, A6 | Planned |
| N4 | No crash when location services, region monitoring, or notifications are unavailable | section 5 of the overview | Planned |
| N5 | Data-race safety | Swift 6 language mode, main-actor default isolation | Built (project setting) |
| N6 | Accessibility: VoiceOver labels on every control, Dynamic Type, 44 by 44 pt targets, contrast in light and dark, state not conveyed by color alone. WCAG 2.2 AA | [coding guidelines](../coding-guidelines.md#accessibility) | Planned |
| N7 | Every user-visible string localizable | `Resources/Localizable.xcstrings` | Built for the screens that exist (attendance home, settings placeholder). Each new screen adds its keys |
| N8 | Light and dark appearance for every screen, with a `#Preview` for each | [coding guidelines](../coding-guidelines.md#views-and-previews) | Built for the screens that exist (attendance home and its components, settings placeholder). Each new screen adds its previews |
| N9 | Privacy: purpose strings for location, a privacy manifest declaring required-reason APIs and collected data, no tracking | `INFOPLIST_KEY_NS*UsageDescription`, `PrivacyInfo.xcprivacy` | Planned |
| N10 | No logging of coordinates or addresses at default level | `Logger` with `privacy: .private` | Planned |
| N11 | No leaks across view and task lifetimes | Instruments Leaks, `[weak self]` in long-lived closures, tasks cancelled on teardown | Planned |
| N12 | Automated gate: build with warnings as errors, unit tests, UI tests | [playbooks/testing.md](../playbooks/testing.md), `.github/workflows/ios-tests.yml` | Built (workflow) |

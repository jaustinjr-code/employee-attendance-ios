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
| `Partly built` | part of the mechanism is merged with tests. The row names what is not |
| `Diverges` | iOS deliberately behaves differently. The row says why |

---

## Functional requirements

### Attendance (home screen)

| # | Requirement (Android behavior) | iOS mechanism | Status |
| --- | --- | --- | --- |
| F1 | Greeting with today's date name | `AttendanceViewModel.todayDateName` via `Date.FormatStyle` | Built |
| F2 | Live clock that ticks once per second | `TimelineView(.periodic(from:by: 1))` in `LiveClockView` | Built |
| F3 | Manual clock in and clock out, recorded with `ClockSource.manual` | `AttendanceRepository.recordClockIn/recordClockOut`, against the active worksite or `AttendanceLocationID.generalTimeclock` when none is active | Built |
| F4 | Exactly one location control: setup chip when not set up, location pill when set up (`isSetUp = isGranted && activeWorkLocation != nil`) | `LocationUiState.isSetUp`. `AttendanceContentView.locationControlSlot` shows `LocationPill` when it holds, `AddWorksiteChip` when access is granted with no worksite, and `LocationSetupChip` otherwise | Built. A toolbar Manage Worksites button (`AccessibilityID.Main.worksitesButton`) sits beside Settings, where Android uses an overflow menu. Accepted divergence |
| F5 | The home screen shows Set Up Location when access is not granted. `AddWorksiteChip` and the pill cover the granted states on both platforms, so the Limited Location Access and Location On labels exist only inside the component | `LocationSetupChip`, shown by `AttendanceContentView` only while access is not granted | Built. The chip keeps its `.whenInUse` and `.always` branches (`location.access.limited`, `location.access.full`) for component parity with Android. The home screen cannot reach them |
| F6 | Tapping the pill opens the location detail screen | `LocationPill` pushes `Route.locationDetail`, which shows `LocationDetailView` over the shared `LocationViewModel` | Built |
| F7 | App bar with profile and settings buttons. Settings opens the settings screen | `.toolbar` on `RootView`, `Route.settings` | Built. The profile button is a no-op, as on Android. `Route.settings` opens the settings screen (S1 to S3), see [settings-and-notifications.md](../features/settings-and-notifications.md#the-settings-screen) |
| F8 | A manual clock-out shows on the attendance screen, an automatic one does not | `AttendanceUiState.attendanceClockOut`: the last clock-out only when it was manual and the user is not clocked in. The detail screen uses `LocationUiState.detailClockOut`, which follows Android's `detailClockOutMillis` rule (any source, only when newer than the last clock-in) | Built. Diverges in mechanism only: Android computes the attendance rule as `LocationUiState.attendanceClockOutMillis`. iOS keeps it in `AttendanceUiState`, which already owns the record the clock button writes |

### Location permissions

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| P1 | Access ladder `none`, `whenInUse`, `always`, with derived `isGranted`, `isDegraded`, `supportsBackgroundTracking` | `LocationAccessLevel`. `LocationPermissionState.init(status:accuracy:)` is the only place that maps `CLAuthorizationStatus` | Built |
| P2 | Precise versus approximate (`isPrecise`) | `LocationPermissionState.isPrecise`, from `CLAccuracyAuthorization.fullAccuracy` | Built |
| P3 | Rationale dialog before the first system prompt, with Maybe Later | `LocationPermissionHost` presents a sheet with `interactiveDismissDisabled`, not an `.alert` ([why](../features/location-permissions.md#testing-the-flow)). Its confirm button calls `requestWhenInUseAuthorization()` | Built |
| P4 | Upgrade prompt from While Using to Always | `requestAlwaysAuthorization()` once, recorded as `hasRequestedAlways`. After that, Settings only | Built |
| P5 | Permanent denial swaps the dialog to an Open Settings path | `.denied` or `.restricted` sets `LocationPermissionState.requiresSettings`. `LocationPermissionPrompt.requiresSettings(for:permission:promptState:)` owns the rule, and `LocationPermissionRepository.requiresSettings(for:)` exposes it | Built |
| P5a | (iOS only) Access blocked by a device policy | `.restricted` (MDM or Screen Time) shows the same Open Settings copy as `.denied` | Diverges (known limitation): the user cannot change a restriction in Settings, so the copy sends them somewhere that does not help |
| P6 | Dismissed prompts and permanent-denial flag survive relaunch | dismissed prompts and `hasRequestedAlways` persisted through `SecureStore` under `location_permission` (Android uses `SavedStateHandle`) | Built. Partly Diverges: iOS does not persist a denial flag. It reads denial live from `CLLocationManager` at launch |
| P7 | Notification permission requested with the first location request | `UNUserNotificationCenter.requestAuthorization` through `NotificationAuthorizer`, after a successful `requestWhenInUse()` | Built |
| P8 | Permission state refreshes when the app returns from Settings | `locationManagerDidChangeAuthorization` (push) plus refresh on `scenePhase == .active` | Built. Diverges: iOS pushes changes, Android polls |

### Location tracking

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| T1 | Two mutually exclusive producers into one `LocationStateRepository` | `LocationProducer.select(access:hasActiveWorksite:)` picks one: `LocationTrackingController`'s background session and stream under `always`, `ForegroundLocationCollector` under `whenInUse`, `none` otherwise. Both publish into `LocationStateRepository` | Built. Diverges: with no active worksite no producer runs at any access level, which saves battery. Android runs its producer by access level alone. `LocationViewModel` owns the `DefaultForegroundLocationCollector` and starts it only while `LocationProducer.select` returns `.foreground`. See [location-tracking.md](../features/location-tracking.md#choosing-the-producer) |
| T2 | Adaptive foreground cadence by proximity: unknown is high accuracy, inside is balanced, outside is low power | `LocationPowerPolicy.foregroundConfig(proximity:)`: `unknown` is `.otherNavigation` filtered to 5 s, `inside` is `.default` at 30 s, `outside` is `.default` at 60 s. `DefaultForegroundLocationCollector` applies it | Built. Only `unknown` changes the radio cost. `balanced` and `lowPower` share the `.default` live configuration, and the interval is a client-side `MinimumIntervalFilter` that saves no radio power ([why](../features/location-tracking.md#cadence-and-what-it-costs)) |
| T3 | Low-power background stream for display only | `CLBackgroundActivitySession` (`CoreLocationBackgroundSession`) plus `CLLocationUpdate.liveUpdates(.default)` filtered to 120 s (`LocationRequestConfig.background`) | Built. The interval only filters delivered fixes: the stream itself runs at the system cadence. Moving it to significant-change monitoring is a carried follow-up ([M9](../features/location-tracking.md#known-issues-and-follow-ups)) |
| T4 | Visible transparency signal while tracking in the background (Android: foreground-service notification) | the status bar indicator that `CLBackgroundActivitySession` shows while it is active | Built. Diverges: iOS shows the system indicator, not a notification. It comes from the session, not from `showsBackgroundLocationIndicator`, because tracking has no `CLLocationManager`. Unverified on the simulator |
| T5 | `TrackingStatus` of `stopped`, `foregroundOnly`, `backgroundActive`. The controller never claims `backgroundActive`, the session confirms it | `LocationTrackingController` publishes the status. `backgroundActive` comes only from `BackgroundLocationSession.onActiveChange(true)`: on iOS 18 and later the first session diagnostic with no blocking condition, on iOS 17 `applicationState != .background` when the session is created | Built. Diverges: with no active worksite the status is `stopped` at every access level, where Android reports `foregroundOnly` under When In Use. The iOS 18 confirmation is unverified on a device ([M4](../features/location-tracking.md#known-issues-and-follow-ups)) |
| T6 | Missing horizontal accuracy is treated as worst case | `LocationSample.normalizedAccuracy`: a negative or NaN `horizontalAccuracy` becomes `.greatestFiniteMagnitude` | Built |

### Proximity and geofencing

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| G1 | `ProximityState` of `unknown`, `inside`, `outside`. Events `arrived(targetId)` and `departed(targetId)` | `ProximityRepository` | Built |
| G2 | Hysteresis: inside at `distance <= radius`, outside at `distance > radius + 50 m`, hold in between | `ProximityCalculator` using `CLLocation.distance(from:)` | Built |
| G3 | Dedupe: unchanged state emits nothing. `unknown` to `outside` emits nothing. `reset()` while inside emits `departed` | `ProximityRepository.setState` | Built |
| G4 | State persisted and re-seeded at construction, so a departure after relaunch is delivered | `SecureProximityStateStore` (a `ProximityStateStore`) over `SecureStore`. `ProximityRepository.reseed()` runs when `ProtectedDataReseeder` sees `ProtectedDataSignal` fire, last of the six stores, and does nothing unless the store was unreadable at construction | Built. The re-seed merge rules are in [ADR 0002](decisions/0002-protected-file-storage.md#amendment-2026-12-03-re-seeding-when-protected-data-becomes-available) |
| G5 | OS geofence registered only with Always access and an active worksite. Cleared otherwise | `LocationFeatureCoordinator` calls `GeofenceRegistrar.register(_:proximity:)` when `supportsBackgroundTracking` and an active worksite hold, and `clear()` otherwise. `RegionMonitor` implements it with `CLMonitor.CircularGeographicCondition` | Built |
| G6 | Initial trigger: already inside at registration reports inside | `RegionMonitor` adds the condition `assuming: .satisfied` only when the known proximity is `inside`, else `.unsatisfied`. `CLMonitor` corrects a wrong assumption with an event, which `GeofenceEventRelay` commits | Built. Real `CLMonitor` events are unverified on the simulator ([details](../features/location-tracking.md#what-the-simulator-cannot-verify)) |
| G7 | Failure to register degrades to foreground proximity, never crashes | `do/catch` in `LocationFeatureCoordinator.reconcile`. `RegionMonitor.register` throws `GeofenceRegistrationError.monitoringUnavailable` when `CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)` is false | Built |
| G8 | Single active target invariant | one `CLMonitor` named `work_location_region`. `RegionRegistrationPlan` removes every other identifier before an add. The registrar is private to `DefaultAppContainer`. See [overview.md section 8](overview.md#8-constraints-the-architecture-depends-on) | Built |
| G9 | Validation: non-empty id, latitude in -90...90, longitude in -180...180, radius in (0, 100_000], rejects NaN and infinity | throwing `init` on `GeofenceTarget` and `WorkLocation` (also run on decode) | Built |

### Worksites (registration and management)

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| W1 | Worksite list with active marker, set active, remove | `WorksitesView`, `WorksitesViewModel`. The active marker is an icon plus the word Active | Built |
| W2 | Switching active while clocked in asks for confirmation | `WorksitesViewModel.onSetActive(id:)` parks the request in `WorksitesUiState.pendingSwitch`. `onConfirmSwitchActive(id:)` records a manual clock-out of the previous worksite, then switches | Built. The confirmed switch also posts "Clocked out at X" for the worksite left, through `ClockNotifier.post` as `.recorded(withUndo: false)`, as Android does |
| W3 | Register by current location (shows captured accuracy) or by address | `WorksiteRegistrationView`, `WorksiteRegistrationViewModel`, `CaptureMode.current` / `.address` | Built. See [worksites.md](../features/worksites.md#registering-a-worksite) |
| W4 | Radius presets near 50 m, default 150 m, distant 600 m, shown in the user's measurement system | `RadiusOption`, `DistanceFormatter` | Built. The measurement system comes from the locale region until the units setting exists (`TODO(#5)` in `MeasurementSystem.swift`) |
| W5 | Forward geocoding of an address and optional reverse geocoding of a capture | `AddressGeocoder`, implemented by `PlatformAddressGeocoder`: `MKGeocodingRequest` and `MKReverseGeocodingRequest` on iOS 26 and later, `CLGeocoder` on iOS 17 to 25 | Built. The `CLGeocoder` path cannot run on the iOS 26 simulator ([details](../features/worksites.md#geocoding-and-the-ios-26-split)) |
| W6 | Reverse geocoding can be turned off in privacy settings | `PrivacySettingsStore.reverseGeocodeEnabled` (`DefaultPrivacySettingsStore` over `SecureStore`, key `privacy_settings`, default `true`). `WorksiteRegistrationViewModel` reads it at capture time | Built. The settings screen toggle (S2) writes the store |
| W7 | Address autocomplete biased near the user | `AddressAutocomplete`, implemented by `MapKitAddressAutocomplete` over `MKLocalSearchCompleter`: 250 ms debounce, 3-character minimum, top 3 results, biased by the latest fix or a one-shot fix | Built. Diverges: real on iOS, stub on Android (no key needed) |
| W8 | Worksites and active id persisted. Register replaces same id and activates if none active. Unknown id in set active is a no-op. Removing active falls back, removing last clears | `DefaultWorkLocationRepository` over `SecureStore` | Diverges: re-registering an existing id replaces it in place, where Android removes it and appends it to the end of the list. Removing the active worksite falls back to the first remaining one on both platforms, so after a re-registration the two can pick a different worksite (and list the worksites in a different order) |
| W9 | Remote data source seam for provisioned worksites (stub) | `WorkLocationRemoteDataSource` with `StubWorkLocationRemoteDataSource`, mirrored through `BestEffortMirror` | Built |
| W10 | Map of the worksite on the detail screen, shown only with Always access and an active worksite (`canShowMap`). Locked notice otherwise | `WorkLocationMapView`: SwiftUI `Map` with a `Marker` and a `MapCircle` for the radius, gated on `LocationUiState.canShowMap`. `MapLockedNoticeView` otherwise | Built. Diverges: real map on iOS, placeholder on Android. Map rendering is unverified by automation |

### Automatic attendance and notifications

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| A1 | Append-only attendance event log (`locationId`, `type`, `timestamp`, `source`) is the source of truth. Per-site last in and last out are derived | `DefaultAttendanceRepository` over `SecureStore` | Built |
| A2 | Undo the last event for a worksite | `AttendanceRepository.undoLast(locationId:)`, reached from the notification's Undo action through `ClockActionHandler` (A5) | Built |
| A3 | Auto clock on `arrived` and `departed`, choosing a strategy from the current preference on every event | `AttendanceAutoClockController` reads `ClockNotificationSettingsStore.currentPreference` on every `ProximityEvent` and maps it with `ClockNotificationStrategy.forPreference(_:)`. An event for an id that is not a registered worksite is ignored and logged. There is no duplicate filter, as on Android: `ProximityRepository` emits only on a state change | Built |
| A4 | Preference `silent`, `notifyUndo` (default), `confirm` | `ClockNotificationPreference`, persisted by `DefaultClockNotificationSettingsStore` under `clock_notification_settings` | Built |
| A5 | Notify with Undo action. Confirm notification records only when the user taps Confirm | `UserNotificationClockNotifier` registers three `UNNotificationCategory`s (Undo, Confirm with Dismiss, and recorded with no action). `ClockNotificationDelegate` hands each action to `ClockActionHandler`. Confirm records at the tap time with source `auto`, as Android does | Built. Diverges in two deliberate improvements: Undo acts only when the worksite's latest event still has the payload's type and timestamp (within 2 ms), and Confirm for a worksite that no longer exists does nothing. Android acts unconditionally in both cases. The confirm card also carries a Dismiss action that Android does not have. See [settings-and-notifications.md](../features/settings-and-notifications.md#what-an-action-tap-does) |
| A6 | Auto clock works after a background relaunch with no UI | launch-time `StartupTask`s, see overview section 8. `AttendanceAutoClockController` and `GeofenceEventRelay` are both `launchTasks`, and the controller subscribes in `prepare()` before either task runs | Built. Unit-tested through the real `DefaultAppContainer`. A real background relaunch is unverified on a device |

### Settings and data

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| S1 | Clock notification preference picker | `SettingsContentView` rows over `SettingsViewModel.onPreferenceSelected(_:)`, writing `ClockNotificationSettingsStore`. Selection shows as an icon and the selected trait | Built |
| S2 | Reverse geocoding toggle | `SettingsContentView` toggle over `SettingsViewModel.onReverseGeocodeChanged(_:)`, writing `PrivacySettingsStore` | Built |
| S3 | Delete all data: worksites, attendance, proximity state, region monitors | `SettingsViewModel.onDeleteTapped()` asks, `onDeleteConfirmed()` calls `AppDataEraser.eraseAll()`: the region, the clock notifications, then every store's `clearAll()` | Built. It also clears the preferences, the dismissed permission prompts, and the latest fix, and keeps `hasRequestedAlways` |

---

## Non-functional requirements

| # | Requirement | iOS mechanism | Status |
| --- | --- | --- | --- |
| N1 | Sensitive data (coordinates, attendance, proximity) encrypted at rest and not extractable from backups | `ProtectedFileStore`, [ADR 0002](decisions/0002-protected-file-storage.md) | Built. The protection class is unit-tested through the `writeOptions` and `directoryAttributes` constants. The on-disk check runs only on a device and is skipped on the simulator |
| N2 | Battery: no duplicate location streams. Adaptive cadence. Region monitoring for precise arrival | T1, T2, G5 | Partly built: one producer at a time, none without an active worksite, and region monitoring are built. `LocationViewModel` starts the foreground collector only for the `.foreground` producer. Current-location capture on the registration form opens its own short balanced stream (first fix, 15 s timeout, closed when the screen disappears) beside whatever producer runs. Accepted divergence. The background stream runs `liveUpdates(.default)` continuously and the cadence intervals only filter, so the redesign onto significant-change monitoring is open ([M9](../features/location-tracking.md#known-issues-and-follow-ups)) |
| N3 | Survives termination and background relaunch without losing a departure | G4, A6 | Built. Code-complete and unit-tested: the launch-time relay and controller (A6), the G4 re-seed, and `ProtectedDataReseeder`'s fixed order, which re-seeds proximity last so a recovered departure is clocked out. A real background relaunch and a real locked-boot recovery are unverified on a device |
| N4 | No crash when location services, region monitoring, or notifications are unavailable | section 5 of the overview | Built: a failed region registration is logged and the feature degrades (G7), and an ended live-update stream is reopened on the next `sync` or activation. `UserNotificationClockNotifier` never requests authorization, and when notifications are not authorized or posting fails it logs and returns, so the record is unaffected |
| N5 | Data-race safety | Swift 6 language mode, main-actor default isolation | Built (project setting) |
| N6 | Accessibility: VoiceOver labels on every control, Dynamic Type, 44 by 44 pt targets, contrast in light and dark, state not conveyed by color alone. WCAG 2.2 AA | [coding guidelines](../coding-guidelines.md#accessibility) | Planned |
| N7 | Every user-visible string localizable | `Resources/Localizable.xcstrings`. Info.plist purpose strings live in `INFOPLIST_KEY_*` build settings instead, see [coding guidelines](../coding-guidelines.md#strings-and-localization) | Built for the screens that exist (attendance home, location controls and detail, location permission dialogs, worksite list and registration, settings, clock notifications). Each new screen adds its keys |
| N8 | Light and dark appearance for every screen, with a `#Preview` for each | [coding guidelines](../coding-guidelines.md#views-and-previews) | Built for the screens that exist (attendance home and its components, location detail, worksite list and registration, settings). Each new screen adds its previews. Appearance is unverified by automation |
| N9 | Privacy: purpose strings for location, a privacy manifest declaring required-reason APIs and collected data, no tracking | `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription` and `INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription` in `project.pbxproj`. `Resources/PrivacyInfo.xcprivacy`: tracking false, no required-reason APIs, precise and coarse location collected, linked, for app functionality | Built |
| N10 | No logging of coordinates or addresses at default level | `Logger` with `privacy: .private` | Planned |
| N11 | No leaks across view and task lifetimes | Instruments Leaks, `[weak self]` in long-lived closures, tasks cancelled on teardown | Planned |
| N12 | Automated gate: build with warnings as errors, unit tests, UI tests | [playbooks/testing.md](../playbooks/testing.md), `.github/workflows/ios-tests.yml` | Built (workflow) |

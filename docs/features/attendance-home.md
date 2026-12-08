# Attendance Home Screen

The attendance home screen is the root of `RootView`'s `NavigationStack`. It shows today's date, a
greeting, a clock that ticks every second, the current clock status, one button that clocks the
user in or out manually, and one location control. It delivers parity rows F1 to F8 (F7 diverges:
there is no profile button). The setup
chip's permission flow is in [location-permissions.md](location-permissions.md), and the worksite
screens the toolbar and the chips open are in [worksites.md](worksites.md).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `App/RootView.swift` | creates `AttendanceViewModel`, `LocationViewModel`, and `LocationPermissionViewModel` once, owns the toolbar (Manage Worksites and settings buttons), `navigationDestination(for: Route.self)`, the `locationPermissionHost(viewModel:)` modifier, the scene-phase calls into `LocationViewModel`, and the launch intro overlay ([brand-and-launch.md](brand-and-launch.md#the-launch-intro)) |
| `App/Route.swift` | `settings`, `legalDocument(id:)`, `locationDetail`, `worksites`, `worksiteRegistration` |
| `UI/Attendance/AttendanceView.swift` | container: passes `uiState`, `LocationViewModel.uiState`, and closures down. Refreshes the date every minute and when the scene becomes active. Posts a VoiceOver announcement when the clock status changes |
| `UI/Attendance/AttendanceContentView.swift` | stateless screen layout, plus `locationControlSlot`, which holds one location control, and the approximate-location notice |
| `UI/Location/LocationViewModel.swift`, `UI/Location/LocationUiState.swift` | the location state the slot and the detail screen read, and the foreground collector ([location-tracking.md](location-tracking.md#choosing-the-producer)) |
| `UI/Location/LocationPill.swift`, `UI/Location/AddWorksiteChip.swift`, `UI/Location/LocationSetupChip.swift` | the three controls the slot chooses between |
| `UI/Location/LocationDetailView.swift`, `LocationDetailContentView.swift`, `WorkLocationMapView.swift`, `MapLockedNoticeView.swift`, `LocationNoticeView.swift`, `ProximityStatusRow.swift` | the detail screen the pill opens |
| `UI/Attendance/AttendanceViewModel.swift` | derives `AttendanceUiState` from `AttendanceRepository` and `WorkLocationRepository`, records manual clock events |
| `UI/Attendance/AttendanceUiState.swift` | raw fields plus the display rules (`isClockedIn`, `attendanceClockIn`, `attendanceClockOut`, `status`) |
| `UI/Attendance/AttendanceUiState+Presentation.swift` | `Status.message`, the status line text, shared by the card and the announcement |
| `UI/Attendance/AttendanceUiState+Preview.swift` | `#Preview` fixtures, `DEBUG` only |
| `UI/Attendance/GreetingHeaderView.swift`, `ClockCardView.swift`, `LiveClockView.swift` | components |
| `UI/Settings/SettingsView.swift` | the settings screen the settings button pushes, through `LazyViewModelHost` ([settings-and-notifications.md](settings-and-notifications.md#the-settings-screen)) |

---

## Which record the clock button writes to

The button records against the active worksite's id. With no active worksite it records against
`AttendanceLocationID.generalTimeclock` (`"__general_timeclock__"`, the same value as Android), so
the app works as a plain timeclock before any worksite is registered. The status card reads the
same record, so what the button writes is what the card shows.

```mermaid
sequenceDiagram
    participant CCV as ClockCardView
    participant AVM as AttendanceViewModel
    participant AR as AttendanceRepository
    participant WLR as WorkLocationRepository
    CCV->>AVM: onClockIn()
    AVM->>WLR: currentActiveWorkLocation
    WLR-->>AVM: WorkLocation? (nil means general timeclock)
    AVM->>AR: recordClockIn(locationId, source: .manual)
    AR-->>AVM: attendance publisher, [String: LocationAttendance]
    AVM-->>CCV: uiState.record for the same id
```

The diagram leaves out persistence. `DefaultAttendanceRepository` writes the event log through
`SecureStore` and queues a no-op remote push through `BestEffortMirror`, described in
[storage-and-proximity.md](storage-and-proximity.md).

---

## The location control

`AttendanceContentView.locationControlSlot` shows exactly one control, chosen from
`LocationUiState` (F4):

| Condition | Control | A tap |
| --- | --- | --- |
| `isSetUp` (access granted and an active worksite) | `LocationPill` | pushes `Route.locationDetail` |
| access granted, no worksite | `AddWorksiteChip` ("Add Worksite") | pushes `Route.worksiteRegistration` |
| access not granted | `LocationSetupChip` ("Set Up Location") | calls `LocationPermissionViewModel.onSetupRequested` |

The pill shows the worksite name, the proximity as an icon and words (`ProximityState.symbolName`
and `label`), and the distance from the latest fix once one exists. Below the slot,
`LocationNoticeView(kind: .approximate)` appears when access is granted without precise location.

`LocationSetupChip` keeps its `.whenInUse` and `.always` branches, with the labels Limited Location
Access (`location.access.limited`) and Location On (`location.access.full`), for component parity
with Android. The home screen never reaches them, because a granted user sees the pill or
`AddWorksiteChip`. Android's home screen behaves the same way (parity F5).

The detail screen (`LocationDetailView`) shares the `LocationViewModel` instance with this screen,
so opening it starts no second collector. It shows the worksite name and address, the proximity,
the distance, a tracking line, the map or a locked notice, the last clock-in and clock-out, and a
Manage Worksites button. The map shows only when `canShowMap` holds (Always access and an active
worksite, W10). The tracking line comes from `LocationUiState.trackingDisplay`, which reads the
selected producer and not `TrackingStatus`
([why](location-tracking.md#choosing-the-producer)).

The toolbar holds Manage Worksites (`AccessibilityID.Main.worksitesButton`, pushes
`Route.worksites`) beside Settings on the trailing side. Android puts Manage Worksites in an
overflow menu. A visible button is an accepted divergence (parity F4). There is no profile button:
Android's does nothing, and a control that does nothing was removed until a profile screen is
specified (parity F7).

---

## Display rules

`AttendanceUiState` holds the rules so the views never re-derive them.

| State | Status line | Button |
| --- | --- | --- |
| no events for the record | none | Clock in |
| clocked in | "Clocked in at <time>" | Clock out |
| clocked out manually | "Clocked out at <time>" | Clock in |
| clocked out automatically | none | Clock in |

An automatic clock-out stays off this screen, matching Android (F8). The rule is
`AttendanceUiState.attendanceClockOut`. The detail screen uses a different rule,
`LocationUiState.detailClockOut`, which shows a clock-out of any source when it is newer than the
last clock-in. Automatic events come from `AttendanceAutoClockController` (parity A3,
[settings-and-notifications.md](settings-and-notifications.md#how-auto-clock-runs)). An automatic
clock-in does show here, as "Clocked in at <time>", because the rule hides only an automatic
clock-out. The UI tests seed an automatic clock-out with `-uiTestingAttendance autoClockOut`.

A clock event can happen off screen: an automatic one, or a notification action. When
`AttendanceUiState.status` changes, `AttendanceView` posts `Status.message` as a VoiceOver
announcement, so the status line is heard as well as shown (WCAG 4.1.3).

`LiveClockView` uses `Theme.Typography.clockAccessible` (`.title`) at accessibility text sizes and
`Theme.Typography.clock` (`.largeTitle`) otherwise. It does not shrink text with
`minimumScaleFactor`, which would undo the user's size choice.

---

## Changing the screen

- **Adding a string:** add the key to `Resources/Localizable.xcstrings` as
  `attendance.<element>.<purpose>` and reference it with `LocalizedStringResource`.
- **Adding an interactive element:** add its identifier to `AccessibilityID.Attendance` and copy the
  same literal into the `ID` enum in `EmployeeAttendanceUITests/AttendanceHomeUITests.swift`.
- **Changing the location control:** keep `locationControlSlot` to one control. The choice reads
  `LocationUiState.isSetUp` and `isGranted`, so change the rule there, not in the view.
- **Adding a destination:** add a `Route` case and its branch in `RootView`. A view model that
  only that screen uses goes through `LazyViewModelHost`, as the worksite screens do. A view model
  that two destinations share is created once in `RootView`'s `ViewModels` holder
  ([overview.md section 5](../architecture/overview.md#5-lifetimes-and-scopes)).

The greeting text is a fixed string (`attendance.greeting.title`). The date name comes from
`AttendanceViewModel.todayDateName`, which formats with the injected `now`, `calendar`, and `locale`.

---

## Tests

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/UI/AttendanceViewModelTests.swift` | date name and midnight rollover, which record the button writes to, the manual versus automatic clock-out rule, release of the view model |
| `EmployeeAttendanceTests/Attendance/DefaultAttendanceRepositoryTests.swift` | the event log, derivation, undo, persistence |
| `EmployeeAttendanceTests/UI/LocationViewModelTests.swift` | `isSetUp`, `canShowMap`, approximate-only, the collector start and stop rules, the tracking display, distance, the detail record and `detailClockOut`, release of the view model |
| `EmployeeAttendanceUITests/AttendanceHomeUITests.swift` | greeting and date shown, the clock ticks, clock in then out toggles the button and status, settings navigation (it waits for `settings.preference.notifyUndo`) |
| `EmployeeAttendanceUITests/LocationHomeUITests.swift` | which control shows for each access and worksite combination, the pill's proximity and distance, the pill opening the detail screen, the map versus the locked notice, Manage Worksites from the detail screen, a manual clock-out showing and an automatic one staying off the screen, arriving at the worksite clocking the user in automatically |

---

## Known issues and follow-ups

- The appearance of the screen, the pill, the chips, the detail screen, and their previews is
  unverified by automation, and so is map rendering. No screenshot tool is chosen yet
  ([testing.md](../playbooks/testing.md#open-decision-screenshot-tests)).
- The detail screen's While Using notice (`LocationNoticeView(kind: .degraded)`) is text only.
  Making it a button that calls `onSetupRequested`, so a user can reach the Always upgrade from the
  app, is an open option and not a defect. Android has no such path either, and nobody has asked
  for it.

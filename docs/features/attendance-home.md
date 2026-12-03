# Attendance Home Screen

The attendance home screen is the root of `RootView`'s `NavigationStack`. It shows today's date, a
greeting, a clock that ticks every second, the current clock status, and one button that clocks
the user in or out manually. It delivers parity rows F1, F2, F3, and F7. The location slot holds
a minimal setup chip (F5), described in [location-permissions.md](location-permissions.md). The
pill and the choice between chip and pill (F4, F6) are not built yet.

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `App/RootView.swift` | creates `AttendanceViewModel` and `LocationPermissionViewModel` once, owns the toolbar (profile and settings buttons), `navigationDestination(for: Route.self)`, and the `locationPermissionHost(viewModel:)` modifier |
| `App/Route.swift` | `Route.settings`, the only destination so far |
| `UI/Attendance/AttendanceView.swift` | container: passes `uiState`, the access level from `LocationPermissionViewModel`, and closures down, refreshes the date every minute and when the scene becomes active |
| `UI/Attendance/AttendanceContentView.swift` | stateless screen layout, plus `locationControlSlot`, which holds `LocationSetupChip` |
| `UI/Attendance/AttendanceViewModel.swift` | derives `AttendanceUiState` from `AttendanceRepository` and `WorkLocationRepository`, records manual clock events |
| `UI/Attendance/AttendanceUiState.swift` | raw fields plus the display rules (`isClockedIn`, `attendanceClockIn`, `attendanceClockOut`, `status`) |
| `UI/Attendance/AttendanceUiState+Preview.swift` | `#Preview` fixtures, `DEBUG` only |
| `UI/Attendance/GreetingHeaderView.swift`, `ClockCardView.swift`, `LiveClockView.swift` | components |
| `UI/Settings/SettingsView.swift` | placeholder pushed by the settings button until S1 to S3 land |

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

## Display rules

`AttendanceUiState` holds the rules so the views never re-derive them.

| State | Status line | Button |
| --- | --- | --- |
| no events for the record | none | Clock in |
| clocked in | "Clocked in at <time>" | Clock out |
| clocked out manually | "Clocked out at <time>" | Clock in |
| clocked out automatically | none | Clock in |

An automatic clock-out stays off this screen, matching Android. Nothing records automatic events
yet. They arrive with the auto clock controller (parity A3).

---

## Changing the screen

- **Adding a string:** add the key to `Resources/Localizable.xcstrings` as
  `attendance.<element>.<purpose>` and reference it with `LocalizedStringResource`.
- **Adding an interactive element:** add its identifier to `AccessibilityID.Attendance` and copy the
  same literal into the `ID` enum in `EmployeeAttendanceUITests/AttendanceHomeUITests.swift`.
- **Adding the location pill:** `locationControlSlot` in `AttendanceContentView` holds
  `LocationSetupChip`, driven by `locationAccess` alone. Keep the slot to one control, either the
  setup chip or the pill, chosen by `isSetUp` (parity F4). The chip is a button that calls
  `onSetupLocation` (`LocationPermissionViewModel.onSetupRequested`) below `always`, and static text
  at `always`.
- **Adding a destination:** add a `Route` case and its branch in `RootView`.

The greeting text is a fixed string (`attendance.greeting.title`). The date name comes from
`AttendanceViewModel.todayDateName`, which formats with the injected `now`, `calendar`, and `locale`.

---

## Tests

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/UI/AttendanceViewModelTests.swift` | date name and midnight rollover, which record the button writes to, the manual versus automatic clock-out rule, release of the view model |
| `EmployeeAttendanceTests/Attendance/DefaultAttendanceRepositoryTests.swift` | the event log, derivation, undo, persistence |
| `EmployeeAttendanceUITests/AttendanceHomeUITests.swift` | greeting and date shown, the clock ticks, clock in then out toggles the button and status, settings navigation |

Appearance is not covered by automation until the screenshot decision in
[../playbooks/testing.md](../playbooks/testing.md#open-decision-screenshot-tests) is made.

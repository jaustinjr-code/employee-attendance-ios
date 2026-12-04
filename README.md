# Employee Attendance (iOS)

A SwiftUI iPhone app that records employee attendance at registered worksites. It clocks the user
in and out manually, or automatically when they arrive at or leave a worksite, using Core Location
region monitoring. It is the iOS counterpart of the Android app in `employee-attendance-android`
and targets feature parity with it.

---

## Purpose

Hourly and field employees need an attendance record that does not depend on remembering to tap a
button. The app registers one or more worksites, watches the active one, and records arrival and
departure with a user-chosen level of confirmation. It stores everything on the device.

It does not sync to an attendance backend yet (the remote data source is a stub), and it does not
track location history beyond the latest fix.

Status: the architecture and parity plan are in place. Feature code is being built on `v2`.
See [docs/architecture/android-parity.md](docs/architecture/android-parity.md) for what is built.

---

## Getting started

Prerequisites: Xcode 26.0 or newer with an iOS 26 simulator runtime. No packages to install.

```bash
git clone https://github.com/jaustinjr-code/employee-attendance-ios.git
```

```bash
cd employee-attendance-ios && git switch v2
```

Build and run every test layer:

```bash
scripts/validate.sh
```

Open in Xcode and run the `EmployeeAttendance` scheme on an iPhone simulator:

```bash
open EmployeeAttendance/EmployeeAttendance.xcodeproj
```

---

## Tech stack

| Technology | Why it is here |
| --- | --- |
| Swift 6, main-actor default isolation | compile-time data-race safety for code reached by two location producers |
| SwiftUI, `NavigationStack`, Observation | UI, typed routing, view-model state |
| Combine | multicast state and event streams below the view model ([ADR 0001](docs/architecture/decisions/0001-combine-for-repository-streams.md)) |
| Core Location (`CLMonitor`, `CLLocationUpdate`, `CLBackgroundActivitySession`) | region monitoring and adaptive tracking ([ADR 0003](docs/architecture/decisions/0003-clmonitor-region-monitoring.md)) |
| UserNotifications | clock notifications with Undo and Confirm actions |
| MapKit | worksite map, address autocomplete, geocoding |
| Swift Testing, XCUITest | unit and UI tests |

Minimum iOS version: 17.0. There are no third-party dependencies
([ADR 0004](docs/architecture/decisions/0004-no-third-party-dependencies.md)).

---

## Resources

| Document | What it covers |
| --- | --- |
| [docs/README.md](docs/README.md) | index of all documentation |
| [docs/onboarding.md](docs/onboarding.md) | access, setup, first change |
| [docs/coding-guidelines.md](docs/coding-guidelines.md) | the rules a review cites |
| [docs/architecture/overview.md](docs/architecture/overview.md) | layers, threading, invariants |
| [docs/architecture/android-parity.md](docs/architecture/android-parity.md) | requirements and build status |
| [docs/playbooks/](docs/playbooks/) | testing, adding a feature, change impact, docs workflow |
| [docs/features/](docs/features/) | guides to built features: the attendance home screen and its location controls, the storage, proximity, and startup foundations, location permissions, location tracking with region monitoring, worksite management and registration, and auto clock with its notifications and the settings screen ([settings-and-notifications.md](docs/features/settings-and-notifications.md)) |

CI: `.github/workflows/ios-tests.yml` (validation gate), `.github/workflows/code-review.yml`
(Claude review on pull requests), `.github/workflows/docs-sync.yml` (documentation follow-up).

---

## Usage guidance

Branch from `v2` and open pull requests against `v2`. Start from a `Planned` row in the parity
matrix, follow [docs/playbooks/adding-a-feature.md](docs/playbooks/adding-a-feature.md), and run
`scripts/validate.sh` before you open the pull request. Conventions are summarized in
[docs/coding-guidelines.md](docs/coding-guidelines.md).

---

## Reporting issues

File bugs as GitHub issues on this repository with the iOS version, device or simulator, the
worksite radius, the clock notification preference, and steps to reproduce. Report security
problems privately to the repository owner through a GitHub security advisory, not a public issue.

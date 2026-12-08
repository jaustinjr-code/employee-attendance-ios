# Onboarding

You can build, test, and run the app on a simulator within an hour of cloning. This page covers
access, setup, a first change, and where the rules live.

---

## Access

| What | Why | Who grants it |
| --- | --- | --- |
| GitHub repository `jaustinjr-code/employee-attendance-ios` | clone, branch, open pull requests | repository owner |
| Apple Developer team `V24WYDFG68` | run on a physical device (region events, significant-change relaunch, and notification actions need one) | repository owner |
| Read access to `employee-attendance-android` | it is the behavioral reference for every feature | repository owner |

The simulator needs no Apple Developer account.

---

## Setup

Prerequisites: macOS with Xcode 26.0 or newer, and an iOS 26 simulator runtime (Xcode, Settings,
Components).

```bash
git clone https://github.com/jaustinjr-code/employee-attendance-ios.git
```

```bash
cd employee-attendance-ios && git switch v2
```

```bash
scripts/validate.sh
```

A green run prints `==> all: passed`. Open the project in Xcode:

```bash
open EmployeeAttendance/EmployeeAttendance.xcodeproj
```

Pick the `EmployeeAttendance` scheme and an iPhone simulator, then run.

---

## Branches

`v2` is the integration branch for the iOS rebuild. Branch from it and merge back into it. Do not
push to `main` or edit other branches.

```
feature/<author>/<slug>      feature/claude/location-permissions
fix/<author>/<issue>-<slug>  fix/claude/12-region-relaunch
docs/<author>/<slug>         docs/jaustinjr/ios-architecture
```

---

## A first change

1. Pick a `Planned` or `Partly built` row in
   [architecture/android-parity.md](architecture/android-parity.md). Every functional row is built
   or deliberately diverges, so the open work is N11 (Instruments Leaks), the known issues in the
   feature guides, and the developer TODOs in
   [playbooks/app-store-readiness.md](playbooks/app-store-readiness.md#todo).
2. Read the Android implementation it names.
3. Follow [playbooks/adding-a-feature.md](playbooks/adding-a-feature.md).
4. Run `scripts/validate.sh`, flip the row to `Built`, and open a pull request against `v2`.

---

## Where the rules live

| Topic | Document |
| --- | --- |
| Layers, threading, invariants | [architecture/overview.md](architecture/overview.md) |
| Conventions a review cites | [coding-guidelines.md](coding-guidelines.md) |
| Tests and the validation gate | [playbooks/testing.md](playbooks/testing.md) |
| Shipping to the App Store | [playbooks/app-store-readiness.md](playbooks/app-store-readiness.md) |

---

## Checklist

- [ ] `scripts/validate.sh` passes on your machine
- [ ] The app runs on a simulator
- [ ] You read overview section 8
- [ ] You know which parity row you are delivering

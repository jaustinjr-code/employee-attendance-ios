# Employee Attendance iOS: Developer Documentation

Documentation for building and maintaining the iOS app. Open the row that answers your question.

| If you want to | Read |
| --- | --- |
| Get the app building and running | [onboarding.md](onboarding.md) |
| Know the rules a review cites | [coding-guidelines.md](coding-guidelines.md) |
| Understand the layers, threading, and invariants | [architecture/overview.md](architecture/overview.md) |
| See what is built versus planned, against the Android app | [architecture/android-parity.md](architecture/android-parity.md) |
| Know why a technology was chosen | [architecture/decisions/](architecture/decisions/) |
| Validate a change and pick the right test | [playbooks/testing.md](playbooks/testing.md) |
| Add a feature the way this repository does | [playbooks/adding-a-feature.md](playbooks/adding-a-feature.md) |
| Know what breaks if you change file X | [playbooks/change-impact-map.md](playbooks/change-impact-map.md) |
| Keep docs in step with code | [playbooks/documentation-workflow.md](playbooks/documentation-workflow.md) |
| Prepare a build for App Review | [playbooks/app-store-readiness.md](playbooks/app-store-readiness.md) |
| Know why an old design was replaced | [architecture/legacy.md](architecture/legacy.md) |

## Decision records

| ADR | Decision |
| --- | --- |
| [0001](architecture/decisions/0001-combine-for-repository-streams.md) | Combine subjects for repository state and events |
| [0002](architecture/decisions/0002-protected-file-storage.md) | Protected, backup-excluded files for sensitive data |
| [0003](architecture/decisions/0003-clmonitor-region-monitoring.md) | `CLMonitor` region monitoring, iOS 17 minimum |
| [0004](architecture/decisions/0004-no-third-party-dependencies.md) | No third-party code without approval. Warnings are errors |
| [0005](architecture/decisions/0005-significant-change-background-producer.md) | Significant-change background producer, no background location mode |

## Feature guides

Feature guides live in `features/` and are created with the code they describe.

| Guide | Open it when you |
| --- | --- |
| [features/attendance-home.md](features/attendance-home.md) | change the home screen, the clock button, the location control (pill and chips), the location detail screen, or the toolbar and routes |
| [features/worksites.md](features/worksites.md) | change the worksite list, the switch confirmation, the registration form, geocoding, autocomplete, or how the reverse-geocode setting is read |
| [features/settings-and-notifications.md](features/settings-and-notifications.md) | change auto clock, the clock notification preference, notification categories and actions, the notification delegate, the settings screen, or delete all data (`EraseGeneration`, the cache cleaner) |
| [features/storage-and-proximity.md](features/storage-and-proximity.md) | add a persisted repository (`DegradedPersistence`, `DegradedSetting`, the reseeder list), feed proximity, or add startup work (`prepare()`) |
| [features/location-permissions.md](features/location-permissions.md) | change the permission sheets, the setup chip, what persists under `location_permission`, or the purpose strings |
| [features/location-tracking.md](features/location-tracking.md) | change the location producers or their cadence, significant-change monitoring, `TrackingLaunchTask`, the tracking status, region registration, the launch relay, the coordinator, or the re-seed order after a locked launch |
| [features/legal.md](features/legal.md) | change the privacy policy or support text, add a legal document, change the support contact, or change code the privacy policy describes |
| [features/brand-and-launch.md](features/brand-and-launch.md) | change a color token or its contrast, the app icon, the launch screen, the launch intro, or icon usage, or look up which brand assets are missing |

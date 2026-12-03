# 0002: Protected file storage for sensitive data

Status: Accepted (2026-12-02)

## Context

Android stores worksite coordinates, attendance history, proximity state, and settings in
`EncryptedSharedPreferences` so a rooted device or a backup extraction cannot read them. The iOS
app must deliver the same protection (parity row N1). It must also read proximity state during a
background relaunch, which can happen while the device is locked.

## Decision

A `SecureStore` protocol saves and loads `Codable` values by key. The default
`ProtectedFileStore` writes one JSON file per key under Application Support with
`FileProtectionType.completeUntilFirstUserAuthentication` and sets
`URLResourceValues.isExcludedFromBackup = true`. Writes are atomic (`Data.write(to:options:)` with
`.atomic`) and go through a serial actor. `InMemorySecureStore` backs unit tests.

## Consequences

- Data is encrypted by the OS with a key that is unavailable before the first unlock after boot.
  It is readable after that, which background relaunch requires.
- Data is excluded from iCloud and device backups, so a restore to a new phone starts empty. That
  matches the Android behavior.
- Complete protection (`.complete`) is ruled out because a region event while locked would fail
  to read proximity state and drop a departure.
- There is no migration path from an earlier format because there is no earlier format. The first
  schema change needs a version field. Every stored type carries `schemaVersion` from day one.

## Alternatives considered

- Keychain: suited to small secrets, not a growing attendance log.
- `UserDefaults`: stored as a plain plist and included in backups.
- SwiftData or Core Data: adds a persistence framework for a few small documents, and the app
  template's SwiftData code was never used.

## Amendment (2026-12-02): consequences of unreadable entries

These consequences were found while building `ProtectedFileStore`. The decision is unchanged.

- A file that exists but cannot be read (for example, protected data is unavailable before the
  first unlock after boot) makes `SecureStore.load` throw `SecureStoreError.unavailable`. Only
  file-not-found is cached as absent, so a later read can succeed once the data is readable. A
  repository that sees `unavailable` at construction seeds empty state, keeps working in memory,
  and refuses to write that key, because a write would replace real data with the empty state.
  `DefaultWorkLocationRepository`, `DefaultAttendanceRepository`, and `SecureProximityStateStore`
  all follow this rule.
- A repository seeded during a locked relaunch stays on its in-memory state for the life of the
  process. Re-seeding on `UIApplication.protectedDataDidBecomeAvailableNotification` is a known
  follow-up, owned by the region-monitoring work item (parity G5).

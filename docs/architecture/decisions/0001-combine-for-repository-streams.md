# 0001: Combine for repository streams

Status: Accepted (2026-12-02)

## Context

The Android app's repositories expose `StateFlow` for current truth and `SharedFlow` (replay 0)
for transitions. Several consumers subscribe to the same repository: `LocationFeatureCoordinator`,
`AttendanceAutoClockController`, and view models. Swift's `AsyncStream` is single-consumer, and
the multi-consumer `Observations` sequence needs iOS 26, above the iOS 17 minimum.

## Decision

Repositories hold a `CurrentValueSubject<T, Never>` for state and a `PassthroughSubject<T, Never>`
for events. They expose `AnyPublisher` plus a synchronous `current` value. Consumers that need
`async` iteration use `publisher.values`. View models are `@Observable` and copy values in from a
subscription. Views never import Combine.

## Consequences

- Multicast and replay semantics match Android without a third-party package.
- `PassthroughSubject` drops events with no subscriber. A late subscriber misses earlier events,
  exactly like Android's replay 0. Auto clock must subscribe during launch (overview section 8).
- Two observation systems coexist: Combine below the view model, Observation above it. The view
  model is the only place they meet.
- `.values` buffers without limit. Consumers must not do slow work inline on an event stream.

## Alternatives considered

- `AsyncStream` per subscriber with a hand-written broadcaster: more code to own and test.
- Observation only (`@Observable` repositories): no event semantics, and `withObservationTracking`
  fires once per registration, which makes reconcile loops awkward below iOS 26.
- `AsyncAlgorithms`: a third-party package. See [0004](0004-no-third-party-dependencies.md).

## Amendment (2026-12-02): naming the synchronous read

The decision above says "a synchronous `current` value". The code names that read after its
publisher with a `current` prefix, because one repository can expose more than one state stream
and a single `current` would be ambiguous: `ProximityRepository.currentProximity`,
`WorkLocationRepository.currentWorkLocations` and `currentActiveWorkLocation`, and
`AttendanceRepository.currentAttendance`. New repositories follow the `currentX` form. The decision
itself is unchanged.

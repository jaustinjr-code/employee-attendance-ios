# 0004: No third-party dependencies without approval, and warnings as errors

Status: Accepted (2026-12-02)

## Context

The Android app limits dependencies to its version catalog and requires explicit approval for
anything new (LeakCanary is the one standing exception). Its lint job blocks on errors. iOS has no
built-in linter equivalent to Android Lint, and adding SwiftLint is itself a new dependency.

## Decision

- No Swift package, binary framework, or build plugin is added without the developer's explicit
  approval in the conversation or issue that introduces it.
- The static gate is the compiler. CI builds with `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES` and
  `GCC_TREAT_WARNINGS_AS_ERRORS=YES`, under Swift 6 strict concurrency. A warning on a pull request
  fails the run.
- Leak checking uses Instruments (Leaks, Allocations) and Xcode's Memory Graph Debugger, which
  ship with Xcode and need no approval.

## Consequences

- Deprecation warnings fail CI. A deprecated API is wrapped in an `if #available` branch or
  replaced in the change that surfaces it.
- Style issues a linter would catch are the reviewer's job until a linter is approved.
- Screenshot testing has no tool yet. Picking one is an open decision in the testing playbook.

## Alternatives considered

- SwiftLint or SwiftFormat as build plugins: reasonable, deferred until the developer approves them.

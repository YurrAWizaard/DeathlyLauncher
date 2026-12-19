# Phase 3 Events QA

## Verification

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build --filter EventsTests
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build
```

Swift 6.0.3 on x86-64 Linux built the package and reported 11 Events tests and 23 package tests, with zero failures. The tests use synthetic fixtures and make no requests to the live endpoint.

| Check | Result |
| --- | --- |
| Request contract | PASS. Tests captured the exact current and next-week HTTPS URLs and verified two parallel requests shared by concurrent calls to one store. Source review confirmed GET, an ephemeral session, disabled cookies, absent credential storage, a five-second timeout and rejection of redirects. |
| Ordering and presentation data | PASS. Tests covered current-before-next ordering, duplicate and earlier next-week suppression, absent week and event fields, empty weeks, local date formatting, omission of Unknown guild and duration, and rejection of malformed or insecure link targets. |
| Cache format and freshness | PASS. Tests covered UTF-8 round-trip without a BOM, missing or invalid timestamps, 24-hour freshness boundary, atomic writes by source review, and no network calls or file rewrite with a fresh cache. |
| Offline and failures | PASS. Tests covered stale and empty fallback, corrupt cache, timeout warnings, invalid response, a durable gate persisted before requests and read across newly created stores, and no network requests if the attempt marker cannot be written. Warnings contain fixed text. |
| Scope | PASS. This is the Events data layer. It exposes schedule results and warnings for later UI integration. Review found no game launch, login or patch operations. |

## Not tested

- Native macOS build and execution, deployed URLSession behavior against the live service, certificate handling, and redirect handling against a real server.
- SwiftUI event panel, Activity display, actual browser opening, and macOS date formatting at runtime.
- Independent application processes concurrently writing to the same cache. The concurrent fixture covers callers of one store.

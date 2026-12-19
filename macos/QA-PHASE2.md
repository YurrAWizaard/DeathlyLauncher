# Phase 2 QA

I reviewed the macOS Swift package and ran its portable tests with Swift 6.0.3 on x86-64 Linux. The macOS deployment target is Ventura 13.

## Verification commands

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift --version
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build
bash -n macos/diagnose.sh
python3 macos/Tests/test_diagnostic.py -v
git status --short --branch
git diff --check 39c7784
```

## Results

| Scope | Result |
| --- | --- |
| Package and models | PASS. `Build complete!` and `Executed 12 tests, with 0 failures (0 unexpected)`. The package exposes a library and declares macOS 13. Models cover Wizard101 US, Wizard101 EU and Pirate101 US plus the six documented scale choices. |
| Install discovery | PASS. Four tests cover an empty inventory, wrong game, unsupported EU install selection, malformed and nested bundles, invalid executable paths, escaping symlinks, duplicate roots, multiple candidates and a moved selection requiring reconfirmation. |
| Settings | PASS. Five tests cover manual-login defaults, ordered UUID deduplication, round trips with Unicode paths, private file modes, atomic replacement, preserving corrupt settings, and rejecting remote or credential-bearing install URLs. |
| Logging | PASS. Three tests cover typed messages, bounded visible activity, DEBUG retention on disk, UTC daily files and 14-day pruning, private permissions, and recovery when a log write fails. The logger has no free-form data parameter for credentials, usernames or paths. |
| Diagnostic regression | PASS. Bash syntax exited 0. The synthetic diagnostic printed `Ran 1 test` and `OK`. |
| Scope and workflow | PASS. Phase 2 changes reviewed under `macos/` and `.github/workflows/macos.yml`. YAML parsed with PyYAML. The workflow uses a macOS runner, read-only contents permission and checkout with credential persistence disabled. It runs Bash syntax, the diagnostic fixture and Swift tests. |
| Documentation and execution boundary | PASS. The Phase 2 discovery section labels matches as Settings candidates and documents the unsupported or omitted region/client cases. Source review found no game start, stop or login execution path and no credential storage. Actual vendor bundle metadata awaits diagnostic evidence. Events code belongs to a separate phase. |

SwiftPM reported inaccessible user cache directories in the sandbox. The initial Linux build identified a nullable URL-to-path pointer at the log-file open call. The corrected build passed all checks above.

## Native validation

**NOT TESTED** on this Linux host.

- Compiling with the macOS SDK and running on macOS 13 or later.
- Default system and user Applications discovery on a Mac with installed games.
- Current KingsIsle bundle metadata, signing identity, runtime architecture and official launch behavior.
- SwiftUI integration and operations involving system permissions or Keychain.

# Phase 1 QA

The diagnostic passed Bash syntax checks and the synthetic filesystem test on Linux. This phase adds research, a Windows parity inventory and a read-only diagnostic on the `macos-launcher` branch. Native macOS validation remains pending.

## Automated checks

| Check | Command | Result |
| --- | --- | --- |
| Bash syntax | `bash -n macos/diagnose.sh` | PASS. Exit status 0 with no output. |
| Synthetic install and privacy | `python3 macos/Tests/test_diagnostic.py -v` | PASS. `test_synthetic_installations_and_redaction ... ok`, `Ran 1 test`, `OK`. |
| Linux platform guard | `/bin/bash macos/diagnose.sh` on Linux | PASS. Printed `This diagnostic requires macOS.` and exited with status 1. |
| Local ignores | `git check-ignore macos/.build/x macos/Test.app/x macos/diagnostics.txt macos/private-token.json macos/repro.log macos/accounts.json macos/config.json macos/gold.json macos/release.zip macos/cert.p12` | PASS. All ten paths matched ignore rules. |
| Branch and scope | `git branch --show-current` and `git diff --name-only 6141dd5 HEAD` plus `git status --short` | PASS. Branch `macos-launcher`. Changes observed under `macos/` only. |
| Whitespace | `git diff --check 6141dd5` | PASS for tracked changes at review time. |

The synthetic test uses temporary bundles, paths and tool responses. It checks app and client discovery, extra roots, shared CrossOver tools, candidate architecture reporting, symlink handling, redaction of personal components and a username matching a path component, exclusion of an account file and dummy credential marker from output, and filesystem contents before and after execution.

Static review found metadata and file-type reads, no game execution, no process argument inspection, no log content reads, no network requests and no filesystem writes.

## Manual macOS checklist

All items below are **NOT TESTED**. Use machines with the official apps installed where available.

- Run `/bin/bash macos/diagnose.sh` on Apple silicon and Intel. Check the reported macOS version, shell architecture and arm64 hardware flag. On Apple silicon, compare native and translated shells if Rosetta is already present.
- Run with an install outside Applications by passing its absolute app or parent path as a single quoted argument. Check the output for the app, bundle metadata and recognized files while confirming that personal path components are masked.
- Compare bundle identifier, executable and candidate Wine architecture output with the installed bundles. Record which wrapper versions and game regions were present and which expected files were missing.
- Observe that the diagnostic leaves installed games, logs and settings untouched. Review output locally before sharing it privately.
- Mark actual official-app opening, client process ownership, patch detection, concurrent-instance behavior, input targeting, Keychain, signing and updates as separate future validation. The Phase 1 diagnostic inventory does not exercise those operations.

## Documentation review

- PASS. Checked 679 inline file-and-line references in `PARITY.md` against the Windows sources. The appendix has 607 classified rows. A source scan found coverage of the PowerShell output call sites and XAML content and tooltip lines, excluding logging function definitions. Spot checks covered account identity and launch order, close behavior, settings, events, Gold and updates.
- PASS. The research distinguishes documentation, historical leads and facts still requiring a Mac. Spot checks included the official EU download page, Steam requirements, the Pirate101 M-series patch announcement, Sparkle's signed-feed requirements and the Windows updater's size and SHA-256 checks. Diagnostic collection instructions match the script's read-only scope.

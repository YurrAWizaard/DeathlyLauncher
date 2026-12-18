# macOS launcher QA

This report covers the current `macos-launcher` changes. Portable tests ran on x86-64 Linux with Swift 6.0.3 and local socket permission. The tests used synthetic data, dummy credentials and injected requests. The Apple-target compiler checks syntax only.

## Results

| Scope | Result | Evidence |
| --- | --- | --- |
| Portable Swift package | PASS | 47 tests, zero failures. The suites cover install discovery, private settings, account lifecycle and ordered selection, consent and refusal, activity logging, events, Discord loopback and membership, Gold appearance, and release verification policy. |
| Read-only install diagnostic | PASS | One synthetic fixture passed. It checks discovery, extra roots, username and path redaction, exclusion of credential and log contents, and unchanged inputs. |
| SwiftUI source and known game-action boundary | PASS for source review | Apple-silicon debug and Intel release syntax parse passed. The password failure assigns view state, the account row's selection gesture respects credential availability and leaves its menu independent, and game and region appear as separate badges. Settings distinguishes install candidates, unavailable locations and launch verification. Launch reports the verification dependency. Close actions are disabled. |
| Packaging and workflow configuration | PASS for static checks | Shell syntax, plist structure, workflow YAML and ignore-pattern checks passed. The workflow selects the Intel macOS 15 runner and includes native tests, a universal local app and DMG build, and a debug fixture that checks for 12 nonempty PNGs. Compiler and packaging failures produce annotations. |
| Game discovery on installed vendor clients | NOT TESTED | Synthetic candidates passed. The current Wizard101 US and Pirate101 US bundle, runtime and process layouts require the on-Mac diagnostic. Wizard101 EU and Steam lack a verified Mac path. |
| Native UI, Keychain, live Discord and events | NOT TESTED | Linux cannot validate SwiftUI runtime, browser integration, Keychain entitlements or the live services. |
| Signed distribution and update replacement | NOT TESTED | Release policy and feed matching passed fixture tests. Developer ID signing, notarization, Gatekeeper, native archives, Keychain continuity and a signed Sparkle upgrade across real builds require macOS verification. |

No failures remained in the portable acceptance run. See the [Phase 4 detailed report](QA-PHASE4.md) for the signature handoff and redirect boundary.

## Hosted macOS results

| Scope | Result | Evidence |
| --- | --- | --- |
| Intel macOS 15 native Swift build and tests | PASS | GitHub Actions built SwiftUI and passed the Swift suite and read-only diagnostic fixture on the Intel runner. [Run 50232161229](https://github.com/YurrAWizaard/DeathlyLauncher/actions/runs/50232161229) |
| Intel macOS 15 local app and DMG packaging | PASS | The rerun produced the local app and verified the disk image. The script verified both architecture slices for the executable and embedded Sparkle binaries. The earlier attempt stopped at the incorrect `lipo -verify_arch` argument order. [Successful rerun](https://github.com/YurrAWizaard/DeathlyLauncher/actions/runs/50232161229), [Earlier failure](https://github.com/YurrAWizaard/DeathlyLauncher/actions/runs/50231577889) |
| Debug screenshots | FAIL on the recorded run. Revised capture NOT TESTED | Screenshot capture timed out. The revised debug entry renders the 12 fixture views in a separate AppKit hosting window without waiting on the main SwiftUI scene or sheets. CI builds the debug executable and invokes it directly. Apple-target source parsing and workflow checks passed. [Run 50232161229](https://github.com/YurrAWizaard/DeathlyLauncher/actions/runs/50232161229) |

## Commands

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build
export LD_LIBRARY_PATH=/tmp/deathly-swift/lib
find macos/Sources macos/Tests/LauncherCoreTests -name '*.swift' -print0 | xargs -0 /tmp/deathly-swift/usr/bin/swiftc -frontend -parse -D DEBUG -target arm64-apple-macosx13.0
find macos/Sources -name '*.swift' -print0 | xargs -0 /tmp/deathly-swift/usr/bin/swiftc -frontend -parse -target x86_64-apple-macosx13.0
bash -n macos/diagnose.sh
bash -n macos/build-app.sh
python3 macos/Tests/test_diagnostic.py -v
git diff --check
```

## Manual Mac checklist

1. On Apple silicon and Intel, run `/bin/bash macos/diagnose.sh` with the official Wizard101 US and Pirate101 US clients installed. Pass a quoted absolute path for an app outside Applications. Review the redacted inventory locally before sharing it privately. Confirm vendor bundle identifiers, executables, wrapper architectures and patcher layout before any launch or close implementation.
2. Build and open the app on supported macOS versions. Check first-run Settings, install status messages, labeled controls, keyboard and VoiceOver navigation, minimum-window scrolling, and every scale option. Run the debug capture fixture and inspect all 12 views.
3. Use dummy accounts to add, edit and remove, persist selection order, reveal and explicitly copy passwords, and inspect missing or inaccessible credential behavior. On a signed build, verify the Keychain state across restarts, an update and lock status.
4. Exercise the Events and Activity panels with populated, empty, stale and offline data. Confirm only valid HTTPS event links are actionable. Verify a live Discord authorization, denial, cancellation, timeout, member loss and temporary outage with a test account. Confirm Gold imagery, contrast, fallback and restore behavior.
5. Verify signed and notarized universal app and DMG artifacts under Gatekeeper. Exercise a user-initiated update between two signed builds. Confirm app restart, unchanged credentials and game processes, and safe handling of unavailable, altered or rejected update assets.

Game launch, game close, patch detection, multiple clients and automated credential delivery remain dependent on native client evidence from the diagnostic and targeted follow-up checks. The current interface supports using the official game launcher separately for manual sign-in.

# Phase 4 QA

## Portable verification

```sh
LD_LIBRARY_PATH=/tmp/deathly-swift/lib PATH=/tmp/deathly-swift/usr/bin:$PATH swift test --package-path macos --scratch-path /tmp/deathly-qa-build
export LD_LIBRARY_PATH=/tmp/deathly-swift/lib
find macos/Sources -name '*.swift' -print0 | xargs -0 /tmp/deathly-swift/usr/bin/swiftc -frontend -parse -D DEBUG -target arm64-apple-macosx13.0
find macos/Sources -name '*.swift' -print0 | xargs -0 /tmp/deathly-swift/usr/bin/swiftc -frontend -parse -target x86_64-apple-macosx13.0
bash -n macos/build-app.sh
bash macos/build-app.sh --help
bash -n macos/diagnose.sh
python3 macos/Tests/test_diagnostic.py -v
```

The Swift suite used x86-64 Linux and local socket permission for dummy loopback callbacks, with no live accounts or external requests. The Apple-target frontend command only checks source syntax.

| Check | Result |
| --- | --- |
| Portable Swift suite | PASS. `Executed 47 tests, with 0 failures (0 unexpected)`. |
| Release policy | PASS in four injected-fixture tests. Coverage includes version ordering, valid stable assets, repository and redirect restrictions, size/digest/signature rejection, appcast enclosure matching, and the 24-hour metadata cache and failed-attempt gate. A CryptoKit-conditional test uses real Ed25519 signatures and the known SHA-256 digest of a fixture on Apple platforms. That test was outside the Linux run. |
| macOS Swift syntax | PASS. The Apple-silicon debug and Intel release-style parser commands exited 0. SwiftUI, AppKit and Sparkle type checking require a macOS SDK. |
| Packaging static checks | PASS. Bash syntax and usage worked. Python plistlib parsed the info dictionary and entitlement file. The repository logo exists. Source review traced architecture checks, nested signing, local ad-hoc app and DMG generation, and release signing, notarization, stapling and signed update artifact generation. Linux correctly stopped before packaging. Ignore checks covered provisioning profiles, PFX and DER files, Keychain databases and screenshot output. |
| UI and screenshot fixture | Source reviewed. The game actions report the verification boundary without starting or terminating a game. Debug capture prepares dummy accounts and events in a temporary directory and captures 12 views without opening the browser, reading real Keychain entries or using live events. Actual capture and visual inspection are NOT TESTED. |
| CI | The previous Phase 2 core run passed on macOS-15. The current workflow adds a local universal app and DMG smoke step, plus a debug run that checks for 12 non-empty fixture PNGs. It does not publish screenshots. Current Phase 4 hosted execution is pending verification. [Phase 2 CI run](https://github.com/YurrAWizaard/DeathlyLauncher/actions/runs/50160131902) |
| Installer handoff | The initial file-URL handoff was rejected in review because Sparkle accepts only HTTP(S). The revised code preflights the HTTPS assets under the GitHub delivery allowlist, checks ZIP size and SHA-256 and verifies Ed25519. It then matches URL, version, size and the exact signature in Sparkle's signed feed. Sparkle downloads again and verifies that signature before extraction. Its downloader uses default redirect handling, so the GitHub delivery-host allowlist applies to preflight only. Native signed replacement is NOT TESTED. [Pinned Sparkle downloader](https://github.com/sparkle-project/Sparkle/blob/2.11.0/Downloader/SPUDownloader.m#L59), [Pinned Sparkle validator](https://github.com/sparkle-project/Sparkle/blob/2.11.0/Sparkle/SUUpdateValidator.m#L54) |

## Native validation

**NOT TESTED** on this host. Building with SwiftUI and AppKit, Intel and Apple-silicon app launch, rendering behavior, keyboard and VoiceOver navigation, screenshot capture, Developer ID profile and Keychain continuity, notarization, drag-to-Applications installation, live Discord, and signed update replacement and recovery require a Mac.

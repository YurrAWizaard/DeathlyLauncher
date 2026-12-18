# macOS verification, December 18, 2026

Tested on Apple silicon, macOS 15.6.1, using Xcode’s Swift 6.2.4 toolchain and the installed US wrappers. The standalone Command Line Tools did not include XCTest. Selecting Xcode per command fixed that without changing system settings. The original checkout passed 49 tests. The updated app and a separate Sol QA build each passed 59 XCTest cases before the Keychain fix. Build 7 passed 62 XCTest cases with zero failures. The Python diagnostic fixture passed separately. Prior phase reports are historical.

PASS applies to the scope and evidence in each row. No real game or Discord credentials were used. No account was signed into a game.

| Scope | Result | Evidence or remaining check |
| --- | --- | --- |
| Game discovery, manual selection validation and remembered paths | PASS | Both installed bundles discovered. Real publisher checks accepted the correct bundles and rejected a cross-game swap. Fixtures covered missing, moved, ambiguous and malformed installs and paths with spaces and parentheses. |
| US direct starts and multi-instance operation | PASS | Native Swift harness started two Wizard101 and two Pirate101 clients through the OEM wrappers. No credentials or account identifiers in launch arguments. See [research](RESEARCH.md). |
| Ticked order, duplicate suppression, mixed games | PASS | XCTest verified ordered UUID filtering with duplicates, running, missing and unsupported entries. Real session harness started both games. |
| Correct-process close | PASS | Four clients verified. Closing each in turn left all remaining clients verified. Both graceful and forced closure were observed in live probes. A repeat run exposed alternate kernel paths for the same active preloader. After checking file identity independently on each observation, the four-client isolation test passed again. A dummy child process rejected an unrelated pipe marker. No Wine environment was terminated. |
| Immediate exit, ambiguous registration, PID reuse and late handoff | PASS | Regression tests cover a failed wrapper, clean early wrapper exit, temporary missing registration, confirmed disappearance, changed birth time and conflicting clients. |
| Real unexpected crash and automatic patch handoff | NOT TESTED | No client crash was induced and no genuine update was pending. Verify Activity and official application opening on the next required update. |
| Installed revision and server log parsing | PASS | Local files confirmed. Tests covered bounded reads, stale data, truncation, rotation, numbered logs, conflicting versions and symlink rejection. The live Pirate probe found matching markers in numbered logs. |
| Consistent current version on every game start | NOT TESTED | Some starts of both games had no fresh version marker. No Wizard101 server revision confirmed. The app reports unknown and leaves the client open. |
| Manual login safety | PASS | Dummy tests cover fresh consent, stale preferences and persisted submission holds. Manual is the default. |
| Build 9 Swift suite | PASS | 71 tests with zero failures including UTF-8 framing and bounded fresh reply parsing. |
| Local build 9 packaging | PASS | arm64 and x86_64, strict signature check, matching helper digest, verified DMG and 17 fixture screenshots reviewed. |
| Isolated Wine dummy dialog | PASS | Fake form received one submission. Changed focus, unrelated processes and ambiguous controls prevented submission. |
| Existing Wizard101 process | PASS | No-input preflight stopped on an existing launcher or client. |
| Live automated sign-in and client handoff | NOT TESTED | Read-only inspection confirmed field IDs. The existing instance prevented a fresh readiness check. Player must check login, Play and client tracking. Never deliberately provoke a refusal. |
| Account add, edit, remove, reveal, persistence and failures | PASS | Mock secret store tests and isolated SwiftUI fixture exercised account creation, password-preserving edit, reveal and removal. Private metadata, selection, refusal and error handling tested. |
| Local Keychain on Apple silicon | PASS | Build 6 failed with missing entitlement -34018. Build 7 uses a separate login Keychain service with device-bound encryption. A three-process native probe and an independent ad-hoc harness using the packaged storage setting each created, reopened, edited, reopened and removed a dummy account. Neither the raw Keychain value nor JSON contained the test password in plaintext. |
| Local encryption and separation | PASS | Native tests restored a Secure Enclave key, rejected altered ciphertext, invalid records and a different account context, and confirmed separate local and release services. |
| Ad-hoc replacement, locked Mac and unsupported hardware | NOT TESTED | Check permission prompts on a changed signature and behavior on an Intel Mac without a Secure Enclave. No automatic storage fallback. |
| Provisioned Keychain persistence and explicit real clipboard copy | NOT TESTED | Verify a device-only, nonsynchronizing item across lock, restart and signed upgrade. Copy must require a click. The fixture does not write to the system clipboard. |
| Settings and safe logging | PASS | Tests covered round trip, private writes, corruption, unsafe locations, fixed log messages, retention and symlink rejection. |
| Events and offline cache | PASS | Live public fetch returned four events without warnings. Fixture tests covered 24-hour freshness, failed requests, stale fallback, bad cache and links. |
| Discord and Gold eligibility | PASS | Mock PKCE, real local callback socket, state, membership, denial, offline behavior, rotation and cancellation tests. Canceling during membership now prevents persisted unlock. |
| Live Discord account and browser callback | NOT TESTED | Player sign-in needed. |
| Visual parity and Gold | PASS | Reviewed the original 12 captures and updated 17 fixture images. Fixed collapsed Events, Settings clipping, Launch count for running accounts and header contrast. Includes 840 × 620, 720 × 480, 125% scale, Gold accent, logo and 45% background. Contrast and theme persistence tested. |
| System menus, VoiceOver, Dock icon, other scales and full manual interaction | NOT TESTED | Packaged app opened. External System Events UI automation was denied assistive access. An in-process harness confirmed all three native window controls, but did not find the SwiftUI buttons after three attempts. Fixture images capture content and dialogs without system window chrome. |
| GitHub and Sparkle validation | PASS | Public latest release V1.0.1 had the exact Windows installer and no Mac ZIP. Tests covered daily policy, stable asset scope, digest, Ed25519, signed feed binding and failure paths. |
| Universal local app and DMG | PASS | Packaging verified arm64 and x86_64 executable and Sparkle components, ad-hoc signatures and disk image checksum. Build outputs are ignored. |
| Intel hardware, notarization, distribution, signed Sparkle upgrade | NOT TESTED | Requires another machine or signed builds with provisioning and update keys. No release or tag created. |

Reproduce from the repository root using [the build instructions](README.md) and `python3 macos/Tests/test_diagnostic.py -v`. Use a fresh build number for each package. Never commit screenshots, diagnostic output or build products.

## Build 10

| Scope | Result | Evidence |
| --- | --- | --- |
| Swift tests and independent build | PASS | Both runs passed 73 tests. New cases check delayed activation, one handoff request, focus loss and stopped helpers. |
| Official form readiness | PASS | Closed input pipe reached READY then stopped. No credentials were sent. |
| Build 9 foreground check | FAIL | Native process inactive in three samples despite Wine readiness. |
| Universal local package | PASS | Both architectures, strict signature verification, matching helper digest and verified DMG. |
| Build 10 foreground handoff and live login | NOT TESTED | Existing launcher blocked a new run. Close it before testing. Check Activity for the specific stop reason. |

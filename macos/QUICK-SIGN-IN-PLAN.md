# Default quick sign-in for Wizard101 and Pirate101

**Build 15 implementation plan.** See [QA](QA.md) for completed checks and remaining live validation. The user selects saved US standalone accounts and clicks **Launch & Sign In** once. DeathlyLauncher starts each game directly and signs in using its saved credentials. No Settings toggle, recurring prompt or launch on app startup. Keep **Open for manual sign-in** as a separate action that never requests a password from Keychain.

The current [design](DESIGN.md) already supports direct launch for both games. The Windows [QuickLauncher script](../QuickLauncher.ps1) uses manual login. Its [GUI counterpart](../DeathlyLauncher.ps1) provides the reference for automatic sign-in. No changes to Windows, EU, Steam or game patching are planned.

## 1. Verify the Pirate101 client before adapting the helper

Observe a clean manual launch in the installed Mac wrapper without submitting credentials. Record window ownership, splash and loading transitions, and which log receives new data. Use sanitized fixtures to capture the sequence. Verify response formats separately with an authorized test account. Never deliberately trigger a live refusal.

| Signal | Wizard101 US | Pirate101 US |
| --- | --- | --- |
| Direct executable | WizardGraphicalClient.exe | Pirate.exe |
| Window class | Wizard Graphical Client | Client |
| Expected title | Wizard101 | Pirate101 |
| Log family relative to Bin | WizardClient*.log | Logs/Captains*.log |
| Ready for input | Fresh CLIENT Patched entry plus settling time | Fresh patch, graphics and CharacterCreation markers plus a stable verified window |
| Sign-in outcome | Fresh LOGIN RESPONSE and update evidence | Confirm success, refusal and update formats independently |

Pirate's window class and title are Windows observations. The generic class can belong to unrelated processes. Verify the exact installed client owns the window. A matching title alone was too early in a [Wizard101 live test](QA.md). If no reliable readiness signal exists, keep Pirate in manual testing until one is established.

## 2. Share the engine and isolate differences

- Keep [GameLaunch](Sources/LauncherCore/GameLaunch.swift) and [GameSession](Sources/LauncherCore/GameSession.swift) responsible for the official runner, bottle, publisher checks and process ownership. Define two fixed game profiles keyed by GameVersion. Require the account, session and helper profile to agree.
- Generalize WizardLogin.swift, WizardLoginReply.swift and Tools/WizardLogin.c. Select a known profile inside the helper. Reject unknown games, wrong owners, duplicate windows, splash screens and targets that change during input. Retain helper digest validation and private pipes. Keep credentials out of arguments, clipboard, logs and global keyboard events.
- Share log tracking with GameRevision.swift. Snapshot files before launch for readiness and revision checks, then establish a fresh boundary before submission for the reply. Handle numbered files, truncation and rotation. Reject conflicting or unattributable results. Preserve the official updater path on confirmed mismatch.
- Wait for readiness before fetching credentials. Recheck the session, selection, account identity, game, install location and credential freshness before handoff. Cancel if these change. Keep password data in memory only as long as needed.

## 3. Make the default explicit and preserve recovery

In LauncherApp.swift and LauncherDialogs.swift, show **Launch & Sign In** and a short notice that saved credentials will be submitted and automation can risk account lockout. Make this visible to upgrading users before their first launch. Remove the toggle, consent sheet and obsolete screenshot fixture. Keep paused status visible per account.

In Settings.swift, read old files regardless of the previous toggle, acknowledgement or consent version. Preserve scale, paths and ordered selections. Write a compatibility value of false for the old required autoLoginEnabled key so older builds can still decode settings without enabling submission. New builds ignore that key.

In Accounts.swift, retain existing autoLoginRefused holds and generalize reservation and confirmation to both games. Persist a hold before releasing credentials. If reservation fails, send nothing.

| Result | Behavior |
| --- | --- |
| Verified success | Clear hold and monitor game. Report any failure to persist clearance. |
| Confirmed outdated client | Clear any reservation, close only the verified new session and hand off to the official updater after closure. |
| Refusal, warning, crash or uncertain result after reservation | Keep hold across restarts. Allow manual recovery. Saving the password again clears the hold. Never retry automatically. |
| Missing helper, denied Keychain access, paused account or ambiguous target before reservation | Explain the reason in Activity and leave sign-in to the user. No new hold. |

## 4. Handle multiple accounts in selection order

Replace the single-selection condition in LauncherModel.begin with an ordered queue. Process one start and sign-in outcome at a time. Revalidate each queued account before its turn. A Wizard and Pirate selection should both sign in automatically in either order.

For two accounts of the same game, serialization alone cannot identify which running client wrote a shared log. Retain the sole-client check initially. Let the second client open for manual sign-in when attribution is ambiguous. To extend automatic login to concurrent same-game clients, prove a unique mapping from each verified Mac session to its Wine window and log stream, then test with interleaved replies. Never infer ownership from the newest file or foreground window.

## 5. Package and validate before release

1. Update build-app.sh and [macOS CI](../.github/workflows/macos.yml) together. Pin Zig 0.13.0, supply DEATHLY_ZIG, package the shared helper and verify its embedded digest. Fail release builds if missing or mismatched. Label helper-free developer builds as manual only.
2. Run `xcrun swift test --package-path macos`. Add migration tests for old true, false and absent keys, existing holds, stale selections, changed credentials, failed writes, crash recovery and mixed queues.
3. Extend the C fixture and Swift log tests for both profiles. Exercise wrong owners, duplicate windows, focus changes, slow loading, rotated logs, stale success lines, refusal, timeout and update precedence. Assert zero submissions before readiness and at most one per attempt.
4. Test the packaged app with authorized accounts on each supported wrapper, then in mixed queues. Verify the correct account enters each game, manual launch sends nothing, and no secrets appear in diagnostics. Record results in QA.md. Update README, DESIGN and PARITY after validation.

**Release criterion.** Both games must complete a verified sign-in from the default button in a packaged build. Current evidence leaves Pirate101 login behavior and the revised Wizard101 timing unconfirmed. Fixture results alone cannot establish either live outcome.

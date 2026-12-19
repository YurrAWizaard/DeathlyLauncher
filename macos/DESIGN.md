# DeathlyLauncher for macOS — design and runtime behavior

DeathlyLauncher is a native SwiftUI app that manages accounts and starts the Windows game clients inside the Wine environments provided by the official Mac apps. The official apps install and patch the games. DeathlyLauncher uses their existing files and runtimes. The Windows PowerShell launcher is outside this execution path.

This describes the working tree through the build 15 notes in [QA](QA.md). The supported targets are US standalone Wizard101 and Pirate101 on macOS 13 or later. The tested Intel Wine runtimes require Rosetta on Apple silicon. EU and Steam launches are unavailable. See [installation research](RESEARCH.md) and [platform parity](PARITY.md).

## System boundaries

```mermaid
flowchart TD
    UI[SwiftUI views and dialogs] --> M[LauncherModel]
    M --> S[Settings, accounts and theme stores]
    S --> D[Local JSON]
    S --> K[Keychain]
    M --> E[Events and Discord Gold]
    E --> K
    E --> N[Events API and Discord]
    M --> P[InstallDiscovery and GameLaunch]
    P --> G[GameSession]
    G --> W[Official Wine runtime]
    W --> C[Game client]
    C --> L[Client logs]
    L --> R[GameRevision and WizardLoginReply]
    R --> M
    M --> H[Shared sign-in helper]
    H --> C
    M --> O[Official app for game updates]
    UI --> U[LauncherUpdater and Sparkle]
```

The arrows show control and data flow. The Swift package separates presentation from the code that interacts with macOS and the games.

| Component | Responsibility |
| --- | --- |
| [LauncherApp](Sources/DeathlyLauncher/LauncherApp.swift) and [LauncherDialogs](Sources/DeathlyLauncher/LauncherDialogs.swift) | Render account selection, settings, activity and confirmation sheets. |
| [LauncherModel](Sources/DeathlyLauncher/LauncherModel.swift) | Own UI state on the main actor, coordinate asynchronous work and map request IDs to live sessions. Start here to trace a button click. |
| [LauncherCore](Sources/LauncherCore) | Implement storage, installation checks, launch plans, session identity, log parsing and network services. |
| [WizardLogin.c](Tools/WizardLogin.c) | Run under Wine and interact with the selected game’s login window. Swift decides whether an attempt is allowed. |

## Startup and saved state

The first call to `LauncherModel.start()` loads settings, accounts and appearance off the main actor. Missing settings open the setup sheet. An unreadable account or settings file disables writes to that store to avoid overwriting it. A theme error leaves the default appearance available. The model then refreshes events, Discord membership and password availability concurrently.

The normal data directory is `~/Library/Application Support/DeathlyLauncher/`.

| Location | Contents |
| --- | --- |
| `settings.json` | Install paths, ordered account selections and a disabled legacy login flag for older builds |
| `accounts.json` | Account IDs, display names, usernames, game versions and automatic sign-in holds |
| `events.json` | Cached event data |
| `gold.json` and `gold-theme.json` | Discord membership state and appearance preferences |
| `Logs/launcher-*.log` | Daily launcher records. Activity also shows transient messages and keeps the last 100 entries. |
| macOS Keychain | Game passwords and Discord refresh tokens |

Usernames are readable in local metadata. [AccountStore](Sources/LauncherCore/Accounts.swift) stages metadata, updates the associated secret and attempts to restore the old secret if file replacement fails. A rollback failure is reported separately. The two stores cannot commit as one atomic operation.

[KeychainSecretStore](Sources/LauncherCore/Keychain.swift) uses the Data Protection Keychain for provisioned releases. Packaged local builds use a separate login Keychain service with [Secure Enclave–backed encryption](Sources/LauncherCore/DeviceKeyEnvelope.swift). Switching builds can require re-entering passwords and reconnecting Discord. Manual launch from Settings works without saved credentials.

## What happens when you click Launch

1. **Build the queue.** Saved accounts run in checkbox selection order. The queue skips unsupported and already-running accounts. Manual sign-in from Settings uses a per-game ID and joins the same launch path. The model processes starts sequentially while previously opened games can keep running.
2. **Verify the installation.** [InstallDiscovery](Sources/LauncherCore/InstallDiscovery.swift) resolves a candidate from the saved location or discovery. [GameLaunch](Sources/LauncherCore/GameLaunch.swift) checks the expected bundle ID and publisher signature, then checks the Wine executable and client paths before starting. A failed installation check skips that game for the batch.
3. **Start the client directly.** Wine runs from the official app. Its bottle, the directory containing the game's Windows environment, lives under the user's Application Support directory. The launch arguments specify that bottle, the game working directory, the US login endpoint and English. Both manual and automatic sign-in start this way.
4. **Identify the new client.** [GameSession](Sources/LauncherCore/GameSession.swift) snapshots running process IDs and log boundaries before launch. Wine can reparent the client, so the original process handle alone cannot identify it. The launcher looks for one stable new registration with the expected birth time, executable, Wine preloader file identity and inherited launch marker. It polls up to 120 times at 250 ms intervals.
5. **Check the revision.** [GameRevision](Sources/LauncherCore/GameRevision.swift) compares the installed `revision.dat` with the server revision found in newly written client log text. The model polls up to 20 times at half-second intervals. Another client of the same game can share the log, so the session requires a sole client to attribute the result.
6. **Monitor the session.** The model tracks the verified session by ID, checks for exit about once per second and removes ended sessions. Eligible Wizard101 and Pirate101 accounts can proceed to quick sign-in.

| Game | Bottle under Application Support | Client | Log prefix relative to Bin |
| --- | --- | --- | --- |
| Wizard101 US | `Wizard101/Bottles/wizard101` | `WizardGraphicalClient.exe` | `WizardClient` |
| Pirate101 US | `Pirate101/Bottles/pirate101_64` | `Pirate.exe` | `Logs/Captains` |

### Recovery and close behavior

| Observation | Launcher action |
| --- | --- |
| Direct start unavailable or client exits immediately | Stop further starts for that game in the batch, reverify the app and open the official launcher. |
| Client identity uncertain | Avoid starting a second copy. Block that game for the rest of this launcher run. Check for an open client before restarting. |
| Missing or conflicting revision evidence | Treat the revision as unknown. Leave the client open. If the game requests an update, use the official app. |
| Confirmed revision mismatch | Ask the new session to close. Open the official updater only after successful closure and app verification. If closure fails, request manual intervention. |

**Close game** and **Close games** operate on sessions tracked during this run. Each close rechecks identity, requests termination, waits up to ten seconds and verifies ownership again before attempting forced termination. Restarting DeathlyLauncher loses its session registry. It cannot take control of earlier clients or the official updater.

## Default quick sign-in

**Launch & Sign In** starts a sequential queue of saved accounts. An old login preference has no effect. The separate manual action bypasses the helper. A paused account, unavailable helper or multiple running clients of one game leads to manual sign-in. A mixed Wizard101 and Pirate101 queue can sign in to both.

1. [GameLogin](Sources/LauncherCore/WizardLogin.swift) waits for fresh log lines from one client. Wizard101 reports `CLIENT Patched`. Pirate101 reports patch completion, graphical initialization and completion of CharacterCreation patching in sequence. These are indirect readiness signals. A login response already present in the new session invalidates readiness.
2. The shared helper runs under the same Wine bottle with a fixed game profile. It requires one stable window with the expected title, class and owning executable. Pirate101 uses a generic `Client` class, so checking the exact `Pirate.exe` owner is essential. Wine's `--no-convert` preserves the literal English locale in the game arguments.
3. Swift checks the session, selection, installation, helper digest and account identity. It gets the password from Keychain, snapshots the log family and reserves a single attempt. The store rechecks the credential and persists a hold with a unique reservation ID before any credentials go to the helper's input pipe.
4. The helper rechecks the target while entering credentials. [WizardLoginReply](Sources/LauncherCore/WizardLoginReply.swift) interprets complete new lines in the game’s log family. Multiple responding streams or lost file identity prevent confirmation.
5. Acceptance or an outdated client allows clearance of the matching reservation. Refusal, crash or unknown outcome keeps the hold. Saving a password again in Edit clears it and changes the credential revision to invalidate earlier attempts.

**Validation gap.** Synthetic testing exercises both profiles. Successful submission and server responses with real accounts remain unverified. See [QA](QA.md).

## Independent services and updates

- [Events](Sources/LauncherCore/Events.swift) fetches current and next-week schedules and maintains a local cache. Activity reports network and cache failures.
- [Discord](Sources/LauncherCore/Discord.swift) uses OAuth with PKCE and a [local callback](Sources/LauncherCore/DiscordCallback.swift) to check membership for Deathly Gold. The model applies the unlocked theme separately from game sign-in.
- [LauncherUpdater](Sources/DeathlyLauncher/LauncherUpdater.swift) checks GitHub release metadata and uses Sparkle for launcher updates. Local builds omit release update credentials. Game patches always go through the official game app.

## Verification and maintenance

Run `xcrun swift test --package-path macos` from the repository root with Xcode selected. [Core tests](Tests/LauncherCoreTests) cover queue and registration decisions, revision parsing, account holds, helper replies and service behavior. Debug screenshot mode uses temporary fixture data and in-memory secrets and disables game launches.

For a wrapper change, verify discovery, bundle identity, bottle paths and client registration against [RESEARCH.md](RESEARCH.md). For a login change, test loading delays, ambiguous windows, rejected credentials and missing replies separately. A passing parser test cannot confirm a real game window accepted input. See the [build guide](README.md) and [QA history](QA.md) for packaging and live checks.

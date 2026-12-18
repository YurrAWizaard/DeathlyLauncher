# Windows-to-macOS parity

This inventories the Windows baseline and records the intended Mac behavior. **Same** preserves the player-visible behavior. **Adapted** preserves the purpose with a Mac-specific interaction, API, or safety check. **Left out** records an intentional omission. Steam and game-specific launch or sign-in mechanisms require evidence from the actual Mac client. This is a scope document, so inclusion here does not certify an install or a launch path.

## Local Mac status, December 18, 2026

The US standalone clients now launch through their installed wrappers. Ordered launches skip unavailable, duplicate and already running accounts. Account menus and the footer use verified sessions for individual and bulk close. The game updater checks newly written log data and delegates to the official app. [Research](RESEARCH.md) records process ownership and [QA](QA.md) separates fixture coverage from live evidence.

The Windows login injection path remains disabled. Settings preserves the preference and risk warning. Manual launch from Settings works without a saved password. The fixture gallery covers the main panels, dialogs, both close confirmations, minimum size, scaling and custom imagery. It excludes native OS menus and traffic lights. The following matrix describes the Windows reference and design targets.

## Screens and controls

| Windows surface and source | Disposition | Mac behavior |
| --- | --- | --- |
| Main window, header logo, fixed DeathlyLauncher wordmark and Wizard101 & Pirate101 subtitle ([GUI](../DeathlyLauncher.ps1#L2874)) | Adapted | Native SwiftUI using SF fonts and SF Symbols. Start at 840 × 620 points, minimum 720 × 480. Preserve the identity and functional hierarchy. Use a 60-point custom header with space for native traffic lights, resizing, standard window menus and keyboard conventions in place of WPF framing, custom minimize/close buttons, and title-bar drag/rounded-corner handlers. |
| Header Update button, available version, restart tooltip, downloading state ([GUI](../DeathlyLauncher.ps1#L2910), [handlers](../DeathlyLauncher.ps1#L4849)) | Adapted | Keep availability, version, progress and recovery affordance for a verified Mac update. |
| Header Join our Discord button and invite tooltip ([GUI](../DeathlyLauncher.ps1#L2916), [handler](../DeathlyLauncher.ps1#L4833)) | Same | Open the guild invite in the browser, with a recoverable message if it fails. |
| Gear and first-run configuration, Settings, version/build ([GUI](../DeathlyLauncher.ps1#L2922), [Settings](../DeathlyLauncher.ps1#L4137), [startup](../DeathlyLauncher.ps1#L5638)) | Adapted | Native Settings entry and first-run setup. Show version/build and discovered installs. Use validated Mac application selections and native Browse controls. Keep Cancel and Save. Missing installs can be configured later. |
| Appearance scale radio buttons, Follow Windows / 90 / 100 / 110 / 125 / 150% ([Settings](../DeathlyLauncher.ps1#L4141), [scale logic](../DeathlyLauncher.ps1#L3302)) | Adapted | Follow macOS replaces Follow Windows. Keep 90%, 100%, 110%, 125% and 150% and persist the choice. |
| Settings paths for Wizard101 US Regular, Wizard101 US Steam, Wizard101 EU and Pirate101, editable text and Browse ([Settings](../DeathlyLauncher.ps1#L4163)) | Adapted | Separate Mac bundle discovery and manual selection for each proven install type. Keep EU separate from US. Expose Steam only after the Mac path is proven. Retain Gold access and settings persistence with independent writes. |
| Accounts title and count, scrollable list, empty-state logo and Add account buttons ([GUI](../DeathlyLauncher.ps1#L2939), [refresh](../DeathlyLauncher.ps1#L3661)) | Same | Preserve both Add entry points, empty guidance, and row count. |
| Account checkbox, numbered order badge and tooltip, display name, username, game/region, Steam and unreadable-password badges ([rows](../DeathlyLauncher.ps1#L3489)) | Same | Preserve the visible selections and launch order. Keep Steam conditional and report a missing or inaccessible Keychain password. |
| Row ellipsis and context menu for Edit account, Reveal password, Close game, Remove account ([rows](../DeathlyLauncher.ps1#L3560)) | Same | Keep per-row actions, contextual availability, menu accessibility, and destructive styling. |
| Add/Edit account, display name, username, Secure password field, Game/Server/Client pickers, edit password hint, validation, Cancel, Save account/Save changes ([form](../DeathlyLauncher.ps1#L3773)) | Adapted | Preserve default Wizard101 US Regular, collision checks, initial field focus, and the rule that an empty edit preserves the password. Pirate101 forces US Regular. EU and Steam are mutually exclusive when Steam is supported. Store passwords in Keychain. |
| Reveal password, read-only account and password, eight bullets, Show/Hide, Copy/Copied, Close ([reveal](../DeathlyLauncher.ps1#L3895)) | Adapted | Mask on open and allow explicit show or copy. Read from Keychain. Offer manual typing and avoid claiming paste works in the game. Keep failures out of the password display. |
| Remove account confirmation, Cancel and Remove ([confirm](../DeathlyLauncher.ps1#L3683), [dialog](../DeathlyLauncher.ps1#L3753)) | Adapted | Confirm deletion of local metadata and the corresponding Keychain item. |
| Footer tri-state Select all, Launch / Launch N / Launching…, disabled busy controls ([GUI](../DeathlyLauncher.ps1#L2968), [state](../DeathlyLauncher.ps1#L3451)) | Same | Preserve selection in click order across restarts and rename, renumber after deselection, skip unreadable rows and prevent overlapping launch/close operations. |
| Close game and Close games, confirmation with affected accounts and unnamed game counts, battle warning, Closing… ([GUI](../DeathlyLauncher.ps1#L2970), [close flow](../DeathlyLauncher.ps1#L5297)) | Adapted | Terminate only verified Mac game instances. Request normal close, then after 10 seconds revalidate each surviving game before force-close as covered by confirmation. Report forced close and failure. Identify other clients by verified game identity and offer Activity Monitor if close fails. |
| Status marker, Ready or latest message, Activity toggle and chevron, read-only log view with scrolling and auto-scroll to latest, Logs button and tooltip ([footer](../DeathlyLauncher.ps1#L2991), [log writer](../DeathlyLauncher.ps1#L3087), [handlers](../DeathlyLauncher.ps1#L4909)) | Adapted | Preserve always-visible latest activity and expandable history. Open Logs in Finder. |
| Events toggle and chevron, scrollable panel, empty message, Raids and Gold Keys headers, event row with local date/time, name, guild and duration, sign-up tooltip ([footer](../DeathlyLauncher.ps1#L3007), [rows and groups](../DeathlyLauncher.ps1#L3214)) | Same | Show both weeks in source order within categories. Hide unknown guild/duration and the separator without duration. Open validated HTTPS sign-up links in the browser and keep rows without a valid target readable. |
| Gold unlock sheet, membership/browser explanation, Join, Sign in with Discord, Cancel, status feedback and browser completion views ([unlock](../DeathlyLauncher.ps1#L3960), [callback](../DeathlyLauncher.ps1#L2542)) | Adapted | Use browser-based Discord OAuth PKCE. Preserve progress, rejection, nonmember, cancel, timeout, setup, and connection messages. |
| Gold editor, accent hex field, preview, Reset, background path/Browse/Clear, logo path/Browse/Reset, validation hint, Cancel, Save ([editor](../DeathlyLauncher.ps1#L4030)) | Adapted | Native image picker, live swatch, accessible accent and fallback, fixed wordmark, custom logo in all app surfaces and the running Dock icon without altering the signed bundle, immediate apply on Save. Background at 45% per current implementation. The older 35% value in [development notes](../DEVELOPMENT.md#L165) has drifted from the [actual view](../DeathlyLauncher.ps1#L2897). Keep the signed Mac app icon intact. |
| Arrange windows action, gold screen frames, drag/move/edge and corner resize, screen/frame snapping, current size display, redraw/next-launch hint, per-frame right-click size presets (800 × 600 through 1920 × 1080), Fill this screen, Exact size Width/Height/X/Y and Apply/Cancel, per-frame Remove/Keep title bar, Use the game's own size, Done/Cancel ([layouts](../DeathlyLauncher.ps1#L434), [dialogs and frame handlers](../DeathlyLauncher.ps1#L4291)) | Left out | Game window placement, size and chrome manipulation are intentionally outside the Mac scope. |
| Arrangement toolbar, Tile and monitor choices, Hide/Show all title bars, Done/Cancel and Enter/Esc, 640 × 480 drawing minimum, saved layout, client preference/resize handling ([toolbar](../DeathlyLauncher.ps1#L4655), [save](../DeathlyLauncher.ps1#L4728), [development notes](../DEVELOPMENT.md#L188)) | Left out | The app does not write game resolution or fullscreen settings, move or restyle game windows, or persist Windows layout data. |
| Windows setup screen, Install, Starting/Start, install status/path, updater and startup error windows ([setup](../Setup/DeathlyLauncherSetup.cs#L416), [bootstrap](../Launcher/DeathlyLauncher.cs#L100), [distribution](../DEVELOPMENT.md#L118)) | Adapted | Deliver a signed, notarized app with conventional Mac installation and update UX. Preserve visible failure and log recovery. Windows installer UI, Start menu/desktop shortcuts, PowerShell bootstrap and batch fallbacks are left out. |
| QuickLauncher numbered console menu and default/invalid-choice handling, command-line `-Setup`, first-run setup, detected paths, comma-delimited launches, manual password reveal, account list/add/remove, exit ([script](../QuickLauncher.ps1#L297)) | Adapted | The native app supplies the account workflows, setup and manual login. The separate terminal interface, literal console prompts, numeric selectors, raw console password print and batch entry point are left out. |

## Backend behavior and release scope

| Windows feature and source | Disposition | Mac behavior |
| --- | --- | --- |
| Per-user DPAPI and profile migration, encrypted password and user-scope storage ([storage](../DeathlyLauncher.ps1#L163), [QuickLauncher](../QuickLauncher.ps1#L184), [development notes](../DEVELOPMENT.md#L295)) | Adapted | Persist account metadata and nonsensitive settings in per-user Mac storage. Keep game passwords and Discord refresh tokens in Keychain. Windows DPAPI migration and its deletion/verification flow are left out. Windows passwords require re-entry. |
| Account identity, duplicate prevention across launches and launcher restarts, saved PID and start time, legacy title fallback ([GUI](../DeathlyLauncher.ps1#L318), [QuickLauncher](../QuickLauncher.ps1#L106)) | Adapted | Hash game, region and the trimmed, lowercase-invariant username. Display name and client type do not contribute to identity. Record process identity and start time, prune stale/reused PIDs and serialize launch reservations. A game opened manually has no established account mapping. Windows title matching and renaming are left out. |
| Regular Wizard101 US and Wizard101 EU, Pirate101 US, distinct install/client paths and login servers, defaults for older accounts ([games](../DeathlyLauncher.ps1#L70), [path resolution](../DeathlyLauncher.ps1#L282), [server rules](../DeathlyLauncher.ps1#L625)) | Adapted | Keep account types and distinct install resolution. Advertise launch capability only for verified Mac install/region combinations. KingsIsle explicitly excludes Mac for EU, so it remains unavailable pending verification. Report missing or unsupported clients and never substitute another region. Windows executable paths, path heuristics, port flags and English CLI switches require Mac verification. |
| Hidden LoginServers and LoginPort config overrides ([server rules](../DeathlyLauncher.ps1#L625), [development notes](../DEVELOPMENT.md#L345)) | Adapted | Only support a server-selection method if the native launch contract is verified. Automated credentials are only sent to the expected verified game and official server. Arbitrary custom destinations cannot receive automated input. |
| Ordered mixed-account multi-instance launch, per-account failure isolation, direct starts and recognition of a ready login target ([launch](../DeathlyLauncher.ps1#L4997), [batch](../DeathlyLauncher.ps1#L5545)) | Adapted | Keep sequential starts and mixed supported accounts. Use Mac process/window identity and a verified login target, never a splash or unrelated window. Non-auth failures can be isolated to one account. |
| Regular credential autofill/submit, Steam launcher form readiness checks, refusal messages, QuickLauncher manual launch and history of account flags ([GUI](../DeathlyLauncher.ps1#L5062), [Steam form](../DeathlyLauncher.ps1#L828), [development notes](../DEVELOPMENT.md#L454)) | Adapted | Warn that automated login may flag or lock an account. Offer an explicit manual option on first use and a persistent Settings switch. Default to manual until the player opts in. If a Mac automation path is proven, verify the target and readiness, avoid misdirected/global input and stop automated submission on refusal or warning without retry. Disable auto-login for that account and offer Reveal password. Ask for Accessibility only immediately before the first use of a method that needs it, explaining why. Permission denial or unverifiable input goes to manual login. Windows messages and Win32 control IDs are left out. |
| Steam US quick start and fallback, app ID 799960, Steam prerequisite, one Steam launch per click, launcher dialog settle config, QuickLauncher Steam URL ([Steam](../DeathlyLauncher.ps1#L645), [QuickLauncher](../QuickLauncher.ps1#L424), [development notes](../DEVELOPMENT.md#L358)) | Left out until proven | Official Steam support for Mac is unproven. Enable Steam only after a Mac installation and supported launch/login contract are demonstrated. Preserve same-account deduplication and the platform's verified session and instance constraints if enabled. A Windows URI, executable, `-ST` flag or observed Windows ticket flow is insufficient evidence. |
| Game version/update detection, launcher fallback and updater login, install isolation, conflicting process check, progress and timeout, one automatic patch per install per batch ([update detection](../DeathlyLauncher.ps1#L5099), [patch flow](../DeathlyLauncher.ps1#L5426), [development notes](../DEVELOPMENT.md#L422)) | Adapted | Use a verified Mac update-required signal when available. Halt automated login on an outdated or refused client. Close only the just-started game, explain the reason in Activity and open the correct official launcher to patch manually, including any requirement to close other clients from that install. Automatic patching, launcher login, Play click, progress polling and Windows revision/log assumptions are left out. |
| Events cache, this/next-week requests, a rolling 24-hour freshness check, malformed cache and network fallback, nonblocking startup ([implementation](../DeathlyLauncher.ps1#L3109), [startup](../DeathlyLauncher.ps1#L5651)) | Same | Keep the existing endpoint contract, no account information in requests, one refresh per 24 hours, stale results on failure, empty results without cache, and nonblocking Activity warnings. Store cache in the user's Mac data area and use native async HTTPS and atomic writes. |
| Event test contract ([Windows tests](../Tests/Test-Events.ps1#L59)) | Same | Verify missing timestamp/invalid date is stale, 1 and 23.5 hours fresh, 25 hours stale, current before next, duplicate/missing week start ignored, empty current or next handled, missing events empty, UTF-8 round-trip including apostrophes, no BOM, no fetch/rewrite when fresh, stale fallback with network WARN, empty fallback without cache, and corrupt cache WARN. WPF rendering and Windows PowerShell dependency checks are left out. |
| Gold membership unlock, minimal scope, public client with PKCE S256 and state, loopback callback, refresh/expiration and refresh rotation, 7-day recheck, revoke on definitive loss, retain during outage ([OAuth and renewal](../DeathlyLauncher.ps1#L2407)) | Adapted | Preserve the membership semantics using the Discord-approved redirect configuration and native network APIs. Keep tokens and other secrets out of logs. Store the refresh token in Keychain; switch to the default look on definite lock and restore the saved look when unlocked again. HTTP 400/401 on refresh means the saved sign-in is invalid. A definite guild nonmembership also locks Gold, and a temporary failure preserves access. |
| Log levels, structured daily logs, per-operation cause/context, 14-day retention, user folder scrubbing ([implementation](../DeathlyLauncher.ps1#L986), [development notes](../DEVELOPMENT.md#L227)) | Adapted | Retain FATAL/ERROR/WARN/INFO and on-disk DEBUG, useful diagnostics without credentials or usernames, redaction of sensitive fields and paths, and automatic pruning. PowerShell types/stack traces and setup.exe logs are left out. |
| Daily GitHub version check, stable release choice, trusted asset scope, checks, install attempt suppression, update in place and reopen ([logic](../DeathlyLauncher.ps1#L2177), [release process](../DEVELOPMENT.md#L144)) | Adapted | Accept only a newer compatible Mac release from the configured official source. Verify download integrity and expected signing identity with a signed-update mechanism. Maintain Settings/Keychain, avoid updating during active launch/close, and keep the existing app intact on failure. Offer a manual official release link if no safe in-app path is available. Windows assets and invocation switches are left out. |
| Proposed paid Gold and additional game languages ([development notes](../DEVELOPMENT.md#L283)) | Left out | These are future Windows ideas rather than shipped behaviors. |

## Windows control and message reference

The following source inventory captures literal and interpolated user-facing copy, diagnostic templates and their writing sites. It also records XAML control names so icon-only actions and panels can be traced. Expressions remain in source form where the words are assembled at runtime. Logging exception details and event data are supplied at runtime.

The disposition on each row applies to the behavior or message outcome. Follow the screen and backend tables for the exact Mac treatment of grouped rows. Script-only UI text, Win32 diagnostics and console-specific copy need no literal Mac equivalent. Where a message is retained, use the native action names and the verified outcome rather than carrying over a Windows implementation detail.

### DeathlyLauncher.ps1

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [227](../DeathlyLauncher.ps1#L227) | Adapted | <code>Write-Log -Level DEBUG -Context @{ account = $account.Name } -ErrorRecord $_ 'A saved password could not be decrypted.'</code> |
| [232](../DeathlyLauncher.ps1#L232) | Left out | <code>$UnreadablePasswordHint = "This password was saved by another Windows user or on another PC, so it can't be decrypted here. Remove the account and add it again with your password."</code> |
| [251](../DeathlyLauncher.ps1#L251) | Left out | <code>return [pscustomobject]@{ Level = 'WARN'; Message = 'accounts.json in the program folder could not be read, so it was left where it is.'; Context = @{ file = $LegacyAccountsPath }; Error = $_ }</code> |
| [258](../DeathlyLauncher.ps1#L258) | Left out | <code>return [pscustomobject]@{ Level = 'WARN'; Message = "accounts.json in the program folder was saved by another Windows user or on another PC, so it was not imported. Delete it if it isn't yours."; Context = @{ file = $LegacyAccountsPath; accounts = $legacy.Count } }</code> |
| [275](../DeathlyLauncher.ps1#L275) | Left out | <code>return [pscustomobject]@{ Level = 'ERROR'; Message = "accounts.json could not be copied to $AccountsPath, so it was left in the program folder."; Context = @{ from = $LegacyAccountsPath; to = $AccountsPath; accounts = $legacy.Count } }</code> |
| [279](../DeathlyLauncher.ps1#L279) | Left out | <code>return [pscustomobject]@{ Level = 'INFO'; Message = "Moved $added account(s) from the program folder to $AccountsPath."; Context = @{ moved = $added; from = $LegacyAccountsPath; to = $AccountsPath } }</code> |
| [351](../DeathlyLauncher.ps1#L351) | Adapted | <code>Write-Log -Level WARN -Context @{ file = $RunningPath } -ErrorRecord $_ 'running.json could not be read, so games started earlier are not recognised as running.'</code> |
| [371](../DeathlyLauncher.ps1#L371) | Adapted | <code>Write-Log -Level DEBUG -Context @{ account = $account.Name; pid = $processId } 'The game closed before it could be remembered as running.'</code> |
| [385](../DeathlyLauncher.ps1#L385) | Adapted | <code>Write-Log -Level WARN -Context @{ account = $account.Name; pid = $processId; file = $RunningPath } -ErrorRecord $_ "Could not remember that '$($account.Name)' is running, so launching it again will not be blocked."</code> |
| [412](../DeathlyLauncher.ps1#L412) | Adapted | <code>$title = Get-GameWindowTitle $h</code> |
| [479](../DeathlyLauncher.ps1#L479) | Left out | <code>Write-Log -Level WARN -Context @{ account = $account.Name; field = $key } "The saved window for '$($account.Name)' is damaged, so it launches at the game's own size. Use Arrange windows to set it again."</code> |
| [489](../DeathlyLauncher.ps1#L489) | Left out | <code>Write-Log -Level WARN -Context @{ account = $account.Name; window = "$($values.X),$($values.Y) $($values.Width)x$($values.Height)"; minimum = "${MinDrawingWidth}x$MinDrawingHeight" } "The saved window for '$($account.Name)' is too small or off the map, so it launches at the game's own size. Use Arrange windows to set it again."</code> |
| [529](../DeathlyLauncher.ps1#L529) | Left out | <code>Write-Log -Level WARN -Context $context "The game has no preferences.xml yet, so '$($account.Name)' opens at its own size. Start this game once without DeathlyLauncher to create it."</code> |
| [549](../DeathlyLauncher.ps1#L549) | Left out | <code>Write-Log -Level WARN -Context ($context + $found) "preferences.xml does not have exactly one Resolution and IsFullscreen setting, so it is left alone and '$($account.Name)' opens at the game's own size."</code> |
| [555](../DeathlyLauncher.ps1#L555) | Left out | <code>Write-Log -Level DEBUG -Context $context "Set the game to open at $width x $height for '$($account.Name)'."</code> |
| [559](../DeathlyLauncher.ps1#L559) | Left out | <code>Write-Log -Level WARN -Context $context -ErrorRecord $_ "Could not set the window size in preferences.xml, so '$($account.Name)' opens at the game's own size."</code> |
| [583](../DeathlyLauncher.ps1#L583) | Left out | <code>Write-Log -Level WARN -Context $context "'$($account.Name)' opened at $($drawing[0]) x $($drawing[1]) instead of $($layout.DrawWidth) x $($layout.DrawHeight), so its window keeps that size and the picture is not stretched."</code> |
| [589](../DeathlyLauncher.ps1#L589) | Left out | <code>Write-Log -Level WARN -Context ($context + @{ nearestScreen = "$($area[0]),$($area[1]) $($area[2])x$($area[3])" }) "The saved window for '$($account.Name)' is on a screen that is not connected, so it opens on the nearest one."</code> |
| [593](../DeathlyLauncher.ps1#L593) | Left out | <code>Write-Log -Level WARN -Context ($context + @{ after = "$($final[0])x$($final[1])" }) "'$($account.Name)' changed size while being placed. If its picture looks stretched, close it and launch it again."</code> |
| [596](../DeathlyLauncher.ps1#L596) | Left out | <code>Write-Log -Level DEBUG -Context ($context + @{ placedAt = "$x,$y" }) "Placed the window for '$($account.Name)'."</code> |
| [642](../DeathlyLauncher.ps1#L642) | Adapted | <code>return "$((Get-AccountGame $account).Name) $(Get-AccountRegion $account), $clientType"</code> |
| [762](../DeathlyLauncher.ps1#L762) | Left out until proven | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; clientType = 'Steam'; setting = 'SteamClientPath' } "Could not find the Steam copy of Wizard101 for '$($account.Name)'. Use Configure Paths."</code> |
| [766](../DeathlyLauncher.ps1#L766) | Left out until proven | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; clientType = 'Steam' } "Steam is not running. Open Steam and sign in, then launch '$($account.Name)' again."</code> |
| [791](../DeathlyLauncher.ps1#L791) | Left out until proven | <code>Write-Log -Level INFO -Context @{ account = $account.Name; clientType = 'Steam'; mode = 'Quick'; steamAppId = $appId; timeoutSeconds = $SteamQuickWindowTimeoutSeconds } "Launched '$($account.Name)' (Steam) straight to the login screen, waiting for it..."</code> |
| [798](../DeathlyLauncher.ps1#L798) | Left out until proven | <code>Write-Log -Level WARN -Context @{ account = $account.Name; mode = 'Quick'; fallback = 'Wizard101 launcher' } "Steam refused the quick start and opened the Wizard101 launcher instead. Filling that in for '$($account.Name)'..."</code> |
| [801](../DeathlyLauncher.ps1#L801) | Left out until proven | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; mode = 'Quick'; timeoutSeconds = $SteamQuickWindowTimeoutSeconds; waitedSeconds = [int]((Get-Date) - $launchedAt).TotalSeconds } "The game did not open within $SteamQuickWindowTimeoutSeconds seconds for '$($account.Name)'. Check that Steam is signed in, or set SteamLaunchMode to Launcher in config.json."</code> |
| [810](../DeathlyLauncher.ps1#L810) | Left out until proven | <code>Write-Log -Level INFO -Context @{ account = $account.Name; clientType = 'Steam'; mode = 'Launcher'; steamAppId = $appId } "Launched '$($account.Name)' through the Wizard101 launcher (Steam app $appId), waiting for it..."</code> |
| [814](../DeathlyLauncher.ps1#L814) | Left out until proven | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; mode = 'Launcher'; steamAppId = $appId; timeoutSeconds = $SteamWindowTimeoutSeconds } "No Wizard101 launcher window appeared within $SteamWindowTimeoutSeconds seconds for '$($account.Name)'. Check that Steam is running and signed in, then log in manually."</code> |
| [840](../DeathlyLauncher.ps1#L840) | Left out | <code>Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; maxAttempts = 2 } "The launcher restarted itself. Waiting for its login form again..."</code> |
| [843](../DeathlyLauncher.ps1#L843) | Left out | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; timeoutSeconds = $SteamWindowTimeoutSeconds } "The launcher's login form did not come back for '$($account.Name)'. Log in manually."</code> |
| [852](../DeathlyLauncher.ps1#L852) | Left out | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; usernameFieldFound = ($userBox -ne [IntPtr]::Zero); passwordFieldFound = ($pwdBox -ne [IntPtr]::Zero); loginButtonFound = ($loginBtn -ne [IntPtr]::Zero) } "Found the launcher but not all of its login fields for '$($account.Name)'. Log in manually."</code> |
| [855](../DeathlyLauncher.ps1#L855) | Left out | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; settleSeconds = $settle } "Launcher login form found. Filling it in for '$($account.Name)'..."</code> |
| [877](../DeathlyLauncher.ps1#L877) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; waitedSeconds = $LauncherLoginEnableTimeoutSeconds } "The launcher's Login button stayed disabled for '$($account.Name)', so the credentials did not register. Not submitting - log in manually."</code> |
| [894](../DeathlyLauncher.ps1#L894) | Left out | <code>Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt } -ErrorRecord $_ "Could not locate the launcher's own log for '$($account.Name)'; waiting for the game window instead."</code> |
| [903](../DeathlyLauncher.ps1#L903) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; launcherLogFound = [bool]$launcherLog } "Submitted login for '$($account.Name)'."</code> |
| [906](../DeathlyLauncher.ps1#L906) | Left out | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempts = $attempt - 1 } "The launcher kept restarting before the login could be submitted for '$($account.Name)'. Log in manually."</code> |
| [916](../DeathlyLauncher.ps1#L916) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "Game client started for '$($account.Name)'."</code> |
| [944](../DeathlyLauncher.ps1#L944) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; serverAnswer = $answer; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher's login was refused for '$($account.Name)': $answer"</code> |
| [948](../DeathlyLauncher.ps1#L948) | Left out | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher accepted the login for '$($account.Name)'. Waiting for it to update and start the game..."</code> |
| [959](../DeathlyLauncher.ps1#L959) | Left out | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher finished and offered Play. Clicked it for '$($account.Name)'."</code> |
| [970](../DeathlyLauncher.ps1#L970) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds; clickedPlay = $clickedPlay } "The launcher closed without starting the game for '$($account.Name)'."</code> |
| [975](../DeathlyLauncher.ps1#L975) | Left out | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedMinutes = [int]((Get-Date) - $submittedAt).TotalMinutes; timeoutMinutes = [int]($timeoutSeconds / 60) } "Still waiting for the launcher to finish for '$($account.Name)', $([int]((Get-Date) - $submittedAt).TotalMinutes) min so far..."</code> |
| [980](../DeathlyLauncher.ps1#L980) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $timeoutSeconds; clickedPlay = $clickedPlay; loginAnswerSeen = $answerKnown } "The game did not start within $([int]($timeoutSeconds / 60)) minutes for '$($account.Name)'. Check the launcher window."</code> |
| [1029](../DeathlyLauncher.ps1#L1029) | Adapted | <code>if ($name -and $name -ne '&lt;ScriptBlock&gt;' -and $name -notmatch '^(Write-Log&#124;Write-LogEvent&#124;Get-LogSource)$') { return $name }</code> |
| [1076](../DeathlyLauncher.ps1#L1076) | Adapted | <code>message = Hide-UserProfile $root.Message</code> |
| [1104](../DeathlyLauncher.ps1#L1104) | Adapted | <code>Write-LogEvent -Level WARN -Message 'An old log file could not be deleted; it is tried again at the next start.' -Context @{</code> |
| [1120](../DeathlyLauncher.ps1#L1120) | Adapted | <code>Write-LogEvent -Level DEBUG -Source 'Startup' -Message 'This script could not be read to work out its build.' -ErrorRecord $_</code> |
| [1122](../DeathlyLauncher.ps1#L1122) | Adapted | <code>Write-LogEvent -Level INFO -Source 'Startup' -Message 'DeathlyLauncher started.' -Context @{</code> |
| [1683](../DeathlyLauncher.ps1#L1683) | Adapted | <code>Write-LogEvent -Level DEBUG -Source 'Startup' -Message "Could not stop games inheriting this launcher's error output." -ErrorRecord $_</code> |
| [1723](../DeathlyLauncher.ps1#L1723) | Adapted | <code>Name=Bd</code> |
| [1829](../DeathlyLauncher.ps1#L1829) | Adapted | <code>Name=Bd</code> |
| [1830](../DeathlyLauncher.ps1#L1830) | Adapted | <code>Name=PART_ContentHost</code> |
| [1857](../DeathlyLauncher.ps1#L1857) | Adapted | <code>Name=Bd</code> |
| [1858](../DeathlyLauncher.ps1#L1858) | Adapted | <code>Name=PART_ContentHost</code> |
| [1882](../DeathlyLauncher.ps1#L1882) | Adapted | <code>Name=PART_ContentHost</code> |
| [1896](../DeathlyLauncher.ps1#L1896) | Adapted | <code>Name=Box</code> |
| [1897](../DeathlyLauncher.ps1#L1897) | Adapted | <code>Name=Mark</code> |
| [1944](../DeathlyLauncher.ps1#L1944) | Adapted | <code>Name=Pill</code> |
| [2146](../DeathlyLauncher.ps1#L2146) | Adapted | <code>Name=Bd</code> |
| [2236](../DeathlyLauncher.ps1#L2236) | Adapted | <code>Write-Log -Level DEBUG -Source 'Get-LauncherUpdateState' -ErrorRecord $_ 'The saved update check could not be read, so GitHub is asked again.'</code> |
| [2246](../DeathlyLauncher.ps1#L2246) | Adapted | <code>Write-Log -Level DEBUG -Source 'Save-LauncherUpdateState' -ErrorRecord $_ 'The update check could not be saved, so GitHub is asked again at the next start.'</code> |
| [2265](../DeathlyLauncher.ps1#L2265) | Adapted | <code>throw "GitHub did not answer within $LauncherUpdateCheckSeconds seconds."</code> |
| [2272](../DeathlyLauncher.ps1#L2272) | Adapted | <code>throw $failure</code> |
| [2288](../DeathlyLauncher.ps1#L2288) | Adapted | <code>if ($answer.Status -ne 200) { throw "GitHub answered $($answer.Status) to the update check." }</code> |
| [2292](../DeathlyLauncher.ps1#L2292) | Adapted | <code>Write-Log -Level WARN -Source 'Get-LatestLauncherRelease' -Context @{ tag = [string]$release.tag_name; wanted = $LauncherUpdateAssetName } "The latest release on GitHub has no $LauncherUpdateAssetName attached, so there is nothing to update to."</code> |
| [2306](../DeathlyLauncher.ps1#L2306) | Adapted | <code>Write-Log -Level DEBUG -Source 'Get-LauncherUpdate' -Context @{ installDir = $ScriptDir } 'This is not the installed copy, so it does not look for updates.'</code> |
| [2311](../DeathlyLauncher.ps1#L2311) | Adapted | <code>Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ version = $LauncherVersion } 'This copy has no usable version number, so it cannot tell whether a release is newer.'</code> |
| [2331](../DeathlyLauncher.ps1#L2331) | Adapted | <code>Write-Log -Level DEBUG -Source 'Get-LauncherUpdate' -ErrorRecord $_ -Context @{ url = $LauncherUpdateApiUrl } 'Could not check GitHub for a new version this time.'</code> |
| [2344](../DeathlyLauncher.ps1#L2344) | Adapted | <code>Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ tag = $release.Tag } "The latest release on GitHub is tagged '$($release.Tag)', which is not a version number like v1.0.1, so it is ignored."</code> |
| [2351](../DeathlyLauncher.ps1#L2351) | Adapted | <code>Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ version = $LauncherVersion; tag = $release.Tag } "The update to $($release.Tag) was run, but this is still version $LauncherVersion. You can try again, or install it yourself from $LauncherUpdatePageUrl"</code> |
| [2363](../DeathlyLauncher.ps1#L2363) | Adapted | <code>throw "The download address is not this launcher's own release page: $url"</code> |
| [2366](../DeathlyLauncher.ps1#L2366) | Adapted | <code>throw 'GitHub gave no SHA-256 for the setup file, so it cannot be checked.'</code> |
| [2383](../DeathlyLauncher.ps1#L2383) | Adapted | <code>throw "The download did not finish within $LauncherUpdateDownloadSeconds seconds."</code> |
| [2385](../DeathlyLauncher.ps1#L2385) | Adapted | <code>if ($task.IsFaulted) { throw $task.Exception.GetBaseException() }</code> |
| [2394](../DeathlyLauncher.ps1#L2394) | Adapted | <code>throw "The downloaded setup file is not the one GitHub has (size $size, expected $($release.Size); SHA-256 $actual, expected $expected)."</code> |
| [2456](../DeathlyLauncher.ps1#L2456) | Adapted | <code>Write-LogEvent -Level WARN -Source 'Get-GoldState' -Message 'The saved Deathly Gold sign-in could not be read, so Deathly Gold is locked until you sign in again.' -ErrorRecord $_</code> |
| [2512](../DeathlyLauncher.ps1#L2512) | Adapted | <code>throw "Discord did not answer within $DiscordRequestTimeoutSeconds seconds."</code> |
| [2521](../DeathlyLauncher.ps1#L2521) | Adapted | <code>throw $failure</code> |
| [2535](../DeathlyLauncher.ps1#L2535) | Adapted | <code>throw "Discord answered $($answer.Status) to the membership check."</code> |
| [2544](../DeathlyLauncher.ps1#L2544) | Adapted | <code>&lt;!doctype html&gt;&lt;html&gt;&lt;head&gt;&lt;meta charset="utf-8"&gt;&lt;title&gt;DeathlyLauncher&lt;/title&gt;</code> |
| [2559](../DeathlyLauncher.ps1#L2559) | Adapted | <code>Write-Log -Level DEBUG -Source 'Send-BrowserPage' -ErrorRecord $_ 'The browser went away before the page was sent.'</code> |
| [2574](../DeathlyLauncher.ps1#L2574) | Adapted | <code>Write-Log -Level ERROR -Source 'Wait-DiscordSignInCode' -Context @{ port = $DiscordRedirectPort } -ErrorRecord $_ "Another program is using port $DiscordRedirectPort, which the Discord sign-in needs."</code> |
| [2600](../DeathlyLauncher.ps1#L2600) | Adapted | <code>Send-BrowserPage $context 404 'Nothing here' 'This address only finishes a DeathlyLauncher sign-in.'</code> |
| [2604](../DeathlyLauncher.ps1#L2604) | Adapted | <code>Send-BrowserPage $context 200 'Signed in' 'Go back to DeathlyLauncher. You can close this tab.'</code> |
| [2607](../DeathlyLauncher.ps1#L2607) | Adapted | <code>Send-BrowserPage $context 200 'Sign-in cancelled' 'Nothing was shared with DeathlyLauncher. You can close this tab.'</code> |
| [2635](../DeathlyLauncher.ps1#L2635) | Adapted | <code>if ($answer.Status -ne 200) { throw "Discord refused the sign-in (status $($answer.Status)): $($answer.Body)" }</code> |
| [2637](../DeathlyLauncher.ps1#L2637) | Adapted | <code>if (-not $tokens.access_token -or -not $tokens.refresh_token) { throw 'Discord signed in without giving the launcher a token.' }</code> |
| [2645](../DeathlyLauncher.ps1#L2645) | Adapted | <code>Write-Log -Level ERROR -Source 'Invoke-GoldSignIn' -ErrorRecord $_ 'The Discord sign-in for Deathly Gold did not finish.'</code> |
| [2667](../DeathlyLauncher.ps1#L2667) | Adapted | <code>Lock-DeathlyGold 'Deathly Gold is locked: its Discord sign-in is no longer valid. Unlock it again in Settings.' @{ status = $answer.Status }</code> |
| [2670](../DeathlyLauncher.ps1#L2670) | Adapted | <code>if ($answer.Status -ne 200) { throw "Discord answered $($answer.Status) to the sign-in renewal." }</code> |
| [2677](../DeathlyLauncher.ps1#L2677) | Adapted | <code>Lock-DeathlyGold "Deathly Gold is locked: this Discord account is no longer in Deathly Wizards. Rejoin at $DiscordInviteUrl, then unlock it again in Settings." @{ recheckDays = $GoldRecheckDays }</code> |
| [2681](../DeathlyLauncher.ps1#L2681) | Adapted | <code>Write-Log -Level DEBUG -Source 'Update-GoldMembership' 'Still in the Discord server, so Deathly Gold stays unlocked.'</code> |
| [2684](../DeathlyLauncher.ps1#L2684) | Adapted | <code>Write-Log -Level DEBUG -Source 'Update-GoldMembership' -ErrorRecord $_ 'The Discord membership could not be checked this time. Deathly Gold stays as it is.'</code> |
| [2788](../DeathlyLauncher.ps1#L2788) | Adapted | <code>Write-Log -Level WARN -Context @{ brush = $key; colour = $colours[$key] } -ErrorRecord $_ "Could not recolour '$key', so it keeps its old colour until the next start."</code> |
| [2815](../DeathlyLauncher.ps1#L2815) | Adapted | <code>Write-Log -Level WARN -Context @{ brush = $key; colour = $colours[$key]; hasPicture = $hasPicture } -ErrorRecord $_ "Could not change '$key' for the background picture, so it keeps its previous look."</code> |
| [2842](../DeathlyLauncher.ps1#L2842) | Adapted | <code>Write-Log -Level WARN -Context @{ picture = $path } -ErrorRecord $_ 'That background picture could not be used, so the normal look is shown instead.'</code> |
| [2870](../DeathlyLauncher.ps1#L2870) | Adapted | <code>Write-Log -Level WARN -Source 'Lock-DeathlyGold' -Context $context $message</code> |
| [2876](../DeathlyLauncher.ps1#L2876) | Adapted | <code>Title="DeathlyLauncher" Width="840" Height="620" MinWidth="720" MinHeight="480"</code> |
| [2887](../DeathlyLauncher.ps1#L2887) | Adapted | <code>Name=WindowFrame</code> |
| [2897](../DeathlyLauncher.ps1#L2897) | Adapted | <code>Name=BackgroundImage</code> |
| [2902](../DeathlyLauncher.ps1#L2902) | Adapted | <code>Name=HeaderLogo</code> |
| [2904](../DeathlyLauncher.ps1#L2904) | Adapted | <code>Text=DeathlyLauncher</code> |
| [2905](../DeathlyLauncher.ps1#L2905) | Adapted | <code>Text=Wizard101 &amp; Pirate101</code> |
| [2910](../DeathlyLauncher.ps1#L2910) | Adapted | <code>Name=UpdateButton</code> |
| [2913](../DeathlyLauncher.ps1#L2913) | Adapted | <code>Name=UpdateButtonText, Text=Update</code> |
| [2916](../DeathlyLauncher.ps1#L2916) | Adapted | <code>Name=DiscordButton</code> |
| [2919](../DeathlyLauncher.ps1#L2919) | Adapted | <code>Text=Join our Discord</code> |
| [2922](../DeathlyLauncher.ps1#L2922) | Adapted | <code>Name=SetupButton, ToolTip=Configure client paths</code> |
| [2923](../DeathlyLauncher.ps1#L2923) | Adapted | <code>Name=MinimizeButton, ToolTip=Minimize</code> |
| [2924](../DeathlyLauncher.ps1#L2924) | Adapted | <code>Name=CloseButton, ToolTip=Close</code> |
| [2939](../DeathlyLauncher.ps1#L2939) | Same | <code>Text=Accounts</code> |
| [2941](../DeathlyLauncher.ps1#L2941) | Same | <code>Name=AccountCountText, Text=0</code> |
| [2944](../DeathlyLauncher.ps1#L2944) | Same | <code>Name=AddButton</code> |
| [2947](../DeathlyLauncher.ps1#L2947) | Same | <code>Text=Add account</code> |
| [2954](../DeathlyLauncher.ps1#L2954) | Same | <code>Name=AccountScroll</code> |
| [2955](../DeathlyLauncher.ps1#L2955) | Same | <code>Name=AccountRows</code> |
| [2957](../DeathlyLauncher.ps1#L2957) | Same | <code>Name=EmptyState</code> |
| [2958](../DeathlyLauncher.ps1#L2958) | Same | <code>Name=EmptyLogo</code> |
| [2959](../DeathlyLauncher.ps1#L2959) | Same | <code>Text=No accounts yet</code> |
| [2960](../DeathlyLauncher.ps1#L2960) | Same | <code>Text=Add a Wizard101 or Pirate101 account to get started.</code> |
| [2961](../DeathlyLauncher.ps1#L2961) | Same | <code>Name=EmptyAddButton, Content=Add account</code> |
| [2968](../DeathlyLauncher.ps1#L2968) | Same | <code>Name=SelectAllBox, Content=Select all</code> |
| [2970](../DeathlyLauncher.ps1#L2970) | Adapted | <code>Name=CloseGamesButton, ToolTip=Close every Wizard101 and Pirate101 game on this PC</code> |
| [2973](../DeathlyLauncher.ps1#L2973) | Adapted | <code>Name=CloseGamesText, Text=Close games</code> |
| [2976](../DeathlyLauncher.ps1#L2976) | Left out | <code>Name=ArrangeButton, ToolTip=Choose where each Wizard101 window opens and how big it is</code> |
| [2979](../DeathlyLauncher.ps1#L2979) | Left out | <code>Text=Arrange windows</code> |
| [2982](../DeathlyLauncher.ps1#L2982) | Adapted | <code>Name=LaunchButton</code> |
| [2985](../DeathlyLauncher.ps1#L2985) | Adapted | <code>Name=LaunchButtonText, Text=Launch</code> |
| [3006](../DeathlyLauncher.ps1#L3006) | Same | <code>Name=StatusText, Text=Ready</code> |
| [3007](../DeathlyLauncher.ps1#L3007) | Same | <code>Name=EventsButton, ToolTip=This week's and next week's raids and gold keys.</code> |
| [3010](../DeathlyLauncher.ps1#L3010) | Same | <code>Text=Events</code> |
| [3011](../DeathlyLauncher.ps1#L3011) | Same | <code>Name=EventsChevron</code> |
| [3014](../DeathlyLauncher.ps1#L3014) | Adapted | <code>Name=LogsButton, ToolTip=Open the folder with the log files. Send these if something goes wrong.</code> |
| [3017](../DeathlyLauncher.ps1#L3017) | Same | <code>Text=Logs</code> |
| [3020](../DeathlyLauncher.ps1#L3020) | Same | <code>Name=ActivityButton</code> |
| [3022](../DeathlyLauncher.ps1#L3022) | Same | <code>Text=Activity</code> |
| [3023](../DeathlyLauncher.ps1#L3023) | Same | <code>Name=ActivityChevron</code> |
| [3027](../DeathlyLauncher.ps1#L3027) | Adapted | <code>Name=EventsPanel</code> |
| [3031](../DeathlyLauncher.ps1#L3031) | Adapted | <code>Name=EventsList</code> |
| [3034](../DeathlyLauncher.ps1#L3034) | Adapted | <code>Name=ActivityPanel</code> |
| [3035](../DeathlyLauncher.ps1#L3035) | Adapted | <code>Name=LogBox</code> |
| [3050](../DeathlyLauncher.ps1#L3050) | Adapted | <code>$window = [Windows.Markup.XamlReader]::Load($reader)</code> |
| [3096](../DeathlyLauncher.ps1#L3096) | Adapted | <code>Write-LogEvent -Level $Level -Message $Message -Source $Source -Context $Context -ErrorRecord $ErrorRecord</code> |
| [3101](../DeathlyLauncher.ps1#L3101) | Adapted | <code>$StatusText.Text = $Message</code> |
| [3102](../DeathlyLauncher.ps1#L3102) | Adapted | <code>$StatusText.ToolTip = $Message</code> |
| [3124](../DeathlyLauncher.ps1#L3124) | Same | <code>Write-Log -Level WARN -Source 'Get-CachedEvents' -ErrorRecord $_ -Context @{ file = $EventsCachePath } 'The saved events list could not be read, so it will be fetched again.'</code> |
| [3139](../DeathlyLauncher.ps1#L3139) | Same | <code>Write-Log -Level WARN -Source 'Save-EventsCache' -ErrorRecord $_ -Context @{ file = $EventsCachePath } 'The schedule could not be saved for next time.'</code> |
| [3175](../DeathlyLauncher.ps1#L3175) | Same | <code>Write-Log -Level DEBUG -Source 'Update-EventsCache' -Context @{ fetchedAt = [string]$cached.fetchedAt } 'The schedule was already fetched today.'</code> |
| [3194](../DeathlyLauncher.ps1#L3194) | Same | <code>if (-not ($thisTask.IsCompleted -and $nextTask.IsCompleted)) { throw "No answer within $EventsFetchTimeoutSeconds seconds." }</code> |
| [3198](../DeathlyLauncher.ps1#L3198) | Same | <code>Write-Log -Level DEBUG -Source 'Update-EventsCache' -Context @{ count = $events.Count } 'The schedule was updated.'</code> |
| [3203](../DeathlyLauncher.ps1#L3203) | Same | <code>Write-Log -Level WARN -Source 'Update-EventsCache' -ErrorRecord $_ -Context @{ url = $EventsApiUrl } 'The schedule could not be fetched, so the last copy is shown.'</code> |
| [3206](../DeathlyLauncher.ps1#L3206) | Same | <code>Write-Log -Level WARN -Source 'Update-EventsCache' -ErrorRecord $_ -Context @{ url = $EventsApiUrl } 'The schedule could not be fetched.'</code> |
| [3215](../DeathlyLauncher.ps1#L3215) | Same | <code>return [Windows.Markup.XamlReader]::Parse(@"</code> |
| [3223](../DeathlyLauncher.ps1#L3223) | Same | <code>return [Windows.Markup.XamlReader]::Parse(@"</code> |
| [3244](../DeathlyLauncher.ps1#L3244) | Same | <code>$row = [Windows.Markup.XamlReader]::Parse(@"</code> |
| [3248](../DeathlyLauncher.ps1#L3248) | Same | <code>Padding="8,6" Margin="0,1,0,1" ToolTip="Open the sign-up post in Discord"&gt;</code> |
| [3257](../DeathlyLauncher.ps1#L3257) | Same | <code>Text=$(Escape-Xml $when)</code> |
| [3258](../DeathlyLauncher.ps1#L3258) | Same | <code>Text=$(Escape-Xml ([string]$event.name))</code> |
| [3259](../DeathlyLauncher.ps1#L3259) | Same | <code>Text=$(Escape-Xml $guild)</code> |
| [3260](../DeathlyLauncher.ps1#L3260) | Same | <code>Text=$dash</code> |
| [3261](../DeathlyLauncher.ps1#L3261) | Same | <code>Text=$(Escape-Xml $duration)</code> |
| [3275](../DeathlyLauncher.ps1#L3275) | Same | <code>$row.ToolTip = $null</code> |
| [3286](../DeathlyLauncher.ps1#L3286) | Same | <code>$EventsList.Children.Add((New-EventsMessage 'No events posted yet.')) &#124; Out-Null</code> |
| [3290](../DeathlyLauncher.ps1#L3290) | Same | <code>@{ Kind = 'raid';    Title = 'Raids' },</code> |
| [3291](../DeathlyLauncher.ps1#L3291) | Same | <code>@{ Kind = 'goldkey'; Title = 'Gold Keys' }</code> |
| [3348](../DeathlyLauncher.ps1#L3348) | Adapted | <code>Write-Log -Level WARN -Context @{ picture = $path } -ErrorRecord $_ 'The logo picture could not be loaded, so no logo is shown.'</code> |
| [3413](../DeathlyLauncher.ps1#L3413) | Adapted | <code>if (-not $existing) { return "There is no account named '$oldName' any more." }</code> |
| [3415](../DeathlyLauncher.ps1#L3415) | Adapted | <code>return "An account named '$($edited.Name)' already exists."</code> |
| [3467](../DeathlyLauncher.ps1#L3467) | Same | <code>$LaunchButtonText.Text = 'Launching...'</code> |
| [3469](../DeathlyLauncher.ps1#L3469) | Same | <code>$LaunchButtonText.Text = "Launch $checkedCount"</code> |
| [3471](../DeathlyLauncher.ps1#L3471) | Same | <code>$LaunchButtonText.Text = 'Launch'</code> |
| [3479](../DeathlyLauncher.ps1#L3479) | Same | <code>$CloseGamesText.Text = if ($script:ClosingGames) { 'Closing...' } else { 'Close games' }</code> |
| [3500](../DeathlyLauncher.ps1#L3500) | Adapted | <code>$entry.Text.Text = [string]$position</code> |
| [3507](../DeathlyLauncher.ps1#L3507) | Adapted | <code>$script:RowBadges[$name].Text.Text = ''</code> |
| [3522](../DeathlyLauncher.ps1#L3522) | Left out until proven | <code>Text=Steam</code> |
| [3529](../DeathlyLauncher.ps1#L3529) | Adapted | <code>ToolTip=' + (Escape-Xml $UnreadablePasswordHint) + ', Text=Password unreadable</code> |
| [3532](../DeathlyLauncher.ps1#L3532) | Adapted | <code>$row = [Windows.Markup.XamlReader]::Parse(@"</code> |
| [3544](../DeathlyLauncher.ps1#L3544) | Adapted | <code>Name=RowCheck</code> |
| [3545](../DeathlyLauncher.ps1#L3545) | Adapted | <code>Name=OrderBadge, ToolTip=Position in the launch order</code> |
| [3546](../DeathlyLauncher.ps1#L3546) | Adapted | <code>Name=OrderText</code> |
| [3550](../DeathlyLauncher.ps1#L3550) | Adapted | <code>Text=$name</code> |
| [3551](../DeathlyLauncher.ps1#L3551) | Adapted | <code>Text=$user</code> |
| [3554](../DeathlyLauncher.ps1#L3554) | Adapted | <code>Text=$game</code> |
| [3555](../DeathlyLauncher.ps1#L3555) | Adapted | <code>Text=$region</code> |
| [3560](../DeathlyLauncher.ps1#L3560) | Same | <code>Name=MoreBtn, ToolTip=Edit, reveal password, close its game or remove</code> |
| [3563](../DeathlyLauncher.ps1#L3563) | Same | <code>Header=Edit account</code> |
| [3564](../DeathlyLauncher.ps1#L3564) | Same | <code>Header=Reveal password</code> |
| [3565](../DeathlyLauncher.ps1#L3565) | Same | <code>Header=Close game</code> |
| [3567](../DeathlyLauncher.ps1#L3567) | Same | <code>Header=Remove account</code> |
| [3590](../DeathlyLauncher.ps1#L3590) | Adapted | <code>$check.ToolTip = $UnreadablePasswordHint</code> |
| [3614](../DeathlyLauncher.ps1#L3614) | Adapted | <code>$closeItem.ToolTip = if ($closeItem.IsEnabled) { $null } else { "Its game isn't running." }</code> |
| [3633](../DeathlyLauncher.ps1#L3633) | Adapted | <code>Write-Log -Level ERROR -Source 'CloseGame' -Context @{ account = $this.Tag.Name } -ErrorRecord $_ "Closing the game for '$($this.Tag.Name)' stopped because of an error. It may still be open."</code> |
| [3645](../DeathlyLauncher.ps1#L3645) | Adapted | <code>$revealItem.ToolTip = $UnreadablePasswordHint</code> |
| [3672](../DeathlyLauncher.ps1#L3672) | Adapted | <code>$AccountCountText.Text = [string]$count</code> |
| [3684](../DeathlyLauncher.ps1#L3684) | Adapted | <code>$confirmed = Show-ConfirmDialog 'Remove account' "Remove '$name'? Its username and encrypted password are deleted from this PC." 'Remove'</code> |
| [3688](../DeathlyLauncher.ps1#L3688) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $name } "Removed '$name'."</code> |
| [3700](../DeathlyLauncher.ps1#L3700) | Adapted | <code>Title="$safeTitle" Width="$width" SizeToContent="Height"</code> |
| [3715](../DeathlyLauncher.ps1#L3715) | Adapted | <code>Name=DialogLogo</code> |
| [3716](../DeathlyLauncher.ps1#L3716) | Adapted | <code>Text=$safeTitle</code> |
| [3718](../DeathlyLauncher.ps1#L3718) | Adapted | <code>Name=DialogCloseBtn, ToolTip=Close</code> |
| [3729](../DeathlyLauncher.ps1#L3729) | Adapted | <code>$dlg = [Windows.Markup.XamlReader]::Load($reader)</code> |
| [3756](../DeathlyLauncher.ps1#L3756) | Adapted | <code>Text=$(Escape-Xml $message)</code> |
| [3758](../DeathlyLauncher.ps1#L3758) | Adapted | <code>Name=CancelBtn, Content=Cancel</code> |
| [3759](../DeathlyLauncher.ps1#L3759) | Adapted | <code>Name=ConfirmBtn, Content=$(Escape-Xml $confirmText)</code> |
| [3776](../DeathlyLauncher.ps1#L3776) | Adapted | <code>Content=Display name</code> |
| [3777](../DeathlyLauncher.ps1#L3777) | Adapted | <code>Name=NicknameBox</code> |
| [3778](../DeathlyLauncher.ps1#L3778) | Adapted | <code>Content=Username</code> |
| [3779](../DeathlyLauncher.ps1#L3779) | Adapted | <code>Name=UsernameBox</code> |
| [3780](../DeathlyLauncher.ps1#L3780) | Adapted | <code>Content=Password</code> |
| [3781](../DeathlyLauncher.ps1#L3781) | Adapted | <code>Name=PasswordBox</code> |
| [3782](../DeathlyLauncher.ps1#L3782) | Adapted | <code>Name=PasswordHint, Text=Leave empty to keep the saved password.</code> |
| [3783](../DeathlyLauncher.ps1#L3783) | Adapted | <code>Content=Game</code> |
| [3786](../DeathlyLauncher.ps1#L3786) | Adapted | <code>Name=WizardRadio, Content=Wizard101</code> |
| [3787](../DeathlyLauncher.ps1#L3787) | Adapted | <code>Name=PirateRadio, Content=Pirate101</code> |
| [3790](../DeathlyLauncher.ps1#L3790) | Adapted | <code>Content=Server</code> |
| [3793](../DeathlyLauncher.ps1#L3793) | Adapted | <code>Name=UsRadio, Content=US</code> |
| [3794](../DeathlyLauncher.ps1#L3794) | Adapted | <code>Name=EuRadio, Content=EU</code> |
| [3797](../DeathlyLauncher.ps1#L3797) | Adapted | <code>Content=Client</code> |
| [3800](../DeathlyLauncher.ps1#L3800) | Adapted | <code>Name=RegularRadio, Content=Regular</code> |
| [3801](../DeathlyLauncher.ps1#L3801) | Left out until proven | <code>Name=SteamRadio, Content=Steam</code> |
| [3804](../DeathlyLauncher.ps1#L3804) | Adapted | <code>Text=Pirate101 has US servers only. Steam is Wizard101 US only.</code> |
| [3805](../DeathlyLauncher.ps1#L3805) | Adapted | <code>Name=ErrorText, Text=Fill in the display name, username and password.</code> |
| [3807](../DeathlyLauncher.ps1#L3807) | Adapted | <code>Name=CancelBtn, Content=Cancel</code> |
| [3808](../DeathlyLauncher.ps1#L3808) | Adapted | <code>Name=SaveBtn, Content=Save account</code> |
| [3829](../DeathlyLauncher.ps1#L3829) | Adapted | <code>$nickname.Text = [string]$account.Name</code> |
| [3830](../DeathlyLauncher.ps1#L3830) | Adapted | <code>$username.Text = [string]$account.Username</code> |
| [3835](../DeathlyLauncher.ps1#L3835) | Adapted | <code>$errorText.Text = 'Fill in the display name and username.'</code> |
| [3836](../DeathlyLauncher.ps1#L3836) | Adapted | <code>$save.Content = 'Save changes'</code> |
| [3886](../DeathlyLauncher.ps1#L3886) | Adapted | <code>if ($problem) { Write-Log -Level WARN -Context @{ account = [string]$account.Name; requestedName = $result.Name } $problem; return }</code> |
| [3888](../DeathlyLauncher.ps1#L3888) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $result.Name; renamed = ([string]$account.Name -ne $result.Name) } "Account '$($result.Name)' updated."</code> |
| [3899](../DeathlyLauncher.ps1#L3899) | Adapted | <code>Write-Log -Level WARN -Context @{ account = $account.Name; reason = 'password not decryptable by this Windows user' } "Can't reveal the password for '$($account.Name)': $UnreadablePasswordHint"</code> |
| [3904](../DeathlyLauncher.ps1#L3904) | Adapted | <code>Content=Account</code> |
| [3905](../DeathlyLauncher.ps1#L3905) | Adapted | <code>Text=$(Escape-Xml </code> |
| [3906](../DeathlyLauncher.ps1#L3906) | Adapted | <code>Content=Password</code> |
| [3907](../DeathlyLauncher.ps1#L3907) | Adapted | <code>Name=PasswordDisplay, Text=&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;</code> |
| [3908](../DeathlyLauncher.ps1#L3908) | Adapted | <code>Name=RevealHint, Text=Hidden. Press Show to read it, or Copy to paste it into the game.</code> |
| [3910](../DeathlyLauncher.ps1#L3910) | Adapted | <code>Name=ShowBtn, Content=Show</code> |
| [3911](../DeathlyLauncher.ps1#L3911) | Adapted | <code>Name=CopyBtn</code> |
| [3914](../DeathlyLauncher.ps1#L3914) | Adapted | <code>Name=CopyText, Text=Copy</code> |
| [3917](../DeathlyLauncher.ps1#L3917) | Adapted | <code>Name=CloseBtn, Content=Close</code> |
| [3921](../DeathlyLauncher.ps1#L3921) | Adapted | <code>$dlg = New-ThemedDialogWindow -title 'Reveal password' -bodyXaml $body -width 420</code> |
| [3931](../DeathlyLauncher.ps1#L3931) | Adapted | <code>$passwordDisplay.Text = $masked</code> |
| [3932](../DeathlyLauncher.ps1#L3932) | Adapted | <code>$showBtn.Content = 'Show'</code> |
| [3933](../DeathlyLauncher.ps1#L3933) | Adapted | <code>$hint.Text = 'Hidden. Press Show to read it, or Copy to paste it into the game.'</code> |
| [3938](../DeathlyLauncher.ps1#L3938) | Adapted | <code>if ($null -eq $plainPwd) { $hint.Text = $UnreadablePasswordHint; return }</code> |
| [3939](../DeathlyLauncher.ps1#L3939) | Adapted | <code>$passwordDisplay.Text = $plainPwd</code> |
| [3940](../DeathlyLauncher.ps1#L3940) | Adapted | <code>$showBtn.Content = 'Hide'</code> |
| [3941](../DeathlyLauncher.ps1#L3941) | Adapted | <code>$hint.Text = 'On screen now. Close this window when you are done.'</code> |
| [3946](../DeathlyLauncher.ps1#L3946) | Adapted | <code>if ($null -eq $plainPwd) { $hint.Text = $UnreadablePasswordHint; return }</code> |
| [3948](../DeathlyLauncher.ps1#L3948) | Adapted | <code>$copyText.Text = 'Copied'</code> |
| [3949](../DeathlyLauncher.ps1#L3949) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name } "Password copied to clipboard."</code> |
| [3963](../DeathlyLauncher.ps1#L3963) | Adapted | <code>Text=Deathly Gold - your own background picture, accent colour and logo - is for members of the Deathly Wizards Discord.</code> |
| [3964](../DeathlyLauncher.ps1#L3964) | Adapted | <code>Text=Already in the server? Just sign in with Discord - there is nothing to join again. Not in it yet? Join first, then sign in.</code> |
| [3965](../DeathlyLauncher.ps1#L3965) | Adapted | <code>Text=Your browser opens, Discord asks you to approve, and the launcher is told one thing: whether you are in Deathly Wizards. It never sees your Discord password or your messages.</code> |
| [3966](../DeathlyLauncher.ps1#L3966) | Adapted | <code>Name=UnlockStatus</code> |
| [3968](../DeathlyLauncher.ps1#L3968) | Adapted | <code>Name=JoinBtn, Content=Join our Discord</code> |
| [3970](../DeathlyLauncher.ps1#L3970) | Adapted | <code>Name=CancelBtn, Content=Cancel</code> |
| [3971](../DeathlyLauncher.ps1#L3971) | Adapted | <code>Name=SignInBtn, Content=Sign in with Discord</code> |
| [3976](../DeathlyLauncher.ps1#L3976) | Adapted | <code>$dlg = New-ThemedDialogWindow -title 'Unlock Deathly Gold' -bodyXaml $body -width 520</code> |
| [3989](../DeathlyLauncher.ps1#L3989) | Adapted | <code>Write-Log -Level ERROR -Source 'Show-GoldUnlockDialog' -Context @{ url = $DiscordInviteUrl } -ErrorRecord $_ "Could not open the Discord invite. The link is $DiscordInviteUrl"</code> |
| [3995](../DeathlyLauncher.ps1#L3995) | Adapted | <code>$status.Text = 'Waiting for you to approve in your browser...'</code> |
| [4001](../DeathlyLauncher.ps1#L4001) | Adapted | <code>Write-Log -Level INFO -Source 'Show-GoldUnlockDialog' 'Deathly Gold unlocked - welcome to Deathly Wizards.'</code> |
| [4005](../DeathlyLauncher.ps1#L4005) | Adapted | <code>$status.Text = switch ($outcome) {</code> |
| [4006](../DeathlyLauncher.ps1#L4006) | Adapted | <code>'NotMember' { 'That Discord account is not in Deathly Wizards. If you are in the server on another account, switch to it in your browser and sign in again; otherwise join first.' }</code> |
| [4007](../DeathlyLauncher.ps1#L4007) | Adapted | <code>'Denied'    { 'The sign-in was cancelled in Discord, so nothing was unlocked.' }</code> |
| [4008](../DeathlyLauncher.ps1#L4008) | Adapted | <code>'TimedOut'  { 'No answer came back from your browser. Try again when you are ready.' }</code> |
| [4009](../DeathlyLauncher.ps1#L4009) | Adapted | <code>'PortBusy'  { "Another program on this PC is using port $DiscordRedirectPort, which the sign-in needs. Close it and try again." }</code> |
| [4010](../DeathlyLauncher.ps1#L4010) | Adapted | <code>'NotSetUp'  { 'Discord sign-in has not been set up in this copy of DeathlyLauncher yet.' }</code> |
| [4011](../DeathlyLauncher.ps1#L4011) | Adapted | <code>default     { 'The sign-in could not be finished. Check your connection and try again - the details are in Logs.' }</code> |
| [4034](../DeathlyLauncher.ps1#L4034) | Adapted | <code>Text=Make DeathlyLauncher yours: a background picture, your own accent colour and your own logo. The DeathlyLauncher name always stays.</code> |
| [4035](../DeathlyLauncher.ps1#L4035) | Adapted | <code>Content=Accent colour</code> |
| [4042](../DeathlyLauncher.ps1#L4042) | Adapted | <code>Name=AccentBox, ToolTip=A hex colour such as #C9A04F</code> |
| [4043](../DeathlyLauncher.ps1#L4043) | Adapted | <code>Name=AccentPreview</code> |
| [4044](../DeathlyLauncher.ps1#L4044) | Adapted | <code>Name=AccentResetBtn, Content=Reset</code> |
| [4046](../DeathlyLauncher.ps1#L4046) | Adapted | <code>Content=Background picture</code> |
| [4053](../DeathlyLauncher.ps1#L4053) | Adapted | <code>Name=BackgroundBox</code> |
| [4054](../DeathlyLauncher.ps1#L4054) | Adapted | <code>Name=BrowseBackgroundBtn, ToolTip=Choose a picture</code> |
| [4055](../DeathlyLauncher.ps1#L4055) | Adapted | <code>Name=ClearBackgroundBtn, Content=Clear</code> |
| [4057](../DeathlyLauncher.ps1#L4057) | Adapted | <code>Content=Logo picture</code> |
| [4064](../DeathlyLauncher.ps1#L4064) | Adapted | <code>Name=LogoBox</code> |
| [4065](../DeathlyLauncher.ps1#L4065) | Adapted | <code>Name=BrowseLogoBtn, ToolTip=Choose a picture</code> |
| [4066](../DeathlyLauncher.ps1#L4066) | Adapted | <code>Name=ClearLogoBtn, Content=Reset</code> |
| [4068](../DeathlyLauncher.ps1#L4068) | Adapted | <code>Name=GoldHint</code> |
| [4070](../DeathlyLauncher.ps1#L4070) | Adapted | <code>Name=CancelBtn, Content=Cancel</code> |
| [4071](../DeathlyLauncher.ps1#L4071) | Adapted | <code>Name=SaveBtn, Content=Save</code> |
| [4075](../DeathlyLauncher.ps1#L4075) | Adapted | <code>$dlg = New-ThemedDialogWindow -title 'Deathly Gold' -bodyXaml $body -width 560</code> |
| [4083](../DeathlyLauncher.ps1#L4083) | Adapted | <code>$accentBox.Text = Get-AccentColor $config</code> |
| [4084](../DeathlyLauncher.ps1#L4084) | Adapted | <code>$bgBox.Text     = "$($config.BackgroundImage)"</code> |
| [4085](../DeathlyLauncher.ps1#L4085) | Adapted | <code>$logoBox.Text   = "$($config.LogoImage)"</code> |
| [4094](../DeathlyLauncher.ps1#L4094) | Adapted | <code>$hint.Text = "That is not a hex colour like #C9A04F, so the gold is used instead."</code> |
| [4096](../DeathlyLauncher.ps1#L4096) | Adapted | <code>$hint.Text = ''</code> |
| [4101](../DeathlyLauncher.ps1#L4101) | Adapted | <code>$dlg.FindName('AccentResetBtn').Add_Click({ $accentBox.Text = $DefaultAccentColor })</code> |
| [4108](../DeathlyLauncher.ps1#L4108) | Adapted | <code>$ofd.Filter = 'Pictures&#124;*.png;*.jpg;*.jpeg;*.bmp;*.gif&#124;All files&#124;*.*'</code> |
| [4109](../DeathlyLauncher.ps1#L4109) | Adapted | <code>if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $this.Tag.Text = $ofd.FileName }</code> |
| [4115](../DeathlyLauncher.ps1#L4115) | Adapted | <code>$button.Add_Click({ $this.Tag.Text = '' })</code> |
| [4128](../DeathlyLauncher.ps1#L4128) | Adapted | <code>Write-Log -Level INFO -Context @{ accent = $accent; hasBackground = [bool](Get-BackgroundImagePath $fresh); hasLogo = [bool](Get-PicturePath $fresh.LogoImage) } "Deathly Gold look saved."</code> |
| [4141](../DeathlyLauncher.ps1#L4141) | Adapted | <code>Text=Appearance</code> |
| [4142](../DeathlyLauncher.ps1#L4142) | Adapted | <code>Content=App scale</code> |
| [4145](../DeathlyLauncher.ps1#L4145) | Adapted | <code>Name=ScaleSystem, Content=Follow Windows</code> |
| [4146](../DeathlyLauncher.ps1#L4146) | Same | <code>Name=Scale90, Content=90%</code> |
| [4147](../DeathlyLauncher.ps1#L4147) | Same | <code>Name=Scale100, Content=100%</code> |
| [4148](../DeathlyLauncher.ps1#L4148) | Same | <code>Name=Scale110, Content=110%</code> |
| [4149](../DeathlyLauncher.ps1#L4149) | Same | <code>Name=Scale125, Content=125%</code> |
| [4150](../DeathlyLauncher.ps1#L4150) | Same | <code>Name=Scale150, Content=150%</code> |
| [4155](../DeathlyLauncher.ps1#L4155) | Adapted | <code>Name=GoldBtn</code> |
| [4158](../DeathlyLauncher.ps1#L4158) | Adapted | <code>Name=GoldBtnText, Text=Deathly Gold - background, colour and logo</code> |
| [4163](../DeathlyLauncher.ps1#L4163) | Adapted | <code>Text=Game installs</code> |
| [4164](../DeathlyLauncher.ps1#L4164) | Adapted | <code>Text=Where each copy of the game is installed. Detected paths are filled in for you.</code> |
| [4165](../DeathlyLauncher.ps1#L4165) | Adapted | <code>Content=Wizard101 US client</code> |
| [4171](../DeathlyLauncher.ps1#L4171) | Adapted | <code>Name=RegularPathBox</code> |
| [4172](../DeathlyLauncher.ps1#L4172) | Adapted | <code>Name=BrowseRegularBtn, ToolTip=Browse</code> |
| [4174](../DeathlyLauncher.ps1#L4174) | Left out until proven | <code>Content=Wizard101 Steam client</code> |
| [4180](../DeathlyLauncher.ps1#L4180) | Left out until proven | <code>Name=SteamPathBox</code> |
| [4181](../DeathlyLauncher.ps1#L4181) | Left out until proven | <code>Name=BrowseSteamBtn, ToolTip=Browse</code> |
| [4183](../DeathlyLauncher.ps1#L4183) | Adapted | <code>Content=Wizard101 EU client (the Wizard101(EN) install)</code> |
| [4189](../DeathlyLauncher.ps1#L4189) | Adapted | <code>Name=EuPathBox</code> |
| [4190](../DeathlyLauncher.ps1#L4190) | Adapted | <code>Name=BrowseEuBtn, ToolTip=Browse</code> |
| [4192](../DeathlyLauncher.ps1#L4192) | Adapted | <code>Content=Pirate101 client</code> |
| [4198](../DeathlyLauncher.ps1#L4198) | Adapted | <code>Name=PiratePathBox</code> |
| [4199](../DeathlyLauncher.ps1#L4199) | Adapted | <code>Name=BrowsePirateBtn, ToolTip=Browse</code> |
| [4202](../DeathlyLauncher.ps1#L4202) | Adapted | <code>Name=VersionText</code> |
| [4204](../DeathlyLauncher.ps1#L4204) | Adapted | <code>Name=CancelBtn, Content=Cancel</code> |
| [4205](../DeathlyLauncher.ps1#L4205) | Adapted | <code>Name=SaveBtn, Content=Save</code> |
| [4210](../DeathlyLauncher.ps1#L4210) | Adapted | <code>$dlg = New-ThemedDialogWindow -title 'Settings' -bodyXaml $body -width 720</code> |
| [4212](../DeathlyLauncher.ps1#L4212) | Adapted | <code>$dlg.FindName('VersionText').Text = "Version $LauncherVersion ($LauncherBuild)"</code> |
| [4225](../DeathlyLauncher.ps1#L4225) | Adapted | <code>$goldText.Text = if (Test-GoldUnlocked) { 'Deathly Gold - background, colour and logo' } else { 'Unlock Deathly Gold - for Deathly Wizards Discord members' }</code> |
| [4241](../DeathlyLauncher.ps1#L4241) | Adapted | <code>$regularBox.Text = if ($config.RegularClientPath) { $config.RegularClientPath } else { (Resolve-ClientPath $config 'Regular') }</code> |
| [4242](../DeathlyLauncher.ps1#L4242) | Adapted | <code>$steamBox.Text   = if ($config.SteamClientPath)   { $config.SteamClientPath }   else { (Resolve-ClientPath $config 'Steam') }</code> |
| [4243](../DeathlyLauncher.ps1#L4243) | Adapted | <code>$euBox.Text      = if ($config.EuClientPath)      { $config.EuClientPath }      else { (Resolve-ClientPath $config 'Regular' 'Wizard101' 'EU') }</code> |
| [4244](../DeathlyLauncher.ps1#L4244) | Adapted | <code>$pirateBox.Text  = if ($config.PirateClientPath)  { $config.PirateClientPath }  else { (Resolve-ClientPath $config 'Regular' 'Pirate101') }</code> |
| [4258](../DeathlyLauncher.ps1#L4258) | Adapted | <code>$ofd.Filter = "$($this.Tag.Exe)&#124;$($this.Tag.Exe)"</code> |
| [4259](../DeathlyLauncher.ps1#L4259) | Adapted | <code>if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $this.Tag.Box.Text = $ofd.FileName }</code> |
| [4280](../DeathlyLauncher.ps1#L4280) | Adapted | <code>Write-Log -Level INFO -Context @{ appScale = $chosenScale } "Settings saved."</code> |
| [4308](../DeathlyLauncher.ps1#L4308) | Left out | <code>Title="Arrange frame" WindowStyle="None" AllowsTransparency="True" Background="Transparent"</code> |
| [4321](../DeathlyLauncher.ps1#L4321) | Left out | <code>Header=Fill this screen</code> |
| [4322](../DeathlyLauncher.ps1#L4322) | Left out | <code>Header=Exact size...</code> |
| [4324](../DeathlyLauncher.ps1#L4324) | Left out | <code>Header=Remove title bar</code> |
| [4325](../DeathlyLauncher.ps1#L4325) | Left out | <code>Header=Use the game's own size</code> |
| [4327](../DeathlyLauncher.ps1#L4327) | Left out | <code>Header=Done</code> |
| [4328](../DeathlyLauncher.ps1#L4328) | Left out | <code>Header=Cancel</code> |
| [4336](../DeathlyLauncher.ps1#L4336) | Left out | <code>Name=TitleStrip</code> |
| [4337](../DeathlyLauncher.ps1#L4337) | Left out | <code>Name=TitleText</code> |
| [4340](../DeathlyLauncher.ps1#L4340) | Left out | <code>Name=NameText</code> |
| [4341](../DeathlyLauncher.ps1#L4341) | Left out | <code>Name=SizeText</code> |
| [4342](../DeathlyLauncher.ps1#L4342) | Left out | <code>Name=NoteText</code> |
| [4343](../DeathlyLauncher.ps1#L4343) | Left out | <code>Text=Drag to move &#183; drag an edge or corner to resize &#183; right-click for sizes</code> |
| [4375](../DeathlyLauncher.ps1#L4375) | Left out | <code>Write-Log -Level ERROR -Source "Arrange.$step" -Context @{ step = $step; frames = @($script:Arrange.Records).Count } -ErrorRecord $_ "Arrange windows could not $step. The frames are still open."</code> |
| [4410](../DeathlyLauncher.ps1#L4410) | Left out | <code>$record.SizeText.Text = '{0} × {1}' -f $drawing[0], $drawing[1]</code> |
| [4415](../DeathlyLauncher.ps1#L4415) | Left out | <code>$record.NoteText.Text = if ($record.Clear) {</code> |
| [4416](../DeathlyLauncher.ps1#L4416) | Left out | <code>"Goes back to the game's own size and place."</code> |
| [4418](../DeathlyLauncher.ps1#L4418) | Left out | <code>"Running at $($now[0]) × $($now[1]). It moves when you press Done,&#96;nand opens at this size from its next launch."</code> |
| [4420](../DeathlyLauncher.ps1#L4420) | Left out | <code>'Running. It moves here when you press Done.'</code> |
| [4422](../DeathlyLauncher.ps1#L4422) | Left out | <code>'Opens here at this size from its next launch.'</code> |
| [4471](../DeathlyLauncher.ps1#L4471) | Left out | <code>Text=Width and height are the size the game draws at. X and Y are the window's top-left corner on screen.</code> |
| [4482](../DeathlyLauncher.ps1#L4482) | Left out | <code>Content=Width, Name=WidthBox</code> |
| [4483](../DeathlyLauncher.ps1#L4483) | Left out | <code>Content=Height, Name=HeightBox</code> |
| [4484](../DeathlyLauncher.ps1#L4484) | Left out | <code>Content=X, Name=XBox</code> |
| [4485](../DeathlyLauncher.ps1#L4485) | Left out | <code>Content=Y, Name=YBox</code> |
| [4487](../DeathlyLauncher.ps1#L4487) | Left out | <code>Name=ErrorText</code> |
| [4489](../DeathlyLauncher.ps1#L4489) | Left out | <code>Name=CancelBtn, Content=Cancel</code> |
| [4490](../DeathlyLauncher.ps1#L4490) | Left out | <code>Name=ApplyBtn, Content=Apply</code> |
| [4494](../DeathlyLauncher.ps1#L4494) | Left out | <code>$dlg = New-ThemedDialogWindow -title "Window size for $($record.Name)" -bodyXaml $body -width 380</code> |
| [4499](../DeathlyLauncher.ps1#L4499) | Left out | <code>$boxes.Width.Text = [string]$drawing[0]; $boxes.Height.Text = [string]$drawing[1]</code> |
| [4500](../DeathlyLauncher.ps1#L4500) | Left out | <code>$boxes.X.Text = [string]$bounds[0]; $boxes.Y.Text = [string]$bounds[1]</code> |
| [4511](../DeathlyLauncher.ps1#L4511) | Left out | <code>$errorText.Text = "Use whole numbers, with a size of at least $MinDrawingWidth x $MinDrawingHeight."</code> |
| [4541](../DeathlyLauncher.ps1#L4541) | Left out | <code>Write-Log -Level WARN -Context @{ frames = $records.Count; screen = ($area -join ','); minimum = "${MinDrawingWidth}x$MinDrawingHeight" } "$($records.Count) windows don't fit on that screen at the smallest size, $MinDrawingWidth x $MinDrawingHeight, so some frames overlap."</code> |
| [4548](../DeathlyLauncher.ps1#L4548) | Left out | <code>$script:Arrange.TitleBarsText.Text = if ($allFramed) { 'Hide title bars' } else { 'Show title bars' }</code> |
| [4567](../DeathlyLauncher.ps1#L4567) | Left out | <code>$frame = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))</code> |
| [4568](../DeathlyLauncher.ps1#L4568) | Left out | <code>$frame.Title = "Arrange: $($record.Name)"</code> |
| [4573](../DeathlyLauncher.ps1#L4573) | Left out | <code>$frame.FindName('NameText').Text  = [string]$record.Name</code> |
| [4574](../DeathlyLauncher.ps1#L4574) | Left out | <code>$frame.FindName('TitleText').Text = "[$($record.Name)] Wizard101"</code> |
| [4582](../DeathlyLauncher.ps1#L4582) | Left out | <code>$item.Add_Click({ Invoke-ArrangeStep 'use that menu item' { Invoke-ArrangeMenu $this } })</code> |
| [4587](../DeathlyLauncher.ps1#L4587) | Left out | <code>$record.TitleBarItem.Header = if ($record.TitleBar) { 'Remove title bar' } else { 'Show title bar' }</code> |
| [4602](../DeathlyLauncher.ps1#L4602) | Left out | <code>Invoke-ArrangeStep 'update the frame' { Update-ArrangeFrame $record }</code> |
| [4625](../DeathlyLauncher.ps1#L4625) | Left out | <code>Invoke-ArrangeStep 'nudge the frame' { Set-ArrangeFrameBounds $record ($bounds[0] + $dx) ($bounds[1] + $dy) $bounds[2] $bounds[3] }</code> |
| [4658](../DeathlyLauncher.ps1#L4658) | Left out | <code>$label = if ($s[8]) { "Main screen, $($s[2]) × $($s[3])" } else { "Screen $($i + 1), $($s[2]) × $($s[3])" }</code> |
| [4663](../DeathlyLauncher.ps1#L4663) | Left out | <code>Text=Drag a gold frame to move it, and drag its edges or corners to resize it. Right-click a frame for set sizes and the title bar. A running game moves when you press Done; a new size is used from that account's next launch.</code> |
| [4665](../DeathlyLauncher.ps1#L4665) | Left out | <code>Name=TileBtn, ToolTip=Lay the frames side by side, filling a screen</code> |
| [4668](../DeathlyLauncher.ps1#L4668) | Left out | <code>Text=Tile</code> |
| [4676](../DeathlyLauncher.ps1#L4676) | Left out | <code>Name=TitleBarsBtn</code> |
| [4677](../DeathlyLauncher.ps1#L4677) | Left out | <code>Name=TitleBarsText, Text=Hide title bars</code> |
| [4681](../DeathlyLauncher.ps1#L4681) | Left out | <code>Name=CancelBtn, Content=Cancel</code> |
| [4682](../DeathlyLauncher.ps1#L4682) | Left out | <code>Name=DoneBtn, Content=Done</code> |
| [4686](../DeathlyLauncher.ps1#L4686) | Left out | <code>$dlg = New-ThemedDialogWindow -title 'Arrange windows' -bodyXaml $body -width 470</code> |
| [4691](../DeathlyLauncher.ps1#L4691) | Left out | <code>$dlg.Add_ContentRendered({ Invoke-ArrangeStep 'open the frames' { Open-ArrangeFrames } })</code> |
| [4698](../DeathlyLauncher.ps1#L4698) | Left out | <code>$item.Add_Click({ Invoke-ArrangeStep 'tile the frames' { Invoke-ArrangeTile $script:Arrange.Screens[[int]$this.Tag] } })</code> |
| [4702](../DeathlyLauncher.ps1#L4702) | Left out | <code>Invoke-ArrangeStep 'tile the frames' { Invoke-ArrangeTile $script:Arrange.Screens[0] }</code> |
| [4711](../DeathlyLauncher.ps1#L4711) | Left out | <code>Invoke-ArrangeStep 'change the title bars' {</code> |
| [4745](../DeathlyLauncher.ps1#L4745) | Left out | <code>Write-Log -Level WARN -Context @{ account = $record.Name; drawing = ($drawing -join 'x'); after = ($after -join 'x') } "'$($record.Name)' changed size while being moved. If its picture looks stretched, close it and launch it again."</code> |
| [4750](../DeathlyLauncher.ps1#L4750) | Left out | <code>Write-Log -Level INFO -Context @{ frames = @($script:Arrange.Records).Count } 'No window changes to save.'</code> |
| [4759](../DeathlyLauncher.ps1#L4759) | Left out | <code>$note = if ($moved.Count) { ' Running games were moved; a new size is used from the next launch.' } else { '' }</code> |
| [4760](../DeathlyLauncher.ps1#L4760) | Left out | <code>Write-Log -Level INFO -Context @{ saved = $saved.Count; cleared = $cleared.Count; moved = $moved.Count } "$($parts -join '; ').$note"</code> |
| [4815](../DeathlyLauncher.ps1#L4815) | Left out | <code>Write-Log -Level DEBUG -Context @{ frames = $records.Count } 'Arrange windows was cancelled; nothing changed.'</code> |
| [4833](../DeathlyLauncher.ps1#L4833) | Adapted | <code>$DiscordButton.ToolTip = "Join our guild Discord: $DiscordInviteUrl"</code> |
| [4840](../DeathlyLauncher.ps1#L4840) | Adapted | <code>Write-Log -Level ERROR -Source 'DiscordButton.Click' -Context @{ url = $DiscordInviteUrl } -ErrorRecord $_ "Could not open the Discord invite. The link is $DiscordInviteUrl"</code> |
| [4853](../DeathlyLauncher.ps1#L4853) | Adapted | <code>$UpdateButtonText.Text = "Update to $number"</code> |
| [4854](../DeathlyLauncher.ps1#L4854) | Adapted | <code>$UpdateButton.ToolTip = "Download version $number and restart DeathlyLauncher. Your accounts and settings are kept."</code> |
| [4856](../DeathlyLauncher.ps1#L4856) | Adapted | <code>Write-Log -Level INFO -Source 'Show-LauncherUpdate' -Context @{ version = $LauncherVersion; latest = $script:PendingUpdate.Tag } "DeathlyLauncher $number is available. Click 'Update to $number' at the top to install it."</code> |
| [4864](../DeathlyLauncher.ps1#L4864) | Adapted | <code>Write-Log -Level WARN -Source 'UpdateButton.Click' 'Wait for the games to finish starting or closing, then update.'</code> |
| [4869](../DeathlyLauncher.ps1#L4869) | Adapted | <code>$UpdateButtonText.Text = 'Downloading...'</code> |
| [4871](../DeathlyLauncher.ps1#L4871) | Adapted | <code>Write-Log -Level INFO -Source 'UpdateButton.Click' -Context @{ version = $LauncherVersion; latest = $release.Tag } "Downloading DeathlyLauncher $($release.Tag)..."</code> |
| [4874](../DeathlyLauncher.ps1#L4874) | Adapted | <code>Write-Log -Level INFO -Source 'UpdateButton.Click' -Context @{ latest = $release.Tag } "Installing DeathlyLauncher $($release.Tag). It reopens by itself in a moment."</code> |
| [4885](../DeathlyLauncher.ps1#L4885) | Adapted | <code>Write-Log -Level ERROR -Source 'UpdateButton.Click' -Context @{ latest = $release.Tag } -ErrorRecord $_ "The update could not be installed, so this version keeps running. You can download it yourself from $LauncherUpdatePageUrl"</code> |
| [4886](../DeathlyLauncher.ps1#L4886) | Adapted | <code>$UpdateButtonText.Text = $label</code> |
| [4896](../DeathlyLauncher.ps1#L4896) | Left out | <code>Write-Log -Level ERROR -Source 'CloseGamesButton.Click' -Context @{ step = 'close every game'; timeoutSeconds = $CloseGamesTimeoutSeconds } -ErrorRecord $_ 'Closing the games stopped because of an error. Some may still be open.'</code> |
| [4906](../DeathlyLauncher.ps1#L4906) | Left out | <code>Write-Log -Level WARN -Source 'ArrangeButton.Click' -Context @{ ticked = @(Get-CheckedAccountNames (Load-Config)).Count } 'Tick the Wizard101 accounts to arrange, or start their games first.'</code> |
| [4913](../DeathlyLauncher.ps1#L4913) | Left out | <code>Write-Log -Level ERROR -Source 'ArrangeButton.Click' -Context @{ accounts = (@($accounts &#124; ForEach-Object { $_.Name }) -join ', ') } -ErrorRecord $_ 'Arrange windows stopped because of an error. Layouts not yet saved were left as they were.'</code> |
| [4927](../DeathlyLauncher.ps1#L4927) | Adapted | <code>Write-Log -Level WARN -Source 'AddAccount' -Context @{ account = $result.Name } "An account named '$($result.Name)' already exists."</code> |
| [4940](../DeathlyLauncher.ps1#L4940) | Adapted | <code>Write-Log -Level INFO -Source 'AddAccount' -Context @{ account = $result.Name; game = $result.Game; region = $result.Region; clientType = $result.ClientType } "Account '$($result.Name)' saved. Tick it to include it in the next launch."</code> |
| [4960](../DeathlyLauncher.ps1#L4960) | Adapted | <code>$ActivityChevron.Text = [string][char]0xE70D</code> |
| [4963](../DeathlyLauncher.ps1#L4963) | Adapted | <code>$ActivityChevron.Text = [string][char]0xE70E</code> |
| [4971](../DeathlyLauncher.ps1#L4971) | Adapted | <code>$EventsChevron.Text = [string][char]0xE70D</code> |
| [4974](../DeathlyLauncher.ps1#L4974) | Adapted | <code>$EventsChevron.Text = [string][char]0xE70E</code> |
| [5052](../DeathlyLauncher.ps1#L5052) | Adapted | <code>Write-Log -Level WARN -Context @{ game = $game.Name; windowClasses = ($game.WindowClasses -join ','); timeoutSeconds = $timeoutSeconds } "No '$($game.WindowClasses -join ''', ''')' window appeared - falling back to a window owned by the game process."</code> |
| [5087](../DeathlyLauncher.ps1#L5087) | Adapted | <code>Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $titleTimeoutSeconds; windowTitle = [WizWindowHelper]::GetWindowTitle($handle) } "'$($account.Name)' is still loading after $titleTimeoutSeconds seconds - filling the login anyway."</code> |
| [5096](../DeathlyLauncher.ps1#L5096) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name } "Auto-filled login for '$($account.Name)'."</code> |
| [5124](../DeathlyLauncher.ps1#L5124) | Adapted | <code>Write-Log -Level DEBUG -Context @{ file = $file } -ErrorRecord $_ 'revision.dat could not be read.'</code> |
| [5273](../DeathlyLauncher.ps1#L5273) | Adapted | <code>Write-Log -Level WARN -Context @{ pid = $process.Id; process = $process.ProcessName; waitedSeconds = 9 } -ErrorRecord (@($stopErrors) &#124; Select-Object -First 1) 'A game window would not close, so the update may not be able to replace its files.'</code> |
| [5373](../DeathlyLauncher.ps1#L5373) | Adapted | <code>$what = if ($g.Account) { "The game for '$($g.Account)'" } else { "A $($g.Game) game (process $($g.ProcessId))" }</code> |
| [5377](../DeathlyLauncher.ps1#L5377) | Adapted | <code>Write-Log -Level WARN -Source $source -Context $context "$what did not close when asked, so it was forced closed."</code> |
| [5380](../DeathlyLauncher.ps1#L5380) | Adapted | <code>Write-Log -Level ERROR -Source $source -Context $context -ErrorRecord (@($stopErrors) &#124; Select-Object -First 1) "$what could not be closed. Close it from the Task Manager."</code> |
| [5392](../DeathlyLauncher.ps1#L5392) | Adapted | <code>Write-Log -Source $source -Context @{ closed = $result.Closed.Count; forced = $result.Forced.Count; failed = $result.Failed.Count } "Closed $(Format-OpenGames $done)."</code> |
| [5400](../DeathlyLauncher.ps1#L5400) | Adapted | <code>Write-Log -Source 'CloseGamesButton.Click' 'No Wizard101 or Pirate101 games are open.'</code> |
| [5404](../DeathlyLauncher.ps1#L5404) | Adapted | <code>$confirmed = Show-ConfirmDialog 'Close games' "Close $count&#96;: $(Format-OpenGames $open)? A character in a battle leaves it, as if you had quit." 'Close games'</code> |
| [5414](../DeathlyLauncher.ps1#L5414) | Adapted | <code>Write-Log -Source 'CloseGame' -Context @{ account = $account.Name } "'$($account.Name)' has no game open."</code> |
| [5417](../DeathlyLauncher.ps1#L5417) | Adapted | <code>$confirmed = Show-ConfirmDialog 'Close game' "Close the game for '$($account.Name)'? A character in a battle leaves it, as if you had quit." 'Close game'</code> |
| [5434](../DeathlyLauncher.ps1#L5434) | Left out | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; updatesThisLaunch = $script:UpdateAttempted.Count } "Skipped '$($account.Name)': this $($game.Name) install was just sent through an update and still looks out of date. Open $($game.Name) through its official launcher to check."</code> |
| [5440](../DeathlyLauncher.ps1#L5440) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; openClients = @(Get-ClientsFromInstall $game $installRoot).Count } "$($game.Name) needs an update, but other game windows from the same install are still open and the update can't replace files they are using. Close them, then launch '$($account.Name)' again."</code> |
| [5449](../DeathlyLauncher.ps1#L5449) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; launcher = $starter } "Could not find the official $($game.Name) launcher at $starter. Open $($game.Name) normally to update it."</code> |
| [5454](../DeathlyLauncher.ps1#L5454) | Left out | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; viaSteam = [bool](Test-SteamAccount $account) } "Opened the official $($game.Name) launcher to download the update for '$($account.Name)'..."</code> |
| [5458](../DeathlyLauncher.ps1#L5458) | Left out | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; timeoutSeconds = $SteamWindowTimeoutSeconds } "The official launcher did not appear for '$($account.Name)'. Open $($game.Name) normally to update it."</code> |
| [5471](../DeathlyLauncher.ps1#L5471) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installedRevision = $check.Installed; serverRevision = $check.Server } "$($game.Name) has been updated (installed $($check.Installed), current $($check.Server)). Updating '$($account.Name)' first..."</code> |
| [5488](../DeathlyLauncher.ps1#L5488) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installedRevision = $check.Installed; serverRevision = $check.Server } "$($game.Name) has been updated (installed $($check.Installed), current $($check.Server)). Closing the old game without logging in and updating '$($account.Name)' first..."</code> |
| [5494](../DeathlyLauncher.ps1#L5494) | Adapted | <code>Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = $UpdateCheckTimeoutSeconds; installedRevision = $check.Installed } "Could not confirm the game version for '$($account.Name)'. Logging in anyway."</code> |
| [5503](../DeathlyLauncher.ps1#L5503) | Adapted | <code>Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; loginResult = $result } "The login server says this copy of $($game.Name) is out of date. Closing it and updating '$($account.Name)'..."</code> |
| [5507](../DeathlyLauncher.ps1#L5507) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; loginResult = $result } "The login server refused '$($account.Name)' (error $($result.Substring(9))). Check the username and password with Reveal Password."</code> |
| [5518](../DeathlyLauncher.ps1#L5518) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; region = $region } "Could not find the $($game.Name) $region client for '$($account.Name)'. Use Configure Paths."</code> |
| [5532](../DeathlyLauncher.ps1#L5532) | Adapted | <code>Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; region = $region; loginServer = (Get-LoginServer $account $config); port = $config.LoginPort } "Launched '$($account.Name)' ($(Get-AccountLabel $account)), waiting for login screen..."</code> |
| [5537](../DeathlyLauncher.ps1#L5537) | Adapted | <code>Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $RegularWindowTimeoutSeconds; waitedSeconds = [int]((Get-Date) - $launchedAt).TotalSeconds } "Could not detect the game window for '$($account.Name)'. Log in manually."</code> |
| [5549](../DeathlyLauncher.ps1#L5549) | Adapted | <code>if (-not $toLaunch.Count) { Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ ticked = 0 } 'Tick at least one account to launch.'; return }</code> |
| [5562](../DeathlyLauncher.ps1#L5562) | Adapted | <code>Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ account = $account.Name; reason = 'password not decryptable by this Windows user' } "Skipped '$($account.Name)': $UnreadablePasswordHint"</code> |
| [5572](../DeathlyLauncher.ps1#L5572) | Adapted | <code>$as = if ($running.As -and $running.As -ne [string]$account.Name) { " (saved here as '$($running.As)')" } else { '' }</code> |
| [5573](../DeathlyLauncher.ps1#L5573) | Adapted | <code>Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{</code> |
| [5581](../DeathlyLauncher.ps1#L5581) | Left out until proven | <code>Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ account = $account.Name; clientType = 'Steam' } "Skipped '$($account.Name)': Steam only runs one copy of the game at a time. Launch it after closing the other Steam client."</code> |
| [5590](../DeathlyLauncher.ps1#L5590) | Adapted | <code>Write-Log -Level ERROR -Source 'LaunchButton.Click' -Context @{</code> |
| [5627](../DeathlyLauncher.ps1#L5627) | Adapted | <code>Write-Log -Level WARN -Source 'Startup' -Context @{ icon = $iconFile } -ErrorRecord $_ 'A window icon could not be used, so the next one is tried.'</code> |
| [5632](../DeathlyLauncher.ps1#L5632) | Adapted | <code>Write-Log -Level INFO -Source 'Startup' "First run - configure your client paths."</code> |
| [5642](../DeathlyLauncher.ps1#L5642) | Left out | <code>$accountsMove = [pscustomobject]@{ Level = 'ERROR'; Message = 'Could not move accounts.json out of the program folder.'; Context = @{ file = $LegacyAccountsPath }; Error = $_ }</code> |
| [5645](../DeathlyLauncher.ps1#L5645) | Adapted | <code>Write-Log -Source 'Startup' -Context @{ accounts = @($script:Accounts).Count } 'DeathlyLauncher ready.'</code> |
| [5648](../DeathlyLauncher.ps1#L5648) | Adapted | <code>Write-Log -Level $accountsMove.Level -Source 'Move-AccountsToProfile' -Context $accountsMove.Context -ErrorRecord $accountsMove.Error $accountsMove.Message</code> |
| [5666](../DeathlyLauncher.ps1#L5666) | Adapted | <code>Write-LogEvent -Level FATAL -Source 'DeathlyLauncher' -Message 'DeathlyLauncher stopped because of an unhandled error.' -ErrorRecord $_ -Context @{</code> |
| [5674](../DeathlyLauncher.ps1#L5674) | Adapted | <code>[System.Windows.MessageBox]::Show("DeathlyLauncher stopped because of an error. The details were saved in:&#96;r&#96;n$LogDir&#96;r&#96;n&#96;r&#96;n$errorText", 'DeathlyLauncher Error') &#124; Out-Null</code> |

### QuickLauncher.ps1

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [129](../QuickLauncher.ps1#L129) | Adapted | <code>Write-Host "running.json could not be read ($($_.Exception.Message)), so games started earlier are not recognised as running." -ForegroundColor Yellow</code> |
| [157](../QuickLauncher.ps1#L157) | Adapted | <code>Write-Host "Could not remember that '$($account.Name)' is running ($($_.Exception.Message)), so launching it again will not be blocked." -ForegroundColor Yellow</code> |
| [181](../QuickLauncher.ps1#L181) | Adapted | <code>return "$(Get-AccountGame $account) $(Get-AccountRegion $account), $clientType"</code> |
| [231](../QuickLauncher.ps1#L231) | Left out | <code>return "accounts.json in the program folder could not be read ($($_.Exception.GetType().Name): $($_.Exception.Message)), so it was left where it is."</code> |
| [238](../QuickLauncher.ps1#L238) | Left out | <code>return "accounts.json in the program folder was saved by another Windows user or on another PC, so it was not imported. Delete it if it isn't yours."</code> |
| [255](../QuickLauncher.ps1#L255) | Left out | <code>return "accounts.json could not be copied to $AccountsPath, so it was left in the program folder."</code> |
| [259](../QuickLauncher.ps1#L259) | Left out | <code>return "Moved $added account(s) from the program folder to $AccountsPath."</code> |
| [300](../QuickLauncher.ps1#L300) | Left out | <code>Write-Host "&#96;n--- Configure client paths ---" -ForegroundColor Cyan</code> |
| [302](../QuickLauncher.ps1#L302) | Adapted | <code>Write-Host "Detected regular Wizard101 client: $(if ($regular) { $regular } else { '(not found)' })"</code> |
| [303](../QuickLauncher.ps1#L303) | Adapted | <code>$regularInput = Read-Host "Path to regular WizardGraphicalClient.exe (Enter to keep detected/default)"</code> |
| [308](../QuickLauncher.ps1#L308) | Adapted | <code>Write-Host "Detected Steam Wizard101 client: $(if ($steam) { $steam } else { '(not found)' })"</code> |
| [309](../QuickLauncher.ps1#L309) | Adapted | <code>$steamInput = Read-Host "Path to Steam WizardGraphicalClient.exe (Enter to keep detected/default)"</code> |
| [314](../QuickLauncher.ps1#L314) | Adapted | <code>Write-Host "Detected Wizard101 EU client: $(if ($eu) { $eu } else { '(not found)' })"</code> |
| [315](../QuickLauncher.ps1#L315) | Adapted | <code>$euInput = Read-Host "Path to Wizard101 EU WizardGraphicalClient.exe, in Wizard101(EN) (Enter to keep detected/default)"</code> |
| [321](../QuickLauncher.ps1#L321) | Adapted | <code>Write-Host "Detected Pirate101 client: $(if ($pirate) { $pirate } else { '(not found)' })"</code> |
| [322](../QuickLauncher.ps1#L322) | Adapted | <code>$pirateInput = Read-Host "Path to Pirate101 Pirate.exe (Enter to keep detected/default)"</code> |
| [328](../QuickLauncher.ps1#L328) | Adapted | <code>Write-Host "Configuration saved to $ConfigPath" -ForegroundColor Green</code> |
| [334](../QuickLauncher.ps1#L334) | Left out | <code>Write-Host "&#96;n--- Add account ---" -ForegroundColor Cyan</code> |
| [335](../QuickLauncher.ps1#L335) | Adapted | <code>$name = Read-Host "Display name (e.g. 'Main', 'Farmer1')"</code> |
| [336](../QuickLauncher.ps1#L336) | Adapted | <code>if (-not $name) { Write-Host "Cancelled."; return }</code> |
| [340](../QuickLauncher.ps1#L340) | Adapted | <code>Write-Host "An account named '$name' already exists." -ForegroundColor Yellow</code> |
| [344](../QuickLauncher.ps1#L344) | Adapted | <code>$gameChoice = Read-Host "Game - (W)izard101 or (P)irate101 [W]"</code> |
| [350](../QuickLauncher.ps1#L350) | Adapted | <code>$regionChoice = Read-Host "Server - (U)S or (E)U [U]"</code> |
| [355](../QuickLauncher.ps1#L355) | Adapted | <code>$clientChoice = Read-Host "Client type - (R)egular or (S)team [R]"</code> |
| [359](../QuickLauncher.ps1#L359) | Adapted | <code>$username = Read-Host "$game username"</code> |
| [360](../QuickLauncher.ps1#L360) | Left out | <code>$securePwd = Read-Host "$game password" -AsSecureString</code> |
| [377](../QuickLauncher.ps1#L377) | Left out | <code>Write-Host "Account '$name' ($game $region, $clientType) saved (password encrypted with your Windows user profile)." -ForegroundColor Green</code> |
| [382](../QuickLauncher.ps1#L382) | Adapted | <code>if (-not $accounts.Count) { Write-Host "No saved accounts."; return }</code> |
| [384](../QuickLauncher.ps1#L384) | Adapted | <code>$name = Read-Host "&#96;nName of account to remove"</code> |
| [387](../QuickLauncher.ps1#L387) | Adapted | <code>Write-Host "No account named '$name'." -ForegroundColor Yellow</code> |
| [391](../QuickLauncher.ps1#L391) | Adapted | <code>Write-Host "Removed '$name'." -ForegroundColor Green</code> |
| [396](../QuickLauncher.ps1#L396) | Adapted | <code>if (-not $accounts.Count) { Write-Host "No saved accounts."; return }</code> |
| [397](../QuickLauncher.ps1#L397) | Adapted | <code>Write-Host "&#96;nSaved accounts:" -ForegroundColor Cyan</code> |
| [400](../QuickLauncher.ps1#L400) | Adapted | <code>$note = if ($null -eq (Get-AccountPassword $a)) { '  - password unreadable here' } else { '' }</code> |
| [401](../QuickLauncher.ps1#L401) | Adapted | <code>Write-Host ("  [{0}] {1}  (user: {2}, {3}){4}" -f $i, $a.Name, $a.Username, (Get-AccountLabel $a), $note)</code> |
| [408](../QuickLauncher.ps1#L408) | Adapted | <code>if (-not $accounts.Count) { Write-Host "No saved accounts."; return }</code> |
| [410](../QuickLauncher.ps1#L410) | Adapted | <code>$name = Read-Host "&#96;nName of account to reveal password for"</code> |
| [412](../QuickLauncher.ps1#L412) | Adapted | <code>if (-not $account) { Write-Host "No account named '$name'." -ForegroundColor Yellow; return }</code> |
| [415](../QuickLauncher.ps1#L415) | Left out | <code>Write-Host "The password for '$name' can't be decrypted here: it was saved by another Windows user or on another PC. Remove the account and add it again." -ForegroundColor Yellow</code> |
| [418](../QuickLauncher.ps1#L418) | Left out | <code>Write-Host "Password for '$name': $plainPwd" -ForegroundColor Cyan</code> |
| [428](../QuickLauncher.ps1#L428) | Adapted | <code>$as = if ($running.As -and $running.As -ne [string]$account.Name) { " (saved as '$($running.As)')" } else { '' }</code> |
| [429](../QuickLauncher.ps1#L429) | Adapted | <code>Write-Host "Skipped '$($account.Name)': that account is already running on this computer$as. Close its game first to launch it again." -ForegroundColor Yellow</code> |
| [438](../QuickLauncher.ps1#L438) | Adapted | <code>Write-Host "Launched '$($account.Name)' via Steam (signs in as the Steam account currently logged in to Steam)." -ForegroundColor Green</code> |
| [447](../QuickLauncher.ps1#L447) | Adapted | <code>Write-Host "Could not find the $game $region client for '$($account.Name)'. Run setup first (-Setup)." -ForegroundColor Red</code> |
| [468](../QuickLauncher.ps1#L468) | Adapted | <code>Write-Host "Launched '$($account.Name)' ($(Get-AccountLabel $account)). Username: $($account.Username)" -ForegroundColor Green</code> |
| [476](../QuickLauncher.ps1#L476) | Adapted | <code>if (-not $accounts.Count) { Write-Host "No saved accounts. Add one first."; return }</code> |
| [479](../QuickLauncher.ps1#L479) | Left out | <code>$selection = Read-Host "&#96;nEnter number(s) to launch (comma-separated for multiple, e.g. 1,3)"</code> |
| [493](../QuickLauncher.ps1#L493) | Left out | <code>Write-Host "&#96;n=== Wizard101 / Pirate101 QuickLauncher ===" -ForegroundColor Cyan</code> |
| [494](../QuickLauncher.ps1#L494) | Adapted | <code>Write-Host "1) Launch account(s)"</code> |
| [495](../QuickLauncher.ps1#L495) | Adapted | <code>Write-Host "2) Add account"</code> |
| [496](../QuickLauncher.ps1#L496) | Adapted | <code>Write-Host "3) Remove account"</code> |
| [497](../QuickLauncher.ps1#L497) | Adapted | <code>Write-Host "4) List accounts"</code> |
| [498](../QuickLauncher.ps1#L498) | Adapted | <code>Write-Host "5) Configure client paths"</code> |
| [499](../QuickLauncher.ps1#L499) | Adapted | <code>Write-Host "6) Reveal password"</code> |
| [500](../QuickLauncher.ps1#L500) | Left out | <code>Write-Host "0) Exit"</code> |
| [505](../QuickLauncher.ps1#L505) | Adapted | <code>if ($accountsMove) { Write-Host $accountsMove -ForegroundColor Yellow }</code> |
| [513](../QuickLauncher.ps1#L513) | Adapted | <code>Write-Host "First run detected - let's configure your client paths." -ForegroundColor Yellow</code> |
| [519](../QuickLauncher.ps1#L519) | Left out | <code>$choice = Read-Host "&#96;nChoice"</code> |
| [528](../QuickLauncher.ps1#L528) | Left out | <code>default { Write-Host "Invalid choice." -ForegroundColor Yellow }</code> |

### Tests/Test-Events.ps1

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [15](../Tests/Test-Events.ps1#L15) | Same | <code>if ($condition) { Write-Host "  ok    $what" }</code> |
| [16](../Tests/Test-Events.ps1#L16) | Same | <code>else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:Failures++ }</code> |
| [24](../Tests/Test-Events.ps1#L24) | Same | <code>if ($start -lt 0 -or $end -le $start) { throw 'Could not find the Events section to test.' }</code> |
| [42](../Tests/Test-Events.ps1#L42) | Same | <code>$script:Logged.Add([pscustomobject]@{ Level = $Level; Source = $Source; Message = $Message; Error = "$ErrorRecord" })</code> |
| [59](../Tests/Test-Events.ps1#L59) | Same | <code>Write-Host 'Test-EventsCacheFresh'</code> |
| [60](../Tests/Test-Events.ps1#L60) | Same | <code>Assert-That (-not (Test-EventsCacheFresh $null)) 'no cache at all is not fresh'</code> |
| [61](../Tests/Test-Events.ps1#L61) | Same | <code>Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ events = @() }))) 'a cache with no timestamp is not fresh'</code> |
| [62](../Tests/Test-Events.ps1#L62) | Same | <code>Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = 'not a date' }))) 'an unparseable timestamp is not fresh'</code> |
| [63](../Tests/Test-Events.ps1#L63) | Same | <code>Assert-That (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-1).ToString('o') })) 'an hour old is fresh'</code> |
| [64](../Tests/Test-Events.ps1#L64) | Same | <code>Assert-That (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-23.5).ToString('o') })) '23.5 hours old is still fresh'</code> |
| [65](../Tests/Test-Events.ps1#L65) | Same | <code>Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-25).ToString('o') }))) '25 hours old is stale'</code> |
| [67](../Tests/Test-Events.ps1#L67) | Same | <code>Write-Host 'Join-EventWeeks'</code> |
| [73](../Tests/Test-Events.ps1#L73) | Same | <code>Assert-That ($joined.Count -eq 2) 'next week is added after this week'</code> |
| [74](../Tests/Test-Events.ps1#L74) | Same | <code>Assert-That ($joined[0].name -eq 'Blighted Veil Raid' -and $joined[1].name -eq 'Darkmoor Gold Key') 'this week comes first'</code> |
| [76](../Tests/Test-Events.ps1#L76) | Same | <code>Assert-That ($joined.Count -eq 1) 'a server that ignores week_offset (same week_start twice) is not listed twice'</code> |
| [78](../Tests/Test-Events.ps1#L78) | Same | <code>Assert-That (@(Join-EventWeeks $thisWeek $noWeek).Count -eq 1) 'an answer with no week_start is not trusted as next week'</code> |
| [80](../Tests/Test-Events.ps1#L80) | Same | <code>Assert-That (@(Join-EventWeeks $thisWeek $emptyNext).Count -eq 1) 'nothing posted for next week yet leaves this week alone'</code> |
| [83](../Tests/Test-Events.ps1#L83) | Same | <code>Assert-That ($joined.Count -eq 1 -and $joined[0].name -eq 'Darkmoor Gold Key') 'this week over, next week posted: next week is shown'</code> |
| [84](../Tests/Test-Events.ps1#L84) | Same | <code>Assert-That (@(Join-EventWeeks ([pscustomobject]@{ week_start = 1 }) $null).Count -eq 0) 'no events property at all is an empty list, not a null row'</code> |
| [86](../Tests/Test-Events.ps1#L86) | Same | <code>Write-Host 'Get-CachedEvents / Save-EventsCache'</code> |
| [87](../Tests/Test-Events.ps1#L87) | Same | <code>Assert-That ($null -eq (Get-CachedEvents)) 'no file yet reads as no cache'</code> |
| [92](../Tests/Test-Events.ps1#L92) | Same | <code>Assert-That ($null -ne $cached) 'what was saved reads back'</code> |
| [93](../Tests/Test-Events.ps1#L93) | Same | <code>Assert-That (@($cached.events).Count -eq 1) 'one event round-tripped'</code> |
| [94](../Tests/Test-Events.ps1#L94) | Same | <code>Assert-That ($cached.events[0].name -eq "Cabal's Revenge Raid") 'an apostrophe survives the round-trip'</code> |
| [95](../Tests/Test-Events.ps1#L95) | Same | <code>Assert-That (Test-EventsCacheFresh $cached) 'a just-written cache is fresh'</code> |
| [99](../Tests/Test-Events.ps1#L99) | Same | <code>Assert-That ($head -ne '239,187,191') 'written without a BOM'</code> |
| [101](../Tests/Test-Events.ps1#L101) | Same | <code>Write-Host 'Update-EventsCache'</code> |
| [104](../Tests/Test-Events.ps1#L104) | Same | <code>Assert-That (@($result).Count -eq 1) 'a fresh cache is returned as-is'</code> |
| [105](../Tests/Test-Events.ps1#L105) | Same | <code>Assert-That ((Get-Item $EventsCachePath).LastWriteTimeUtc -eq $before) 'a fresh cache is not rewritten (so no call was made)'</code> |
| [113](../Tests/Test-Events.ps1#L113) | Same | <code>Assert-That (@($result).Count -eq 1) 'a failed fetch still returns the stale events'</code> |
| [114](../Tests/Test-Events.ps1#L114) | Same | <code>Assert-That ($result[0].name -eq "Cabal's Revenge Raid") 'and they are the ones that were cached'</code> |
| [115](../Tests/Test-Events.ps1#L115) | Same | <code>Assert-That ((Get-LoggedLevels 'Update-EventsCache') -contains 'WARN') 'and the failure is logged as a WARN'</code> |
| [118](../Tests/Test-Events.ps1#L118) | Left out | <code>Assert-That (-not ((Get-LoggedErrors 'Update-EventsCache') -match 'Cannot find type')) 'and it failed on the network, not on a missing type'</code> |
| [122](../Tests/Test-Events.ps1#L122) | Same | <code>Assert-That (@($result).Count -eq 0) 'a failed fetch with no cache returns an empty list, not an error'</code> |
| [124](../Tests/Test-Events.ps1#L124) | Same | <code>Write-Host 'Bad cache file'</code> |
| [127](../Tests/Test-Events.ps1#L127) | Same | <code>Assert-That ($null -eq (Get-CachedEvents)) 'a corrupt cache reads as no cache'</code> |
| [128](../Tests/Test-Events.ps1#L128) | Same | <code>Assert-That ((Get-LoggedLevels 'Get-CachedEvents') -contains 'WARN') 'and says so as a WARN'</code> |
| [133](../Tests/Test-Events.ps1#L133) | Same | <code>Write-Host ''</code> |
| [134](../Tests/Test-Events.ps1#L134) | Same | <code>if ($script:Failures -gt 0) { Write-Host "$script:Failures check(s) failed." -ForegroundColor Red; exit 1 }</code> |
| [135](../Tests/Test-Events.ps1#L135) | Same | <code>Write-Host 'All checks passed.' -ForegroundColor Green</code> |

### Setup/DeathlyLauncherSetup.cs

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [67](../Setup/DeathlyLauncherSetup.cs#L67) | Adapted | <code>Log("INFO", "Update started.", Ctx("installDir", InstallDir, "waitFor", waitFor), null);</code> |
| [73](../Setup/DeathlyLauncherSetup.cs#L73) | Left out | <code>CurrentStep = "waiting for DeathlyLauncher to close";</code> |
| [76](../Setup/DeathlyLauncherSetup.cs#L76) | Adapted | <code>Log("INFO", "Update finished.", Ctx("installDir", InstallDir), null);</code> |
| [82](../Setup/DeathlyLauncherSetup.cs#L82) | Adapted | <code>Log("ERROR", "The update failed while " + CurrentStep + ".", Ctx("installDir", InstallDir, "step", CurrentStep), ex);</code> |
| [84](../Setup/DeathlyLauncherSetup.cs#L84) | Adapted | <code>MessageBox.Show("DeathlyLauncher could not update itself: " + ex.Message</code> |
| [100](../Setup/DeathlyLauncherSetup.cs#L100) | Adapted | <code>Log("ERROR", "DeathlyLauncher could not be started after the update.", Ctx("installDir", InstallDir), ex);</code> |
| [101](../Setup/DeathlyLauncherSetup.cs#L101) | Adapted | <code>MessageBox.Show("DeathlyLauncher was updated, but could not be started: " + ex.Message</code> |
| [123](../Setup/DeathlyLauncherSetup.cs#L123) | Adapted | <code>throw new TimeoutException("DeathlyLauncher did not close within " + timeoutSeconds + " seconds.");</code> |
| [134](../Setup/DeathlyLauncherSetup.cs#L134) | Adapted | <code>throw new FileNotFoundException("This setup file is missing " + name + ". Download it again.");</code> |
| [140](../Setup/DeathlyLauncherSetup.cs#L140) | Left out | <code>internal static string CurrentStep = "starting";</code> |
| [164](../Setup/DeathlyLauncherSetup.cs#L164) | Left out | <code>Log("WARN", "The Windows version could not be read from the registry, so the one reported may be too old.", null, e);</code> |
| [174](../Setup/DeathlyLauncherSetup.cs#L174) | Adapted | <code>Log("INFO", "Setup started.", Ctx("installDir", InstallDir, "windows", WindowsVersion(), "shortcuts", shortcuts), null);</code> |
| [175](../Setup/DeathlyLauncherSetup.cs#L175) | Left out | <code>CurrentStep = "creating the install folder";</code> |
| [180](../Setup/DeathlyLauncherSetup.cs#L180) | Left out | <code>CurrentStep = "writing " + Payload[i, 0];</code> |
| [184](../Setup/DeathlyLauncherSetup.cs#L184) | Adapted | <code>Log("DEBUG", "Wrote " + Payload[i, 0] + ".", Ctx("file", Payload[i, 0], "bytes", written), null);</code> |
| [189](../Setup/DeathlyLauncherSetup.cs#L189) | Left out | <code>CurrentStep = "finished";</code> |
| [190](../Setup/DeathlyLauncherSetup.cs#L190) | Adapted | <code>Log("INFO", "Setup finished: files written.", Ctx("installDir", InstallDir, "files", Payload.GetLength(0)), null);</code> |
| [193](../Setup/DeathlyLauncherSetup.cs#L193) | Left out | <code>CurrentStep = "creating the shortcuts";</code> |
| [197](../Setup/DeathlyLauncherSetup.cs#L197) | Left out | <code>CurrentStep = "finished";</code> |
| [198](../Setup/DeathlyLauncherSetup.cs#L198) | Left out | <code>Log("INFO", "Setup finished: files written, Desktop and Start menu shortcuts added.", Ctx("installDir", InstallDir, "files", Payload.GetLength(0)), null);</code> |
| [249](../Setup/DeathlyLauncherSetup.cs#L249) | Adapted | <code>Log("DEBUG", "Moved a file that was in use out of the way.", Ctx("file", Path.GetFileName(target), "movedTo", Path.GetFileName(aside)), null);</code> |
| [416](../Setup/DeathlyLauncherSetup.cs#L416) | Adapted | <code>Text = "DeathlyLauncher setup";</code> |
| [429](../Setup/DeathlyLauncherSetup.cs#L429) | Left out | <code>SetupProgram.Log("WARN", "The setup window's icon could not be loaded; the Windows default is used.", null, ex);</code> |
| [440](../Setup/DeathlyLauncherSetup.cs#L440) | Adapted | <code>SetupProgram.Log("WARN", "The guild logo could not be shown in the setup window.", null, ex);</code> |
| [444](../Setup/DeathlyLauncherSetup.cs#L444) | Adapted | <code>title.Text = "DeathlyLauncher";</code> |
| [450](../Setup/DeathlyLauncherSetup.cs#L450) | Adapted | <code>subtitle.Text = "Wizard101 and Pirate101 launcher";</code> |
| [456](../Setup/DeathlyLauncherSetup.cs#L456) | Adapted | <code>where.Text = "Installs for your Windows account in:\r\n" + SetupProgram.Shorten(SetupProgram.InstallDir)</code> |
| [464](../Setup/DeathlyLauncherSetup.cs#L464) | Adapted | <code>status.Text = string.Empty;</code> |
| [466](../Setup/DeathlyLauncherSetup.cs#L466) | Adapted | <code>action.Text = "Install";</code> |
| [496](../Setup/DeathlyLauncherSetup.cs#L496) | Adapted | <code>status.Text = "Installing...";</code> |
| [502](../Setup/DeathlyLauncherSetup.cs#L502) | Left out | <code>status.Text = "Installed. DeathlyLauncher is on your Desktop and in the Start menu.";</code> |
| [503](../Setup/DeathlyLauncherSetup.cs#L503) | Adapted | <code>action.Text = "Start";</code> |
| [510](../Setup/DeathlyLauncherSetup.cs#L510) | Adapted | <code>SetupProgram.Log("ERROR", "Setup failed while " + SetupProgram.CurrentStep + ".",</code> |
| [513](../Setup/DeathlyLauncherSetup.cs#L513) | Adapted | <code>status.Text = "Setup failed: " + ex.Message + "\r\nA log was saved in " + SetupProgram.Shorten(SetupProgram.LogDir);</code> |
| [525](../Setup/DeathlyLauncherSetup.cs#L525) | Adapted | <code>Text = "DeathlyLauncher";</code> |
| [539](../Setup/DeathlyLauncherSetup.cs#L539) | Left out | <code>SetupProgram.Log("WARN", "The setup window's icon could not be loaded; the Windows default is used.", null, ex);</code> |
| [549](../Setup/DeathlyLauncherSetup.cs#L549) | Adapted | <code>SetupProgram.Log("WARN", "The guild logo could not be shown in the setup window.", null, ex);</code> |
| [553](../Setup/DeathlyLauncherSetup.cs#L553) | Adapted | <code>text.Text = "Updating DeathlyLauncher...";</code> |

### Launcher/DeathlyLauncher.cs

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [37](../Launcher/DeathlyLauncher.cs#L37) | Left out | <code>Fail("DeathlyLauncher.ps1 was not found next to DeathlyLauncher.exe:\n" + folder, Ctx("folder", folder), null);</code> |
| [82](../Launcher/DeathlyLauncher.cs#L82) | Left out | <code>Fail("Could not start PowerShell:\n" + e.Message, Ctx("powershell", powershell, "script", script), e);</code> |
| [91](../Launcher/DeathlyLauncher.cs#L91) | Adapted | <code>Log("WARN", "DeathlyLauncher was closed from outside (exit code " + exitCode + "), for example by Windows signing out or shutting down.",</code> |
| [98](../Launcher/DeathlyLauncher.cs#L98) | Left out | <code>Log("FATAL", "DeathlyLauncher.ps1 could not run (exit code " + exitCode + ").",</code> |
| [100](../Launcher/DeathlyLauncher.cs#L100) | Adapted | <code>MessageBox.Show("DeathlyLauncher could not start or stopped unexpectedly.\n\nThe details were saved in:\n" + LogDir,</code> |
| [108](../Launcher/DeathlyLauncher.cs#L108) | Left out | <code>Log("WARN", "PowerShell wrote to its error stream while DeathlyLauncher ran.",</code> |
| [116](../Launcher/DeathlyLauncher.cs#L116) | Adapted | <code>Log("FATAL", message, context, error);</code> |

### Build-Setup.ps1

| Line | Disposition | Windows source or control |
| --- | --- | --- |
| [145](../Build-Setup.ps1#L145) | Left out | <code>if (-not $Csc) { throw "The C# compiler that comes with Windows (.NET Framework 4) was not found in $env:WINDIR\Microsoft.NET." }</code> |
| [148](../Build-Setup.ps1#L148) | Left out | <code>if (-not (Test-Path -LiteralPath $needed)) { throw "Missing file: $needed" }</code> |
| [156](../Build-Setup.ps1#L156) | Left out | <code>if ($scriptText -notmatch $VersionLinePattern) { throw "DeathlyLauncher.ps1 has no &#96;$LauncherVersion = '...' line to write the version into." }</code> |
| [160](../Build-Setup.ps1#L160) | Left out | <code>if ($Version -notmatch '^\d{1,9}(\.\d{1,9}){0,3}$') { throw "-Version must be a number like 1.0.1, not '$Version'." }</code> |
| [170](../Build-Setup.ps1#L170) | Left out | <code>Write-Host "Version: $currentVersion"</code> |
| [182](../Build-Setup.ps1#L182) | Left out | <code>Write-Host "Icon written: $IconPath ($($IconSizes -join ', ') px)"</code> |
| [187](../Build-Setup.ps1#L187) | Left out | <code>if ($LASTEXITCODE -ne 0) { throw "Building DeathlyLauncher.exe failed with exit code $LASTEXITCODE" }</code> |
| [188](../Build-Setup.ps1#L188) | Left out | <code>Write-Host "Launcher built: $LauncherExe"</code> |
| [201](../Build-Setup.ps1#L201) | Left out | <code>if ($LASTEXITCODE -ne 0) { throw "Building the setup file failed with exit code $LASTEXITCODE" }</code> |
| [202](../Build-Setup.ps1#L202) | Left out | <code>Write-Host "Setup file written: $SetupExe ($([int]((Get-Item $SetupExe).Length / 1KB)) KB, 4 files inside)"</code> |
| [203](../Build-Setup.ps1#L203) | Left out | <code>Write-Host "To release it: a GitHub release tagged v$currentVersion with that file attached."</code> |

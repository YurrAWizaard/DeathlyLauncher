# Developing DeathlyLauncher

How the launcher works, how to build it, and how to release it. Players only
need [README.md](README.md).

## Working together

- Make changes on a branch and open a pull request into `main`, so the other
  person sees them before they go in.
- Building needs Windows (it uses the C# compiler that comes with Windows):
  `.\Build-Setup.ps1` makes `dist\DeathlyLauncher-Setup.exe`. Built files are
  not kept in git.
- Only a GitHub release reaches players (see "Releasing an update" below).
  Merging into `main` alone changes nothing for them.

## About


A faster, safer alternative to the stock Wizard101 and Pirate101 launchers, MilkLauncher, and the old `QuickLogin.bat` one-account script.

Join the guild Discord: https://discord.gg/deathlywizards (also one click away in the launcher's header).

## Why

- The official launcher scans/patches files before every launch.
- The old `QuickLogin.bat` skipped that, but only supported one hardcoded account and no credentials.
- MilkLauncher supports multiple accounts but stores credentials without OS-level encryption.

## Features

- **This week's and next week's events**: the guild's raid and gold key
  schedule in the launcher, in your own time zone, one click from the sign-up
  post. Next week shows up as soon as staff post it. Fetched once a day; works
  offline from the last copy.
- **Encrypted credential storage**: passwords are never written to disk in plain text.
  They're encrypted with Windows DPAPI (`ConvertTo-SecureString` / `ConvertFrom-SecureString`),
  which ties the encrypted blob to your Windows user account + machine. Nobody else,
  and no copy of `accounts.json` taken to another PC or user account, can decrypt it.
- **Wizard101 (US or EU) and Pirate101**: each saved account remembers its game
  and the login server it plays on:

  | Game | Server | Install (in `C:\ProgramData\KingsIsle Entertainment`) | Launched with |
  |---|---|---|---|
  | Wizard101 | US | `Wizard101` (or the Steam copy) | `-L login.us.wizard101.com 12000` |
  | Wizard101 | EU | `Wizard101(EN)` | `-L login-en.eu.wizard101.com 12000` |
  | Pirate101 | US (its only server) | `Pirate101` | `-L login.us.pirate101.com 12000` |

- **Regular or Steam client**: Wizard101 US accounts can launch either the
  KingsIsle client or the Steam-installed client. EU and Pirate101 accounts
  always use the KingsIsle client. Common install paths are auto-detected, with
  a one-time setup step to point at custom install locations.
- **Multi-instance launching**: select multiple saved accounts at once to open
  several game clients simultaneously, same as MilkLauncher's multi-boxing.
  Games and servers can be mixed in one launch.
- **Window layouts**: each Wizard101 account can open at its own size and place,
  with or without a title bar, set by dragging frames on screen or tiled
  side by side (see "Window layouts").

## Usage

Two entry points, sharing the same `accounts.json`/`config.json`:
- **`DeathlyLauncher.exe`** - the GUI. It starts with no terminal window.
  `DeathlyLauncher.bat` starts the same GUI as a fallback (a terminal flashes
  for a moment).
- **`QuickLauncher.bat`** - console menu, same features.

On first run you'll be asked to confirm/set the paths to your game clients.

In the GUI, tick the checkbox beside each account you want to play, then click
**Launch**. Accounts start in the order you ticked them, and each ticked row
shows its number in that order; unticking one renumbers the rest. The ticks are
remembered for next time, and **Select all** ticks or clears every account.

An account whose game is already open on this computer is not launched again:
Launch skips it and says so in Activity - close that game first. "The same
account" means the same login on the same game server, so Wizard101 US on the
Steam client and on the regular client count as one account, while Wizard101 EU
and Pirate101 under the same username are separate. This covers games that
DeathlyLauncher or QuickLauncher started; a game opened by hand through the
official launcher is not tied to an account, so it is not recognised.

**Arrange windows**, next to Launch, sets where each Wizard101 account's game
opens and how big it is (see "Window layouts").

**Close games** closes every Wizard101 and Pirate101 game on this PC, including
the Steam copy and games opened without DeathlyLauncher. It first lists them,
by account name where it knows them, and asks. Each game is closed as if its X
had been clicked; one still open 10 seconds later (for example, waiting on the
game's own "quit?" question) is forced closed, and Activity says so. A
character in a battle leaves it, as if you had quit.

Each row's **...** menu has **Edit account** (change the name, username,
password, game, server or client type - leave the password empty to keep the
saved one), **Reveal password** (the password stays hidden until you press
**Show**), **Close game** (closes just that account's game, the same way; greyed
out when it isn't running) and **Remove account**.

The gear icon opens **Settings**: the app scale (follow Windows, or 90% to 150%),
a **Deathly Gold** button for the personal look (see below), and where each game
is installed. **Activity** at the bottom shows what the launcher is doing; its
latest message is always visible, and **Logs** opens the log folder.

**Events**, next to them, lists this week's raids and gold keys, and next
week's once staff have posted them - the same schedule the bot posts in
Discord, in your own time zone. Click one to open its
sign-up post. The list is fetched once a day, the first time you open the
launcher that day, and kept in
`%LOCALAPPDATA%\DeathlyLauncher\events.json`; if you are offline, or the bot
is down, the last list is shown and the reason goes in Activity. Nothing about
it can stop the launcher starting, and no account information is ever sent -
it only asks for the schedule.

`DeathlyLauncher.exe` is built by `Build-Setup.ps1`
from `Launcher\DeathlyLauncher.cs`, with an icon made from the guild logo
(`Assets\DeathlyLogo.png`). The exe only starts `DeathlyLauncher.ps1` next to it;
if nothing appears, the reason is in the log files (see "Log files").

## Sharing with players

Share one file: **`dist\DeathlyLauncher-Setup.exe`**. Run `Build-Setup.ps1` to
make it, and again after changing `DeathlyLauncher.ps1`, the logo or the
launcher. It carries `DeathlyLauncher.exe`, `DeathlyLauncher.ps1`, the logo and
the icon inside it: none of your settings or accounts. Keep `Build-Setup.ps1`,
`DeathlyLauncher.ps1`, `Assets\`, `Launcher\` and `Setup\` in your own copy,
because the setup file is made from them; players only ever need the setup file.

What players do:

1. Download `DeathlyLauncher-Setup.exe` and double-click it. Windows may warn
   that the file came from the internet; click **More info**, then **Run
   anyway**.
2. A small window shows where it will install. They click **Install**: it
   installs DeathlyLauncher for their Windows account in
   `%LOCALAPPDATA%\Programs\DeathlyLauncher` (no administrator rights needed),
   adds Desktop and Start menu shortcuts, and **Start** opens it.
3. On first start DeathlyLauncher finds their game installs; then they add their
   own accounts.

Running the same file again updates an existing install and keeps its settings
and accounts. To remove DeathlyLauncher, delete
`%LOCALAPPDATA%\Programs\DeathlyLauncher` and the two shortcuts; saved accounts
are in `%APPDATA%\DeathlyLauncher`.

### Releasing an update

Installed copies check
[the GitHub releases](https://github.com/YurrAWizaard/DeathlyLauncher/releases)
once a day at start-up. When the latest release is newer than their version, an
**Update to x.y.z** button appears at the top; clicking it downloads that
release's setup file, checks its size and SHA-256 against GitHub's, and runs it
with `/update`, which waits for the launcher to close, installs over it and
starts it again.

To release:

1. Set `$LauncherVersion` in `DeathlyLauncher.ps1` to the new version, for example
   `1.0.2`. On Windows, `.\Build-Setup.ps1 -Version 1.0.2` also does this.
2. After merging, push the matching tag, for example `V1.0.2`, on the release
   commit. The [Windows workflow](.github/workflows/windows-release.yml) checks
   the version, tests and builds on Windows, then verifies the uploaded
   `DeathlyLauncher-Setup.exe` digest before publishing the latest release.
3. For a matching Mac download, follow the [Mac release steps](macos/README.md)
   once the Windows release is public.

The version must go up for installed copies to offer it. Keep the source in
git, or at least back it up: the setup file carries `DeathlyLauncher.ps1`, but
not the setup's or launcher's own source.

## Deathly Gold

The launcher's look is yours to change, in **Settings** -> **Deathly Gold**:

- **Background picture** - any PNG, JPG, BMP or GIF, drawn behind everything at
  35% so the account list stays readable.
- **Accent colour** - a hex code such as `#C9A04F`. The swatch beside the box
  previews it as you type, and anything that isn't a hex code falls back to the
  guild gold. The hover colour is worked out from it, and the text on accent
  buttons flips between dark and light, so a dark colour never leaves black text
  on a black button.
- **Logo picture** - replaces the round badge in the header, the one on the empty
  account list and the one in every dialog, and becomes the taskbar icon.

**The DeathlyLauncher name always stays.** Only the logo picture changes; the
wordmark beside it is fixed and is not a setting.

Saving applies everything straight away, with no restart: the whole app is built
from one block of colours, so recolouring it repaints every window at once. The
three settings live in `config.json` (`AccentColor`, `BackgroundImage`,
`LogoImage`), which is per install and never goes out to players. A picture that
is later moved or deleted is ignored, and the normal look comes back.

## Window layouts

Tick the Wizard101 accounts to lay out and click **Arrange windows**. A gold
frame appears for each one, plus any Wizard101 account whose game is already
running:

- **Drag a frame** to move it, and **drag its edges or corners** to resize it.
  Edges snap to the screen and to other frames. The big number is the size the
  game will draw at.
- **Right-click a frame** for set sizes (800 x 600 up to 1920 x 1080), **Fill this
  screen**, **Exact size...** to type the numbers, the **title bar** on or off, and
  **Use the game's own size** to forget that account's layout.
- **Tile** lays every frame out side by side on a screen you pick, leaving the
  taskbar visible: one window centred, two stacked, then 2 x 2, 3 x 2 and so on.
  **Hide title bars** / **Show title bars** switches them for every frame.
- **Done** (or Enter) saves; **Cancel** (or Esc) changes nothing.

When an account launches, its game opens at that size, in that place, with or
without its title bar. Accounts without a layout launch exactly as before.

**A new size is used from the next launch.** Wizard101 draws at the size it
started with and works out where you clicked from that size. So a window
resized while it runs would show a stretched picture, and every click would land
in the wrong place. The game also won't let its edges be dragged. Tools that
resize a running game get round this by changing the game's code in memory,
which DeathlyLauncher never does. So when you press Done, a running game is
moved (and its title bar taken off or put back) straight away, and its frame
says when a new size is waiting for the next launch.

How it works: just before an account's game starts, DeathlyLauncher writes that
size into the game's own `Bin\preferences.xml` (the same setting as the
resolution in the game's options) and turns off full screen there. Accounts
sharing an install each get their own size, because launches go one at a time.
When the game closes it saves the size it was running at in that file, so a game
started without DeathlyLauncher afterwards opens at the last account's size.

Layouts are Wizard101 only (Pirate101 has no size setting). QuickLauncher
ignores them. The smallest size is 640 x 480.

## Log files

If something goes wrong, ask the player for the log files. They are in
`%LOCALAPPDATA%\DeathlyLauncher\Logs`; in DeathlyLauncher, clicking **Logs** next
to **Activity** opens that folder.

- `DeathlyLauncher-YYYY-MM-DD.log` - one file per day, written by the launcher and
  by `DeathlyLauncher.exe`: everything in Activity, each start, and the details of
  any failure.
- `setup.log` - what `DeathlyLauncher-Setup.exe` did, including the step it was on
  if it failed.

`events.json` sits beside the `Logs` folder in
`%LOCALAPPDATA%\DeathlyLauncher` - this week's and next week's schedule and
when it was fetched. Deleting it just means the next start fetches again.

Every line is one JSON object, so a log reads by eye and filters with any JSON
tool. A picture that could not be used, for example:

```json
{"ts":"2026-09-18T20:34:36.500-05:00","level":"WARN","source":"Set-BackgroundPicture",
 "msg":"That background picture could not be used, so the normal look is shown instead.",
 "ctx":{"picture":"%USERPROFILE%\\Pictures\\bg.png"},
 "error":{"type":"System.Runtime.InteropServices.COMException",
          "message":"The component cannot be found. (Exception from HRESULT: 0x88982F50)",
          "chain":["System.Management.Automation.MethodInvocationException: Exception calling \"EndInit\" ...",
                   "System.NotSupportedException: No imaging component suitable to complete this operation was found.",
                   "System.Runtime.InteropServices.COMException: The component cannot be found. ..."],
          "line":1562,"at":"at Set-BackgroundPicture, ..."}}
```

- `level` - **FATAL**: the launcher stopped. **ERROR**: one operation failed (a
  launch, a login, setup) and the rest carried on. **WARN**: handled, or a fallback
  was used. **INFO**: start-up and what the player asked for. **DEBUG**: tracing,
  in the file only.
- `source` - the function, or the button, where it happened.
- `ctx` - what was going on: the account's display name, the game, the attempt
  number, the timeout that ran out, the game revisions, and so on.
- `error` - for a failure: `type` and `message` of the root cause, the script
  `line` and stack (`at`), and `chain`, every wrapped level from the outside in.
  The chain matters: the innermost cause is not always the clearest (above, the
  COMException gives only a code; the level around it says what went wrong).

Only the problems, in PowerShell (run in the Logs folder). Lines written before this
version are plain text, so the first step skips anything that is not JSON:

```powershell
Get-Content .\DeathlyLauncher-2026-09-18.log | Where-Object { $_ -like '{*' } | ForEach-Object { $_ | ConvertFrom-Json } |
    Where-Object level -in 'FATAL', 'ERROR', 'WARN'
```

Logs never contain usernames or passwords - only account display names - and a
context field named like one (`password`, `username`, `token` and so on) is
written as `[withheld]`. The Windows user folder is written as `%USERPROFILE%`.
Files not written to for 14 days are deleted automatically.

## Future ideas

**Selling Deathly Gold.** The customisation itself is built and open to everyone
(see "Deathly Gold" above). Charging for it is the part that is not designed: it
needs a way to take payments, hand out keys and check them, which means a seller
account and a server to check the keys against.

**Game language.** The launcher always starts the game with `-A English`. A
language setting only makes sense once we know how KingsIsle splits languages:
the installs here carry English data only, and the other European languages look
like separate localized installs rather than a switch on the same one.

## Where things are saved

- `config.json` - client install paths (`RegularClientPath`, `SteamClientPath`,
  `EuClientPath`, `PirateClientPath`), login port, optional login server
  overrides, which accounts are ticked for launching (`CheckedAccounts`), the app
  scale (`AppScale`) and the Deathly Gold look (`AccentColor`, `BackgroundImage`,
  `LogoImage`). No secrets.
- `accounts.json` - account names/usernames, game (`Wizard101`/`Pirate101`),
  server (`US`/`EU`), client type, DPAPI-encrypted passwords and each account's
  window layout (`Window`: position, size and title bar, if one was set).
  Accounts saved before games and servers could be picked count as Wizard101 US.
  **It is stored in your Windows profile, `%APPDATA%\DeathlyLauncher\accounts.json`,
  not in this folder**, so sharing or zipping the DeathlyLauncher folder never
  includes your accounts or usernames (and OneDrive doesn't sync them along with
  the Desktop).
- `running.json` - in `%LOCALAPPDATA%\DeathlyLauncher`: the games DeathlyLauncher
  and QuickLauncher started and which account each one is, as a hash of the login
  (never the username), so an account that is already running is not launched
  twice. A game that has closed is ignored.

`config.json` stays next to the scripts. `accounts.json` is **not** portable to
another PC or Windows user account: the encrypted passwords only decrypt for the
Windows user who saved them, on the PC they were saved on.

- **Upgrading:** older versions kept `accounts.json` in this folder. On first
  start, DeathlyLauncher or QuickLauncher moves it into your profile and deletes
  the folder copy, but only if its passwords decrypt for you. An `accounts.json`
  that came with a copy from someone else is never imported; the log says so, and
  you can delete it.
- **Someone else's accounts:** an account whose password can't be decrypted
  (saved by another Windows user or PC) is shown with "Password unreadable". It
  can't be ticked, launched or revealed; remove it and add it again with your
  own password.

## EU and Pirate101 accounts

Pick the game and server when adding an account. Pirate101 only has US servers
and Steam is Wizard101 US only, so options that don't apply are greyed out in
`DeathlyLauncher.bat` and not asked in `QuickLauncher.bat`.

- **EU Wizard101** is a separate install, `Wizard101(EN)`, with its own servers
  and its own game version (it can be behind US). EU accounts always run from
  that install's `Bin\WizardGraphicalClient.exe`, never the US copy; change the
  path in Configure Paths. The servers are the ones in that install's
  `PatchConfig.xml`: login `login-en.eu.wizard101.com`, updates from
  `patch-en.eu.wizard101.com`.
- **Pirate101** runs `Bin\Pirate.exe` from
  `C:\ProgramData\KingsIsle Entertainment\Pirate101` (change it in Configure
  Paths). Its login window, its log (`Bin\Logs\Captains.log`) and its launcher
  (`PirateLauncher.exe`) were checked on a real install, so auto-fill and update
  detection work the same way as for Wizard101.
- **Changing a login server:** add `LoginServers` to `config.json`. Only the
  servers listed are replaced, the rest keep the defaults in the table above:

  ```json
  "LoginServers": { "Wizard101": { "EU": "login.example.com" } }
  ```

- **EU updates** work like US ones (see "Game updates"), through the EU
  install's own launcher, `Wizard101(EN)\Wizard101.exe`, which signs in to the
  EU servers. Only a launcher running from that install is filled in, so an EU
  login is never typed into the US launcher or the other way round.

## Steam accounts

Steam accounts start the same way regular accounts do. The game is run
directly from the Steam install, it opens straight to its own login screen, and
the launcher types the username and password in. This skips the Wizard101
launcher and its update check, so it is much faster.

Two extras make the Steam copy of the game accept that:

- **Steam's app ID** (`SteamAppId`, default `799960`) is handed to the game at
  startup. Without it the game notices it wasn't started by Steam, quits, and
  Steam opens the Wizard101 launcher instead.
- **The `-ST` option** tells the game it's a Steam copy, so it gets a login
  ticket from Steam and sends it along with the username and password.

Things to know:

- Steam must be open and signed in to the Steam account that owns Wizard101.
  If Steam isn't running, the launcher says so and doesn't start the game.
- **Updates** are handled automatically. See "Game updates" below.
- Only one Steam account is launched per click. Extra Steam accounts in the
  selection are skipped with a log message.

### Fallback: the Wizard101 launcher

If Steam refuses the quick start and opens the Wizard101 launcher anyway, the
launcher's login form is filled in instead. Set `"SteamLaunchMode": "Launcher"`
in `config.json` to always use that slower route, for example if quick logins
start getting rejected.

`steam://rungameid/799960` runs `Wizard101.exe`, which reads `AppStart.dat`
next to it:

```
./PatchClient/BankA/WizardLauncher.exe -r
```

That opens **`WizardLauncher.exe`, the Wizard101 launcher**, and the game is
not started until its login succeeds. The launcher needs completely different
handling from the game's login screen:

| | Regular account | Steam account |
|---|---|---|
| Window | Game client, class `Wizard Graphical Client` | Launcher, a Win32 dialog (`#32770`) |
| UI | Custom-drawn, no child controls | Real child controls |
| Filled by | WM_CHAR to the top-level window | WM_CHAR to the child edit controls, by control id |
| Submitted by | Enter key | Clicking the Login button |

For Steam the launcher's fields are addressed directly: edit `1014` for the
username, edit `1015` for the password, button `1012` to submit.

- Text is typed character by character, never assigned wholesale. The launcher
  enables its Login button off the change notifications typing produces, so
  setting the text directly would leave the button greyed out forever.
- **That disabled Login button is also the safety check.** It only enables once
  both fields hold text, so the launcher waits for it to enable and treats that
  as proof the credentials landed. If it never enables, the login is *not*
  submitted and the log says so. Repeated failed submissions are what trips
  KingsIsle's anti-fraud lockout.
- `SteamLauncherSettleSeconds` (`config.json`, default 3) is a short pause after
  the form appears, before typing. Raise it if a launch fails on a slow machine.
- The bottom log pane reports each step and whether the game client started.
  Check it there first if a launch fails.

## Game updates

Quick starts skip the official Wizard101 launcher, and that launcher is the only
thing that downloads updates. After an update, the login server refuses the old
game with "Client is out of date". `DeathlyLauncher.bat` catches this before
logging in, for regular and Steam accounts alike:

1. The game starts the quick way.
2. About five seconds in, the game asks the update server for the current
   version and writes the answer to `Bin\WizardClient.log`. The installed
   version is in `Bin\revision.dat`.
3. **Same version:** the login is typed as usual.
4. **Newer version on the server:** the game is closed without logging in. The
   install's official launcher is opened, its login form is filled in, and it
   downloads the update. It starts the game itself when it's done, and its
   Play button is clicked if it offers one.
5. The next launch is quick again, because the install is now current.

As a backup, the game's log is also watched right after the login is typed. If
it says "Client is out of date", the same update route is taken.

- The regular, EU (`Wizard101(EN)`), Steam and Pirate101 copies are separate
  installs and are updated separately, each through its own launcher.
- An update can't replace files a running game is using. If other game windows
  from the same install are open, the launcher says so and doesn't update.
- Each install goes through the update route at most once per Launch click, so a
  failed update never loops.
- The launcher's own log is read for its login answer. A refused login stops the
  wait straight away and the reason is shown in the log pane.
- Updates can take several minutes. The log pane shows progress once a minute.
- Set `"UpdateCheck": false` in `config.json` to turn all of this off.

## How login works in QuickLauncher.bat (and why it's manual there)

Two different automated-injection techniques were tried and abandoned:

1. Global `SendKeys` + forced window focus - got the account locked outright
   by KingsIsle's anti-fraud system.
2. `SendMessageW`/`WM_CHAR` posted directly to the window (the same technique
   MilkLauncher, an established third-party launcher, uses) - this also got
   a login rejected as "incorrect password" followed by a "suspicious login
   attempt" warning on the official launcher, even with correct credentials
   visibly typed into the fields.

Clipboard paste into the login field doesn't work either. `QuickLauncher.bat`
therefore never auto-types or auto-submits credentials: use menu option
"6) Reveal password" to decrypt and display a saved password and type it in
yourself.

`DeathlyLauncher.bat` does auto-fill, using technique 2 above (`WM_CHAR` posted
to the window, no global keystrokes or forced focus), for both regular and Steam
accounts. Keep the caveat above in mind, and use "Reveal Password" instead if an
account starts getting login warnings.

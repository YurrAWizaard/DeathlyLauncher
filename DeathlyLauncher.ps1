#Requires -Version 5.1
<#
    DeathlyLauncher - GUI for the QuickLauncher backend, for Wizard101 (US or EU
    servers) and Pirate101 (US servers only).
    Shares accounts.json/config.json with QuickLauncher.ps1 (same folder).
    Launching auto-fills the game's login screen for every account. All of them
    run the game client directly, skipping the official launcher:
      - Regular: from the KingsIsle install (Wizard101 US, Wizard101 EU's own
                 Wizard101(EN) install, or Pirate101), with the account's login
                 server (see "Games and login servers" below).
      - Steam:   Wizard101 US only. From the Steam install, with Steam's app ID
                 and -ST so the game signs in through Steam (see "Steam launching").
    Because that skips the official launcher's update download, each launch
    first checks whether the game has been updated. If it has, the install is
    updated through its official launcher instead (see "Update detection").
    A "Reveal Password" dialog is still available for typing a password by hand.
#>

$ErrorActionPreference = 'Stop'

$ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath   = Join-Path $ScriptDir 'config.json'
# Accounts live in the Windows user's profile, not next to the scripts, so
# sharing or zipping this folder never includes them. Older versions kept them
# in the folder; see Move-AccountsToProfile.
$AccountsPath       = Join-Path $env:APPDATA 'DeathlyLauncher\accounts.json'
$LegacyAccountsPath = Join-Path $ScriptDir 'accounts.json'
$LogoPath     = Join-Path $ScriptDir 'Assets\DeathlyLogo.png'
$IconPath     = Join-Path $ScriptDir 'Assets\DeathlyLauncher.ico'

# The guild Discord, linked from the header.
$DiscordInviteUrl = 'https://discord.gg/deathlywizards'

# This build's version. Build-Setup.ps1 -Version writes this line, and the
# number is the GitHub release tag without its "v" (see "Launcher updates").
$LauncherVersion = '1.0.2'

# This week's and next week's raids and gold keys, for the Events panel. The
# Deathly bot's staff dashboard serves this one route without a password -
# everything on it is already posted publicly in the guild's Discord, and this
# launcher ships as readable source, so it could not hold a credential anyway.
# The answer is cached for a day: the schedule is set by staff days ahead, so
# a player who opens the launcher five times before dinner asks once.
$EventsApiUrl              = 'https://fullstackprogrammer.net/api/events'
$EventsCachePath           = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\events.json'
$EventsCacheMaxAgeHours    = 24
$EventsFetchTimeoutSeconds = 5

$DefaultRegularPath = 'C:\ProgramData\KingsIsle Entertainment\Wizard101\Bin\WizardGraphicalClient.exe'
$DefaultSteamPaths  = @(
    'C:\Program Files (x86)\Steam\steamapps\common\Wizard101\Bin\WizardGraphicalClient.exe',
    'C:\Program Files\Steam\steamapps\common\Wizard101\Bin\WizardGraphicalClient.exe'
)
$DefaultPiratePath  = 'C:\ProgramData\KingsIsle Entertainment\Pirate101\Bin\Pirate.exe'
$DefaultEuPath      = 'C:\ProgramData\KingsIsle Entertainment\Wizard101(EN)\Bin\WizardGraphicalClient.exe'

# How long to wait for the client window to appear, and then for it to finish
# loading (title becomes the game's name).
$RegularWindowTimeoutSeconds = 30
$RegularTitleTimeoutSeconds  = 30
# Steam quick start: the Steam copy of the game run directly. Measured at about
# five seconds to the login screen; the extra headroom covers a cold start.
$SteamQuickWindowTimeoutSeconds = 60
# The slower route through the Wizard101 launcher, used as a fallback: Steam may
# need to start and show its launch prompt before the launcher appears.
$SteamWindowTimeoutSeconds   = 180
# Close games: how long games get to close when asked before they are forced.
$CloseGamesTimeoutSeconds    = 10

# ---------- Games and login servers ----------
# Each account belongs to one game and one login server region. Accounts saved
# before those fields existed are Wizard101 US. Pirate101 only has US servers,
# and Steam launching is Wizard101 US only (see Test-SteamAccount). A server
# can be replaced from config.json, see Get-LoginServer.
#
# Wizard101 EU is a separate install, Wizard101(EN), with its own servers and
# its own game version (it can lag behind US). Its PatchConfig.xml has the login
# server below and the EU patch server its launcher updates from. EU accounts
# therefore always run, and update, from that install (see Resolve-ClientPath).
#
# The game client's login screen is found by window class. Pirate101's values
# were verified by running its client and launcher on this PC:
#   - Its login window's class is the generic "Client", so a "Client" window
#     only counts when Pirate.exe owns it (WindowClassNeedsProcess).
#   - That window is titled "Client" while loading and "Pirate101" once ready.
#   - It logs to Bin\Logs\Captains.log in the same format as Wizard101's
#     Bin\WizardClient.log, so update detection works unchanged.
#   - PirateLauncher.exe's login form has the same control ids as Wizard101's.
$Games = @{
    Wizard101 = @{
        Name                    = 'Wizard101'
        WindowClasses           = @('Wizard Graphical Client')
        WindowClassNeedsProcess = $false
        ProcessNames            = @('WizardGraphicalClient')
        ReadyTitle              = 'Wizard101'
        ClientLogDir            = ''
        ClientLogFilter         = 'WizardClient*.log'
        LauncherProcessNames    = @('WizardLauncher', 'Wizard101')
        Starter                 = 'Wizard101.exe'
        LoginServers            = @{ US = 'login.us.wizard101.com'; EU = 'login-en.eu.wizard101.com' }
    }
    Pirate101 = @{
        Name                    = 'Pirate101'
        WindowClasses           = @('Client')
        WindowClassNeedsProcess = $true
        ProcessNames            = @('Pirate')
        ReadyTitle              = 'Pirate101'
        ClientLogDir            = 'Logs'
        ClientLogFilter         = 'Captains*.log'
        LauncherProcessNames    = @('PirateLauncher', 'Pirate101')
        Starter                 = 'Pirate101.exe'
        LoginServers            = @{ US = 'login.us.pirate101.com' }
    }
}
# Windows the app owns that are never the login window. Both clients show a
# splash, already titled with the game's name, seconds before the real window,
# so it must never be treated as a login target.
$TransientWindowClasses = @('SplashWnd')
# The Wizard101 launcher - what Steam actually opens, and where a Steam account
# types its username and password. Unlike the game client it is a plain Win32
# dialog (class "#32770") with real child controls, verified by enumerating it:
#
#   Edit   id 1014  username   (WS_TABSTOP)
#   Edit   id 1015  password   (WS_TABSTOP | ES_PASSWORD)
#   Button id 1012  "Login"    (disabled until both fields are non-empty)
#
# "#32770" is the generic dialog class used by every Win32 app, so here the
# owning PROCESS identifies the window and the class is only a filter - the
# reverse of how the game client is found. Its process names are per game, in
# $Games (LauncherProcessNames); the Pirate101 launcher's form is identical.
$LauncherDialogClass   = '#32770'
$LauncherUsernameId    = 1014
$LauncherPasswordId    = 1015
$LauncherLoginButtonId = 1012
# How long to wait for the Login button to enable after typing. It enables on
# the EN_CHANGE the typing produces, so this doubles as proof the text landed.
$LauncherLoginEnableTimeoutSeconds = 20

# ---------- Update detection settings ----------
# Both quick starts skip the official Wizard101 launcher, which is the only
# thing that downloads game updates. After an update the login server refuses
# the old game ("Client is out of date"). To catch that before logging in:
#
#   - Installed version: Bin\revision.dat, e.g. "r806919.Wizard_1_610".
#   - Current version:   about five seconds after starting, the game asks the
#     update server and writes the answer to Bin\WizardClient.log as
#     "UrlPrefix=http://.../WizPatcher/V_r806919.Wizard_1_610/LatestBuild".
#
# Launcher logs going back to June show the server's version going up on every
# update and revision.dat matching it afterwards, so a mismatch means an update.
# The game's log is rewritten on each start and every line is timestamped.
$UpdateCheckTimeoutSeconds  = 20    # wait for the game to log the server's version
$LoginResultTimeoutSeconds  = 20    # watch for the login server's answer after typing
$UpdateClientTimeoutSeconds = 1800  # an update download can take many minutes
$ServerRevisionPattern = 'UrlPrefix=\S*/V_(r\d+\.[A-Za-z0-9_]+)/'
$OutOfDatePattern      = '(?i)client is out of date'
# Written only when a login is actually submitted, e.g. "LOGIN RESPONSE: Error=0".
$LoginResponsePattern  = 'LOGIN RESPONSE: Error=(\d+)'
# Installs already sent through an update during the current Launch click, so a
# failed update is never retried in a loop.
$UpdateAttempted = @{}

# ---------- Storage / crypto backend (same schema as QuickLauncher.ps1) ----------

function Load-Config {
    if (Test-Path $ConfigPath) {
        return Get-Content $ConfigPath -Raw | ConvertFrom-Json
    }
    return [pscustomobject]@{
        RegularClientPath          = ''
        SteamClientPath            = ''
        PirateClientPath           = ''
        EuClientPath               = ''
        LoginPort                  = 12000
        SteamAppId                 = 799960
        SteamLaunchMode            = 'Quick'
        SteamLauncherSettleSeconds = 3
        UpdateCheck                = $true
    }
}

function Save-Config($config) {
    $config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Load-Accounts {
    if (Test-Path $AccountsPath) {
        $data = Get-Content $AccountsPath -Raw | ConvertFrom-Json
        if ($null -eq $data) { return , @() }
        return , @($data)
    }
    return , @()
}

function Save-Accounts($accounts) {
    $json = ConvertTo-Json -InputObject @($accounts) -Depth 4
    New-Item -ItemType Directory -Force -Path (Split-Path $AccountsPath -Parent) | Out-Null
    Set-Content -Path $AccountsPath -Value $json -Encoding UTF8
}

function Protect-PasswordText([string]$plainText) {
    $secure = ConvertTo-SecureString -String $plainText -AsPlainText -Force
    return $secure | ConvertFrom-SecureString
}

function Unprotect-PasswordText([string]$encrypted) {
    $secure = $encrypted | ConvertTo-SecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

# The saved password, or $null if this Windows user can't decrypt it. DPAPI only
# opens passwords saved by the same Windows user on the same PC, so accounts
# from someone else's accounts file stay unreadable here.
function Get-AccountPassword($account) {
    if (-not $account.EncryptedPassword) { return $null }
    try {
        return Unprotect-PasswordText $account.EncryptedPassword
    } catch [System.Security.Cryptography.CryptographicException], [System.FormatException] {
        # CryptographicException: saved by another Windows user or on another PC.
        # FormatException: the saved value is damaged. Either way it cannot be
        # used here; the callers that care (Reveal, Launch) say so to the player.
        Write-Log -Level DEBUG -Context @{ account = $account.Name } -ErrorRecord $_ 'A saved password could not be decrypted.'
        return $null
    }
}

$UnreadablePasswordHint = "This password was saved by another Windows user or on another PC, so it can't be decrypted here. Remove the account and add it again with your password."

# ---------- Accounts file location ----------
# Older versions kept accounts.json next to the scripts, where sharing or
# zipping the folder would include it. It is moved into the Windows profile
# ($AccountsPath), but only when it belongs to this Windows user: if none of its
# passwords decrypt here, it came with someone else's copy and is left alone.
# Returns what to report - Level, Message, Context and any Error - or $null when
# there was nothing to report. The caller logs it, after "ready", so the result
# is what stays in the status bar.
function Move-AccountsToProfile {
    if (-not (Test-Path -LiteralPath $LegacyAccountsPath)) { return $null }

    $legacy = @()
    try {
        $data = Get-Content -LiteralPath $LegacyAccountsPath -Raw | ConvertFrom-Json
        if ($null -ne $data) { $legacy = @($data) }
    } catch [System.Management.Automation.ItemNotFoundException], [System.IO.IOException], [System.UnauthorizedAccessException], [System.ArgumentException] {
        # Unreadable, or not valid JSON (ConvertFrom-Json throws ArgumentException).
        return [pscustomobject]@{ Level = 'WARN'; Message = 'accounts.json in the program folder could not be read, so it was left where it is.'; Context = @{ file = $LegacyAccountsPath }; Error = $_ }
    }
    if (-not $legacy.Count) {
        Remove-Item -LiteralPath $LegacyAccountsPath -Force
        return $null
    }
    if (-not @($legacy | Where-Object { $null -ne (Get-AccountPassword $_) }).Count) {
        return [pscustomobject]@{ Level = 'WARN'; Message = "accounts.json in the program folder was saved by another Windows user or on another PC, so it was not imported. Delete it if it isn't yours."; Context = @{ file = $LegacyAccountsPath; accounts = $legacy.Count } }
    }

    $accounts = Load-Accounts
    $added = 0
    foreach ($account in $legacy) {
        if (-not ($accounts | Where-Object { $_.Name -eq $account.Name })) {
            $accounts += $account
            $added++
        }
    }
    Save-Accounts $accounts

    # The folder copy is only deleted once every account reads back from the profile.
    $saved = Load-Accounts
    foreach ($account in $legacy) {
        if (-not ($saved | Where-Object { $_.Name -eq $account.Name })) {
            return [pscustomobject]@{ Level = 'ERROR'; Message = "accounts.json could not be copied to $AccountsPath, so it was left in the program folder."; Context = @{ from = $LegacyAccountsPath; to = $AccountsPath; accounts = $legacy.Count } }
        }
    }
    Remove-Item -LiteralPath $LegacyAccountsPath -Force
    return [pscustomobject]@{ Level = 'INFO'; Message = "Moved $added account(s) from the program folder to $AccountsPath."; Context = @{ moved = $added; from = $LegacyAccountsPath; to = $AccountsPath } }
}

function Resolve-ClientPath($config, [string]$clientType, [string]$gameName = 'Wizard101', [string]$region = 'US') {
    if ($gameName -eq 'Pirate101') {
        if ($config.PirateClientPath -and (Test-Path $config.PirateClientPath)) { return $config.PirateClientPath }
        if (Test-Path $DefaultPiratePath) { return $DefaultPiratePath }
        return $null
    }
    # EU is a different game version, so it never falls back to the US copy.
    if ($region -eq 'EU') {
        if ($config.EuClientPath -and (Test-Path $config.EuClientPath)) { return $config.EuClientPath }
        if (Test-Path $DefaultEuPath) { return $DefaultEuPath }
        return $null
    }
    if ($clientType -eq 'Steam') {
        if ($config.SteamClientPath -and (Test-Path $config.SteamClientPath)) { return $config.SteamClientPath }
        foreach ($p in $DefaultSteamPaths) { if (Test-Path $p) { return $p } }
        return $null
    } else {
        if ($config.RegularClientPath -and (Test-Path $config.RegularClientPath)) { return $config.RegularClientPath }
        if (Test-Path $DefaultRegularPath) { return $DefaultRegularPath }
        return $null
    }
}

# ---------- Account game / server helpers ----------

# The account's entry in $Games.
function Get-AccountGame($account) {
    foreach ($name in $Games.Keys) { if ($name -eq $account.Game) { return $Games[$name] } }
    return $Games.Wizard101
}

function Get-AccountRegion($account) {
    foreach ($region in (Get-AccountGame $account).LoginServers.Keys) { if ($region -eq $account.Region) { return $region } }
    return 'US'
}

# ---------- Accounts already running ----------
# The same account is never launched twice on this computer. "The same account"
# is the same login on the same game server: Wizard101 US on the Steam client is
# the same account as on the regular client, but Wizard101 EU and Pirate101 under
# the same username are separate accounts.
#
# A game started for an account is remembered by its process - its id plus its
# start time, because Windows reuses ids - in running.json. That file survives
# the launcher being closed and reopened, and QuickLauncher reads and writes it
# too. A game that has since closed is simply ignored. The file holds a hash of
# the login, never a username.
$RunningPath = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\running.json'

# QuickLauncher builds this same key from the same account; the two must agree.
function Get-AccountIdentity($account) {
    $key = '{0}|{1}|{2}' -f (Get-AccountGame $account).Name, (Get-AccountRegion $account), ([string]$account.Username).Trim().ToLowerInvariant()
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') })
    } finally {
        $sha.Dispose()
    }
}

# Every remembered game that is still running. Emitted one by one; callers wrap
# in @() so none, one and many all behave.
function Get-RunningGames {
    if (-not (Test-Path -LiteralPath $RunningPath)) { return }
    try {
        $raw = [IO.File]::ReadAllText($RunningPath)
        $data = if ($raw.Trim()) { $raw | ConvertFrom-Json } else { $null }
    } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.ArgumentException] {
        # ArgumentException: not valid JSON.
        Write-Log -Level WARN -Context @{ file = $RunningPath } -ErrorRecord $_ 'running.json could not be read, so games started earlier are not recognised as running.'
        return
    }
    foreach ($entry in @($data)) {
        if (-not $entry -or -not $entry.pid) { continue }
        # Finding nothing is the normal answer for a game that has closed.
        $process = Get-Process -Id ([int]$entry.pid) -ErrorAction SilentlyContinue
        # .StartTime of a process this user may not read comes back empty rather
        # than failing, so an id reused by someone else's process never matches.
        if ($process -and $process.StartTime -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq [string]$entry.started) {
            $entry
        }
    }
}

# Remembers that $account's game is running in process $processId.
function Register-RunningGame($account, [int]$processId) {
    if ($processId -le 0) { return }
    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
    if (-not $process -or -not $process.StartTime) {
        Write-Log -Level DEBUG -Context @{ account = $account.Name; pid = $processId } 'The game closed before it could be remembered as running.'
        return
    }
    $entries = @(Get-RunningGames | Where-Object { [int]$_.pid -ne $processId })
    $entries += [pscustomobject]@{
        identity = Get-AccountIdentity $account
        pid      = $processId
        started  = $process.StartTime.ToUniversalTime().Ticks.ToString()
        account  = [string]$account.Name
    }
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $RunningPath -Parent))
        [IO.File]::WriteAllText($RunningPath, (ConvertTo-Json -InputObject @($entries) -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        Write-Log -Level WARN -Context @{ account = $account.Name; pid = $processId; file = $RunningPath } -ErrorRecord $_ "Could not remember that '$($account.Name)' is running, so launching it again will not be blocked."
    }
}

function Get-GameWindowTitle([IntPtr]$handle) {
    return [string][WizWindowHelper]::GetWindowTitle($handle)
}

# How $account is already running, or $null if it is not: a remembered game for
# the same login, or a game window DeathlyLauncher titled for it - which also
# catches games started before running.json existed.
function Find-RunningAccount($account) {
    $identity = Get-AccountIdentity $account
    foreach ($entry in @(Get-RunningGames)) {
        if ($entry.identity -eq $identity) {
            return [pscustomobject]@{ By = 'process'; ProcessId = [int]$entry.pid; As = [string]$entry.account }
        }
    }
    # Every saved name for this same login - normally just the one.
    $names = New-Object System.Collections.Generic.List[string]
    $names.Add([string]$account.Name)
    $saved = Load-Accounts
    foreach ($other in $saved) {
        if ($other -and -not $names.Contains([string]$other.Name) -and (Get-AccountIdentity $other) -eq $identity) { $names.Add([string]$other.Name) }
    }
    $game = Get-AccountGame $account
    foreach ($h in @(Find-GameWindows $game)) {
        $title = Get-GameWindowTitle $h
        foreach ($name in $names) {
            if ($title.StartsWith("[$name] ")) {
                return [pscustomobject]@{ By = 'window title'; ProcessId = [int][WizWindowHelper]::GetProcessIdOf([IntPtr]$h); As = $name }
            }
        }
    }
    return $null
}

# The window of an account's game that is running now, or [IntPtr]::Zero.
function Get-AccountGameWindow($account) {
    $running = Find-RunningAccount $account
    if (-not $running) { return [IntPtr]::Zero }
    $game = Get-AccountGame $account
    foreach ($h in @(Find-GameWindows $game)) {
        $hp = [IntPtr]$h
        if ([WizWindowHelper]::GetProcessIdOf($hp) -eq $running.ProcessId -and [WizWindowHelper]::IsShown($hp)) { return $hp }
    }
    return [IntPtr]::Zero
}

# ---------- Window layouts ----------
# Each Wizard101 account can have its own window: where it opens, how big it
# is and whether it has a title bar. Arrange windows sets them by dragging.
#
# Only the size the game starts with can be chosen. Wizard101 draws at the
# size it read when it started and maps every click against that size, so a
# window resized while running shows a stretched picture and puts clicks in the
# wrong place. It also answers Windows' "is the mouse on the border?" with "no",
# so its edges can't be dragged at all. (Tools that do resize it inject code
# into the game; DeathlyLauncher never touches the game's memory.)
#
# So before an account's game starts, its drawing size goes into that install's
# Bin\preferences.xml - the same Resolution setting as the game's own menu - and
# once its window is up the window is moved into place and the title bar taken
# away if chosen. Both are safe on a running game; a new size waits for the
# next launch. Launches run one at a time and each waits for its window, so
# accounts sharing an install each start with their own size.
#
# Measured on the game (September 2026): it is not DPI-aware, a moved window
# stays put through loading, removing the title bar while it runs keeps the
# picture as it was, and it writes preferences.xml back when it closes, with the
# size it ran at. That size is then also what it opens at when started outside
# DeathlyLauncher.
#
# A layout is saved on the account in accounts.json as Window = { X, Y, Width,
# Height, TitleBar }: the whole window as it looks on screen, in the game's
# units. Pirate101 has no Resolution setting, so layouts are Wizard101 only.

# The smallest drawing size a layout may ask for.
$MinDrawingWidth  = 640
$MinDrawingHeight = 480
# Sizes offered on a frame's right-click menu, as drawing sizes.
$WindowPresets = @(@(800, 600), @(1024, 768), @(1280, 720), @(1600, 900), @(1920, 1080))

# The account's window layout, or $null: none saved, not Wizard101, or values
# no layout could have (a hand-edited file). DrawWidth and DrawHeight are the
# size the game draws at inside it.
function Get-AccountWindow($account) {
    if ((Get-AccountGame $account).Name -ne 'Wizard101') { return $null }
    $saved = $account.Window
    if (-not $saved) { return $null }
    $values = @{}
    foreach ($key in 'X', 'Y', 'Width', 'Height') {
        $number = 0
        if (-not [int]::TryParse("$($saved.$key)", [ref]$number)) {
            Write-Log -Level WARN -Context @{ account = $account.Name; field = $key } "The saved window for '$($account.Name)' is damaged, so it launches at the game's own size. Use Arrange windows to set it again."
            return $null
        }
        $values[$key] = $number
    }
    # A layout saved without the setting keeps the game's normal title bar.
    $titleBar = -not ("$($saved.TitleBar)" -match '^\s*(false|0|no|off)\s*$')
    $drawing = [WizWindowHelper]::DrawingSizeFor($values.Width, $values.Height, $titleBar)
    if ($drawing[0] -lt $MinDrawingWidth -or $drawing[1] -lt $MinDrawingHeight -or $values.Width -gt 16384 -or $values.Height -gt 16384 -or
        [math]::Abs($values.X) -gt 32000 -or [math]::Abs($values.Y) -gt 32000) {
        Write-Log -Level WARN -Context @{ account = $account.Name; window = "$($values.X),$($values.Y) $($values.Width)x$($values.Height)"; minimum = "${MinDrawingWidth}x$MinDrawingHeight" } "The saved window for '$($account.Name)' is too small or off the map, so it launches at the game's own size. Use Arrange windows to set it again."
        return $null
    }
    return [pscustomobject]@{
        X = $values.X; Y = $values.Y; Width = $values.Width; Height = $values.Height; TitleBar = $titleBar
        DrawWidth = $drawing[0]; DrawHeight = $drawing[1]
    }
}

# Saves several accounts' windows in one go. $windows maps an account name to a
# layout (X, Y, Width, Height, TitleBar), or to $null to go back to the game's
# own size.
function Save-AccountWindows([hashtable]$windows) {
    $accounts = Load-Accounts
    foreach ($account in $accounts) {
        $name = [string]$account.Name
        if (-not $windows.ContainsKey($name)) { continue }
        $layout = $windows[$name]
        if ($null -eq $layout) {
            $account.PSObject.Properties.Remove('Window')
        } else {
            $account | Add-Member -NotePropertyName Window -Force -NotePropertyValue ([pscustomobject]@{
                X = [int]$layout.X; Y = [int]$layout.Y; Width = [int]$layout.Width; Height = [int]$layout.Height; TitleBar = [bool]$layout.TitleBar
            })
        }
    }
    Save-Accounts $accounts
}

# Writes a drawing size into the install's preferences.xml, which the game reads
# as it starts. Only the values of IsFullscreen and Resolution change - both
# found by name as XML elements, never by line, which differs between installs
# - and the rest of the file stays byte for byte. It is written in place rather
# than through a temporary file, because the install folder may not let a new
# file be created; the game rewrites this same file itself when it closes.
# Returns $true when the size is in place.
function Set-GameResolution([string]$clientPath, [int]$width, [int]$height, $account) {
    $file = Join-Path (Split-Path $clientPath -Parent) 'preferences.xml'
    $context = @{ account = $account.Name; file = $file; resolution = "${width}x$height" }
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Log -Level WARN -Context $context "The game has no preferences.xml yet, so '$($account.Name)' opens at its own size. Start this game once without DeathlyLauncher to create it."
        return $false
    }
    try {
        $bytes = [IO.File]::ReadAllBytes($file)
        $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        $encoding = New-Object System.Text.UTF8Encoding($bom)
        $start = if ($bom) { 3 } else { 0 }
        $text = $encoding.GetString($bytes, $start, $bytes.Length - $start)
        $doc = New-Object System.Xml.XmlDocument
        $doc.LoadXml($text)
        $resolutionPattern = '(<Resolution\b[^>/]*>)[^<]*(</Resolution>)'
        $fullscreenPattern = '(<IsFullscreen\b[^>/]*>)[^<]*(</IsFullscreen>)'
        $found = @{
            resolutionElements = $doc.GetElementsByTagName('Resolution').Count
            fullscreenElements = $doc.GetElementsByTagName('IsFullscreen').Count
            resolutionValues   = ([regex]::Matches($text, $resolutionPattern)).Count
            fullscreenValues   = ([regex]::Matches($text, $fullscreenPattern)).Count
        }
        if (($found.Values | Where-Object { $_ -ne 1 }).Count) {
            Write-Log -Level WARN -Context ($context + $found) "preferences.xml does not have exactly one Resolution and IsFullscreen setting, so it is left alone and '$($account.Name)' opens at the game's own size."
            return $false
        }
        $updated = [regex]::Replace($text, $resolutionPattern, "`${1}${width}x${height}`${2}")
        $updated = [regex]::Replace($updated, $fullscreenPattern, '${1}0${2}')
        if ($updated -cne $text) { [IO.File]::WriteAllText($file, $updated, $encoding) }
        Write-Log -Level DEBUG -Context $context "Set the game to open at $width x $height for '$($account.Name)'."
        return $true
    } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.Xml.XmlException] {
        # XmlException: the game left the file damaged; it rebuilds it itself.
        Write-Log -Level WARN -Context $context -ErrorRecord $_ "Could not set the window size in preferences.xml, so '$($account.Name)' opens at the game's own size."
        return $false
    }
}

# Before an account's game starts: its layout's drawing size into preferences.xml.
function Set-AccountResolution($account, [string]$clientPath) {
    if (-not $clientPath) { return }
    $layout = Get-AccountWindow $account
    if (-not $layout) { return }
    Set-GameResolution $clientPath $layout.DrawWidth $layout.DrawHeight $account | Out-Null
}

# Once the game's window is up: moves it where the account's layout says, with
# or without the title bar, at the size the game is drawing at. If the game did
# not take the size from preferences.xml, the window keeps the game's real size
# rather than stretching the picture.
function Set-AccountWindowPlacement([IntPtr]$handle, $account) {
    if ($handle -eq [IntPtr]::Zero -or -not [WizWindowHelper]::Exists($handle)) { return }
    $layout = Get-AccountWindow $account
    if (-not $layout) { return }
    $drawing = [WizWindowHelper]::GetDrawingSize($handle)
    $context = @{ account = $account.Name; window = "$($layout.X),$($layout.Y) $($layout.Width)x$($layout.Height)"; titleBar = $layout.TitleBar; requested = "$($layout.DrawWidth)x$($layout.DrawHeight)"; drawing = "$($drawing[0])x$($drawing[1])" }
    if ($drawing[0] -ne $layout.DrawWidth -or $drawing[1] -ne $layout.DrawHeight) {
        Write-Log -Level WARN -Context $context "'$($account.Name)' opened at $($drawing[0]) x $($drawing[1]) instead of $($layout.DrawWidth) x $($layout.DrawHeight), so its window keeps that size and the picture is not stretched."
    }
    $x = $layout.X; $y = $layout.Y
    $area = [WizWindowHelper]::GetWorkAreaFor($x, $y, $layout.Width, $layout.Height)
    if (-not $area[4]) {
        $x = $area[0]; $y = $area[1]
        Write-Log -Level WARN -Context ($context + @{ nearestScreen = "$($area[0]),$($area[1]) $($area[2])x$($area[3])" }) "The saved window for '$($account.Name)' is on a screen that is not connected, so it opens on the nearest one."
    }
    $final = [WizWindowHelper]::PlaceGameWindow($handle, $x, $y, $drawing[0], $drawing[1], $layout.TitleBar)
    if ($final[0] -ne $drawing[0] -or $final[1] -ne $drawing[1]) {
        Write-Log -Level WARN -Context ($context + @{ after = "$($final[0])x$($final[1])" }) "'$($account.Name)' changed size while being placed. If its picture looks stretched, close it and launch it again."
        return
    }
    Write-Log -Level DEBUG -Context ($context + @{ placedAt = "$x,$y" }) "Placed the window for '$($account.Name)'."
}

# Tiles for $count windows filling a work area ([x, y, width, height]), so the
# taskbar stays visible: wizwall's shapes - one window centred at half the
# width, two stacked, then 2 x 2 and 3 x 2 - and a near-square grid beyond six.
# Each tile is [x, y, width, height]; neighbours touch and never overlap.
function Get-WallLayout([int]$count, [int[]]$area) {
    $ax = $area[0]; $ay = $area[1]; $aw = $area[2]; $ah = $area[3]
    if ($count -le 0) { return , @() }
    if ($count -eq 1) {
        $w = [int][math]::Floor($aw / 2); $h = [int][math]::Floor($ah / 1.7)
        return , @(, [int[]]@(($ax + [int][math]::Floor(($aw - $w) / 2)), ($ay + [int][math]::Floor(($ah - $h) / 2)), $w, $h))
    }
    if ($count -eq 2) { $cols = 1; $rows = 2 }
    elseif ($count -le 4) { $cols = 2; $rows = 2 }
    elseif ($count -le 6) { $cols = 3; $rows = 2 }
    else { $cols = [int][math]::Ceiling([math]::Sqrt($count)); $rows = [int][math]::Ceiling($count / $cols) }
    $tiles = New-Object System.Collections.Generic.List[int[]]
    for ($i = 0; $i -lt $count; $i++) {
        $col = $i % $cols; $row = [int][math]::Floor($i / $cols)
        $x0 = $ax + [int][math]::Floor($aw * $col / $cols); $x1 = $ax + [int][math]::Floor($aw * ($col + 1) / $cols)
        $y0 = $ay + [int][math]::Floor($ah * $row / $rows); $y1 = $ay + [int][math]::Floor($ah * ($row + 1) / $rows)
        $tiles.Add([int[]]@($x0, $y0, ($x1 - $x0), ($y1 - $y0)))
    }
    return , $tiles.ToArray()
}

# config.json can replace a server: "LoginServers": { "Wizard101": { "EU": "..." } }
function Get-LoginServer($account, $config) {
    $game = Get-AccountGame $account
    $region = Get-AccountRegion $account
    $override = $config.LoginServers.($game.Name).$region
    if ($override) { return [string]$override }
    return $game.LoginServers[$region]
}

# Steam launching is only set up for Wizard101 US. Any other account runs its
# regular client, even if accounts.json says Steam.
function Test-SteamAccount($account) {
    return $account.ClientType -eq 'Steam' -and (Get-AccountGame $account).Name -eq 'Wizard101' -and (Get-AccountRegion $account) -eq 'US'
}

# e.g. "Wizard101 EU, Regular"
function Get-AccountLabel($account) {
    $clientType = if (Test-SteamAccount $account) { 'Steam' } else { 'Regular' }
    return "$((Get-AccountGame $account).Name) $(Get-AccountRegion $account), $clientType"
}

# ---------- Steam launching ----------
# QUICK START (default, SteamLaunchMode "Quick")
# Steam accounts start the way regular accounts do: WizardGraphicalClient.exe
# is run directly from the Steam install, straight to the game's own login
# screen, and the regular auto-fill types the username and password. The Steam
# copy of the exe is byte-identical to the regular one; two extras make it work
# (both verified on this PC, including a successful manual login):
#
#   - SteamAppId / SteamGameId = the app ID in the game's environment. Without
#     them the game sees it was not started by Steam, quits within half a
#     second, and Steam opens the Wizard101 launcher instead.
#   - The -ST argument ("Steam Required" in the game's own option list). The
#     game then gets a login ticket from Steam and sends it with the username
#     and password.
#
# The game refuses to run at all unless Steam is running and signed in.
# Skipping the launcher also skips its update download; see "Update detection"
# for how an update is caught and installed before logging in.
#
# LAUNCHER ROUTE (fallback, or always with SteamLaunchMode "Launcher")
# steam://rungameid/799960 runs Wizard101.exe, which reads AppStart.dat:
#
#     ./PatchClient/BankA/WizardLauncher.exe -r
#
# WizardLauncher.exe is a plain Win32 dialog with real child controls, so unlike
# the custom-drawn game client its fields are addressed directly by control id.
# WM_CHAR to the dialog itself would go nowhere - the text has to reach the
# child edit controls. The game client only starts after that login succeeds.

function Get-SteamAppId($config) {
    if ($config.SteamAppId) { return $config.SteamAppId }
    return 799960
}

# A short pause after the dialog's controls exist, before typing into them.
function Get-SteamSettleSeconds($config) {
    if ($config.SteamLauncherSettleSeconds) { return [int]$config.SteamLauncherSettleSeconds }
    return 3
}

# True when a process was started from inside the given install folder.
function Test-ProcessUnder($process, [string]$installRoot) {
    $prefix = $installRoot.TrimEnd('\') + '\'
    # .Path of a process this user may not read, or one that has exited, comes
    # back empty rather than failing (measured), so there is nothing to catch.
    return [bool]($process.Path -and $process.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase))
}

# The launcher dialog, identified by its owning process and confirmed by the
# presence of the username field, so a different "#32770" dialog is never hit.
# Given an install folder, only a launcher running from that install counts, so
# the regular and Steam launchers are never mixed up.
function Find-LauncherDialog($game, [string]$installRoot = $null) {
    $procs = @(Get-Process -Name $game.LauncherProcessNames -ErrorAction SilentlyContinue)
    if ($installRoot) { $procs = @($procs | Where-Object { Test-ProcessUnder $_ $installRoot }) }
    $pids = @($procs | ForEach-Object { $_.Id })
    if (-not $pids.Count) { return [IntPtr]::Zero }
    foreach ($h in [WizWindowHelper]::FindVisibleWindowsByProcessIds([int[]]$pids)) {
        $hp = [IntPtr]$h
        if ([WizWindowHelper]::GetClassNameOf($hp) -ne $LauncherDialogClass) { continue }
        if ([WizWindowHelper]::GetChildById($hp, $LauncherUsernameId) -ne [IntPtr]::Zero) { return $hp }
    }
    return [IntPtr]::Zero
}

function Wait-ForLauncherDialog($game, [int]$timeoutSeconds, [string]$installRoot = $null) {
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $h = Find-LauncherDialog $game $installRoot
        if ($h -ne [IntPtr]::Zero) { return $h }
        Wait-Responsive 250
    }
    return [IntPtr]::Zero
}

# Clears the field, then types it character by character. The launcher enables
# its Login button off the EN_CHANGE notifications that typing produces, and
# WM_SETTEXT alone raises none - setting the text directly would leave the
# button greyed out forever.
function Set-LauncherField($control, [string]$text) {
    [WizWindowHelper]::SetControlText($control, '')
    [WizWindowHelper]::SendChars($control, $text)
}

function Get-SteamLaunchMode($config) {
    if ($config.SteamLaunchMode -eq 'Launcher') { return 'Launcher' }
    return 'Quick'
}

function Start-SteamAccount($account, $config) {
    if ((Get-SteamLaunchMode $config) -eq 'Launcher') {
        Start-SteamViaLauncher $account $config
    } else {
        Start-SteamQuick $account $config
    }
}

# Waits for whichever appears first after a quick start: the game's login
# window (it worked), or a Wizard101 launcher dialog (Steam bounced it).
function Wait-ForSteamQuickStart($before, $launcherBefore, [int]$timeoutSeconds) {
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        foreach ($h in @(Find-GameWindows $Games.Wizard101)) {
            if (-not $before.Contains([IntPtr]$h)) { return @{ Kind = 'Client'; Handle = [IntPtr]$h } }
        }
        $dialog = Find-LauncherDialog $Games.Wizard101
        if ($dialog -ne [IntPtr]::Zero -and $dialog -ne $launcherBefore) {
            return @{ Kind = 'Launcher'; Handle = $dialog }
        }
        Wait-Responsive 200
    }
    return @{ Kind = 'None'; Handle = [IntPtr]::Zero }
}

function Start-SteamQuick($account, $config) {
    $clientPath = Resolve-ClientPath $config 'Steam'
    if (-not $clientPath) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; clientType = 'Steam'; setting = 'SteamClientPath' } "Could not find the Steam copy of Wizard101 for '$($account.Name)'. Use Configure Paths."
        return
    }
    if (-not (Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; clientType = 'Steam' } "Steam is not running. Open Steam and sign in, then launch '$($account.Name)' again."
        return
    }

    $appId = [string](Get-SteamAppId $config)
    $before = Get-GameWindowSnapshot $Games.Wizard101
    $launcherBefore = Find-LauncherDialog $Games.Wizard101

    # Start-Process cannot give a child its own environment variables in
    # PowerShell 5.1, so the process is built by hand. The Steam app ID goes
    # only to the game, never into this launcher's own environment.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName         = $clientPath
    $psi.WorkingDirectory = Split-Path $clientPath -Parent
    $psi.Arguments        = "-L $(Get-LoginServer $account $config) $($config.LoginPort) -A English -ST"
    $psi.UseShellExecute  = $false
    $psi.EnvironmentVariables['SteamAppId']  = $appId
    $psi.EnvironmentVariables['SteamGameId'] = $appId
    Set-AccountResolution $account $clientPath
    $launchedAt = Get-Date
    $proc = [System.Diagnostics.Process]::Start($psi)
    if ($proc) {
        Register-RunningGame $account $proc.Id
        $proc.Dispose()
    }
    Write-Log -Level INFO -Context @{ account = $account.Name; clientType = 'Steam'; mode = 'Quick'; steamAppId = $appId; timeoutSeconds = $SteamQuickWindowTimeoutSeconds } "Launched '$($account.Name)' (Steam) straight to the login screen, waiting for it..."

    $started = Wait-ForSteamQuickStart $before $launcherBefore $SteamQuickWindowTimeoutSeconds
    if ($started.Kind -eq 'Client') {
        Set-AccountWindowPlacement $started.Handle $account
        Complete-QuickLogin $started.Handle $account $config $clientPath $launchedAt
    } elseif ($started.Kind -eq 'Launcher') {
        Write-Log -Level WARN -Context @{ account = $account.Name; mode = 'Quick'; fallback = 'Wizard101 launcher' } "Steam refused the quick start and opened the Wizard101 launcher instead. Filling that in for '$($account.Name)'..."
        Invoke-LauncherLogin $started.Handle $account $config
    } elseif (-not (Invoke-UpdateIfGameReportedOutdated $account $config $clientPath $launchedAt)) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; mode = 'Quick'; timeoutSeconds = $SteamQuickWindowTimeoutSeconds; waitedSeconds = [int]((Get-Date) - $launchedAt).TotalSeconds } "The game did not open within $SteamQuickWindowTimeoutSeconds seconds for '$($account.Name)'. Check that Steam is signed in, or set SteamLaunchMode to Launcher in config.json."
    }
}

function Start-SteamViaLauncher($account, $config) {
    $appId = Get-SteamAppId $config

    Set-AccountResolution $account (Resolve-ClientPath $config 'Steam')
    Start-Process "steam://rungameid/$appId" | Out-Null
    Write-Log -Level INFO -Context @{ account = $account.Name; clientType = 'Steam'; mode = 'Launcher'; steamAppId = $appId } "Launched '$($account.Name)' through the Wizard101 launcher (Steam app $appId), waiting for it..."

    $dialog = Wait-ForLauncherDialog $Games.Wizard101 $SteamWindowTimeoutSeconds
    if ($dialog -eq [IntPtr]::Zero) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; mode = 'Launcher'; steamAppId = $appId; timeoutSeconds = $SteamWindowTimeoutSeconds } "No Wizard101 launcher window appeared within $SteamWindowTimeoutSeconds seconds for '$($account.Name)'. Check that Steam is running and signed in, then log in manually."
        return
    }
    Invoke-LauncherLogin $dialog $account $config
}

# Fills in and submits the Wizard101 launcher's login form, then waits for the
# launcher to start the game. Used by the Steam launcher route, the Steam
# quick-start fallback, and the update route for both install types.
#
# $clientTimeoutSeconds: how long to wait for the game after logging in. The
#   default allows for an update download; the wait ends early if the launcher
#   refuses the login or closes without starting the game.
# $installRoot: when given, only a launcher from that install is used.
function Invoke-LauncherLogin($dialog, $account, $config, [int]$clientTimeoutSeconds = 0, [string]$installRoot = $null) {
    if ($clientTimeoutSeconds -le 0) { $clientTimeoutSeconds = $UpdateClientTimeoutSeconds }
    $settle = Get-SteamSettleSeconds $config
    $game = Get-AccountGame $account

    # The regular launcher can update itself first and restart, which replaces
    # its window. If the form disappears before the login is submitted, the new
    # one is found and filled in. Typing is not a login attempt, so this retry
    # cannot trip the lockout; only the click below submits, and only once.
    $submitted = $false
    for ($attempt = 1; $attempt -le 2 -and -not $submitted; $attempt++) {
        if (-not [WizWindowHelper]::Exists($dialog)) {
            Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; maxAttempts = 2 } "The launcher restarted itself. Waiting for its login form again..."
            $dialog = Wait-ForLauncherDialog $game $SteamWindowTimeoutSeconds $installRoot
            if ($dialog -eq [IntPtr]::Zero) {
                Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; timeoutSeconds = $SteamWindowTimeoutSeconds } "The launcher's login form did not come back for '$($account.Name)'. Log in manually."
                return
            }
        }

        $userBox  = [WizWindowHelper]::GetChildById($dialog, $LauncherUsernameId)
        $pwdBox   = [WizWindowHelper]::GetChildById($dialog, $LauncherPasswordId)
        $loginBtn = [WizWindowHelper]::GetChildById($dialog, $LauncherLoginButtonId)
        if ($userBox -eq [IntPtr]::Zero -or $pwdBox -eq [IntPtr]::Zero -or $loginBtn -eq [IntPtr]::Zero) {
            Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; usernameFieldFound = ($userBox -ne [IntPtr]::Zero); passwordFieldFound = ($pwdBox -ne [IntPtr]::Zero); loginButtonFound = ($loginBtn -ne [IntPtr]::Zero) } "Found the launcher but not all of its login fields for '$($account.Name)'. Log in manually."
            return
        }
        Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; settleSeconds = $settle } "Launcher login form found. Filling it in for '$($account.Name)'..."
        Wait-Responsive ($settle * 1000)
        if (-not [WizWindowHelper]::Exists($dialog)) { continue }

        $plainPwd = Unprotect-PasswordText $account.EncryptedPassword
        try {
            Set-LauncherField $userBox $account.Username
            Set-LauncherField $pwdBox $plainPwd
        } finally {
            $plainPwd = $null
        }

        # The Login button is disabled while either field is empty, so it enabling
        # is proof the text actually landed. If it never enables, the login is NOT
        # submitted - a blind click would do nothing useful, and repeated failed
        # submissions are what trips KingsIsle's anti-fraud lockout.
        $enableDeadline = (Get-Date).AddSeconds($LauncherLoginEnableTimeoutSeconds)
        while ((Get-Date) -lt $enableDeadline -and [WizWindowHelper]::Exists($dialog) -and -not [WizWindowHelper]::IsEnabled($loginBtn)) {
            Wait-Responsive 200
        }
        if (-not [WizWindowHelper]::Exists($dialog)) { continue }
        if (-not [WizWindowHelper]::IsEnabled($loginBtn)) {
            Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; waitedSeconds = $LauncherLoginEnableTimeoutSeconds } "The launcher's Login button stayed disabled for '$($account.Name)', so the credentials did not register. Not submitting - log in manually."
            return
        }

        # The launcher writes the login server's answer to its own log, next to
        # its exe, e.g. "MSG_USER_AUTHEN_RSP: Success. Paying=0".
        $launcherLog = $null
        try {
            # Get-Process finding nothing (the launcher already closed) is a normal answer.
            $launcherProc = Get-Process -Id ([WizWindowHelper]::GetProcessIdOf($dialog)) -ErrorAction SilentlyContinue
            if ($launcherProc -and $launcherProc.Path) {
                # e.g. WizardLauncher.Log.txt, PirateLauncher.Log.txt
                $launcherLog = Join-Path (Split-Path $launcherProc.Path -Parent) "$($launcherProc.ProcessName).Log.txt"
            }
        } catch {
            # Only an extra: without it the login answer is not read early, and the
            # wait falls back to watching for the game window.
            Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt } -ErrorRecord $_ "Could not locate the launcher's own log for '$($account.Name)'; waiting for the game window instead."
        }

        # Snapshot the client windows before submitting, so a client that starts
        # quickly is still recognised as new.
        $clientBefore = Get-GameWindowSnapshot $game
        $submittedAt = Get-Date
        [WizWindowHelper]::ClickButton($loginBtn)
        $submitted = $true
        Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; attempt = $attempt; launcherLogFound = [bool]$launcherLog } "Submitted login for '$($account.Name)'."
    }
    if (-not $submitted) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; attempts = $attempt - 1 } "The launcher kept restarting before the login could be submitted for '$($account.Name)'. Log in manually."
        return
    }

    $clientHandle = Wait-ForLauncherGame $loginBtn $launcherLog $submittedAt $clientBefore $clientTimeoutSeconds $account
    if ($clientHandle -eq [IntPtr]::Zero) { return }
    [WizWindowHelper]::SetTitle($clientHandle, "[$($account.Name)] $($game.Name)") | Out-Null
    Set-AccountWindowPlacement $clientHandle $account
    # The launcher started this client itself, so this is the first sight of it.
    Register-RunningGame $account ([int][WizWindowHelper]::GetProcessIdOf($clientHandle))
    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "Game client started for '$($account.Name)'."
}

# After a launcher login: waits for the launcher to start the game. While an
# update downloads this can take many minutes, so progress is logged once a
# minute. If the launcher offers a Play button instead of starting the game by
# itself, it is clicked once; that sends no credentials. The wait ends early if
# the launcher reports a refused login, or closes without starting the game.
function Wait-ForLauncherGame($loginBtn, $launcherLog, [datetime]$submittedAt, $clientBefore, [int]$timeoutSeconds, $account) {
    $game = Get-AccountGame $account
    $deadline = $submittedAt.AddSeconds($timeoutSeconds)
    $nextProgress = $submittedAt.AddSeconds(60)
    $nextLogRead = Get-Date
    $answerKnown = -not $launcherLog
    $clickedPlay = $false
    $goneSince = $null
    while ((Get-Date) -lt $deadline) {
        foreach ($h in @(Find-GameWindows $game)) {
            if (-not $clientBefore.Contains([IntPtr]$h)) { return [IntPtr]$h }
        }

        # The login answer arrives within seconds, before any download starts,
        # so the launcher's log is only read until it shows up.
        if (-not $answerKnown -and (Get-Date) -ge $nextLogRead) {
            foreach ($line in @(Get-LogLinesSince @($launcherLog) $submittedAt)) {
                if ($line -match 'MSG_USER_(AUTHEN|VALIDATE)_RSP: (.+)$') {
                    $answer = $Matches[2].Trim()
                    if ($answer -notmatch '^Success') {
                        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; serverAnswer = $answer; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher's login was refused for '$($account.Name)': $answer"
                        return [IntPtr]::Zero
                    }
                    $answerKnown = $true
                    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher accepted the login for '$($account.Name)'. Waiting for it to update and start the game..."
                }
            }
            if ((Get-Date) -ge $submittedAt.AddSeconds(120)) { $answerKnown = $true }
            $nextLogRead = (Get-Date).AddSeconds(2)
        }

        if (-not $clickedPlay -and [WizWindowHelper]::Exists($loginBtn) -and [WizWindowHelper]::IsEnabled($loginBtn) -and
            [WizWindowHelper]::GetWindowTitle($loginBtn) -match '^\s*&?Play\s*$') {
            [WizWindowHelper]::ClickButton($loginBtn)
            $clickedPlay = $true
            Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds } "The launcher finished and offered Play. Clicked it for '$($account.Name)'."
        }

        # Neither a launcher nor a game process left: the launcher closed without
        # starting the game. A short grace period covers the hand-over between them.
        $running = @(Get-Process -Name ($game.LauncherProcessNames + $game.ProcessNames) -ErrorAction SilentlyContinue)
        if ($running.Count) {
            $goneSince = $null
        } elseif (-not $goneSince) {
            $goneSince = Get-Date
        } elseif (((Get-Date) - $goneSince).TotalSeconds -ge 20) {
            Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = [int]((Get-Date) - $submittedAt).TotalSeconds; clickedPlay = $clickedPlay } "The launcher closed without starting the game for '$($account.Name)'."
            return [IntPtr]::Zero
        }

        if ((Get-Date) -ge $nextProgress) {
            Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; waitedMinutes = [int]((Get-Date) - $submittedAt).TotalMinutes; timeoutMinutes = [int]($timeoutSeconds / 60) } "Still waiting for the launcher to finish for '$($account.Name)', $([int]((Get-Date) - $submittedAt).TotalMinutes) min so far..."
            $nextProgress = $nextProgress.AddSeconds(60)
        }
        Wait-Responsive 500
    }
    Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $timeoutSeconds; clickedPlay = $clickedPlay; loginAnswerSeen = $answerKnown } "The game did not start within $([int]($timeoutSeconds / 60)) minutes for '$($account.Name)'. Check the launcher window."
    return [IntPtr]::Zero
}

# ---------- WPF setup ----------

# ---------- Log files ----------
# Everything in the Activity panel, plus a line per start and any crash, also
# goes to a daily log file a player can send when something goes wrong (the
# "Logs" button next to Activity opens the folder). Logs are per Windows user,
# outside the program folder, and kept for $LogRetentionDays days.
#
# One JSON object per line, so a log reads by eye and filters with a tool:
#   {"ts":"2026-09-18T20:15:03.123+02:00","level":"ERROR","source":"Invoke-LauncherLogin",
#    "msg":"...","ctx":{"account":"Main","attempt":2,"game":"Wizard101"},
#    "error":{"type":"System.IO.IOException","message":"...","line":512,"at":"..."}}
# Levels: FATAL - the launcher stops. ERROR - one operation failed (a launch, a
# login) and the launcher carries on. WARN - handled, or a fallback was used.
# INFO - start-up and what the player asked for. DEBUG - tracing, file only.
# Never written: usernames or passwords (a context key that could only hold one
# is withheld), or the Windows user folder name (written as %USERPROFILE%).
$LogDir           = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\Logs'
$LogFilePath      = Join-Path $LogDir "DeathlyLauncher-$(Get-Date -Format 'yyyy-MM-dd').log"
$LogRetentionDays = 14
$SensitiveLogKeys = '^(password|pwd|plainpwd|encryptedpassword|username|secret|token|credential)s?$'

function Hide-UserProfile([string]$text) {
    if ($text -and $env:USERPROFILE) { return $text -replace [regex]::Escape($env:USERPROFILE), '%USERPROFILE%' }
    return $text
}

# Appends one line to today's log file.
function Add-LogFileLine([string]$line) {
    try {
        [void][IO.Directory]::CreateDirectory($LogDir)
        [IO.File]::AppendAllText($LogFilePath, $line + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.Security.SecurityException] {
        # The log file is the one thing that cannot record its own failure, so it
        # goes to the error stream: DeathlyLauncher.exe collects that and writes
        # it out separately, and a console run shows it.
        [Console]::Error.WriteLine("DeathlyLauncher could not write $(Hide-UserProfile $LogFilePath): $($_.Exception.Message)")
    }
}

# The function a log call came from. Event handlers have no function name, so
# they pass -Source themselves.
function Get-LogSource {
    foreach ($frame in @(Get-PSCallStack | Select-Object -Skip 1)) {
        $name = $frame.FunctionName
        if ($name -and $name -ne '<ScriptBlock>' -and $name -notmatch '^(Write-Log|Write-LogEvent|Get-LogSource)$') { return $name }
    }
    return 'DeathlyLauncher'
}

# Writes one structured event to the log file. Write-Log also shows it in the
# Activity panel; this alone is for events that happen before the window exists
# (start-up) or after it is gone (a crash).
function Write-LogEvent {
    param(
        [Parameter(Mandatory)] [ValidateSet('FATAL', 'ERROR', 'WARN', 'INFO', 'DEBUG')] [string]$Level,
        [Parameter(Mandatory)] [AllowEmptyString()] [string]$Message,
        [string]$Source,
        [hashtable]$Context,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )
    if (-not $Source) { $Source = Get-LogSource }
    $entry = [ordered]@{
        ts     = (Get-Date).ToString("yyyy-MM-dd'T'HH:mm:ss.fffzzz")
        level  = $Level
        source = $Source
        msg    = Hide-UserProfile $Message
    }
    if ($Context -and $Context.Count) {
        $ctx = [ordered]@{}
        foreach ($key in @($Context.Keys | Sort-Object)) {
            $value = $Context[$key]
            if ($key -match $SensitiveLogKeys) { $value = '[withheld]' }
            elseif ($value -is [string]) { $value = Hide-UserProfile $value }
            $ctx[$key] = $value
        }
        $entry.ctx = $ctx
    }
    if ($ErrorRecord) {
        # type/message are the innermost exception - the root cause. chain keeps
        # every level, outermost first, because the clearest wording is often not
        # the innermost: a bad picture's COMException says only its HRESULT, while
        # the NotSupportedException around it says no imaging component fits.
        $outer = $ErrorRecord.Exception
        $root = $outer
        $chain = New-Object System.Collections.Generic.List[string]
        for ($e = $outer; $e; $e = $e.InnerException) {
            $chain.Add("$($e.GetType().FullName): $(Hide-UserProfile $e.Message)")
            $root = $e
        }
        $err = [ordered]@{
            type    = $root.GetType().FullName
            message = Hide-UserProfile $root.Message
        }
        if ($chain.Count -gt 1) { $err.chain = @($chain) }
        if ($ErrorRecord.InvocationInfo -and $ErrorRecord.InvocationInfo.ScriptLineNumber) {
            $err.line = $ErrorRecord.InvocationInfo.ScriptLineNumber
        }
        if ($ErrorRecord.ScriptStackTrace) { $err.at = Hide-UserProfile ($ErrorRecord.ScriptStackTrace -replace '\r?\n', ' | ') }
        $entry.error = $err
    }
    $json = ConvertTo-Json -InputObject $entry -Compress -Depth 6
    # Windows PowerShell escapes these for HTML's sake. JSON does not need it, and
    # plain quotes keep account names readable. An escape that is really the tail
    # of an escaped backslash is left alone, so the line stays valid JSON.
    foreach ($pair in @(@('\u0027', "'"), @('\u003c', '<'), @('\u003e', '>'), @('\u0026', '&'))) {
        $json = [regex]::Replace($json, '(?<!\\)' + [regex]::Escape($pair[0]), $pair[1])
    }
    Add-LogFileLine $json
}

function Remove-OldLogFiles {
    $cutoff = (Get-Date).AddDays(-$LogRetentionDays)
    # No Logs folder yet is a normal answer, not a failure.
    $old = @(Get-ChildItem -Path $LogDir -Filter '*.log' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cutoff })
    foreach ($file in $old) {
        try {
            Remove-Item -LiteralPath $file.FullName -Force
        } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.Management.Automation.ItemNotFoundException] {
            Write-LogEvent -Level WARN -Message 'An old log file could not be deleted; it is tried again at the next start.' -Context @{
                file = $file.Name; ageDays = [int]((Get-Date) - $file.LastWriteTime).TotalDays; retentionDays = $LogRetentionDays
            } -ErrorRecord $_
        }
    }
}

Remove-OldLogFiles
# Which copy of this script is running: the first 8 characters of its own
# SHA-256. A player's log then says whether they are on the build that was sent
# to them, with no version number for anyone to remember to change.
$LauncherBuild = 'unknown'
try {
    $LauncherBuild = (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.Substring(0, 8).ToLower()
} catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.Management.Automation.ItemNotFoundException] {
    # Not worth stopping a start for; the log line below just says "unknown".
    Write-LogEvent -Level DEBUG -Source 'Startup' -Message 'This script could not be read to work out its build.' -ErrorRecord $_
}
Write-LogEvent -Level INFO -Source 'Startup' -Message 'DeathlyLauncher started.' -Context @{
    windows    = [string][Environment]::OSVersion.Version
    powershell = [string]$PSVersionTable.PSVersion
    installDir = $ScriptDir
    build      = $LauncherBuild
    version    = $LauncherVersion
}

try {

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# Auto-fill technique mirrors MilkLauncher: post WM_CHAR messages directly to
# the target's message queue (SendMessageW) rather than simulating global
# keyboard input. The two clients need different targets:
#   - Game client (regular): custom-drawn window with no child controls, so
#     characters go to the top-level window itself.
#   - Steam launcher: a real Win32 dialog, so characters go to the child edit
#     controls looked up by control id.
Add-Type -Language CSharp -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class WizWindowHelper {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, ExactSpelling = true, PreserveSig = false)]
    public static extern void SetCurrentProcessExplicitAppUserModelID(string appId);

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr GetStdHandle(int nStdHandle);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetHandleInformation(IntPtr hObject, uint dwMask, uint dwFlags);

    // Stops games started from here inheriting this process's output and error
    // handles. Returns how many handles were changed.
    public static int StopStdHandleInheritance() {
        const uint HANDLE_FLAG_INHERIT = 1;
        int changed = 0;
        foreach (int id in new int[] { -11, -12 }) { // STD_OUTPUT_HANDLE, STD_ERROR_HANDLE
            IntPtr handle = GetStdHandle(id);
            if (handle == IntPtr.Zero || handle == new IntPtr(-1)) { continue; }
            if (SetHandleInformation(handle, HANDLE_FLAG_INHERIT, 0)) { changed++; }
        }
        return changed;
    }

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool SetWindowText(IntPtr hWnd, string lpString);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsWindowEnabled(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr GetDlgItem(IntPtr hDlg, int nIDDlgItem);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageW")]
    private static extern IntPtr SendMessageString(IntPtr hWnd, uint Msg, IntPtr wParam, string lParam);

    // Child-control helpers, for the Steam launcher's Win32 dialog.
    public static IntPtr GetChildById(IntPtr parent, int id) {
        return GetDlgItem(parent, id);
    }

    public static bool IsEnabled(IntPtr hWnd) {
        return IsWindowEnabled(hWnd);
    }

    public static void SetControlText(IntPtr hWnd, string text) {
        SendMessageString(hWnd, 0x000C /* WM_SETTEXT */, IntPtr.Zero, text);
    }

    public static void ClickButton(IntPtr hWnd) {
        SendMessage(hWnd, 0x00F5 /* BM_CLICK */, IntPtr.Zero, IntPtr.Zero);
    }

    [DllImport("user32.dll")]
    private static extern bool IsWindow(IntPtr hWnd);

    // False once a window has been destroyed, e.g. the launcher restarting itself.
    public static bool Exists(IntPtr hWnd) {
        return IsWindow(hWnd);
    }

    public static int GetProcessIdOf(IntPtr hWnd) {
        uint pid;
        GetWindowThreadProcessId(hWnd, out pid);
        return (int)pid;
    }

    public static List<IntPtr> FindWindowsByClassName(string className) {
        var results = new List<IntPtr>();
        EnumWindows((hWnd, lParam) => {
            var sb = new StringBuilder(256);
            GetClassName(hWnd, sb, sb.Capacity);
            if (sb.ToString() == className) results.Add(hWnd);
            return true;
        }, IntPtr.Zero);
        return results;
    }

    // Matching on the owning process as well as the class name means a window
    // is still found if KingsIsle renames a window class.
    public static List<IntPtr> FindVisibleWindowsByProcessIds(int[] pids) {
        var wanted = new HashSet<uint>();
        foreach (int p in pids) wanted.Add((uint)p);
        var results = new List<IntPtr>();
        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            if (wanted.Contains(pid)) results.Add(hWnd);
            return true;
        }, IntPtr.Zero);
        return results;
    }

    public static string GetClassNameOf(IntPtr hWnd) {
        var sb = new StringBuilder(256);
        GetClassName(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    public static string GetWindowTitle(IntPtr hWnd) {
        int len = GetWindowTextLength(hWnd);
        var sb = new StringBuilder(len + 1);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    public static void SetTitle(IntPtr hWnd, string title) {
        SetWindowText(hWnd, title);
    }

    public static void SendChar(IntPtr hWnd, char c) {
        SendMessage(hWnd, 0x102 /* WM_CHAR */, (IntPtr)c, IntPtr.Zero);
    }

    public static void SendChars(IntPtr hWnd, string text) {
        foreach (char c in text) SendChar(hWnd, c);
    }

    // A whole key press, as the keyboard produces it: WM_KEYDOWN, WM_CHAR,
    // WM_KEYUP. For keys the game acts on rather than types: its login screen
    // moves between fields on the Tab key going down and ignores a Tab that
    // arrives as WM_CHAR alone.
    public static void PressKey(IntPtr hWnd, int virtualKey) {
        SendMessage(hWnd, 0x100 /* WM_KEYDOWN */, (IntPtr)virtualKey, (IntPtr)1);
        SendMessage(hWnd, 0x102 /* WM_CHAR */, (IntPtr)virtualKey, (IntPtr)1);
        SendMessage(hWnd, 0x101 /* WM_KEYUP */, (IntPtr)virtualKey, unchecked((IntPtr)(long)0xC0000001));
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hWnd, int attribute, ref int value, int size);

    // Windows 11 rounds a borderless window's corners when asked
    // (DWMWA_WINDOW_CORNER_PREFERENCE = DWMWCP_ROUND); older Windows ignores it.
    public static void SetRoundedCorners(IntPtr hWnd) {
        int round = 2;
        try { DwmSetWindowAttribute(hWnd, 33, ref round, sizeof(int)); } catch { }
    }

    public static bool IsShown(IntPtr hWnd) {
        return IsWindowVisible(hWnd);
    }

    [DllImport("user32.dll")]
    private static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    // Asks a window to close, the same as clicking its X (WM_CLOSE). Posted,
    // not sent, so a game busy loading never holds up the launcher.
    public static bool RequestClose(IntPtr hWnd) {
        return PostMessage(hWnd, 0x0010, IntPtr.Zero, IntPtr.Zero);
    }

    // ---------- Window placement (see "Window layouts") ----------
    // Wizard101 is not DPI-aware: it measures itself in 96-DPI units whatever
    // the Windows display scale. So every size and position here is read and set
    // the same way, with this thread briefly DPI-unaware too. At 100% scaling
    // that changes nothing; on a scaled display the numbers stay the game's own.
    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }

    private delegate bool MonitorEnumProc(IntPtr monitor, IntPtr hdc, IntPtr rect, IntPtr data);

    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] private static extern bool GetClientRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] private static extern bool ClientToScreen(IntPtr hWnd, ref POINT point);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] private static extern IntPtr GetWindowLongPtr64(IntPtr hWnd, int index);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowLong32(IntPtr hWnd, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] private static extern IntPtr SetWindowLongPtr64(IntPtr hWnd, int index, IntPtr value);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] private static extern int SetWindowLong32(IntPtr hWnd, int index, int value);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] private static extern bool AdjustWindowRectEx(ref RECT rect, uint style, bool menu, uint exStyle);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool IsZoomed(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr hWnd, int command);
    [DllImport("user32.dll")] private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc callback, IntPtr data);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
    [DllImport("user32.dll")] private static extern IntPtr MonitorFromRect(ref RECT rect, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

    private const int GWL_STYLE = -16;
    private const int GWL_EXSTYLE = -20;
    private const uint SWP_NOSIZE = 0x0001, SWP_NOMOVE = 0x0002, SWP_NOZORDER = 0x0004, SWP_NOACTIVATE = 0x0010, SWP_FRAMECHANGED = 0x0020;
    // The game's title bar, measured on its window (style 0x14CB0000): caption,
    // system menu, minimise and maximise boxes, and no sizing border. Taking it
    // away also drops a sizing border, in case a later version adds one.
    private const uint GameFrameBits = 0x00C00000 | 0x00080000 | 0x00020000 | 0x00010000;
    private const uint AnyFrameBits = GameFrameBits | 0x00040000;
    private const uint GameFramedStyle = 0x04000000 | GameFrameBits;
    private const uint GameExStyle = 0x00000100;

    // Returns the context to go back to, or zero on Windows before 10 (1607),
    // which has no per-thread setting: there the process's own units are used.
    private static IntPtr EnterGameUnits() {
        try { return SetThreadDpiAwarenessContext(new IntPtr(-1)); }
        catch (EntryPointNotFoundException) { return IntPtr.Zero; }
    }

    private static void LeaveGameUnits(IntPtr previous) {
        if (previous != IntPtr.Zero) SetThreadDpiAwarenessContext(previous);
    }

    private static uint GetStyle(IntPtr hWnd, int index) {
        if (IntPtr.Size == 8) return unchecked((uint)GetWindowLongPtr64(hWnd, index).ToInt64());
        return unchecked((uint)GetWindowLong32(hWnd, index));
    }

    private static void SetStyle(IntPtr hWnd, int index, uint value) {
        if (IntPtr.Size == 8) SetWindowLongPtr64(hWnd, index, new IntPtr((long)value));
        else SetWindowLong32(hWnd, index, unchecked((int)value));
    }

    // Everything AdjustWindowRectEx would put around a drawing area, as left,
    // top, right, bottom. Only an estimate for a window that doesn't exist yet;
    // a real window is measured instead (MeasureInsets).
    private static RECT FullInsets(uint style, uint exStyle) {
        RECT r = new RECT();
        AdjustWindowRectEx(ref r, style, false, exStyle);
        RECT inset = new RECT();
        inset.Left = -r.Left; inset.Top = -r.Top; inset.Right = r.Right; inset.Bottom = r.Bottom;
        return inset;
    }

    // The part of a frame a player can see. Windows 10 and 11 draw a 1-pixel
    // border and leave the rest of the sides and bottom invisible, while the
    // top is the title bar. Measured on the game: 1, 31, 1, 1 of 8, 31, 8, 8.
    private static RECT SeenPart(RECT full) {
        RECT inset = new RECT();
        inset.Left = Math.Min(1, full.Left); inset.Top = full.Top; inset.Right = Math.Min(1, full.Right); inset.Bottom = Math.Min(1, full.Bottom);
        return inset;
    }

    private static RECT VisibleInsets(uint style, uint exStyle) {
        return SeenPart(FullInsets(style, exStyle));
    }

    // A real window's frame, measured on the window itself: the frame Windows
    // gives a program depends on the program, so it can't be worked out here.
    private static RECT MeasureInsets(IntPtr hWnd) {
        RECT w, c;
        GetWindowRect(hWnd, out w);
        GetClientRect(hWnd, out c);
        POINT origin = new POINT();
        ClientToScreen(hWnd, ref origin);
        RECT inset = new RECT();
        inset.Left = origin.X - w.Left; inset.Top = origin.Y - w.Top;
        inset.Right = w.Right - (origin.X + c.Right); inset.Bottom = w.Bottom - (origin.Y + c.Bottom);
        return inset;
    }

    private static bool HasTitleBar(uint style) {
        return (style & 0x00C00000) == 0x00C00000;
    }

    // The game's drawing size for a window that looks width x height on
    // screen, with or without the title bar: [width, height].
    public static int[] DrawingSizeFor(int width, int height, bool titleBar) {
        if (!titleBar) return new int[] { width, height };
        IntPtr previous = EnterGameUnits();
        try {
            RECT i = VisibleInsets(GameFramedStyle, GameExStyle);
            return new int[] { width - i.Left - i.Right, height - i.Top - i.Bottom };
        } finally { LeaveGameUnits(previous); }
    }

    // The reverse: how big the window looks for a drawing size.
    public static int[] WindowSizeFor(int drawWidth, int drawHeight, bool titleBar) {
        if (!titleBar) return new int[] { drawWidth, drawHeight };
        IntPtr previous = EnterGameUnits();
        try {
            RECT i = VisibleInsets(GameFramedStyle, GameExStyle);
            return new int[] { drawWidth + i.Left + i.Right, drawHeight + i.Top + i.Bottom };
        } finally { LeaveGameUnits(previous); }
    }

    // Where a game window is, as a player sees it: [x, y, width, height,
    // 1 if it has its title bar else 0].
    public static int[] GetVisibleBounds(IntPtr hWnd) {
        IntPtr previous = EnterGameUnits();
        try {
            RECT w;
            GetWindowRect(hWnd, out w);
            bool titleBar = HasTitleBar(GetStyle(hWnd, GWL_STYLE));
            if (titleBar) {
                RECT full = MeasureInsets(hWnd);
                RECT seen = SeenPart(full);
                w.Left += full.Left - seen.Left; w.Top += full.Top - seen.Top;
                w.Right -= full.Right - seen.Right; w.Bottom -= full.Bottom - seen.Bottom;
            }
            return new int[] { w.Left, w.Top, w.Right - w.Left, w.Bottom - w.Top, titleBar ? 1 : 0 };
        } finally { LeaveGameUnits(previous); }
    }

    // The size the game is drawing at: [width, height].
    public static int[] GetDrawingSize(IntPtr hWnd) {
        IntPtr previous = EnterGameUnits();
        try {
            RECT c;
            GetClientRect(hWnd, out c);
            return new int[] { c.Right - c.Left, c.Bottom - c.Top };
        } finally { LeaveGameUnits(previous); }
    }

    public static bool IsMinimized(IntPtr hWnd) {
        return IsIconic(hWnd);
    }

    // Out of minimised or maximised, so the window has its real drawing size
    // again. A minimised one comes back without taking the focus.
    public static void RestoreWindow(IntPtr hWnd) {
        if (IsIconic(hWnd)) ShowWindow(hWnd, 4 /* SW_SHOWNOACTIVATE */);
        if (IsZoomed(hWnd)) ShowWindow(hWnd, 9 /* SW_RESTORE */);
    }

    // Puts a game window's visible top-left corner at x, y, with or without its
    // title bar, sized so the drawing area is drawWidth x drawHeight. Callers
    // pass the size the game is already drawing at: a drawing area of any other
    // size would stretch the picture and put every click in the wrong place.
    // Returns the drawing size it ended up with, [width, height].
    public static int[] PlaceGameWindow(IntPtr hWnd, int x, int y, int drawWidth, int drawHeight, bool titleBar) {
        RestoreWindow(hWnd);
        IntPtr previous = EnterGameUnits();
        try {
            uint style = GetStyle(hWnd, GWL_STYLE);
            uint wanted = titleBar ? (style | GameFrameBits) : (style & ~AnyFrameBits);
            if (wanted != style) SetStyle(hWnd, GWL_STYLE, wanted);
            const uint flags = SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED;
            if (titleBar) {
                // The frame is measured once it is on, then the window is sized
                // around the drawing area, with the invisible part of the border
                // outside x, y.
                if (wanted != style) SetWindowPos(hWnd, IntPtr.Zero, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | flags);
                RECT full = MeasureInsets(hWnd);
                RECT seen = SeenPart(full);
                SetWindowPos(hWnd, IntPtr.Zero, x - (full.Left - seen.Left), y - (full.Top - seen.Top),
                    drawWidth + full.Left + full.Right, drawHeight + full.Top + full.Bottom, flags);
            } else {
                SetWindowPos(hWnd, IntPtr.Zero, x, y, drawWidth, drawHeight, flags);
            }
            RECT c;
            GetClientRect(hWnd, out c);
            return new int[] { c.Right - c.Left, c.Bottom - c.Top };
        } finally { LeaveGameUnits(previous); }
    }

    // DeathlyLauncher's own Arrange frames: plain rectangles, in the game's units.
    public static int[] GetBounds(IntPtr hWnd) {
        IntPtr previous = EnterGameUnits();
        try {
            RECT w;
            GetWindowRect(hWnd, out w);
            return new int[] { w.Left, w.Top, w.Right - w.Left, w.Bottom - w.Top };
        } finally { LeaveGameUnits(previous); }
    }

    public static void SetBounds(IntPtr hWnd, int x, int y, int width, int height) {
        IntPtr previous = EnterGameUnits();
        try { SetWindowPos(hWnd, IntPtr.Zero, x, y, width, height, SWP_NOZORDER | SWP_NOACTIVATE); }
        finally { LeaveGameUnits(previous); }
    }

    // To the top of the always-on-top windows, without taking the focus.
    public static void RaiseTopmost(IntPtr hWnd) {
        SetWindowPos(hWnd, new IntPtr(-1) /* HWND_TOPMOST */, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }

    // Every screen: [left, top, width, height, work area left, top, width,
    // height, 1 for the main screen else 0]. The work area leaves out the taskbar.
    public static List<int[]> GetScreens() {
        var screens = new List<int[]>();
        IntPtr previous = EnterGameUnits();
        try {
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (monitor, hdc, rect, data) => {
                var info = new MONITORINFO();
                info.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
                if (GetMonitorInfo(monitor, ref info)) {
                    RECT m = info.rcMonitor, w = info.rcWork;
                    screens.Add(new int[] { m.Left, m.Top, m.Right - m.Left, m.Bottom - m.Top, w.Left, w.Top, w.Right - w.Left, w.Bottom - w.Top, (info.dwFlags & 1) != 0 ? 1 : 0 });
                }
                return true;
            }, IntPtr.Zero);
        } finally { LeaveGameUnits(previous); }
        return screens;
    }

    // The work area of the screen a rectangle is on, or of the nearest screen
    // when it is on none (one was unplugged): [x, y, width, height, 1 if the
    // rectangle is on a screen else 0].
    public static int[] GetWorkAreaFor(int x, int y, int width, int height) {
        RECT r = new RECT();
        r.Left = x; r.Top = y; r.Right = x + width; r.Bottom = y + height;
        IntPtr previous = EnterGameUnits();
        try {
            bool onScreen = MonitorFromRect(ref r, 0 /* MONITOR_DEFAULTTONULL */) != IntPtr.Zero;
            var info = new MONITORINFO();
            info.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
            GetMonitorInfo(MonitorFromRect(ref r, 2 /* MONITOR_DEFAULTTONEAREST */), ref info);
            RECT w = info.rcWork;
            return new int[] { w.Left, w.Top, w.Right - w.Left, w.Bottom - w.Top, onScreen ? 1 : 0 };
        } finally { LeaveGameUnits(previous); }
    }
}

// Snapping for the Arrange frames: while one is dragged or resized, an edge
// that comes within a few pixels of a screen's edge or another frame's edge
// jumps onto it, and no frame gets smaller than the game can draw. It is a WPF
// hook on DeathlyLauncher's own frames, never on a game window, and works in
// the frame's own pixels, the units Windows hands it the rectangle in.
public static class ArrangeSnap {
    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }

    private delegate bool MonitorEnumProc(IntPtr monitor, IntPtr hdc, IntPtr rect, IntPtr data);

    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc callback, IntPtr data);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr hWnd);

    private const int Reach = 10;
    private const int WM_SIZING = 0x0214, WM_MOVING = 0x0216;
    // Frame -> smallest width and height, in the game's units.
    private static readonly Dictionary<IntPtr, int[]> frames = new Dictionary<IntPtr, int[]>();

    public static void SetFrame(IntPtr hWnd, int minWidth, int minHeight) { frames[hWnd] = new int[] { minWidth, minHeight }; }
    public static void Clear() { frames.Clear(); }

    // Signature of System.Windows.Interop.HwndSourceHook.
    public static IntPtr Hook(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled) {
        if (msg != WM_SIZING && msg != WM_MOVING) return IntPtr.Zero;
        int[] min;
        if (!frames.TryGetValue(hWnd, out min)) return IntPtr.Zero;
        RECT r = (RECT)Marshal.PtrToStructure(lParam, typeof(RECT));
        var xs = new List<int>();
        var ys = new List<int>();
        CollectEdges(hWnd, xs, ys);
        if (msg == WM_MOVING) {
            int dx = Pull(xs, r.Left, r.Right), dy = Pull(ys, r.Top, r.Bottom);
            r.Left += dx; r.Right += dx; r.Top += dy; r.Bottom += dy;
        } else {
            int edge = wParam.ToInt32();
            bool left = edge == 1 || edge == 4 || edge == 7, right = edge == 2 || edge == 5 || edge == 8;
            bool top = edge == 3 || edge == 4 || edge == 5, bottom = edge == 6 || edge == 7 || edge == 8;
            if (left) r.Left += Pull(xs, r.Left, r.Left);
            if (right) r.Right += Pull(xs, r.Right, r.Right);
            if (top) r.Top += Pull(ys, r.Top, r.Top);
            if (bottom) r.Bottom += Pull(ys, r.Bottom, r.Bottom);
            double scale = Scale(hWnd);
            int minWidth = (int)Math.Ceiling(min[0] * scale), minHeight = (int)Math.Ceiling(min[1] * scale);
            if (r.Right - r.Left < minWidth) { if (left) r.Left = r.Right - minWidth; else r.Right = r.Left + minWidth; }
            if (r.Bottom - r.Top < minHeight) { if (top) r.Top = r.Bottom - minHeight; else r.Bottom = r.Top + minHeight; }
        }
        Marshal.StructureToPtr(r, lParam, false);
        return IntPtr.Zero;
    }

    // The frame's pixels per game unit: its DPI over 96. Windows before 10
    // (1607) have no per-window DPI, and there the two are the same.
    private static double Scale(IntPtr hWnd) {
        try {
            uint dpi = GetDpiForWindow(hWnd);
            return dpi > 0 ? dpi / 96.0 : 1.0;
        } catch (EntryPointNotFoundException) {
            return 1.0;
        }
    }

    private static void CollectEdges(IntPtr self, List<int> xs, List<int> ys) {
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (monitor, hdc, rect, data) => {
            var info = new MONITORINFO();
            info.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
            if (GetMonitorInfo(monitor, ref info)) {
                xs.Add(info.rcMonitor.Left); xs.Add(info.rcMonitor.Right); xs.Add(info.rcWork.Left); xs.Add(info.rcWork.Right);
                ys.Add(info.rcMonitor.Top); ys.Add(info.rcMonitor.Bottom); ys.Add(info.rcWork.Top); ys.Add(info.rcWork.Bottom);
            }
            return true;
        }, IntPtr.Zero);
        foreach (IntPtr other in frames.Keys) {
            RECT o;
            if (other == self || !IsWindowVisible(other) || !GetWindowRect(other, out o)) continue;
            xs.Add(o.Left); xs.Add(o.Right);
            ys.Add(o.Top); ys.Add(o.Bottom);
        }
    }

    // How far to move so the nearer of two edges lands on a target within reach.
    private static int Pull(List<int> targets, int a, int b) {
        int best = 0, bestDistance = Reach + 1;
        foreach (int t in targets) {
            if (Math.Abs(t - a) < bestDistance) { bestDistance = Math.Abs(t - a); best = t - a; }
            if (Math.Abs(t - b) < bestDistance) { bestDistance = Math.Abs(t - b); best = t - b; }
        }
        return best;
    }
}
"@

# DeathlyLauncher.exe reads PowerShell's error output to the end, so it waits
# until nothing holds that pipe open. A game started with UseShellExecute off
# (the Steam quick start, which needs its own environment) inherited the pipe:
# the game's Steam library wrote into it ("Setting breakpad minidump AppID"),
# and DeathlyLauncher.exe could not exit - nor be replaced by an update - until
# every such game had closed. Making the handles non-inheritable once, here,
# covers every game started later. PowerShell itself still writes to them.
try {
    [WizWindowHelper]::StopStdHandleInheritance() | Out-Null
} catch {
    # Any error: this is a tidy-up, never a reason not to start.
    Write-LogEvent -Level DEBUG -Source 'Startup' -Message "Could not stop games inheriting this launcher's error output." -ErrorRecord $_
}

# Give the GUI its own taskbar group before WPF creates any windows. Otherwise
# Windows can show the PowerShell host's icon instead of the launcher's logo.
try {
    [WizWindowHelper]::SetCurrentProcessExplicitAppUserModelID('Deathly.DeathlyLauncher')
} catch {
    Write-LogEvent -Level WARN -Source 'Startup' -Message 'Could not set the launcher taskbar identity.' -ErrorRecord $_
}

# ---------- Theme ----------
# "Deathly gold": the colours and control styles shared by the main window and
# every dialog. A XAML document gets them wherever it says __THEME__. Icons are
# glyphs from Segoe Fluent Icons (Windows 11), with Segoe MDL2 Assets (Windows
# 10) as the fallback, so they need no image files.
$ThemeResources = @'
        <SolidColorBrush x:Key="WindowBgBrush" Color="#1B1D1A"/>
        <SolidColorBrush x:Key="SurfaceBrush" Color="#242723"/>
        <SolidColorBrush x:Key="CardBrush" Color="#242723"/>
        <SolidColorBrush x:Key="ControlBrush" Color="#242723"/>
        <SolidColorBrush x:Key="ControlHoverBrush" Color="#2C302A"/>
        <SolidColorBrush x:Key="SurfaceHoverBrush" Color="#2C302A"/>
        <SolidColorBrush x:Key="LineBrush" Color="#353A33"/>
        <SolidColorBrush x:Key="InputBorderBrush" Color="#747C6C"/>
        <SolidColorBrush x:Key="LineStrongBrush" Color="#4A5046"/>
        <SolidColorBrush x:Key="TextBrush" Color="#ECEBDF"/>
        <SolidColorBrush x:Key="MutedBrush" Color="#9A9C8E"/>
        <SolidColorBrush x:Key="AccentBrush" Color="#C9A04F"/>
        <SolidColorBrush x:Key="AccentHoverBrush" Color="#D8B062"/>
        <SolidColorBrush x:Key="OnAccentBrush" Color="#1B1D1A"/>
        <SolidColorBrush x:Key="DangerBrush" Color="#D9665B"/>
        <SolidColorBrush x:Key="DangerHoverBrush" Color="#E27A70"/>
        <FontFamily x:Key="IconFont">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>
        <FontFamily x:Key="MonoFont">Cascadia Mono, Consolas</FontFamily>

        <Style x:Key="BaseButton" TargetType="Button">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Background" Value="{DynamicResource ControlBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource LineStrongBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,8"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" SnapsToDevicePixels="True">
                            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center" Margin="{TemplateBinding Padding}" RecognizesAccessKey="False"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource TextBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="{DynamicResource ControlHoverBrush}"/>
                    <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="PrimaryButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="{DynamicResource AccentHoverBrush}"/>
                    <Setter Property="BorderBrush" Value="{DynamicResource AccentHoverBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="{StaticResource DangerBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource DangerBrush}"/>
            <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="{StaticResource DangerHoverBrush}"/>
                    <Setter Property="BorderBrush" Value="{StaticResource DangerHoverBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="GhostButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
            <Setter Property="Padding" Value="10,5"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="{DynamicResource ControlHoverBrush}"/>
                    <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="IconButton" TargetType="Button" BasedOn="{StaticResource BaseButton}">
            <Setter Property="Width" Value="34"/>
            <Setter Property="Height" Value="34"/>
            <Setter Property="Padding" Value="0"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
            <Setter Property="FontFamily" Value="{StaticResource IconFont}"/>
            <Setter Property="FontSize" Value="14"/>
            <Style.Triggers>
                <!-- Only the glyph lights up. A filled box behind a small icon
                     sits badly over a background picture, and the close button
                     still overrides this with its own red fill. -->
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="DangerIconButton" TargetType="Button" BasedOn="{StaticResource IconButton}">
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Foreground" Value="{StaticResource DangerBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="CloseButton" TargetType="Button" BasedOn="{StaticResource IconButton}">
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="{StaticResource DangerBrush}"/>
                    <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Draw outside the selection fill so checked and mixed choices keep their focus cue. -->
        <Style x:Key="ChoiceFocus" TargetType="Control">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Control">
                        <Border Margin="-2" BorderThickness="2" CornerRadius="7" BorderBrush="{StaticResource TextBrush}"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ThemedTextBox" TargetType="TextBox">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Background" Value="{StaticResource WindowBgBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource InputBorderBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="Margin" Value="0,0,0,12"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="CaretBrush" Value="{StaticResource TextBrush}"/>
            <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" SnapsToDevicePixels="True">
                            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsReadOnly" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceBrush}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="ThemedPasswordBox" TargetType="PasswordBox">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Background" Value="{StaticResource WindowBgBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource InputBorderBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="Margin" Value="0,0,0,12"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="CaretBrush" Value="{StaticResource TextBrush}"/>
            <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="PasswordBox">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" SnapsToDevicePixels="True">
                            <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="LogTextBox" TargetType="TextBox">
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="IsReadOnly" Value="True"/>
            <Setter Property="TextWrapping" Value="Wrap"/>
            <Setter Property="FontFamily" Value="{StaticResource MonoFont}"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="16,10"/>
            <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Disabled" VerticalScrollBarVisibility="Auto"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ThemedCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource ChoiceFocus}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" Background="Transparent">
                            <Border x:Name="Box" Width="20" Height="20" CornerRadius="5" BorderThickness="1.5" BorderBrush="{StaticResource InputBorderBrush}" Background="{StaticResource WindowBgBrush}" VerticalAlignment="Center">
                                <TextBlock x:Name="Mark" Text="&#xE73E;" FontFamily="{StaticResource IconFont}" FontSize="12" Foreground="{DynamicResource OnAccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter x:Name="ContentHost" Margin="10,0,0,0" VerticalAlignment="Center" RecognizesAccessKey="False"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="HasContent" Value="False">
                                <Setter TargetName="ContentHost" Property="Margin" Value="0"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                                <Setter TargetName="Mark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="{x:Null}">
                                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
                                <Setter TargetName="Mark" Property="Text" Value="&#xE738;"/>
                                <Setter TargetName="Mark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="CheckBox" BasedOn="{StaticResource ThemedCheckBox}"/>

        <!-- Radio buttons are segmented "pills" inside a SegmentGroup border. -->
        <Style TargetType="RadioButton">
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Padding" Value="14,6"/>
            <Setter Property="Margin" Value="0,0,2,0"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{StaticResource ChoiceFocus}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <Border x:Name="Pill" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="False"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
                                <Setter TargetName="Pill" Property="Background" Value="{StaticResource SurfaceHoverBrush}"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Pill" Property="Background" Value="{DynamicResource AccentBrush}"/>
                                <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="SegmentGroup" TargetType="Border">
            <Setter Property="Background" Value="{StaticResource WindowBgBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource LineBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="9"/>
            <Setter Property="Padding" Value="3"/>
            <Setter Property="Margin" Value="0,0,0,12"/>
            <Setter Property="HorizontalAlignment" Value="Left"/>
        </Style>

        <Style TargetType="Label">
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
            <Setter Property="Padding" Value="0,0,0,5"/>
            <Setter Property="FontSize" Value="12"/>
        </Style>
        <Style TargetType="ToolTip">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToolTip">
                        <Border Background="#2C302A" BorderBrush="#4A5046" BorderThickness="1" CornerRadius="6" Padding="9,5">
                            <ContentPresenter/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ScrollBar">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Width" Value="10"/>
            <Setter Property="MinWidth" Value="10"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Track x:Name="PART_Track" Orientation="Vertical" IsDirectionReversed="True" Focusable="False">
                            <Track.Thumb>
                                <Thumb>
                                    <Thumb.Template>
                                        <ControlTemplate TargetType="Thumb">
                                            <Border Background="#4A5046" CornerRadius="3" Margin="3,2"/>
                                        </ControlTemplate>
                                    </Thumb.Template>
                                </Thumb>
                            </Track.Thumb>
                        </Track>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="10"/>
                    <Setter Property="MinHeight" Value="10"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Track x:Name="PART_Track" Orientation="Horizontal" Focusable="False">
                                    <Track.Thumb>
                                        <Thumb>
                                            <Thumb.Template>
                                                <ControlTemplate TargetType="Thumb">
                                                    <Border Background="#4A5046" CornerRadius="3" Margin="2,3"/>
                                                </ControlTemplate>
                                            </Thumb.Template>
                                        </Thumb>
                                    </Track.Thumb>
                                </Track>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="Card" TargetType="Border">
            <Setter Property="Background" Value="{DynamicResource CardBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource LineBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="12"/>
        </Style>
        <Style x:Key="AccountRow" TargetType="Border">
            <!-- Transparent rather than unset, so the whole row is still
                 hit-testable and hovering anywhere on it counts. There is
                 deliberately no background on hover: a grey bar fights a
                 background picture, so the account name lights up instead. -->
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="CornerRadius" Value="8"/>
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="Margin" Value="0,0,0,2"/>
            <Setter Property="Cursor" Value="Hand"/>
        </Style>
        <Style x:Key="AccountName" TargetType="TextBlock">
            <Setter Property="FontSize" Value="14"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding IsMouseOver, RelativeSource={RelativeSource AncestorType={x:Type Border}}}" Value="True">
                    <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="AccountUser" TargetType="TextBlock">
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Foreground" Value="{DynamicResource MutedBrush}"/>
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Style.Triggers>
                <DataTrigger Binding="{Binding IsMouseOver, RelativeSource={RelativeSource AncestorType={x:Type Border}}}" Value="True">
                    <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
                </DataTrigger>
            </Style.Triggers>
        </Style>
        <Style x:Key="Badge" TargetType="Border">
            <Setter Property="Background" Value="{StaticResource WindowBgBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource LineBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="6"/>
            <Setter Property="Padding" Value="7,2"/>
            <Setter Property="Margin" Value="6,0,0,0"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>
        <Style x:Key="AccentBadge" TargetType="Border" BasedOn="{StaticResource Badge}">
            <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
        </Style>
        <Style x:Key="BadgeText" TargetType="TextBlock">
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Foreground" Value="{StaticResource MutedBrush}"/>
        </Style>
        <Style x:Key="AccentBadgeText" TargetType="TextBlock" BasedOn="{StaticResource BadgeText}">
            <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
        </Style>
        <Style x:Key="DangerBadge" TargetType="Border" BasedOn="{StaticResource Badge}">
            <Setter Property="BorderBrush" Value="{StaticResource DangerBrush}"/>
        </Style>
        <Style x:Key="DangerBadgeText" TargetType="TextBlock" BasedOn="{StaticResource BadgeText}">
            <Setter Property="Foreground" Value="{StaticResource DangerBrush}"/>
        </Style>

        <!-- The small number showing a ticked account's place in the launch order. -->
        <Style x:Key="OrderBadge" TargetType="Border">
            <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
            <Setter Property="CornerRadius" Value="9"/>
            <Setter Property="Width" Value="18"/>
            <Setter Property="Height" Value="18"/>
            <Setter Property="Margin" Value="8,0,0,0"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>
        <Style x:Key="OrderBadgeText" TargetType="TextBlock">
            <Setter Property="FontSize" Value="10"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Foreground" Value="{DynamicResource OnAccentBrush}"/>
            <Setter Property="HorizontalAlignment" Value="Center"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>

        <Style TargetType="ContextMenu">
            <Setter Property="Background" Value="{StaticResource SurfaceBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource LineStrongBrush}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="4"/>
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ContextMenu">
                        <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <StackPanel IsItemsHost="True"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="MenuItem">
            <Setter Property="Foreground" Value="{StaticResource TextBrush}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Padding" Value="12,7"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="MenuItem">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter ContentSource="Header" VerticalAlignment="Center" RecognizesAccessKey="False"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{StaticResource SurfaceHoverBrush}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DangerMenuItem" TargetType="MenuItem" BasedOn="{StaticResource {x:Type MenuItem}}">
            <Setter Property="Foreground" Value="{StaticResource DangerBrush}"/>
        </Style>
        <Style TargetType="Separator">
            <Setter Property="Background" Value="{StaticResource LineBrush}"/>
            <Setter Property="Margin" Value="6,4"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Separator">
                        <Border Background="{TemplateBinding Background}" Height="1"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
'@

# ---------- Launcher updates ----------
# DeathlyLauncher keeps itself current from its GitHub releases page. Once a
# day, at start-up, the installed copy asks GitHub for the latest release. If
# its tag is a higher version than $LauncherVersion, an Update button appears in
# the header; clicking it downloads that release's setup file, checks it, and
# runs it with /update, which installs over this copy and starts it again.
#
# Releasing is therefore: Build-Setup.ps1 -Version 1.0.1, then a GitHub release
# tagged v1.0.1 with dist\DeathlyLauncher-Setup.exe attached. Nothing else.
#
# What is checked before the downloaded file is run:
#   - it came from this repository's own release downloads, over HTTPS, whatever
#     address the answer from GitHub named;
#   - its size and SHA-256 are the ones GitHub recorded when it was uploaded.
# That stops a damaged or swapped download. It does not stop someone who can
# publish releases on that GitHub account, which is why the account needs
# two-factor sign-in.
#
# Only the installed copy updates itself. A copy run from anywhere else (an
# unzipped folder, the source folder) is left alone: the setup file would
# update the installed copy, not the one that asked.

$LauncherUpdateRepository     = 'YurrAWizaard/DeathlyLauncher'
$LauncherUpdateApiUrl         = "https://api.github.com/repos/$LauncherUpdateRepository/releases/latest"
$LauncherUpdateDownloadPrefix = "https://github.com/$LauncherUpdateRepository/releases/download/"
$LauncherUpdatePageUrl        = "https://github.com/$LauncherUpdateRepository/releases/latest"
$LauncherUpdateAssetName      = 'DeathlyLauncher-Setup.exe'
$LauncherUpdateUserAgent      = 'DeathlyLauncher'
$LauncherInstallDir           = Join-Path $env:LOCALAPPDATA 'Programs\DeathlyLauncher'
$LauncherUpdateStatePath      = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\update.json'
$LauncherUpdateDownloadDir    = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\Update'
$LauncherUpdateMaxAgeHours    = 24
$LauncherUpdateCheckSeconds   = 5
$LauncherUpdateDownloadSeconds = 180

# '1.2.3' or 'v1.2.3' as a [version], or $null for anything else. Padded to
# four parts, because [version]'1.0' counts as lower than [version]'1.0.0'.
function ConvertTo-LauncherVersion([string]$text) {
    $clean = "$text".Trim() -replace '^[vV]', ''
    if ($clean -notmatch '^\d{1,9}(\.\d{1,9}){0,3}$') { return $null }
    $parts = @($clean.Split('.'))
    while ($parts.Count -lt 4) { $parts += '0' }
    return [version]($parts -join '.')
}

function Test-InstalledCopy {
    $here = [IO.Path]::GetFullPath($ScriptDir).TrimEnd('\')
    $installed = [IO.Path]::GetFullPath($LauncherInstallDir).TrimEnd('\')
    return [string]::Equals($here, $installed, [StringComparison]::OrdinalIgnoreCase)
}

# What the last check found, or $null: { CheckedAt, Tag, Url, Digest, Size,
# Attempted }. Tag is empty when there was no release to offer.
function Get-LauncherUpdateState {
    if (-not (Test-Path -LiteralPath $LauncherUpdateStatePath)) { return $null }
    try {
        return Get-Content -LiteralPath $LauncherUpdateStatePath -Raw | ConvertFrom-Json
    } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.ArgumentException] {
        # ArgumentException: not JSON. Either way the next check starts afresh.
        Write-Log -Level DEBUG -Source 'Get-LauncherUpdateState' -ErrorRecord $_ 'The saved update check could not be read, so GitHub is asked again.'
        return $null
    }
}

function Save-LauncherUpdateState($state) {
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $LauncherUpdateStatePath -Parent) | Out-Null
        Set-Content -LiteralPath $LauncherUpdateStatePath -Value ($state | ConvertTo-Json) -Encoding UTF8
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        Write-Log -Level DEBUG -Source 'Save-LauncherUpdateState' -ErrorRecord $_ 'The update check could not be saved, so GitHub is asked again at the next start.'
    }
}

# One GET, waited on with Wait-Responsive so the window stays alive. An answer
# is returned whatever its status, as @{ Status; Body }; no answer throws.
function Get-GitHubText([string]$url) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $client = New-Object System.Net.WebClient
    try {
        $client.Encoding = [Text.Encoding]::UTF8
        # GitHub refuses requests that do not say what is calling.
        $client.Headers['User-Agent'] = $LauncherUpdateUserAgent
        $client.Headers['Accept'] = 'application/vnd.github+json'
        $task = $client.DownloadStringTaskAsync($url)
        $deadline = (Get-Date).AddSeconds($LauncherUpdateCheckSeconds)
        while (-not $task.IsCompleted -and (Get-Date) -lt $deadline) { Wait-Responsive 100 }
        if (-not $task.IsCompleted) {
            $client.CancelAsync()
            throw "GitHub did not answer within $LauncherUpdateCheckSeconds seconds."
        }
        if ($task.IsFaulted) {
            $failure = $task.Exception.GetBaseException()
            if ($failure -is [System.Net.WebException] -and $failure.Response) {
                return @{ Status = [int]$failure.Response.StatusCode; Body = '' }
            }
            throw $failure
        }
        return @{ Status = 200; Body = $task.Result }
    } finally {
        $client.Dispose()
    }
}

# The latest release as { Tag, Url, Digest, Size }, with an empty Tag when
# there is nothing to offer: no release yet, or one without the setup file.
# Throws when GitHub could not be asked at all.
function Get-LatestLauncherRelease {
    $nothing = [pscustomobject]@{ Tag = ''; Url = ''; Digest = ''; Size = 0 }
    $answer = Get-GitHubText $LauncherUpdateApiUrl
    # 404 is GitHub's answer for a repository with no published release.
    if ($answer.Status -eq 404) { return $nothing }
    if ($answer.Status -ne 200) { throw "GitHub answered $($answer.Status) to the update check." }
    $release = $answer.Body | ConvertFrom-Json
    $asset = @($release.assets | Where-Object { $_.name -eq $LauncherUpdateAssetName })[0]
    if (-not $release.tag_name -or -not $asset) {
        Write-Log -Level WARN -Source 'Get-LatestLauncherRelease' -Context @{ tag = [string]$release.tag_name; wanted = $LauncherUpdateAssetName } "The latest release on GitHub has no $LauncherUpdateAssetName attached, so there is nothing to update to."
        return $nothing
    }
    return [pscustomobject]@{
        Tag = [string]$release.tag_name; Url = [string]$asset.browser_download_url
        Digest = [string]$asset.digest; Size = [long]$asset.size
    }
}

# The release to offer, or $null when this copy is current, is not the installed
# copy, or GitHub could not be asked. Asks GitHub at most once a day; in between
# the last answer is used, so the button is still there at the next start.
function Get-LauncherUpdate {
    if (-not (Test-InstalledCopy)) {
        Write-Log -Level DEBUG -Source 'Get-LauncherUpdate' -Context @{ installDir = $ScriptDir } 'This is not the installed copy, so it does not look for updates.'
        return $null
    }
    $current = ConvertTo-LauncherVersion $LauncherVersion
    if (-not $current) {
        Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ version = $LauncherVersion } 'This copy has no usable version number, so it cannot tell whether a release is newer.'
        return $null
    }

    $state = Get-LauncherUpdateState
    $fresh = $false
    if ($state -and $state.CheckedAt) {
        $checkedAt = [datetime]::MinValue
        if ([datetime]::TryParse([string]$state.CheckedAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$checkedAt)) {
            $fresh = $checkedAt.ToUniversalTime().AddHours($LauncherUpdateMaxAgeHours) -gt (Get-Date).ToUniversalTime()
        }
    }
    if ($fresh) {
        $release = [pscustomobject]@{ Tag = [string]$state.Tag; Url = [string]$state.Url; Digest = [string]$state.Digest; Size = [long]$state.Size }
    } else {
        try {
            $release = Get-LatestLauncherRelease
        } catch {
            # Deliberately any error, like the events fetch: offline, GitHub down
            # or rate-limited. Nothing is saved, so the next start asks again.
            Write-Log -Level DEBUG -Source 'Get-LauncherUpdate' -ErrorRecord $_ -Context @{ url = $LauncherUpdateApiUrl } 'Could not check GitHub for a new version this time.'
            return $null
        }
        Save-LauncherUpdateState ([pscustomobject]@{
            CheckedAt = (Get-Date).ToUniversalTime().ToString('o')
            Tag = $release.Tag; Url = $release.Url; Digest = $release.Digest; Size = $release.Size
            Attempted = if ($state) { [string]$state.Attempted } else { '' }
        })
    }

    if (-not $release.Tag) { return $null }
    $latest = ConvertTo-LauncherVersion $release.Tag
    if (-not $latest) {
        Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ tag = $release.Tag } "The latest release on GitHub is tagged '$($release.Tag)', which is not a version number like v1.0.1, so it is ignored."
        return $null
    }
    if ($latest -le $current) { return $null }
    if ($state -and [string]$state.Attempted -eq $release.Tag) {
        # The update ran and this copy is still older: either the install failed
        # (the setup file said so), or the release was built without -Version.
        Write-Log -Level WARN -Source 'Get-LauncherUpdate' -Context @{ version = $LauncherVersion; tag = $release.Tag } "The update to $($release.Tag) was run, but this is still version $LauncherVersion. You can try again, or install it yourself from $LauncherUpdatePageUrl"
    }
    return $release
}

# Downloads a release's setup file and returns its path - but only after it has
# passed every check in the notes at the top of this section. Throws otherwise,
# and never leaves a file that failed a check behind.
function Save-LauncherUpdateFile($release) {
    $url = [string]$release.Url
    if (-not $url.StartsWith($LauncherUpdateDownloadPrefix, [StringComparison]::Ordinal) -or
        -not $url.EndsWith("/$LauncherUpdateAssetName", [StringComparison]::Ordinal)) {
        throw "The download address is not this launcher's own release page: $url"
    }
    if ([string]$release.Digest -notmatch '^sha256:([0-9a-fA-F]{64})$') {
        throw 'GitHub gave no SHA-256 for the setup file, so it cannot be checked.'
    }
    $expected = $Matches[1].ToLower()

    New-Item -ItemType Directory -Force -Path $LauncherUpdateDownloadDir | Out-Null
    $file = Join-Path $LauncherUpdateDownloadDir $LauncherUpdateAssetName
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -Confirm:$false }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $client = New-Object System.Net.WebClient
    try {
        $client.Headers['User-Agent'] = $LauncherUpdateUserAgent
        $task = $client.DownloadFileTaskAsync($url, $file)
        $deadline = (Get-Date).AddSeconds($LauncherUpdateDownloadSeconds)
        while (-not $task.IsCompleted -and (Get-Date) -lt $deadline) { Wait-Responsive 100 }
        if (-not $task.IsCompleted) {
            $client.CancelAsync()
            throw "The download did not finish within $LauncherUpdateDownloadSeconds seconds."
        }
        if ($task.IsFaulted) { throw $task.Exception.GetBaseException() }
    } finally {
        $client.Dispose()
    }

    $size = (Get-Item -LiteralPath $file).Length
    $actual = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLower()
    if ($size -ne [long]$release.Size -or $actual -ne $expected) {
        Remove-Item -LiteralPath $file -Force -Confirm:$false
        throw "The downloaded setup file is not the one GitHub has (size $size, expected $($release.Size); SHA-256 $actual, expected $expected)."
    }
    return $file
}

# Records that the update to a tag was started, for the "still older" warning.
function Set-LauncherUpdateAttempted([string]$tag) {
    $state = Get-LauncherUpdateState
    if (-not $state) { return }
    $state | Add-Member -NotePropertyName Attempted -NotePropertyValue $tag -Force
    Save-LauncherUpdateState $state
}

# ---------- Deathly Gold membership ----------
# Deathly Gold is for members of the guild's Discord. The player signs in with
# Discord in their own browser, and the launcher asks Discord one question: is
# this account in the Deathly Wizards server?
#
# The sign-in is OAuth2 "authorization code with PKCE", the flow Discord gives
# to apps that cannot keep a secret - this launcher ships as readable source,
# so it has none. That needs a Discord application with "Public Client" switched
# on and $DiscordRedirectUri in its redirect list (see the README). The client
# ID is not a secret: it is in the sign-in address every player opens.
#
# What is kept is the refresh token, DPAPI-encrypted like the game passwords, so
# membership can be checked again every $GoldRecheckDays days without another
# sign-in. A player who has left the server is locked again; a player who is
# only offline is not.
#
# This is a courtesy lock, not a licence check: anyone who edits this file can
# take it out.

$DiscordClientId     = '1570876492827594873'
$DiscordGuildId      = '1308128592432988222'
$DiscordScope        = 'guilds.members.read'
$DiscordRedirectPort = 47813
$DiscordRedirectPath = '/deathly-gold'
$DiscordRedirectUri  = "http://localhost:$DiscordRedirectPort$DiscordRedirectPath"
$DiscordAuthorizeUrl = 'https://discord.com/oauth2/authorize'
$DiscordTokenUrl     = 'https://discord.com/api/oauth2/token'
$DiscordApiUrl       = 'https://discord.com/api/v10'
# Discord turns away requests that do not say what is calling.
$DiscordUserAgent    = 'DeathlyLauncher (https://discord.gg/deathlywizards, 1.0)'
$DiscordRequestTimeoutSeconds = 15
# How long the player has to approve in the browser before the launcher gives up.
$GoldSignInTimeoutSeconds     = 180
$GoldRecheckDays              = 7
$GoldStatePath                = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\gold.json'

# The saved sign-in, or $null when there is none this Windows user can read. A
# gold.json copied from someone else does not decrypt, so it does not unlock.
function Get-GoldState {
    if (-not (Test-Path -LiteralPath $GoldStatePath)) { return $null }
    try {
        $saved = Get-Content -LiteralPath $GoldStatePath -Raw | ConvertFrom-Json
        $token = Unprotect-PasswordText ([string]$saved.RefreshToken)
        if (-not $token) { return $null }
        $checkedAt = [datetime]::Parse([string]$saved.CheckedAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
        return [pscustomobject]@{ RefreshToken = $token; CheckedAt = $checkedAt.ToUniversalTime() }
    } catch {
        # Deliberately any error: this is read before the first window is built,
        # and a damaged file must mean "locked", never a launcher that won't start.
        Write-LogEvent -Level WARN -Source 'Get-GoldState' -Message 'The saved Deathly Gold sign-in could not be read, so Deathly Gold is locked until you sign in again.' -ErrorRecord $_
        return $null
    }
}

function Save-GoldState([string]$refreshToken, [datetime]$checkedAt) {
    $saved = [pscustomobject]@{
        RefreshToken = Protect-PasswordText $refreshToken
        CheckedAt    = $checkedAt.ToUniversalTime().ToString('o')
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $GoldStatePath -Parent) | Out-Null
    Set-Content -LiteralPath $GoldStatePath -Value ($saved | ConvertTo-Json) -Encoding UTF8
}

function Clear-GoldState {
    if (Test-Path -LiteralPath $GoldStatePath) { Remove-Item -LiteralPath $GoldStatePath -Force -Confirm:$false }
}

function Test-GoldUnlocked {
    if (-not $DiscordClientId) { return $false }
    return $null -ne (Get-GoldState)
}

function ConvertTo-Base64Url([byte[]]$bytes) {
    return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function New-RandomToken([int]$byteCount) {
    $bytes = New-Object byte[] $byteCount
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $random.GetBytes($bytes) } finally { $random.Dispose() }
    return ConvertTo-Base64Url $bytes
}

# One request to Discord, waited on with Wait-Responsive so the window stays
# alive (see Update-EventsCache). An answer Discord gave is returned whatever
# its status, as @{ Status; Body }; only "no answer at all" throws.
function Invoke-DiscordRequest([string]$url, $form = $null, [string]$bearer = $null) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $client = New-Object System.Net.WebClient
    try {
        $client.Encoding = [Text.Encoding]::UTF8
        $client.Headers['User-Agent'] = $DiscordUserAgent
        if ($bearer) { $client.Headers['Authorization'] = "Bearer $bearer" }
        if ($form) {
            # The token address accepts a form only, never JSON.
            $client.Headers['Content-Type'] = 'application/x-www-form-urlencoded'
            $pairs = foreach ($key in $form.Keys) { [Uri]::EscapeDataString($key) + '=' + [Uri]::EscapeDataString([string]$form[$key]) }
            $task = $client.UploadStringTaskAsync($url, ($pairs -join '&'))
        } else {
            $task = $client.DownloadStringTaskAsync($url)
        }
        $deadline = (Get-Date).AddSeconds($DiscordRequestTimeoutSeconds)
        while (-not $task.IsCompleted -and (Get-Date) -lt $deadline) { Wait-Responsive 100 }
        if (-not $task.IsCompleted) {
            $client.CancelAsync()
            throw "Discord did not answer within $DiscordRequestTimeoutSeconds seconds."
        }
        if ($task.IsFaulted) {
            $failure = $task.Exception.GetBaseException()
            if ($failure -is [System.Net.WebException] -and $failure.Response) {
                $reader = New-Object IO.StreamReader($failure.Response.GetResponseStream())
                try { $body = $reader.ReadToEnd() } finally { $reader.Dispose() }
                return @{ Status = [int]$failure.Response.StatusCode; Body = $body }
            }
            throw $failure
        }
        return @{ Status = 200; Body = $task.Result }
    } finally {
        $client.Dispose()
    }
}

# 'Member' or 'NotMember'. Discord answers 404 for a server the account is not
# in. Anything else (rate limit, outage) says nothing either way, so it throws.
function Get-DiscordMembership([string]$accessToken) {
    $answer = Invoke-DiscordRequest "$DiscordApiUrl/users/@me/guilds/$DiscordGuildId/member" $null $accessToken
    if ($answer.Status -eq 200) { return 'Member' }
    if ($answer.Status -eq 404) { return 'NotMember' }
    throw "Discord answered $($answer.Status) to the membership check."
}

# Opens the player's browser. Its own function so the tests can stand in for it.
function Open-Browser([string]$url) { Start-Process $url }

# The page the browser lands on after Discord, served by the launcher itself.
function Send-BrowserPage($context, [int]$status, [string]$heading, [string]$message) {
    $html = @"
<!doctype html><html><head><meta charset="utf-8"><title>DeathlyLauncher</title>
<style>body{background:#1B1D1A;color:#ECEBDF;font-family:Segoe UI,sans-serif;text-align:center;padding-top:18vh}
h1{color:#C9A04F;font-weight:600}p{color:#A9AB9E}</style></head>
<body><h1>$([System.Security.SecurityElement]::Escape($heading))</h1><p>$([System.Security.SecurityElement]::Escape($message))</p></body></html>
"@
    $bytes = [Text.Encoding]::UTF8.GetBytes($html)
    try {
        $context.Response.StatusCode = $status
        $context.Response.ContentType = 'text/html; charset=utf-8'
        $context.Response.ContentLength64 = $bytes.Length
        $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        $context.Response.Close()
    } catch [System.Net.HttpListenerException], [System.IO.IOException], [System.ObjectDisposedException] {
        # The tab was closed before the page arrived. The sign-in itself is
        # unaffected: the code was already read from the request.
        Write-Log -Level DEBUG -Source 'Send-BrowserPage' -ErrorRecord $_ 'The browser went away before the page was sent.'
    }
}

# Sends the player to Discord and waits for the browser to come back to
# $DiscordRedirectUri with the one-time code. Returns @{ Outcome; Code }, where
# Outcome is Code, Cancelled, TimedOut, Denied or PortBusy. $cancel is a
# hashtable whose Cancelled flag the dialog sets when it is closed.
function Wait-DiscordSignInCode($cancel, [string]$challenge) {
    $nonce = New-RandomToken 16
    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://localhost:$DiscordRedirectPort/")
    try {
        $listener.Start()
    } catch [System.Net.HttpListenerException] {
        Write-Log -Level ERROR -Source 'Wait-DiscordSignInCode' -Context @{ port = $DiscordRedirectPort } -ErrorRecord $_ "Another program is using port $DiscordRedirectPort, which the Discord sign-in needs."
        return @{ Outcome = 'PortBusy' }
    }
    try {
        Open-Browser ($DiscordAuthorizeUrl +
            '?response_type=code' +
            '&client_id=' + [Uri]::EscapeDataString($DiscordClientId) +
            '&scope=' + [Uri]::EscapeDataString($DiscordScope) +
            '&state=' + $nonce +
            '&redirect_uri=' + [Uri]::EscapeDataString($DiscordRedirectUri) +
            '&code_challenge=' + $challenge +
            '&code_challenge_method=S256')

        $deadline = (Get-Date).AddSeconds($GoldSignInTimeoutSeconds)
        while ($true) {
            $pending = $listener.GetContextAsync()
            while (-not $pending.IsCompleted -and -not $cancel.Cancelled -and (Get-Date) -lt $deadline) { Wait-Responsive 100 }
            if ($cancel.Cancelled) { return @{ Outcome = 'Cancelled' } }
            if (-not $pending.IsCompleted) { return @{ Outcome = 'TimedOut' } }
            $context = $pending.GetAwaiter().GetResult()

            # Browsers also ask for /favicon.ico, and anything on this PC can
            # call a local port: only the redirect carrying this sign-in's own
            # state counts, and everything else is turned away.
            $query = $context.Request.QueryString
            if ($context.Request.Url.AbsolutePath -ne $DiscordRedirectPath -or $query['state'] -cne $nonce) {
                Send-BrowserPage $context 404 'Nothing here' 'This address only finishes a DeathlyLauncher sign-in.'
                continue
            }
            if ($query['code']) {
                Send-BrowserPage $context 200 'Signed in' 'Go back to DeathlyLauncher. You can close this tab.'
                return @{ Outcome = 'Code'; Code = $query['code'] }
            }
            Send-BrowserPage $context 200 'Sign-in cancelled' 'Nothing was shared with DeathlyLauncher. You can close this tab.'
            return @{ Outcome = 'Denied' }
        }
    } finally {
        $listener.Close()
    }
}

# The whole sign-in: browser, code, token, membership. Returns the outcome as a
# string - Member, NotMember, Cancelled, TimedOut, Denied, PortBusy, NotSetUp or
# Failed - and saves the sign-in only for Member.
function Invoke-GoldSignIn($cancel) {
    if (-not $DiscordClientId) { return 'NotSetUp' }
    try {
        $verifier = New-RandomToken 48
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $challenge = ConvertTo-Base64Url $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($verifier)) } finally { $sha.Dispose() }

        $signIn = Wait-DiscordSignInCode $cancel $challenge
        if ($signIn.Outcome -ne 'Code') { return $signIn.Outcome }

        $answer = Invoke-DiscordRequest $DiscordTokenUrl ([ordered]@{
            client_id     = $DiscordClientId
            grant_type    = 'authorization_code'
            code          = $signIn.Code
            redirect_uri  = $DiscordRedirectUri
            code_verifier = $verifier
        })
        if ($answer.Status -ne 200) { throw "Discord refused the sign-in (status $($answer.Status)): $($answer.Body)" }
        $tokens = $answer.Body | ConvertFrom-Json
        if (-not $tokens.access_token -or -not $tokens.refresh_token) { throw 'Discord signed in without giving the launcher a token.' }

        $membership = Get-DiscordMembership $tokens.access_token
        if ($membership -eq 'Member') { Save-GoldState $tokens.refresh_token (Get-Date) }
        return $membership
    } catch {
        # Deliberately any error: offline, a proxy, Discord down, an answer in a
        # shape nobody expected. The dialog tells the player; the cause is here.
        Write-Log -Level ERROR -Source 'Invoke-GoldSignIn' -ErrorRecord $_ 'The Discord sign-in for Deathly Gold did not finish.'
        return 'Failed'
    }
}

# Once every $GoldRecheckDays days, at start-up: is the signed-in account still
# in the server? Only a definite "no" locks Deathly Gold again - the account
# has left, or the sign-in was withdrawn in Discord. No answer (offline, Discord
# down) leaves everything as it is and asks again at the next start.
function Update-GoldMembership {
    if (-not $DiscordClientId) { return }
    $saved = Get-GoldState
    if (-not $saved) { return }
    if ($saved.CheckedAt.AddDays($GoldRecheckDays) -gt (Get-Date).ToUniversalTime()) { return }

    try {
        $answer = Invoke-DiscordRequest $DiscordTokenUrl ([ordered]@{
            client_id     = $DiscordClientId
            grant_type    = 'refresh_token'
            refresh_token = $saved.RefreshToken
        })
        if ($answer.Status -eq 400 -or $answer.Status -eq 401) {
            Lock-DeathlyGold 'Deathly Gold is locked: its Discord sign-in is no longer valid. Unlock it again in Settings.' @{ status = $answer.Status }
            return
        }
        if ($answer.Status -ne 200) { throw "Discord answered $($answer.Status) to the sign-in renewal." }
        $tokens = $answer.Body | ConvertFrom-Json
        # Discord replaces the refresh token each time, so the new one is kept
        # straight away - with the old date, in case the next step gets no answer.
        Save-GoldState $tokens.refresh_token $saved.CheckedAt

        if ((Get-DiscordMembership $tokens.access_token) -eq 'NotMember') {
            Lock-DeathlyGold "Deathly Gold is locked: this Discord account is no longer in Deathly Wizards. Rejoin at $DiscordInviteUrl, then unlock it again in Settings." @{ recheckDays = $GoldRecheckDays }
            return
        }
        Save-GoldState $tokens.refresh_token (Get-Date)
        Write-Log -Level DEBUG -Source 'Update-GoldMembership' 'Still in the Discord server, so Deathly Gold stays unlocked.'
    } catch {
        # Deliberately any error, for the same reason as the events fetch.
        Write-Log -Level DEBUG -Source 'Update-GoldMembership' -ErrorRecord $_ 'The Discord membership could not be checked this time. Deathly Gold stays as it is.'
    }
}

# ---------- Deathly Gold ----------
# A personal look, kept in config.json: an accent colour, a background picture
# and a logo picture. The DeathlyLauncher name in the header is never one of
# them - the wordmark always stays.

$DefaultAccentColor = '#C9A04F'

# '#RRGGBB' or 'RRGGBB', any case. Anything else falls back to the gold.
function Get-AccentColor($config) {
    $value = "$($config.AccentColor)".Trim()
    if ($value -match '^#?([0-9A-Fa-f]{6})$') { return '#' + $Matches[1].ToUpper() }
    return $DefaultAccentColor
}

function ConvertFrom-HexColor([string]$hex) {
    $h = $hex.TrimStart('#')
    return @{
        R = [Convert]::ToInt32($h.Substring(0, 2), 16)
        G = [Convert]::ToInt32($h.Substring(2, 2), 16)
        B = [Convert]::ToInt32($h.Substring(4, 2), 16)
    }
}

function ConvertTo-HexColor([int]$r, [int]$g, [int]$b) {
    $clamp = { param($n) [Math]::Max(0, [Math]::Min(255, $n)) }
    return '#{0:X2}{1:X2}{2:X2}' -f (& $clamp $r), (& $clamp $g), (& $clamp $b)
}

# The hover colour is the accent lifted towards white, so whichever colour is
# picked, buttons still react to the mouse.
function Get-AccentHoverColor([string]$accent) {
    $c = ConvertFrom-HexColor $accent
    return ConvertTo-HexColor ($c.R + [int]((255 - $c.R) * 0.18)) ($c.G + [int]((255 - $c.G) * 0.18)) ($c.B + [int]((255 - $c.B) * 0.18))
}

# Text drawn ON the accent (the Launch button): dark on a light colour, light on
# a dark one, so a dark accent does not leave black text on a black button.
function Get-OnAccentColor([string]$accent) {
    $c = ConvertFrom-HexColor $accent
    $luminance = (0.299 * $c.R + 0.587 * $c.G + 0.114 * $c.B) / 255.0
    if ($luminance -ge 0.55) { return '#1B1D1A' }
    return '#F5F4EA'
}

# A picture setting only counts while the file is still there, so a moved or
# deleted picture quietly goes back to the normal look.
function Get-PicturePath($value) {
    $path = "$value".Trim()
    if ($path -and (Test-Path -LiteralPath $path)) { return $path }
    return ''
}

function Get-BackgroundImagePath($config) { return Get-PicturePath $config.BackgroundImage }

function Get-LogoImagePath($config) {
    $custom = Get-PicturePath $config.LogoImage
    if ($custom) { return $custom }
    return $LogoPath
}

# The main window and every dialog are built from $ThemeResources, so swapping
# the three accent colours in it recolours the whole app at once. Matching on
# the key name rather than the old colour keeps this repeatable.
function Set-ThemeAccent([string]$accent) {
    $pairs = @(
        @('AccentBrush', $accent),
        @('AccentHoverBrush', (Get-AccentHoverColor $accent)),
        @('OnAccentBrush', (Get-OnAccentColor $accent))
    )
    foreach ($pair in $pairs) {
        $script:ThemeResources = [regex]::Replace(
            $script:ThemeResources,
            "(x:Key=""$($pair[0])"" Color="")#[0-9A-Fa-f]{6}("")",
            "`${1}$($pair[1])`${2}")
    }
}

# Repaints the running window. XAML freezes the brushes in its resource
# dictionary, so their colour cannot be changed in place; the entries are
# replaced instead. That only reaches the controls because everything referring
# to these three colours uses DynamicResource, which looks them up again when
# they change - a StaticResource would keep the old brush forever.
function Update-AccentBrushes([string]$accent) {
    $colours = @{
        AccentBrush      = $accent
        AccentHoverBrush = Get-AccentHoverColor $accent
        OnAccentBrush    = Get-OnAccentColor $accent
    }
    foreach ($key in @($colours.Keys)) {
        try {
            $brush = New-Object System.Windows.Media.SolidColorBrush(
                [System.Windows.Media.ColorConverter]::ConvertFromString($colours[$key]))
            # Remove + Add, not Resources[$key] = ... : assigning through the
            # indexer stores PowerShell's PSObject wrapper instead of the brush,
            # and WPF then rejects it ("not a valid value for property Stroke")
            # and later fails casting PSObject to Brush. Add() takes the real
            # object, because arguments to a .NET method are unwrapped.
            $window.Resources.Remove($key)
            $window.Resources.Add($key, $brush)
        } catch {
            Write-Log -Level WARN -Context @{ brush = $key; colour = $colours[$key] } -ErrorRecord $_ "Could not recolour '$key', so it keeps its old colour until the next start."
        }
    }
}

# The account list and the activity bar are "cards". With a background picture
# they turn translucent so it shows through them; with no picture they stay
# solid, which is how the launcher looks by default. Menus, dialogs and hover
# highlights keep their own opaque brush, so only these two boxes change.
function Set-SurfaceTranslucency([bool]$hasPicture) {
    $colours = if ($hasPicture) {
        # ControlBrush alpha 00: the fill disappears entirely, so a button over a
        # picture is just its text and its outline (the border is a separate
        # brush and still draws). Hover puts a faint wash back so it still reacts.
        @{ CardBrush = '#99242723'; ControlBrush = '#00242723'; ControlHoverBrush = '#40242723' }
    } else {
        @{ CardBrush = '#FF242723'; ControlBrush = '#FF242723'; ControlHoverBrush = '#FF2C302A' }
    }
    foreach ($key in @($colours.Keys)) {
        try {
            $brush = New-Object System.Windows.Media.SolidColorBrush(
                [System.Windows.Media.ColorConverter]::ConvertFromString($colours[$key]))
            # Remove + Add, for the same reason as the accent brushes: assigning
            # through the indexer stores a PSObject wrapper instead of the brush.
            $window.Resources.Remove($key)
            $window.Resources.Add($key, $brush)
        } catch {
            Write-Log -Level WARN -Context @{ brush = $key; colour = $colours[$key]; hasPicture = $hasPicture } -ErrorRecord $_ "Could not change '$key' for the background picture, so it keeps its previous look."
        }
    }
}

function Set-BackgroundPicture([string]$path) {
    if (-not $BackgroundImage) { return }
    if (-not $path) {
        $BackgroundImage.Source = $null
        $BackgroundImage.Visibility = [System.Windows.Visibility]::Collapsed
        return
    }
    try {
        $image = New-Object System.Windows.Media.Imaging.BitmapImage
        $image.BeginInit()
        $image.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $image.UriSource = New-Object System.Uri($path)
        $image.EndInit()
        $image.Freeze()
        $BackgroundImage.Source = $image
        $BackgroundImage.Visibility = [System.Windows.Visibility]::Visible
    } catch {
        # Deliberately any error: this setting is re-applied at every start, so a
        # picture that fails in some unforeseen way must fall back rather than
        # stop the launcher opening, again and again.
        $BackgroundImage.Source = $null
        $BackgroundImage.Visibility = [System.Windows.Visibility]::Collapsed
        Write-Log -Level WARN -Context @{ picture = $path } -ErrorRecord $_ 'That background picture could not be used, so the normal look is shown instead.'
    }
}

# The look to draw: the saved one while Deathly Gold is unlocked, the normal one
# otherwise. The saved settings stay in config.json either way, so a player who
# rejoins the Discord gets their look back.
function Get-LookConfig {
    if (Test-GoldUnlocked) { return Load-Config }
    return [pscustomobject]@{ AccentColor = ''; BackgroundImage = ''; LogoImage = '' }
}

# Repaints the running launcher with a look, without a restart.
function Set-LauncherLook($look) {
    $accent = Get-AccentColor $look
    Set-ThemeAccent $accent
    Update-AccentBrushes $accent
    Set-BackgroundPicture (Get-BackgroundImagePath $look)
    Set-SurfaceTranslucency ([bool](Get-BackgroundImagePath $look))
    $script:LogoImage = Get-LogoImage (Get-LogoImagePath $look)
    Set-LogoFill $HeaderLogo
    Set-LogoFill $EmptyLogo
}

# Forgets the Discord sign-in and goes back to the normal look.
function Lock-DeathlyGold([string]$message, [hashtable]$context) {
    Clear-GoldState
    Set-LauncherLook (Get-LookConfig)
    Write-Log -Level WARN -Source 'Lock-DeathlyGold' -Context $context $message
}

$MainWindowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DeathlyLauncher" Width="840" Height="620" MinWidth="720" MinHeight="480"
        WindowStyle="None" ResizeMode="CanResize" WindowStartupLocation="CenterScreen"
        Background="#1B1D1A" Foreground="#ECEBDF" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13"
        UseLayoutRounding="True">
    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="60" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>
    <Window.Resources>
__THEME__
    </Window.Resources>

    <Border Name="WindowFrame" BorderBrush="#353A33" BorderThickness="1">
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="60"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <!-- Deathly Gold: the chosen background picture, behind everything.
                 The cards on top stay solid, so the lists remain readable. -->
            <Image Name="BackgroundImage" Grid.Row="0" Grid.RowSpan="3" Stretch="UniformToFill" Opacity="0.45" Visibility="Collapsed" IsHitTestVisible="False"/>

            <!-- Header: logo, title, Discord, settings and window buttons -->
            <Grid Grid.Row="0" Margin="18,0,12,0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Ellipse Name="HeaderLogo" Width="34" Height="34" Stroke="{DynamicResource AccentBrush}" StrokeThickness="1.5"/>
                    <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
                        <TextBlock Text="DeathlyLauncher" FontSize="16" FontWeight="SemiBold" Foreground="{StaticResource TextBrush}"/>
                        <TextBlock Text="Wizard101 &amp; Pirate101" FontSize="11" Foreground="{StaticResource MutedBrush}"/>
                    </StackPanel>
                </StackPanel>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" WindowChrome.IsHitTestVisibleInChrome="True">
                    <!-- Shown only when GitHub has a newer release (see "Launcher updates"). -->
                    <Button Name="UpdateButton" Style="{StaticResource PrimaryButton}" Padding="12,7" Margin="0,0,10,0" Visibility="Collapsed">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Text="&#xE896;" FontFamily="{StaticResource IconFont}" FontSize="13" VerticalAlignment="Center"/>
                            <TextBlock Name="UpdateButtonText" Text="Update" Margin="8,0,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                    </Button>
                    <Button Name="DiscordButton" Style="{StaticResource SecondaryButton}" Padding="12,7" Margin="0,0,10,0">
                        <StackPanel Orientation="Horizontal">
                            <TextBlock Text="&#xE8BD;" FontFamily="{StaticResource IconFont}" FontSize="14" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center"/>
                            <TextBlock Text="Join our Discord" Margin="8,0,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                    </Button>
                    <Button Name="SetupButton" AutomationProperties.Name="Configure client paths" Content="&#xE713;" Style="{StaticResource IconButton}" ToolTip="Configure client paths"/>
                    <Button Name="MinimizeButton" AutomationProperties.Name="Minimize" Content="&#xE921;" Style="{StaticResource IconButton}" FontSize="10" ToolTip="Minimize"/>
                    <Button Name="CloseButton" AutomationProperties.Name="Close" Content="&#xE8BB;" Style="{StaticResource CloseButton}" FontSize="10" ToolTip="Close"/>
                </StackPanel>
            </Grid>

            <!-- Accounts -->
            <Border Grid.Row="1" Style="{StaticResource Card}" Margin="18,2,18,12">
                <Grid>
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <Grid Grid.Row="0" Margin="18,12,12,12">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="Accounts" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Border Style="{StaticResource Badge}" Margin="10,0,0,0">
                                <TextBlock Name="AccountCountText" Text="0" Style="{StaticResource BadgeText}"/>
                            </Border>
                        </StackPanel>
                        <Button Name="AddButton" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Right" Padding="12,7">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE710;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                <TextBlock Text="Add account" Margin="8,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </Grid>

                    <Border Grid.Row="1" BorderBrush="{StaticResource LineBrush}" BorderThickness="0,1,0,0">
                        <Grid>
                            <ScrollViewer Name="AccountScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="8,6">
                                <StackPanel Name="AccountRows"/>
                            </ScrollViewer>
                            <StackPanel Name="EmptyState" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed">
                                <Ellipse Name="EmptyLogo" Width="120" Height="120" Opacity="0.25" HorizontalAlignment="Center"/>
                                <TextBlock Text="No accounts yet" FontSize="15" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,16,0,4"/>
                                <TextBlock Text="Add a Wizard101 or Pirate101 account to get started." Foreground="{StaticResource MutedBrush}" HorizontalAlignment="Center"/>
                                <Button Name="EmptyAddButton" Content="Add account" Style="{StaticResource PrimaryButton}" HorizontalAlignment="Center" Margin="0,16,0,0"/>
                            </StackPanel>
                        </Grid>
                    </Border>

                    <Border Grid.Row="2" BorderBrush="{StaticResource LineBrush}" BorderThickness="0,1,0,0" Padding="18,12,12,12">
                        <Grid>
                            <CheckBox Name="SelectAllBox" Content="Select all" Foreground="{StaticResource MutedBrush}" VerticalAlignment="Center"/>
                            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                                <Button Name="CloseGamesButton" Style="{StaticResource SecondaryButton}" Padding="14,9" Margin="0,0,8,0" ToolTip="Close every Wizard101 and Pirate101 game on this PC">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="&#xE7E8;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                        <TextBlock Name="CloseGamesText" Text="Close games" Margin="8,0,0,0" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Button>
                                <Button Name="ArrangeButton" Style="{StaticResource SecondaryButton}" Padding="14,9" Margin="0,0,8,0" ToolTip="Choose where each Wizard101 window opens and how big it is">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="&#xE8A9;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                        <TextBlock Text="Arrange windows" Margin="8,0,0,0" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Button>
                                <Button Name="LaunchButton" Style="{StaticResource PrimaryButton}" Padding="18,9" MinWidth="136">
                                    <StackPanel Orientation="Horizontal">
                                        <TextBlock Text="&#xE768;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                        <TextBlock Name="LaunchButtonText" Text="Launch" Margin="8,0,0,0" VerticalAlignment="Center"/>
                                    </StackPanel>
                                </Button>
                            </StackPanel>
                        </Grid>
                    </Border>
                </Grid>
            </Border>

            <!-- Activity: latest message always visible, full log on demand -->
            <Border Grid.Row="2" Style="{StaticResource Card}" Margin="18,0,18,18">
                <DockPanel>
                    <Grid DockPanel.Dock="Top" Margin="16,6,6,6">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <Ellipse Width="7" Height="7" Fill="{DynamicResource AccentBrush}" VerticalAlignment="Center"/>
                        <TextBlock Name="StatusText" Grid.Column="1" Text="Ready" Margin="10,0,12,0" FontSize="12" Foreground="{StaticResource MutedBrush}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                        <Button Name="EventsButton" Grid.Column="2" Style="{StaticResource GhostButton}" Margin="0,0,4,0" ToolTip="This week's and next week's raids and gold keys.">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE787;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                <TextBlock Text="Events" FontSize="12" Margin="8,0,0,0" VerticalAlignment="Center"/>
                                <TextBlock Name="EventsChevron" Text="&#xE70D;" FontFamily="{StaticResource IconFont}" FontSize="10" Margin="8,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                        <Button Name="LogsButton" Grid.Column="3" Style="{StaticResource GhostButton}" Margin="0,0,4,0" ToolTip="Open the folder with the log files. Send these if something goes wrong.">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="&#xE838;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                                <TextBlock Text="Logs" FontSize="12" Margin="8,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                        <Button Name="ActivityButton" Grid.Column="4" Style="{StaticResource GhostButton}">
                            <StackPanel Orientation="Horizontal">
                                <TextBlock Text="Activity" FontSize="12" VerticalAlignment="Center"/>
                                <TextBlock Name="ActivityChevron" Text="&#xE70D;" FontFamily="{StaticResource IconFont}" FontSize="10" Margin="8,0,0,0" VerticalAlignment="Center"/>
                            </StackPanel>
                        </Button>
                    </Grid>
                    <Border Name="EventsPanel" DockPanel.Dock="Top" BorderBrush="{StaticResource LineBrush}" BorderThickness="0,1,0,0" Visibility="Collapsed">
                        <ScrollViewer MaxHeight="220" VerticalScrollBarVisibility="Auto">
                            <!-- The shared-size scope makes every event row's
                                 columns the same widths (see New-EventRow). -->
                            <StackPanel Name="EventsList" Margin="16,10,16,12" Grid.IsSharedSizeScope="True"/>
                        </ScrollViewer>
                    </Border>
                    <Border Name="ActivityPanel" BorderBrush="{StaticResource LineBrush}" BorderThickness="0,1,0,0" Visibility="Collapsed">
                        <TextBox Name="LogBox" AutomationProperties.Name="Activity" Style="{StaticResource LogTextBox}" Height="140"/>
                    </Border>
                </DockPanel>
            </Border>
        </Grid>
    </Border>
</Window>
'@

# The chosen accent is baked into the theme before any window is built, so the
# main window and every dialog match from the first frame.
Set-ThemeAccent (Get-AccentColor (Get-LookConfig))

[xml]$mainXaml = $MainWindowXaml.Replace('__THEME__', $ThemeResources)
$reader = New-Object System.Xml.XmlNodeReader $mainXaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$WindowFrame      = $window.FindName('WindowFrame')
$BackgroundImage  = $window.FindName('BackgroundImage')
$HeaderLogo       = $window.FindName('HeaderLogo')
$DiscordButton    = $window.FindName('DiscordButton')
$UpdateButton     = $window.FindName('UpdateButton')
$UpdateButtonText = $window.FindName('UpdateButtonText')
$SetupButton      = $window.FindName('SetupButton')
$MinimizeButton   = $window.FindName('MinimizeButton')
$CloseButton      = $window.FindName('CloseButton')
$AccountCountText = $window.FindName('AccountCountText')
$AddButton        = $window.FindName('AddButton')
$AccountScroll    = $window.FindName('AccountScroll')
$AccountRows      = $window.FindName('AccountRows')
$EmptyState       = $window.FindName('EmptyState')
$EmptyLogo        = $window.FindName('EmptyLogo')
$EmptyAddButton   = $window.FindName('EmptyAddButton')
$SelectAllBox     = $window.FindName('SelectAllBox')
$LaunchButton     = $window.FindName('LaunchButton')
$ArrangeButton    = $window.FindName('ArrangeButton')
$CloseGamesButton = $window.FindName('CloseGamesButton')
$CloseGamesText   = $window.FindName('CloseGamesText')
$LaunchButtonText = $window.FindName('LaunchButtonText')
$StatusText       = $window.FindName('StatusText')
$ActivityButton   = $window.FindName('ActivityButton')
$LogsButton       = $window.FindName('LogsButton')
$ActivityChevron  = $window.FindName('ActivityChevron')
$ActivityPanel    = $window.FindName('ActivityPanel')
$EventsButton     = $window.FindName('EventsButton')
$EventsChevron    = $window.FindName('EventsChevron')
$EventsPanel      = $window.FindName('EventsPanel')
$EventsList       = $window.FindName('EventsList')
$LogBox           = $window.FindName('LogBox')

# Shows a message in the Activity panel and files it in the log as a structured
# event (see Write-LogEvent). DEBUG goes to the file only.
function Write-Log {
    param(
        [Parameter(Mandatory, Position = 0)] [AllowEmptyString()] [string]$Message,
        [ValidateSet('FATAL', 'ERROR', 'WARN', 'INFO', 'DEBUG')] [string]$Level = 'INFO',
        [string]$Source,
        [hashtable]$Context,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )
    if (-not $Source) { $Source = Get-LogSource }
    Write-LogEvent -Level $Level -Message $Message -Source $Source -Context $Context -ErrorRecord $ErrorRecord
    if ($Level -eq 'DEBUG' -or -not $LogBox) { return }
    $LogBox.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $Message`r`n")
    $LogBox.ScrollToEnd()
    # The newest message stays visible even with the Activity panel closed.
    $StatusText.Text = $Message
    $StatusText.ToolTip = $Message
}

function Escape-Xml([string]$text) {
    return [System.Security.SecurityElement]::Escape($text)
}

# ---------- Events ----------
# This week's and next week's raids and gold keys, read from the Deathly bot's
# dashboard (see $EventsApiUrl). This is the only place the launcher talks to a
# network service at all, so it is written to be entirely optional: every
# failure is a WARN and leaves whatever was cached on screen. A player with no
# internet, or with the bot down, sees a slightly old list or an empty panel -
# never an error dialog, and never a launcher that will not start.

function Get-CachedEvents {
    if (-not (Test-Path $EventsCachePath)) { return $null }
    try {
        return Get-Content $EventsCachePath -Raw | ConvertFrom-Json
    } catch {
        # Truncated by a power cut mid-write, or hand-edited. Treated as no
        # cache at all, which just means the next fetch is not skipped.
        Write-Log -Level WARN -Source 'Get-CachedEvents' -ErrorRecord $_ -Context @{ file = $EventsCachePath } 'The saved events list could not be read, so it will be fetched again.'
        return $null
    }
}

function Save-EventsCache($events) {
    $payload = [pscustomobject]@{
        fetchedAt = (Get-Date).ToUniversalTime().ToString('o')
        events    = @($events)
    }
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $EventsCachePath -Parent))
        [IO.File]::WriteAllText($EventsCachePath, (ConvertTo-Json -InputObject $payload -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        # The list is already in memory and on screen; only next start loses it.
        Write-Log -Level WARN -Source 'Save-EventsCache' -ErrorRecord $_ -Context @{ file = $EventsCachePath } 'The schedule could not be saved for next time.'
    }
}

# $true when the cache is younger than $EventsCacheMaxAgeHours.
function Test-EventsCacheFresh($cached) {
    if (-not $cached -or -not $cached.fetchedAt) { return $false }
    $fetched = [datetime]::MinValue
    if (-not [datetime]::TryParse([string]$cached.fetchedAt, [ref]$fetched)) { return $false }
    return ((Get-Date).ToUniversalTime() - $fetched.ToUniversalTime()).TotalHours -lt $EventsCacheMaxAgeHours
}

# One list from the API's answers for this week and next week. A server that
# does not know week_offset ignores it and sends this week again, which shows
# as the same week_start: that copy is dropped instead of listed twice, so the
# launcher works the same against the old server and the new one.
function Join-EventWeeks($thisWeek, $nextWeek) {
    $events = @($thisWeek.events | Where-Object { $_ })
    if ($nextWeek -and [long]$nextWeek.week_start -gt [long]$thisWeek.week_start) {
        $events += @($nextWeek.events | Where-Object { $_ })
    }
    return $events
}

# Fetches this week's and next week's events unless the cache is still fresh,
# and returns the list to show (new if the fetch worked, cached if it did not).
# Next week is its own request so it is there as soon as staff post it, even
# while this week still has events left.
#
# This GUI is single-threaded, so a plain Invoke-RestMethod would freeze the
# window for the whole request - the same problem the Steam launch path has,
# and it is solved the same way: start the requests, then wait on them with
# Wait-Responsive, which pumps the WPF dispatcher instead of blocking it.
function Update-EventsCache {
    $cached = Get-CachedEvents
    if (Test-EventsCacheFresh $cached) {
        Write-Log -Level DEBUG -Source 'Update-EventsCache' -Context @{ fetchedAt = [string]$cached.fetchedAt } 'The schedule was already fetched today.'
        return @($cached.events)
    }

    $thisClient = $null
    $nextClient = $null
    try {
        # PowerShell 5.1 still defaults to TLS 1.0 on some Windows builds, which
        # every current server refuses.
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        # WebClient is part of the .NET Framework loaded by Windows PowerShell
        # 5.1, so this does not depend on System.Net.Http type resolution. One
        # client per request: a WebClient runs only one at a time.
        $thisClient = New-Object System.Net.WebClient
        $nextClient = New-Object System.Net.WebClient
        $thisTask = $thisClient.DownloadStringTaskAsync($EventsApiUrl)
        $nextTask = $nextClient.DownloadStringTaskAsync($EventsApiUrl + '?week_offset=1')
        $deadline = (Get-Date).AddSeconds($EventsFetchTimeoutSeconds)
        while (-not ($thisTask.IsCompleted -and $nextTask.IsCompleted) -and (Get-Date) -lt $deadline) { Wait-Responsive 100 }
        if (-not ($thisTask.IsCompleted -and $nextTask.IsCompleted)) { throw "No answer within $EventsFetchTimeoutSeconds seconds." }

        $events = Join-EventWeeks ($thisTask.GetAwaiter().GetResult() | ConvertFrom-Json) ($nextTask.GetAwaiter().GetResult() | ConvertFrom-Json)
        Save-EventsCache $events
        Write-Log -Level DEBUG -Source 'Update-EventsCache' -Context @{ count = $events.Count } 'The schedule was updated.'
        return $events
    } catch {
        # Offline, bot down, DNS, a proxy, a timeout - all the same to a player.
        if ($cached) {
            Write-Log -Level WARN -Source 'Update-EventsCache' -ErrorRecord $_ -Context @{ url = $EventsApiUrl } 'The schedule could not be fetched, so the last copy is shown.'
            return @($cached.events)
        }
        Write-Log -Level WARN -Source 'Update-EventsCache' -ErrorRecord $_ -Context @{ url = $EventsApiUrl } 'The schedule could not be fetched.'
        return @()
    } finally {
        if ($thisClient) { $thisClient.Dispose() }
        if ($nextClient) { $nextClient.Dispose() }
    }
}

function New-EventsHeader([string]$text) {
    return [Windows.Markup.XamlReader]::Parse(@"
<TextBlock xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
           Text="$(Escape-Xml $text)" FontSize="14" FontWeight="SemiBold"
           Foreground="{DynamicResource AccentBrush}" Margin="0,6,0,4"/>
"@)
}

function New-EventsMessage([string]$text) {
    return [Windows.Markup.XamlReader]::Parse(@"
<TextBlock xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
           Text="$(Escape-Xml $text)" FontSize="12" TextWrapping="Wrap"
           Foreground="{DynamicResource MutedBrush}" Margin="0,2,0,2"/>
"@)
}

# One clickable line per event. The whole row is the button, so the click
# target is the width of the panel rather than a small link. Each row is its
# own Grid, so the date, guild, dash and duration columns are SharedSizeGroups:
# EventsList is the scope, and every row (raids and gold keys alike) takes the
# widest entry's width, which keeps each column starting at the same place.
function New-EventRow($event) {
    # The API sends UTC seconds; every player wants their own clock.
    $when = [DateTimeOffset]::FromUnixTimeSeconds([long]$event.unix_ts).ToLocalTime().ToString('ddd MMM d, h:mm tt')
    $guild = [string]$event.guild
    if ($guild -eq 'Unknown') { $guild = '' }
    $duration = [string]$event.duration
    if ($duration -eq 'Unknown') { $duration = '' }
    $dash = if ($duration) { '-' } else { '' }

    $row = [Windows.Markup.XamlReader]::Parse(@"
<Button xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Style="{DynamicResource GhostButton}" HorizontalContentAlignment="Stretch"
        Padding="8,6" Margin="0,1,0,1" ToolTip="Open the sign-up post in Discord">
    <Grid>
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto" SharedSizeGroup="EventWhen"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto" SharedSizeGroup="EventGuild"/>
            <ColumnDefinition Width="Auto" SharedSizeGroup="EventDash"/>
            <ColumnDefinition Width="Auto" SharedSizeGroup="EventDuration"/>
        </Grid.ColumnDefinitions>
        <TextBlock Text="$(Escape-Xml $when)" FontSize="12" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center"/>
        <TextBlock Grid.Column="1" Text="$(Escape-Xml ([string]$event.name))" FontSize="12" Margin="16,0,12,0" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
        <TextBlock Grid.Column="2" Text="$(Escape-Xml $guild)" FontSize="11" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center"/>
        <TextBlock Grid.Column="3" Text="$dash" FontSize="11" Foreground="{DynamicResource MutedBrush}" Margin="10,0,10,0" VerticalAlignment="Center"/>
        <TextBlock Grid.Column="4" Text="$(Escape-Xml $duration)" FontSize="11" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center"/>
    </Grid>
</Button>
"@)

    # Only https, and only ever handed to the browser: Start-Process on an
    # arbitrary string would run a program, and this string came off the
    # network. The bot only ever sends discord.com message links.
    $link = [string]$event.link
    if ($link -like 'https://*') {
        $row.Tag = $link
        $row.Add_Click({ Start-Process ([string]$this.Tag) })
    } else {
        $row.IsHitTestVisible = $false
        $row.ToolTip = $null
    }
    return $row
}

# Rebuilds the Events panel from $events, the same clear-and-re-add shape
# Refresh-AccountList uses for the account rows.
function Refresh-EventsList($events) {
    $EventsList.Children.Clear()
    $events = @($events)
    if ($events.Count -eq 0) {
        $EventsList.Children.Add((New-EventsMessage 'No events posted yet.')) | Out-Null
        return
    }
    foreach ($section in @(
        @{ Kind = 'raid';    Title = 'Raids' },
        @{ Kind = 'goldkey'; Title = 'Gold Keys' }
    )) {
        $rows = @($events | Where-Object { [string]$_.kind -eq $section.Kind })
        if ($rows.Count -eq 0) { continue }
        $EventsList.Children.Add((New-EventsHeader $section.Title)) | Out-Null
        foreach ($event in $rows) {
            $EventsList.Children.Add((New-EventRow $event)) | Out-Null
        }
    }
}

# ---------- Application scale ----------
# 'System' follows Windows' own display scaling (what WPF does by default); a
# number scales the whole window by that percentage.

function Get-AppScale($config) {
    $value = "$($config.AppScale)"
    if (-not $value -or $value -eq 'System') { return 'System' }
    $number = 0
    if ([int]::TryParse($value, [ref]$number) -and $number -ge 50 -and $number -le 300) { return $number }
    return 'System'
}

function Set-AppScale($scale, [bool]$resizeWindow) {
    $factor = 1.0
    if ($scale -eq 'System') {
        $WindowFrame.LayoutTransform = [System.Windows.Media.Transform]::Identity
    } else {
        $factor = [double]$scale / 100.0
        $WindowFrame.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($factor, $factor)
    }
    $window.MinWidth = 720 * $factor
    $window.MinHeight = 480 * $factor
    if ($resizeWindow -and $window.WindowState -ne [System.Windows.WindowState]::Maximized) {
        $window.Width = 840 * $factor
        $window.Height = 620 * $factor
    }
}

# ---------- Logo ----------
# The guild logo (Assets\DeathlyLogo.png) is shown in round badges. It is
# optional: without the file the badges are simply hidden.

function Get-LogoImage([string]$path) {
    if (-not $path) { $path = $LogoPath }
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $image = New-Object System.Windows.Media.Imaging.BitmapImage
        $image.BeginInit()
        $image.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $image.UriSource = New-Object System.Uri($path)
        $image.EndInit()
        $image.Freeze()
        return $image
    } catch {
        # Any error, for the same reason as the background picture: a logo that
        # fails must never stop the launcher from starting.
        Write-Log -Level WARN -Context @{ picture = $path } -ErrorRecord $_ 'The logo picture could not be loaded, so no logo is shown.'
        return $null
    }
}

function Set-LogoFill($ellipse) {
    if (-not $ellipse) { return }
    if ($script:LogoImage) {
        $brush = New-Object System.Windows.Media.ImageBrush($script:LogoImage)
        $brush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        $ellipse.Fill = $brush
        # Swapping the logo while running has to undo an earlier hide.
        $ellipse.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $ellipse.Visibility = [System.Windows.Visibility]::Collapsed
    }
}

# ---------- Launch checkboxes ----------
# Which accounts are ticked for launching, remembered in config.json as
# CheckedAccounts (account names) so the ticks survive a restart.

function Get-CheckedAccountNames($config) {
    return , @($config.CheckedAccounts | Where-Object { $_ })
}

function Save-CheckedAccountNames([string[]]$names) {
    $config = Load-Config
    $config | Add-Member -NotePropertyName CheckedAccounts -NotePropertyValue @($names | Where-Object { $_ }) -Force
    Save-Config $config
}

function Set-AccountChecked([string]$name, [bool]$checked) {
    $names = Get-CheckedAccountNames (Load-Config)
    $names = @($names | Where-Object { $_ -ne $name })
    if ($checked) { $names += $name }
    Save-CheckedAccountNames $names
}

# The ticked accounts, in the order they were ticked: the launch order shown by
# the numbers on the rows.
function Get-CheckedAccounts {
    $names = Get-CheckedAccountNames (Load-Config)
    $accounts = Load-Accounts
    $ordered = New-Object System.Collections.Generic.List[object]
    foreach ($name in $names) {
        foreach ($account in $accounts) {
            if ($account.Name -eq $name) { $ordered.Add($account); break }
        }
    }
    return , $ordered.ToArray()
}

function Remove-SavedAccount([string]$name) {
    $accounts = Load-Accounts
    Save-Accounts @($accounts | Where-Object { $_.Name -ne $name })
    Set-AccountChecked $name $false
}

# Saves an edited account in its place in the list. An empty password keeps the
# saved one, and a rename follows the account through the launch order. Returns
# $null when it worked, or a message to show.
function Update-SavedAccount([string]$oldName, $edited) {
    $accounts = Load-Accounts
    $existing = $accounts | Where-Object { $_.Name -eq $oldName } | Select-Object -First 1
    if (-not $existing) { return "There is no account named '$oldName' any more." }
    if ($edited.Name -ne $oldName -and ($accounts | Where-Object { $_.Name -eq $edited.Name })) {
        return "An account named '$($edited.Name)' already exists."
    }

    $encrypted = if ($edited.Password) { Protect-PasswordText $edited.Password } else { [string]$existing.EncryptedPassword }
    $updated = foreach ($account in $accounts) {
        if ($account.Name -eq $oldName) {
            $replacement = [pscustomobject]@{
                Name              = $edited.Name
                Username          = $edited.Username
                EncryptedPassword = $encrypted
                Game              = $edited.Game
                Region            = $edited.Region
                ClientType        = $edited.ClientType
            }
            # The edit dialog has no window settings, so a saved layout carries over.
            if ($existing.Window) { $replacement | Add-Member -NotePropertyName Window -NotePropertyValue $existing.Window }
            $replacement
        } else {
            $account
        }
    }
    Save-Accounts @($updated)

    if ($edited.Name -ne $oldName) {
        $names = Get-CheckedAccountNames (Load-Config)
        if ($names -contains $oldName) {
            Save-CheckedAccountNames @($names | ForEach-Object { if ($_ -eq $oldName) { $edited.Name } else { $_ } })
        }
    }
    return $null
}

# ---------- Account list ----------

# Keeps the footer in step with the ticks ("Launch N", Select all), and locks
# the list while games are being launched or closed.
function Update-LaunchState {
    $total = $script:RowChecks.Count
    $checkedCount = @($script:RowChecks | Where-Object { $_.IsChecked -eq $true }).Count
    $busy = $script:Launching -or $script:ClosingGames

    if ($total -and $checkedCount -eq $total) {
        $SelectAllBox.IsChecked = $true
    } elseif ($checkedCount) {
        $SelectAllBox.IsChecked = $null
    } else {
        $SelectAllBox.IsChecked = $false
    }
    $SelectAllBox.IsEnabled = $total -gt 0 -and -not $busy

    $LaunchButton.IsEnabled = $checkedCount -gt 0 -and -not $busy
    if ($script:Launching) {
        $LaunchButtonText.Text = 'Launching...'
    } elseif ($checkedCount) {
        $LaunchButtonText.Text = "Launch $checkedCount"
    } else {
        $LaunchButtonText.Text = 'Launch'
    }

    $AccountRows.IsEnabled = -not $busy
    $AddButton.IsEnabled = -not $busy
    if ($ArrangeButton) { $ArrangeButton.IsEnabled = -not $busy }
    if ($CloseGamesButton) {
        $CloseGamesButton.IsEnabled = -not $busy
        $CloseGamesText.Text = if ($script:ClosingGames) { 'Closing...' } else { 'Close games' }
    }
    $EmptyAddButton.IsEnabled = -not $busy

    Update-OrderBadges
}

# The number on each ticked row: its place in the launch order, which is the
# order the boxes were ticked (CheckedAccounts in config.json). Accounts that
# can't be launched are skipped, so the numbers match what Launch will start.
function Update-OrderBadges {
    $names = Get-CheckedAccountNames (Load-Config)
    $launchable = @($script:RowChecks | ForEach-Object { [string]$_.Tag })
    $ticked = @()
    $position = 0
    foreach ($name in $names) {
        if ($launchable -notcontains $name) { continue }
        $entry = $script:RowBadges[[string]$name]
        if (-not $entry) { continue }
        $position++
        $ticked += [string]$name
        $entry.Text.Text = [string]$position
        $entry.Badge.Visibility = [System.Windows.Visibility]::Visible
    }
    foreach ($name in @($script:RowBadges.Keys)) {
        if ($ticked -notcontains $name) {
            $script:RowBadges[$name].Badge.Visibility = [System.Windows.Visibility]::Collapsed
            # Cleared as well as hidden, so no stale number is left behind.
            $script:RowBadges[$name].Text.Text = ''
        }
    }
}

# One account row: launch checkbox, name and username, game/server badges, and
# Reveal / Remove buttons. The row is parsed on its own, so it uses
# DynamicResource to pick up the theme once it is in the window.
function New-AccountRow($account, [bool]$isChecked) {
    $name = Escape-Xml $account.Name
    $user = Escape-Xml $account.Username
    $game = Escape-Xml (Get-AccountGame $account).Name
    $region = Escape-Xml (Get-AccountRegion $account)
    $steamBadge = ''
    if (Test-SteamAccount $account) {
        $steamBadge = '<Border Style="{DynamicResource AccentBadge}"><TextBlock Text="Steam" Style="{DynamicResource AccentBadgeText}"/></Border>'
    }
    # Passwords only decrypt for the Windows user and PC that saved them, so an
    # account from someone else's accounts file is listed but can't be used.
    $readable = $null -ne (Get-AccountPassword $account)
    $unreadableBadge = ''
    if (-not $readable) {
        $unreadableBadge = '<Border Style="{DynamicResource DangerBadge}" ToolTip="' + (Escape-Xml $UnreadablePasswordHint) + '"><TextBlock Text="Password unreadable" Style="{DynamicResource DangerBadgeText}"/></Border>'
    }

    $row = [Windows.Markup.XamlReader]::Parse(@"
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Style="{DynamicResource AccountRow}">
    <Grid>
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="2,0,0,0">
            <CheckBox Name="RowCheck" AutomationProperties.Name="Select $name" Style="{DynamicResource ThemedCheckBox}" VerticalAlignment="Center"/>
            <Border Name="OrderBadge" Style="{DynamicResource OrderBadge}" Visibility="Collapsed" ToolTip="Position in the launch order">
                <TextBlock Name="OrderText" Text="" Style="{DynamicResource OrderBadgeText}"/>
            </Border>
        </StackPanel>
        <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="14,0,12,0">
            <TextBlock Text="$name" Style="{DynamicResource AccountName}"/>
            <TextBlock Text="$user" Style="{DynamicResource AccountUser}"/>
        </StackPanel>
        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,10,0">
            <Border Style="{DynamicResource Badge}"><TextBlock Text="$game" Style="{DynamicResource BadgeText}"/></Border>
            <Border Style="{DynamicResource Badge}"><TextBlock Text="$region" Style="{DynamicResource BadgeText}"/></Border>
            $steamBadge
            $unreadableBadge
        </StackPanel>
        <StackPanel Grid.Column="3" Orientation="Horizontal" VerticalAlignment="Center">
            <Button Name="MoreBtn" AutomationProperties.Name="Actions for $name" Content="&#xE712;" Style="{DynamicResource IconButton}" ToolTip="Edit, reveal password, close its game or remove">
                <Button.ContextMenu>
                    <ContextMenu>
                        <MenuItem Header="Edit account"/>
                        <MenuItem Header="Reveal password"/>
                        <MenuItem Header="Close game"/>
                        <Separator/>
                        <MenuItem Header="Remove account" Style="{DynamicResource DangerMenuItem}"/>
                    </ContextMenu>
                </Button.ContextMenu>
            </Button>
        </StackPanel>
    </Grid>
</Border>
"@)

    # Handlers read what they act on from Tag ($this is the clicked control),
    # so they need no captured variables.
    $check = $row.FindName('RowCheck')
    $check.IsChecked = $isChecked -and $readable
    $check.Tag = [string]$account.Name
    $check.Add_Click({
        Set-AccountChecked ([string]$this.Tag) ([bool]$this.IsChecked)
        Update-LaunchState
    })
    # Only accounts that can be launched count towards "Launch N" and Select all.
    if ($readable) {
        $script:RowChecks.Add($check)
    } else {
        $check.IsEnabled = $false
        $check.ToolTip = $UnreadablePasswordHint
        [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($check, $true)
    }

    # Clicking anywhere else on the row toggles its checkbox too. The checkbox
    # and buttons handle their own clicks, so they never reach this.
    $row.Tag = $check
    $row.Add_MouseLeftButtonUp({
        $box = $this.Tag
        if (-not $box.IsEnabled) { return }
        $box.IsChecked = -not [bool]$box.IsChecked
        Set-AccountChecked ([string]$box.Tag) ([bool]$box.IsChecked)
        Update-LaunchState
    })

    # The row's "..." menu. Its items are reached by position, because names
    # inside a ContextMenu are not in the row's name scope.
    $more = $row.FindName('MoreBtn')
    $more.Add_Click({
        $menu = $this.ContextMenu
        # Close game only while this account's game is open, checked now
        # because games open and close while the list stays the same.
        $closeItem = $menu.Items[2]
        $closeItem.IsEnabled = (Get-AccountGameWindow $closeItem.Tag) -ne [IntPtr]::Zero
        $closeItem.ToolTip = if ($closeItem.IsEnabled) { $null } else { "Its game isn't running." }
        $menu.PlacementTarget = $this
        # Opens to the left of the button, so it stays inside the window instead
        # of hanging off the right edge.
        $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Left
        $menu.IsOpen = $true
    })
    $menu = $more.ContextMenu
    $editItem   = $menu.Items[0]
    $revealItem = $menu.Items[1]
    $closeItem  = $menu.Items[2]
    $removeItem = $menu.Items[4]

    $closeItem.Tag = $account
    $closeItem.Add_Click({
        try {
            Invoke-CloseAccountGame $this.Tag
        } catch {
            # Any error: closing a game must never take the launcher down.
            Write-Log -Level ERROR -Source 'CloseGame' -Context @{ account = $this.Tag.Name } -ErrorRecord $_ "Closing the game for '$($this.Tag.Name)' stopped because of an error. It may still be open."
        }
    })
    [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($closeItem, $true)

    $editItem.Tag = $account
    $editItem.Add_Click({ Invoke-EditAccount $this.Tag })

    $revealItem.Tag = $account
    $revealItem.Add_Click({ Show-RevealPasswordDialog $this.Tag })
    if (-not $readable) {
        $revealItem.IsEnabled = $false
        $revealItem.ToolTip = $UnreadablePasswordHint
        [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($revealItem, $true)
    }

    $removeItem.Tag = [string]$account.Name
    $removeItem.Add_Click({ Confirm-RemoveAccount ([string]$this.Tag) })

    # Looked up by account name when the launch order numbers are refreshed.
    $script:RowBadges[[string]$account.Name] = @{
        Badge = $row.FindName('OrderBadge')
        Text  = $row.FindName('OrderText')
    }

    return $row
}

function Refresh-AccountList {
    $script:Accounts = Load-Accounts
    $checkedNames = Get-CheckedAccountNames (Load-Config)
    $AccountRows.Children.Clear()
    $script:RowChecks = New-Object System.Collections.Generic.List[object]
    $script:RowBadges = @{}
    foreach ($a in $script:Accounts) {
        $AccountRows.Children.Add((New-AccountRow $a ($checkedNames -contains $a.Name))) | Out-Null
    }

    $count = @($script:Accounts).Count
    $AccountCountText.Text = [string]$count
    if ($count) {
        $EmptyState.Visibility = [System.Windows.Visibility]::Collapsed
        $AccountScroll.Visibility = [System.Windows.Visibility]::Visible
    } else {
        $EmptyState.Visibility = [System.Windows.Visibility]::Visible
        $AccountScroll.Visibility = [System.Windows.Visibility]::Collapsed
    }
    Update-LaunchState
}

function Confirm-RemoveAccount([string]$name) {
    $confirmed = Show-ConfirmDialog 'Remove account' "Remove '$name'? Its username and encrypted password are deleted from this PC." 'Remove'
    if (-not $confirmed) { return }
    Remove-SavedAccount $name
    Refresh-AccountList
    Write-Log -Level INFO -Context @{ account = $name } "Removed '$name'."
}

# ---------- Themed dialog helper ----------

# A borderless dialog in the shared theme: logo badge, title and close button
# on top, $bodyXaml below. Its height follows its content; Esc closes it.
function New-ThemedDialogWindow([string]$title, [string]$bodyXaml, [int]$width = 420, [switch]$hasOwnScroll) {
    if (-not $hasOwnScroll) {
        $bodyXaml = '<ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">' + $bodyXaml + '</ScrollViewer>'
    }
    $safeTitle = Escape-Xml $title
    $dialogXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$safeTitle" Width="$width" SizeToContent="Height"
        WindowStyle="None" ResizeMode="NoResize" ShowInTaskbar="False"
        WindowStartupLocation="CenterOwner"
        Background="#1B1D1A" Foreground="#ECEBDF" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13"
        UseLayoutRounding="True">
    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="50" ResizeBorderThickness="0" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>
    <Window.Resources>
__THEME__
    </Window.Resources>
    <Border BorderBrush="#353A33" BorderThickness="1">
        <DockPanel>
            <Grid DockPanel.Dock="Top" Height="50" Margin="18,0,8,0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Ellipse Name="DialogLogo" Width="22" Height="22" Stroke="{DynamicResource AccentBrush}" StrokeThickness="1"/>
                    <TextBlock Text="$safeTitle" FontSize="14" FontWeight="SemiBold" Margin="10,0,0,0" VerticalAlignment="Center"/>
                </StackPanel>
                <Button Name="DialogCloseBtn" AutomationProperties.Name="Close" Content="&#xE8BB;" Style="{StaticResource CloseButton}" FontSize="10" HorizontalAlignment="Right" VerticalAlignment="Center" WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Close"/>
            </Grid>
            <Grid Margin="20,4,20,20">
$bodyXaml
            </Grid>
        </DockPanel>
    </Border>
</Window>
"@
    [xml]$xaml = $dialogXaml.Replace('__THEME__', $ThemeResources)
    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $dlg = [Windows.Markup.XamlReader]::Load($reader)
    $dlg.Icon = $window.Icon

    # WPF only accepts an owner that is already on screen (the first-run setup
    # dialog opens before the main window).
    if ($window -and $window.IsVisible) {
        $dlg.Owner = $window
    } else {
        $dlg.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterScreen
    }

    Set-LogoFill $dlg.FindName('DialogLogo')
    $closeBtn = $dlg.FindName('DialogCloseBtn')
    $closeBtn.Tag = $dlg
    $closeBtn.Add_Click({ $this.Tag.Close() })
    $dlg.Add_KeyDown({ if ($_.Key -eq [System.Windows.Input.Key]::Escape) { $this.Close() } })
    $dlg.Add_SourceInitialized({
        $handle = (New-Object System.Windows.Interop.WindowInteropHelper($this)).Handle
        [WizWindowHelper]::SetRoundedCorners($handle)
        # Use the owner's monitor and convert its working area to WPF units.
        $monitorHandle = if ($this.Owner) { (New-Object System.Windows.Interop.WindowInteropHelper($this.Owner)).Handle } else { $handle }
        $area = [System.Windows.Forms.Screen]::FromHandle($monitorHandle).WorkingArea
        $scale = [System.Windows.Interop.HwndSource]::FromHwnd($handle).CompositionTarget.TransformFromDevice
        $this.MaxHeight = $area.Height * $scale.M22 - 24
    })
    return $dlg
}

# ---------- Confirm dialog ----------

# Returns $true only if the confirm button was clicked.
function Show-ConfirmDialog([string]$title, [string]$message, [string]$confirmText) {
    $body = @"
    <StackPanel>
        <TextBlock Text="$(Escape-Xml $message)" TextWrapping="Wrap" Foreground="{StaticResource TextBrush}" Margin="0,0,0,20"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
            <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
            <Button Name="ConfirmBtn" Content="$(Escape-Xml $confirmText)" Style="{StaticResource DangerButton}" Margin="8,0,0,0"/>
        </StackPanel>
    </StackPanel>
"@
    $dlg = New-ThemedDialogWindow -title $title -bodyXaml $body -width 420
    $dlg.FindName('CancelBtn').Add_Click({ $dlg.DialogResult = $false })
    $dlg.FindName('ConfirmBtn').Add_Click({ $dlg.DialogResult = $true })
    return [bool]$dlg.ShowDialog()
}

# ---------- Add Account dialog ----------

# Add and Edit share this dialog: $account is $null when adding, and when editing
# the fields start filled in and an empty password keeps the saved one.
function Show-AccountDialog([string]$title, $account) {
    $body = @'
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
            <StackPanel>
                <Label Content="Display name"/>
                <TextBox Name="NicknameBox" AutomationProperties.Name="Display name" Style="{StaticResource ThemedTextBox}"/>
                <Label Content="Username"/>
                <TextBox Name="UsernameBox" AutomationProperties.Name="Username" Style="{StaticResource ThemedTextBox}"/>
                <Label Content="Password"/>
                <PasswordBox Name="PasswordBox" AutomationProperties.Name="Password" Style="{StaticResource ThemedPasswordBox}"/>
                <TextBlock Name="PasswordHint" Text="Leave empty to keep the saved password." Foreground="{StaticResource MutedBrush}" FontSize="12" Margin="0,-6,0,12" Visibility="Collapsed"/>
                <Label Content="Game"/>
                <Border Style="{StaticResource SegmentGroup}">
                    <StackPanel Orientation="Horizontal">
                        <RadioButton Name="WizardRadio" Content="Wizard101" IsChecked="True" GroupName="Game"/>
                        <RadioButton Name="PirateRadio" Content="Pirate101" GroupName="Game"/>
                    </StackPanel>
                </Border>
                <Label Content="Server"/>
                <Border Style="{StaticResource SegmentGroup}">
                    <StackPanel Orientation="Horizontal">
                        <RadioButton Name="UsRadio" Content="US" IsChecked="True" GroupName="Region"/>
                        <RadioButton Name="EuRadio" Content="EU" GroupName="Region"/>
                    </StackPanel>
                </Border>
                <Label Content="Client"/>
                <Border Style="{StaticResource SegmentGroup}">
                    <StackPanel Orientation="Horizontal">
                        <RadioButton Name="RegularRadio" Content="Regular" IsChecked="True" GroupName="ClientType"/>
                        <RadioButton Name="SteamRadio" Content="Steam" GroupName="ClientType"/>
                    </StackPanel>
                </Border>
                <TextBlock Text="Pirate101 has US servers only. Steam is Wizard101 US only." Foreground="{StaticResource MutedBrush}" FontSize="12" TextWrapping="Wrap"/>
            </StackPanel>
        </ScrollViewer>
        <StackPanel Grid.Row="1">
            <TextBlock Name="ErrorText" Text="Fill in the display name, username and password." Foreground="{StaticResource DangerBrush}" FontSize="12" TextWrapping="Wrap" Margin="0,8,0,0" Visibility="Collapsed"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
                <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
                <Button Name="SaveBtn" Content="Save account" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
            </StackPanel>
        </StackPanel>
    </Grid>
'@
    $dlg = New-ThemedDialogWindow -title $title -bodyXaml $body -width 420 -hasOwnScroll

    $nickname  = $dlg.FindName('NicknameBox')
    $username  = $dlg.FindName('UsernameBox')
    $password  = $dlg.FindName('PasswordBox')
    $wizard    = $dlg.FindName('WizardRadio')
    $pirate    = $dlg.FindName('PirateRadio')
    $us        = $dlg.FindName('UsRadio')
    $eu        = $dlg.FindName('EuRadio')
    $regular   = $dlg.FindName('RegularRadio')
    $steam     = $dlg.FindName('SteamRadio')
    $errorText = $dlg.FindName('ErrorText')
    $passwordHint = $dlg.FindName('PasswordHint')
    $cancel    = $dlg.FindName('CancelBtn')
    $save      = $dlg.FindName('SaveBtn')

    if ($account) {
        $nickname.Text = [string]$account.Name
        $username.Text = [string]$account.Username
        if ((Get-AccountGame $account).Name -eq 'Pirate101') { $pirate.IsChecked = $true } else { $wizard.IsChecked = $true }
        if ((Get-AccountRegion $account) -eq 'EU') { $eu.IsChecked = $true } else { $us.IsChecked = $true }
        if (Test-SteamAccount $account) { $steam.IsChecked = $true } else { $regular.IsChecked = $true }
        $passwordHint.Visibility = [System.Windows.Visibility]::Visible
        $errorText.Text = 'Fill in the display name and username.'
        $save.Content = 'Save changes'
    }

    # Only valid combinations can be picked: Pirate101 forces US + Regular, and
    # EU and Steam rule each other out. Checked also fires when this handler
    # itself checks a radio, which settles after one extra pass.
    $syncOptions = {
        if ($pirate.IsChecked) {
            $us.IsChecked = $true
            $regular.IsChecked = $true
        }
        $eu.IsEnabled    = -not $pirate.IsChecked -and -not $steam.IsChecked
        $steam.IsEnabled = -not $pirate.IsChecked -and -not $eu.IsChecked
    }
    foreach ($radio in @($wizard, $pirate, $us, $eu, $regular, $steam)) { $radio.Add_Checked($syncOptions) }
    & $syncOptions

    $dlg.Add_Loaded({ $nickname.Focus() | Out-Null })

    $result = $null
    $save.Add_Click({
        # When editing, an empty password box means "keep the saved password".
        if (-not $nickname.Text -or -not $username.Text -or (-not $password.Password -and -not $account)) {
            $errorText.Visibility = [System.Windows.Visibility]::Visible
            $missing = if (-not $nickname.Text) { $nickname } elseif (-not $username.Text) { $username } else { $password }
            $missing.Focus() | Out-Null
            $missing.BringIntoView()
            return
        }
        $script:result = [pscustomobject]@{
            Name       = $nickname.Text
            Username   = $username.Text
            Password   = $password.Password
            Game       = if ($pirate.IsChecked) { 'Pirate101' } else { 'Wizard101' }
            Region     = if ($eu.IsChecked) { 'EU' } else { 'US' }
            ClientType = if ($steam.IsChecked) { 'Steam' } else { 'Regular' }
        }
        $dlg.DialogResult = $true
        $dlg.Close()
    })
    $cancel.Add_Click({ $dlg.DialogResult = $false; $dlg.Close() })

    if ($dlg.ShowDialog()) { return $script:result }
    return $null
}

function Show-AddAccountDialog { return Show-AccountDialog 'Add account' $null }

# The row menu's "Edit account".
function Invoke-EditAccount($account) {
    $result = Show-AccountDialog 'Edit account' $account
    if (-not $result) { return }
    $problem = Update-SavedAccount ([string]$account.Name) $result
    if ($problem) { Write-Log -Level WARN -Context @{ account = [string]$account.Name; requestedName = $result.Name } $problem; return }
    Refresh-AccountList
    Write-Log -Level INFO -Context @{ account = $result.Name; renamed = ([string]$account.Name -ne $result.Name) } "Account '$($result.Name)' updated."
}

# ---------- Reveal Password dialog ----------

# The password stays hidden until Show is pressed, so opening this by accident
# never puts it on screen. It is only decrypted when Show or Copy is used.
function Show-RevealPasswordDialog($account) {
    # Nothing to reveal if this Windows user can't decrypt it (the row menu
    # disables Reveal for those accounts, so this is the belt-and-braces check).
    if ($null -eq (Get-AccountPassword $account)) {
        Write-Log -Level WARN -Context @{ account = $account.Name; reason = 'password not decryptable by this Windows user' } "Can't reveal the password for '$($account.Name)': $UnreadablePasswordHint"
        return
    }
    $body = @"
    <StackPanel>
        <Label Content="Account"/>
        <TextBox AutomationProperties.Name="Account" Text="$(Escape-Xml "$($account.Name) ($($account.Username))")" Style="{StaticResource ThemedTextBox}" IsReadOnly="True"/>
        <Label Content="Password"/>
        <TextBox Name="PasswordDisplay" AutomationProperties.Name="Password" Text="&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;&#x2022;" Style="{StaticResource ThemedTextBox}" FontFamily="{StaticResource MonoFont}" IsReadOnly="True"/>
        <TextBlock Name="RevealHint" Text="Hidden. Press Show to read it, or Copy to paste it into the game." Foreground="{StaticResource MutedBrush}" FontSize="12" TextWrapping="Wrap"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
            <Button Name="ShowBtn" Content="Show" Style="{StaticResource SecondaryButton}"/>
            <Button Name="CopyBtn" Style="{StaticResource SecondaryButton}" Margin="8,0,0,0">
                <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE8C8;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock Name="CopyText" Text="Copy" Margin="8,0,0,0" VerticalAlignment="Center"/>
                </StackPanel>
            </Button>
            <Button Name="CloseBtn" Content="Close" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
        </StackPanel>
    </StackPanel>
"@
    $dlg = New-ThemedDialogWindow -title 'Reveal password' -bodyXaml $body -width 420
    $passwordDisplay = $dlg.FindName('PasswordDisplay')
    $copyText = $dlg.FindName('CopyText')
    $hint = $dlg.FindName('RevealHint')
    $showBtn = $dlg.FindName('ShowBtn')
    $script:RevealShown = $false
    $masked = [string][char]0x2022 * 8

    $showBtn.Add_Click({
        if ($script:RevealShown) {
            $passwordDisplay.Text = $masked
            $showBtn.Content = 'Show'
            $hint.Text = 'Hidden. Press Show to read it, or Copy to paste it into the game.'
            $script:RevealShown = $false
            return
        }
        $plainPwd = Get-AccountPassword $account
        if ($null -eq $plainPwd) { $hint.Text = $UnreadablePasswordHint; return }
        $passwordDisplay.Text = $plainPwd
        $showBtn.Content = 'Hide'
        $hint.Text = 'On screen now. Close this window when you are done.'
        $script:RevealShown = $true
    })
    $dlg.FindName('CopyBtn').Add_Click({
        $plainPwd = Get-AccountPassword $account
        if ($null -eq $plainPwd) { $hint.Text = $UnreadablePasswordHint; return }
        Set-Clipboard -Value $plainPwd
        $copyText.Text = 'Copied'
        Write-Log -Level INFO -Context @{ account = $account.Name } "Password copied to clipboard."
    })
    $dlg.FindName('CloseBtn').Add_Click({ $dlg.Close() })
    $dlg.ShowDialog() | Out-Null
    $script:RevealShown = $false
}

# ---------- Deathly Gold dialog ----------

# Shown instead of Deathly Gold while it is locked. Returns $true once the
# player has signed in with a Discord account that is in the server.
function Show-GoldUnlockDialog {
    $body = @'
    <StackPanel>
        <TextBlock Text="Deathly Gold - your own background picture, accent colour and logo - is for members of the Deathly Wizards Discord." Foreground="{StaticResource TextBrush}" TextWrapping="Wrap" Margin="0,0,0,10"/>
        <TextBlock Text="Already in the server? Just sign in with Discord - there is nothing to join again. Not in it yet? Join first, then sign in." Foreground="{StaticResource TextBrush}" TextWrapping="Wrap" Margin="0,0,0,10"/>
        <TextBlock Text="Your browser opens, Discord asks you to approve, and the launcher is told one thing: whether you are in Deathly Wizards. It never sees your Discord password or your messages." Foreground="{StaticResource MutedBrush}" TextWrapping="Wrap" Margin="0,0,0,14"/>
        <TextBlock Name="UnlockStatus" Text="" Foreground="{DynamicResource AccentBrush}" TextWrapping="Wrap" Margin="0,0,0,14" Visibility="Collapsed"/>
        <Grid>
            <Button Name="JoinBtn" Content="Join our Discord" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
                <Button Name="SignInBtn" Content="Sign in with Discord" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
            </StackPanel>
        </Grid>
    </StackPanel>
'@
    $dlg = New-ThemedDialogWindow -title 'Unlock Deathly Gold' -bodyXaml $body -width 520
    $status    = $dlg.FindName('UnlockStatus')
    $signInBtn = $dlg.FindName('SignInBtn')
    # Closing the dialog is how a sign-in in progress is called off: the wait in
    # Wait-DiscordSignInCode watches this flag.
    $cancel = @{ Cancelled = $false }
    $dlg.Add_Closed({ $cancel.Cancelled = $true })

    $dlg.FindName('JoinBtn').Add_Click({
        try {
            Start-Process $DiscordInviteUrl
        } catch [System.ComponentModel.Win32Exception], [System.InvalidOperationException] {
            # No default browser, or the shell refused: the same as the header button.
            Write-Log -Level ERROR -Source 'Show-GoldUnlockDialog' -Context @{ url = $DiscordInviteUrl } -ErrorRecord $_ "Could not open the Discord invite. The link is $DiscordInviteUrl"
        }
    })

    $signInBtn.Add_Click({
        $signInBtn.IsEnabled = $false
        $status.Text = 'Waiting for you to approve in your browser...'
        $status.Visibility = [System.Windows.Visibility]::Visible
        $outcome = Invoke-GoldSignIn $cancel
        # The dialog was closed while waiting, so there is nothing left to update.
        if ($cancel.Cancelled) { return }
        if ($outcome -eq 'Member') {
            Write-Log -Level INFO -Source 'Show-GoldUnlockDialog' 'Deathly Gold unlocked - welcome to Deathly Wizards.'
            $dlg.Close()
            return
        }
        $status.Text = switch ($outcome) {
            'NotMember' { 'That Discord account is not in Deathly Wizards. If you are in the server on another account, switch to it in your browser and sign in again; otherwise join first.' }
            'Denied'    { 'The sign-in was cancelled in Discord, so nothing was unlocked.' }
            'TimedOut'  { 'No answer came back from your browser. Try again when you are ready.' }
            'PortBusy'  { "Another program on this PC is using port $DiscordRedirectPort, which the sign-in needs. Close it and try again." }
            'NotSetUp'  { 'Discord sign-in has not been set up in this copy of DeathlyLauncher yet.' }
            default     { 'The sign-in could not be finished. Check your connection and try again - the details are in Logs.' }
        }
        $signInBtn.IsEnabled = $true
    })
    $dlg.FindName('CancelBtn').Add_Click({ $dlg.Close() })
    $dlg.ShowDialog() | Out-Null
    return (Test-GoldUnlocked)
}

# The Deathly Gold button: straight in for a member, the unlock dialog first for
# everyone else. Unlocking brings back a look saved before the lock.
function Open-DeathlyGold {
    if (-not (Test-GoldUnlocked)) {
        if (-not (Show-GoldUnlockDialog)) { return }
        Set-LauncherLook (Get-LookConfig)
    }
    Show-DeathlyGoldDialog
}

function Show-DeathlyGoldDialog {
    $config = Load-Config
    $body = @'
    <StackPanel>
        <TextBlock Text="Make DeathlyLauncher yours: a background picture, your own accent colour and your own logo. The DeathlyLauncher name always stays." Foreground="{StaticResource MutedBrush}" TextWrapping="Wrap" Margin="0,0,0,16"/>
        <Label Content="Accent colour"/>
        <Grid Margin="0,0,0,14">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="AccentBox" AutomationProperties.Name="Accent colour" Style="{StaticResource ThemedTextBox}" FontFamily="{StaticResource MonoFont}" Margin="0,0,8,0" ToolTip="A hex colour such as #C9A04F"/>
            <Border Name="AccentPreview" Grid.Column="1" Width="46" CornerRadius="8" BorderBrush="{StaticResource LineStrongBrush}" BorderThickness="1" Margin="0,0,8,0"/>
            <Button Name="AccentResetBtn" Grid.Column="2" Content="Reset" Style="{StaticResource SecondaryButton}" Padding="14,0"/>
        </Grid>
        <Label Content="Background picture"/>
        <Grid Margin="0,0,0,14">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="BackgroundBox" AutomationProperties.Name="Background picture" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowseBackgroundBtn" AutomationProperties.Name="Choose a background picture" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" Margin="0,0,8,0" ToolTip="Choose a picture"/>
            <Button Name="ClearBackgroundBtn" Grid.Column="2" Content="Clear" Style="{StaticResource SecondaryButton}" Padding="14,0"/>
        </Grid>
        <Label Content="Logo picture"/>
        <Grid Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="LogoBox" AutomationProperties.Name="Logo picture" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowseLogoBtn" AutomationProperties.Name="Choose a logo picture" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" Margin="0,0,8,0" ToolTip="Choose a picture"/>
            <Button Name="ClearLogoBtn" Grid.Column="2" Content="Reset" Style="{StaticResource SecondaryButton}" Padding="14,0"/>
        </Grid>
        <TextBlock Name="GoldHint" Text="" Foreground="{StaticResource MutedBrush}" FontSize="12" TextWrapping="Wrap"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
            <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
            <Button Name="SaveBtn" Content="Save" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
        </StackPanel>
    </StackPanel>
'@
    $dlg = New-ThemedDialogWindow -title 'Deathly Gold' -bodyXaml $body -width 560

    $accentBox = $dlg.FindName('AccentBox')
    $preview   = $dlg.FindName('AccentPreview')
    $bgBox     = $dlg.FindName('BackgroundBox')
    $logoBox   = $dlg.FindName('LogoBox')
    $hint      = $dlg.FindName('GoldHint')

    $accentBox.Text = Get-AccentColor $config
    $bgBox.Text     = "$($config.BackgroundImage)"
    $logoBox.Text   = "$($config.LogoImage)"

    # The swatch follows what is typed, so the colour can be seen before saving.
    $paint = {
        $typed = $accentBox.Text.Trim()
        # Get-AccentColor always returns a valid #RRGGBB, so this cannot fail.
        $colour = [System.Windows.Media.ColorConverter]::ConvertFromString((Get-AccentColor ([pscustomobject]@{ AccentColor = $typed })))
        $preview.Background = New-Object System.Windows.Media.SolidColorBrush($colour)
        if ($typed -and $typed -notmatch '^#?[0-9A-Fa-f]{6}$') {
            $hint.Text = "That is not a hex colour like #C9A04F, so the gold is used instead."
        } else {
            $hint.Text = ''
        }
    }
    & $paint
    $accentBox.Add_TextChanged($paint)
    $dlg.FindName('AccentResetBtn').Add_Click({ $accentBox.Text = $DefaultAccentColor })

    foreach ($pair in @(@('BrowseBackgroundBtn', $bgBox), @('BrowseLogoBtn', $logoBox))) {
        $button = $dlg.FindName($pair[0])
        $button.Tag = $pair[1]
        $button.Add_Click({
            $ofd = New-Object System.Windows.Forms.OpenFileDialog
            $ofd.Filter = 'Pictures|*.png;*.jpg;*.jpeg;*.bmp;*.gif|All files|*.*'
            if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $this.Tag.Text = $ofd.FileName }
        })
    }
    foreach ($pair in @(@('ClearBackgroundBtn', $bgBox), @('ClearLogoBtn', $logoBox))) {
        $button = $dlg.FindName($pair[0])
        $button.Tag = $pair[1]
        $button.Add_Click({ $this.Tag.Text = '' })
    }

    $dlg.FindName('SaveBtn').Add_Click({
        $accent = Get-AccentColor ([pscustomobject]@{ AccentColor = $accentBox.Text })
        # Same rule as Settings: reload, then change only these three settings,
        # so nothing else in config.json is ever written back from an old copy.
        $fresh = Load-Config
        $fresh | Add-Member -NotePropertyName AccentColor -NotePropertyValue $accent -Force
        $fresh | Add-Member -NotePropertyName BackgroundImage -NotePropertyValue $bgBox.Text.Trim() -Force
        $fresh | Add-Member -NotePropertyName LogoImage -NotePropertyValue $logoBox.Text.Trim() -Force
        Save-Config $fresh
        Set-LauncherLook $fresh
        Write-Log -Level INFO -Context @{ accent = $accent; hasBackground = [bool](Get-BackgroundImagePath $fresh); hasLogo = [bool](Get-PicturePath $fresh.LogoImage) } "Deathly Gold look saved."
        $dlg.Close()
    })
    $dlg.FindName('CancelBtn').Add_Click({ $dlg.Close() })
    $dlg.ShowDialog() | Out-Null
}

# ---------- Settings dialog ----------

function Show-SettingsDialog {
    $config = Load-Config
    $body = @'
    <StackPanel>
        <TextBlock Text="Appearance" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,10"/>
        <Label Content="App scale"/>
        <Border Style="{StaticResource SegmentGroup}">
            <StackPanel Orientation="Horizontal">
                <RadioButton Name="ScaleSystem" Content="Follow Windows" IsChecked="True" GroupName="Scale"/>
                <RadioButton Name="Scale90" Content="90%" GroupName="Scale"/>
                <RadioButton Name="Scale100" Content="100%" GroupName="Scale"/>
                <RadioButton Name="Scale110" Content="110%" GroupName="Scale"/>
                <RadioButton Name="Scale125" Content="125%" GroupName="Scale"/>
                <RadioButton Name="Scale150" Content="150%" GroupName="Scale"/>
            </StackPanel>
        </Border>
        <Grid Margin="0,14,0,0">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
                <Button Name="GoldBtn" Style="{StaticResource SecondaryButton}" Padding="14,7">
                    <StackPanel Orientation="Horizontal">
                        <TextBlock Text="&#xE790;" FontFamily="{StaticResource IconFont}" FontSize="13" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center"/>
                        <TextBlock Name="GoldBtnText" Text="Deathly Gold - background, colour and logo" Margin="8,0,0,0" VerticalAlignment="Center"/>
                    </StackPanel>
                </Button>
            </StackPanel>
        </Grid>
        <TextBlock Text="Game installs" FontSize="14" FontWeight="SemiBold" Margin="0,18,0,8"/>
        <TextBlock Text="Where each copy of the game is installed. Detected paths are filled in for you." Foreground="{StaticResource MutedBrush}" TextWrapping="Wrap" Margin="0,0,0,16"/>
        <Label Content="Wizard101 US client"/>
        <Grid Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="RegularPathBox" AutomationProperties.Name="Wizard101 US client path" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowseRegularBtn" AutomationProperties.Name="Browse for Wizard101 US client" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" ToolTip="Browse"/>
        </Grid>
        <Label Content="Wizard101 Steam client"/>
        <Grid Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="SteamPathBox" AutomationProperties.Name="Wizard101 Steam client path" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowseSteamBtn" AutomationProperties.Name="Browse for Wizard101 Steam client" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" ToolTip="Browse"/>
        </Grid>
        <Label Content="Wizard101 EU client (the Wizard101(EN) install)"/>
        <Grid Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="EuPathBox" AutomationProperties.Name="Wizard101 EU client path" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowseEuBtn" AutomationProperties.Name="Browse for Wizard101 EU client" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" ToolTip="Browse"/>
        </Grid>
        <Label Content="Pirate101 client"/>
        <Grid Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBox Name="PiratePathBox" AutomationProperties.Name="Pirate101 client path" Style="{StaticResource ThemedTextBox}" Margin="0,0,8,0"/>
            <Button Name="BrowsePirateBtn" AutomationProperties.Name="Browse for Pirate101 client" Grid.Column="1" Content="&#xE838;" FontFamily="{StaticResource IconFont}" Style="{StaticResource SecondaryButton}" Padding="12,0" ToolTip="Browse"/>
        </Grid>
        <Grid Margin="0,8,0,0">
            <TextBlock Name="VersionText" Text="" Foreground="{StaticResource MutedBrush}" FontSize="12" VerticalAlignment="Center" HorizontalAlignment="Left"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
                <Button Name="SaveBtn" Content="Save" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
            </StackPanel>
        </Grid>
    </StackPanel>
'@
    $dlg = New-ThemedDialogWindow -title 'Settings' -bodyXaml $body -width 720
    # Which version and build this is: the first thing to ask a player for.
    $dlg.FindName('VersionText').Text = "Version $LauncherVersion ($LauncherBuild)"

    $regularBox = $dlg.FindName('RegularPathBox')
    $steamBox   = $dlg.FindName('SteamPathBox')
    $euBox      = $dlg.FindName('EuPathBox')
    $pirateBox  = $dlg.FindName('PiratePathBox')
    $cancel = $dlg.FindName('CancelBtn')
    $save   = $dlg.FindName('SaveBtn')
    # The personal look lives in its own dialog, so this one stays short enough
    # for a small screen.
    # The button says so while Deathly Gold is still locked to Discord members.
    $goldText = $dlg.FindName('GoldBtnText')
    $labelGold = {
        $goldText.Text = if (Test-GoldUnlocked) { 'Deathly Gold - background, colour and logo' } else { 'Unlock Deathly Gold - for Deathly Wizards Discord members' }
    }
    & $labelGold
    $dlg.FindName('GoldBtn').Add_Click({ Open-DeathlyGold; & $labelGold })

    $scaleRadios = [ordered]@{
        'System' = $dlg.FindName('ScaleSystem')
        '90'     = $dlg.FindName('Scale90')
        '100'    = $dlg.FindName('Scale100')
        '110'    = $dlg.FindName('Scale110')
        '125'    = $dlg.FindName('Scale125')
        '150'    = $dlg.FindName('Scale150')
    }
    $currentScale = [string](Get-AppScale $config)
    if ($scaleRadios.Contains($currentScale)) { $scaleRadios[$currentScale].IsChecked = $true }

    $regularBox.Text = if ($config.RegularClientPath) { $config.RegularClientPath } else { (Resolve-ClientPath $config 'Regular') }
    $steamBox.Text   = if ($config.SteamClientPath)   { $config.SteamClientPath }   else { (Resolve-ClientPath $config 'Steam') }
    $euBox.Text      = if ($config.EuClientPath)      { $config.EuClientPath }      else { (Resolve-ClientPath $config 'Regular' 'Wizard101' 'EU') }
    $pirateBox.Text  = if ($config.PirateClientPath)  { $config.PirateClientPath }  else { (Resolve-ClientPath $config 'Regular' 'Pirate101') }

    # Each browse button carries its text box and the exe it looks for.
    $browseTargets = @(
        @('BrowseRegularBtn', $regularBox, 'WizardGraphicalClient.exe'),
        @('BrowseSteamBtn',   $steamBox,   'WizardGraphicalClient.exe'),
        @('BrowseEuBtn',      $euBox,      'WizardGraphicalClient.exe'),
        @('BrowsePirateBtn',  $pirateBox,  'Pirate.exe')
    )
    foreach ($target in $browseTargets) {
        $button = $dlg.FindName($target[0])
        $button.Tag = @{ Box = $target[1]; Exe = $target[2] }
        $button.Add_Click({
            $ofd = New-Object System.Windows.Forms.OpenFileDialog
            $ofd.Filter = "$($this.Tag.Exe)|$($this.Tag.Exe)"
            if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $this.Tag.Box.Text = $ofd.FileName }
        })
    }

    $save.Add_Click({
        # Start from what is on disk NOW, not the copy read when this dialog
        # opened. Deathly Gold is opened from here and saves its own settings in
        # between, and writing that old copy back silently undid them: a chosen
        # accent colour, background and logo were all gone on the next start.
        # So this dialog only ever writes the settings it owns.
        $fresh = Load-Config
        # Add-Member -Force covers config files saved before a key existed.
        $fresh | Add-Member -NotePropertyName RegularClientPath -NotePropertyValue $regularBox.Text -Force
        $fresh | Add-Member -NotePropertyName SteamClientPath -NotePropertyValue $steamBox.Text -Force
        $fresh | Add-Member -NotePropertyName EuClientPath -NotePropertyValue $euBox.Text -Force
        $fresh | Add-Member -NotePropertyName PirateClientPath -NotePropertyValue $pirateBox.Text -Force
        $chosenScale = 'System'
        foreach ($key in $scaleRadios.Keys) { if ($scaleRadios[$key].IsChecked) { $chosenScale = $key } }
        $fresh | Add-Member -NotePropertyName AppScale -NotePropertyValue $chosenScale -Force
        Save-Config $fresh
        Set-AppScale (Get-AppScale $fresh) $true
        Write-Log -Level INFO -Context @{ appScale = $chosenScale } "Settings saved."
        $dlg.Close()
    })
    $cancel.Add_Click({ $dlg.Close() })

    $dlg.ShowDialog() | Out-Null
}

# The name used before settings had more than client paths.
function Show-SetupDialog { Show-SettingsDialog }

# ---------- Arrange windows ----------
# A gold frame per account that the mouse can drag and resize. DeathlyLauncher
# owns the frames because the game's own window can't be resized (see "Window
# layouts"). A frame starts where the account's saved layout says, else over
# its running game, and otherwise in a tile on the main screen.
#
# Done saves each frame that changed as that account's layout and moves a
# running game straight away, keeping the size it is drawing at; a new size is
# used from that account's next launch. A running game whose frame was left
# alone is not given a layout. Cancel, Esc or the toolbar's X change nothing.
#
# The frames and the toolbar are all always on top, so the toolbar is lifted
# back above the frames whenever one is clicked.

$ArrangeFrameXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Arrange frame" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="CanResize" ShowInTaskbar="False" Topmost="True" ShowActivated="False"
        WindowStartupLocation="Manual" Foreground="#ECEBDF" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13"
        UseLayoutRounding="True" Cursor="SizeAll">
    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="0" ResizeBorderThickness="10" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>
    <Window.Resources>
__THEME__
    </Window.Resources>
    <Window.ContextMenu>
        <ContextMenu>
__PRESETS__
            <MenuItem Header="Fill this screen" Tag="fill"/>
            <MenuItem Header="Exact size..." Tag="exact"/>
            <Separator/>
            <MenuItem Header="Remove title bar" Tag="titlebar"/>
            <MenuItem Header="Use the game's own size" Tag="reset"/>
            <Separator/>
            <MenuItem Header="Done" Tag="done"/>
            <MenuItem Header="Cancel" Tag="cancel"/>
        </ContextMenu>
    </Window.ContextMenu>
    <Grid>
        <!-- Dark enough to read over a busy game picture, light enough to see the game. -->
        <Border Background="#DC141612" BorderBrush="{DynamicResource AccentBrush}" BorderThickness="2">
            <DockPanel>
                <!-- Where the game's title bar will be: 31 pixels, less this 2-pixel outline. -->
                <Border Name="TitleStrip" DockPanel.Dock="Top" Height="29" Background="#F02C302A" BorderBrush="{StaticResource LineStrongBrush}" BorderThickness="0,0,0,1">
                    <TextBlock Name="TitleText" Margin="10,0" VerticalAlignment="Center" FontSize="12" Foreground="{StaticResource MutedBrush}" TextTrimming="CharacterEllipsis"/>
                </Border>
                <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" Margin="16">
                    <TextBlock Name="NameText" FontSize="20" FontWeight="SemiBold" HorizontalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                    <TextBlock Name="SizeText" FontSize="30" FontWeight="SemiBold" Foreground="{DynamicResource AccentBrush}" HorizontalAlignment="Center" Margin="0,2,0,0"/>
                    <TextBlock Name="NoteText" FontSize="12" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,6,0,0"/>
                    <TextBlock Text="Drag to move &#183; drag an edge or corner to resize &#183; right-click for sizes" FontSize="11" Foreground="{StaticResource MutedBrush}" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </StackPanel>
            </DockPanel>
        </Border>
        <!-- Grab marks on the corners and edges. The outer 10 pixels resize. -->
        <Grid IsHitTestVisible="False">
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Left" VerticalAlignment="Top"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Top"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Right" VerticalAlignment="Top"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Left" VerticalAlignment="Center"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Left" VerticalAlignment="Bottom"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Center" VerticalAlignment="Bottom"/>
            <Rectangle Width="10" Height="10" Fill="{DynamicResource AccentBrush}" HorizontalAlignment="Right" VerticalAlignment="Bottom"/>
        </Grid>
    </Grid>
</Window>
'@

# What was being arranged: the frames' records, the screens and the toolbar.
$script:Arrange = $null
# The frames' snapping hook, made once and kept here: WPF only holds window
# hooks weakly, so without this reference it would be collected mid-drag.
$script:ArrangeSnapHook = $null

# Runs one frame or toolbar action. Any error is filed with the step it
# happened in and the rest of Arrange keeps working: an action failing must
# neither close the frames nor take the launcher down.
function Invoke-ArrangeStep([string]$step, [scriptblock]$action) {
    try {
        & $action
    } catch {
        Write-Log -Level ERROR -Source "Arrange.$step" -Context @{ step = $step; frames = @($script:Arrange.Records).Count } -ErrorRecord $_ "Arrange windows could not $step. The frames are still open."
    }
}

# The ticked Wizard101 accounts in launch order, then any other Wizard101
# account whose game is running.
function Get-ArrangeAccounts {
    $list = New-Object System.Collections.Generic.List[object]
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($account in (Get-CheckedAccounts)) {
        if ((Get-AccountGame $account).Name -eq 'Wizard101' -and $names.Add([string]$account.Name)) { $list.Add($account) }
    }
    foreach ($account in (Load-Accounts)) {
        if ((Get-AccountGame $account).Name -ne 'Wizard101' -or $names.Contains([string]$account.Name)) { continue }
        if ((Get-AccountGameWindow $account) -ne [IntPtr]::Zero) {
            $names.Add([string]$account.Name) | Out-Null
            $list.Add($account)
        }
    }
    return , $list.ToArray()
}

# Sets a frame's rectangle, never smaller than the smallest layout.
function Set-ArrangeFrameBounds($record, [int]$x, [int]$y, [int]$width, [int]$height) {
    $min = [WizWindowHelper]::WindowSizeFor($MinDrawingWidth, $MinDrawingHeight, [bool]$record.TitleBar)
    [ArrangeSnap]::SetFrame($record.Handle, $min[0], $min[1])
    [WizWindowHelper]::SetBounds($record.Handle, $x, $y, [math]::Max($width, $min[0]), [math]::Max($height, $min[1]))
    Update-ArrangeFrame $record
}

# The frame's readout: the size the game will draw at, and what Done will do.
function Update-ArrangeFrame($record) {
    if ($record.Handle -eq [IntPtr]::Zero) { return }
    $bounds = [WizWindowHelper]::GetBounds($record.Handle)
    $drawing = [WizWindowHelper]::DrawingSizeFor($bounds[2], $bounds[3], [bool]$record.TitleBar)
    $record.SizeText.Text = '{0} × {1}' -f $drawing[0], $drawing[1]
    $record.TitleStrip.Visibility = if ($record.TitleBar) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    $record.Frame.Opacity = if ($record.Clear) { 0.55 } else { 1.0 }
    $running = $record.Game -ne [IntPtr]::Zero
    $now = $record.GameDrawing
    $record.NoteText.Text = if ($record.Clear) {
        "Goes back to the game's own size and place."
    } elseif ($running -and $now -and $now[0] -gt 0 -and ($now[0] -ne $drawing[0] -or $now[1] -ne $drawing[1])) {
        "Running at $($now[0]) × $($now[1]). It moves when you press Done,`nand opens at this size from its next launch."
    } elseif ($running) {
        'Running. It moves here when you press Done.'
    } else {
        'Opens here at this size from its next launch.'
    }
}

# One of a frame's menu items was clicked.
function Invoke-ArrangeMenu($item) {
    $record = $item.Tag.Record
    switch -Regex ([string]$item.Tag.Action) {
        '^size:(\d+)x(\d+)$' { Set-ArrangeDrawingSize $record ([int]$Matches[1]) ([int]$Matches[2]) }
        '^fill$' {
            $bounds = [WizWindowHelper]::GetBounds($record.Handle)
            $area = [WizWindowHelper]::GetWorkAreaFor($bounds[0], $bounds[1], $bounds[2], $bounds[3])
            $record.Clear = $false
            Set-ArrangeFrameBounds $record $area[0] $area[1] $area[2] $area[3]
        }
        '^exact$' { Show-ArrangeExactSize $record }
        '^titlebar$' {
            # The frame keeps its outline, so tiles stay touching; the drawing
            # size inside it changes by the title bar's height.
            $record.TitleBar = -not $record.TitleBar
            $record.Clear = $false
            $bounds = [WizWindowHelper]::GetBounds($record.Handle)
            Set-ArrangeFrameBounds $record $bounds[0] $bounds[1] $bounds[2] $bounds[3]
            Update-ArrangeToolbar
        }
        '^reset$' { $record.Clear = $true; Update-ArrangeFrame $record }
        '^done$' { Complete-Arrange 'Done' }
        '^cancel$' { Complete-Arrange 'Cancel' }
    }
}

# Resizes a frame for a drawing size, keeping its corner but pulling it back
# onto its screen if the new size would run off the edge.
function Set-ArrangeDrawingSize($record, [int]$width, [int]$height) {
    $size = [WizWindowHelper]::WindowSizeFor($width, $height, [bool]$record.TitleBar)
    $bounds = [WizWindowHelper]::GetBounds($record.Handle)
    $area = [WizWindowHelper]::GetWorkAreaFor($bounds[0], $bounds[1], $bounds[2], $bounds[3])
    $x = [math]::Max($area[0], [math]::Min($bounds[0], $area[0] + $area[2] - $size[0]))
    $y = [math]::Max($area[1], [math]::Min($bounds[1], $area[1] + $area[3] - $size[1]))
    $record.Clear = $false
    Set-ArrangeFrameBounds $record $x $y $size[0] $size[1]
}

# Typed numbers for one frame: the drawing size and the window's corner.
function Show-ArrangeExactSize($record) {
    $bounds = [WizWindowHelper]::GetBounds($record.Handle)
    $drawing = [WizWindowHelper]::DrawingSizeFor($bounds[2], $bounds[3], [bool]$record.TitleBar)
    $body = @'
    <StackPanel>
        <TextBlock Text="Width and height are the size the game draws at. X and Y are the window's top-left corner on screen." TextWrapping="Wrap" Foreground="{StaticResource MutedBrush}" Margin="0,0,0,14"/>
        <Grid>
            <Grid.ColumnDefinitions>
                <ColumnDefinition/>
                <ColumnDefinition Width="12"/>
                <ColumnDefinition/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
                <RowDefinition/>
                <RowDefinition/>
            </Grid.RowDefinitions>
            <StackPanel Grid.Row="0" Grid.Column="0"><Label Content="Width"/><TextBox Name="WidthBox" AutomationProperties.Name="Width" Style="{StaticResource ThemedTextBox}"/></StackPanel>
            <StackPanel Grid.Row="0" Grid.Column="2"><Label Content="Height"/><TextBox Name="HeightBox" AutomationProperties.Name="Height" Style="{StaticResource ThemedTextBox}"/></StackPanel>
            <StackPanel Grid.Row="1" Grid.Column="0"><Label Content="X"/><TextBox Name="XBox" AutomationProperties.Name="X" Style="{StaticResource ThemedTextBox}"/></StackPanel>
            <StackPanel Grid.Row="1" Grid.Column="2"><Label Content="Y"/><TextBox Name="YBox" AutomationProperties.Name="Y" Style="{StaticResource ThemedTextBox}"/></StackPanel>
        </Grid>
        <TextBlock Name="ErrorText" Foreground="{StaticResource DangerBrush}" TextWrapping="Wrap" Visibility="Collapsed" Margin="0,0,0,12"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
            <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
            <Button Name="ApplyBtn" Content="Apply" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
        </StackPanel>
    </StackPanel>
'@
    $dlg = New-ThemedDialogWindow -title "Window size for $($record.Name)" -bodyXaml $body -width 380
    # Above the frames, which are always on top too.
    $dlg.Owner = $script:Arrange.Toolbar
    $dlg.Topmost = $true
    $boxes = [ordered]@{ Width = $dlg.FindName('WidthBox'); Height = $dlg.FindName('HeightBox'); X = $dlg.FindName('XBox'); Y = $dlg.FindName('YBox') }
    $boxes.Width.Text = [string]$drawing[0]; $boxes.Height.Text = [string]$drawing[1]
    $boxes.X.Text = [string]$bounds[0]; $boxes.Y.Text = [string]$bounds[1]
    $errorText = $dlg.FindName('ErrorText')
    $script:ArrangeExact = $null
    $dlg.FindName('CancelBtn').Add_Click({ $dlg.DialogResult = $false })
    $dlg.FindName('ApplyBtn').Add_Click({
        $numbers = @{}
        foreach ($key in $boxes.Keys) {
            $number = 0
            if ([int]::TryParse($boxes[$key].Text.Trim(), [ref]$number)) { $numbers[$key] = $number }
        }
        if ($numbers.Count -ne 4 -or $numbers.Width -lt $MinDrawingWidth -or $numbers.Height -lt $MinDrawingHeight -or $numbers.Width -gt 16384 -or $numbers.Height -gt 16384) {
            $errorText.Text = "Use whole numbers, with a size of at least $MinDrawingWidth x $MinDrawingHeight."
            $errorText.Visibility = [System.Windows.Visibility]::Visible
            return
        }
        $script:ArrangeExact = $numbers
        $dlg.DialogResult = $true
    })
    if ($dlg.ShowDialog() -and $script:ArrangeExact) {
        $n = $script:ArrangeExact
        $size = [WizWindowHelper]::WindowSizeFor($n.Width, $n.Height, [bool]$record.TitleBar)
        $record.Clear = $false
        Set-ArrangeFrameBounds $record $n.X $n.Y $size[0] $size[1]
    }
}

# Every frame side by side, filling a screen's work area.
function Invoke-ArrangeTile($screen) {
    $records = @($script:Arrange.Records | Where-Object { $_.Handle -ne [IntPtr]::Zero })
    $area = [int[]]@($screen[4], $screen[5], $screen[6], $screen[7])
    $tiles = Get-WallLayout $records.Count $area
    $tooSmall = 0
    for ($i = 0; $i -lt $records.Count; $i++) {
        $record = $records[$i]
        $drawing = [WizWindowHelper]::DrawingSizeFor($tiles[$i][2], $tiles[$i][3], [bool]$record.TitleBar)
        if ($drawing[0] -lt $MinDrawingWidth -or $drawing[1] -lt $MinDrawingHeight) { $tooSmall++ }
        $record.Clear = $false
        $record.Touched = $true
        Set-ArrangeFrameBounds $record $tiles[$i][0] $tiles[$i][1] $tiles[$i][2] $tiles[$i][3]
    }
    if ($tooSmall) {
        Write-Log -Level WARN -Context @{ frames = $records.Count; screen = ($area -join ','); minimum = "${MinDrawingWidth}x$MinDrawingHeight" } "$($records.Count) windows don't fit on that screen at the smallest size, $MinDrawingWidth x $MinDrawingHeight, so some frames overlap."
    }
}

function Update-ArrangeToolbar {
    if (-not $script:Arrange -or -not $script:Arrange.TitleBarsText) { return }
    $allFramed = -not @($script:Arrange.Records | Where-Object { -not $_.TitleBar }).Count
    $script:Arrange.TitleBarsText.Text = if ($allFramed) { 'Hide title bars' } else { 'Show title bars' }
}

# Ends Arrange from a frame or the toolbar. Done reads every frame's final
# rectangle now, while the frames still exist.
function Complete-Arrange([string]$result) {
    if (-not $script:Arrange -or $script:Arrange.Result) { return }
    if ($result -eq 'Done') {
        foreach ($record in $script:Arrange.Records) {
            if ($record.Handle -ne [IntPtr]::Zero) { $record.Final = [WizWindowHelper]::GetBounds($record.Handle) }
        }
    }
    $script:Arrange.Result = $result
    $script:Arrange.Toolbar.Close()
}

function New-ArrangeFrame($record) {
    $presets = ($WindowPresets | ForEach-Object { "            <MenuItem Header=`"$($_[0]) × $($_[1])`" Tag=`"size:$($_[0])x$($_[1])`"/>" }) -join "`n"
    [xml]$xaml = $ArrangeFrameXaml.Replace('__THEME__', $ThemeResources).Replace('__PRESETS__', $presets)
    $frame = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
    $frame.Icon = $window.Icon
    $frame.Title = "Arrange: $($record.Name)"
    $record.Frame      = $frame
    $record.SizeText   = $frame.FindName('SizeText')
    $record.NoteText   = $frame.FindName('NoteText')
    $record.TitleStrip = $frame.FindName('TitleStrip')
    $frame.FindName('NameText').Text  = [string]$record.Name
    $frame.FindName('TitleText').Text = "[$($record.Name)] Wizard101"
    $frame.Tag = $record
    # WPF's own units, only until the exact rectangle is set once it has a handle.
    $frame.Left = $record.Rect[0]; $frame.Top = $record.Rect[1]; $frame.Width = $record.Rect[2]; $frame.Height = $record.Rect[3]

    foreach ($item in $frame.ContextMenu.Items) {
        if ($item -isnot [System.Windows.Controls.MenuItem]) { continue }
        $item.Tag = @{ Record = $record; Action = [string]$item.Tag }
        $item.Add_Click({ Invoke-ArrangeStep 'use that menu item' { Invoke-ArrangeMenu $this } })
        if ($item.Tag.Action -eq 'titlebar') { $record.TitleBarItem = $item }
    }
    $frame.Add_ContextMenuOpening({
        $record = $this.Tag
        $record.TitleBarItem.Header = if ($record.TitleBar) { 'Remove title bar' } else { 'Show title bar' }
    })
    $frame.Add_SourceInitialized({
        $record = $this.Tag
        $record.Handle = (New-Object System.Windows.Interop.WindowInteropHelper($this)).Handle
        [System.Windows.Interop.HwndSource]::FromHwnd($record.Handle).AddHook($script:ArrangeSnapHook)
    })
    $frame.Add_MouseLeftButtonDown({
        # DragMove needs the button still down; a click already over has nothing to drag.
        if ($_.ButtonState -eq [System.Windows.Input.MouseButtonState]::Pressed) { $this.DragMove() }
    })
    # Dragging a frame after "Use the game's own size" means it is wanted again.
    $onChanged = {
        $record = $this.Tag
        if ($record.Ready -and $record.Clear) { $record.Clear = $false }
        Invoke-ArrangeStep 'update the frame' { Update-ArrangeFrame $record }
    }
    $frame.Add_SizeChanged($onChanged)
    $frame.Add_LocationChanged($onChanged)
    $frame.Add_Activated({
        if ($script:Arrange -and $script:Arrange.ToolbarHandle -ne [IntPtr]::Zero) { [WizWindowHelper]::RaiseTopmost($script:Arrange.ToolbarHandle) }
    })
    $frame.Add_KeyDown({
        $record = $this.Tag
        $key = $_.Key
        if ($key -eq [System.Windows.Input.Key]::Enter) { Complete-Arrange 'Done'; return }
        if ($key -eq [System.Windows.Input.Key]::Escape) { Complete-Arrange 'Cancel'; return }
        # Arrow keys nudge a pixel at a time, ten with Shift.
        $step = if ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) { 10 } else { 1 }
        $dx = 0; $dy = 0
        switch ($key) {
            ([System.Windows.Input.Key]::Left)  { $dx = -$step }
            ([System.Windows.Input.Key]::Right) { $dx = $step }
            ([System.Windows.Input.Key]::Up)    { $dy = -$step }
            ([System.Windows.Input.Key]::Down)  { $dy = $step }
        }
        if ($dx -or $dy) {
            $bounds = [WizWindowHelper]::GetBounds($record.Handle)
            Invoke-ArrangeStep 'nudge the frame' { Set-ArrangeFrameBounds $record ($bounds[0] + $dx) ($bounds[1] + $dy) $bounds[2] $bounds[3] }
            $_.Handled = $true
        }
    })
    return $frame
}

# Made once the toolbar is on screen: windows that already exist when a
# dialog opens stay disabled until it closes.
function Open-ArrangeFrames {
    foreach ($record in $script:Arrange.Records) {
        New-ArrangeFrame $record | Out-Null
        $record.Frame.Show()
        Set-ArrangeFrameBounds $record $record.Rect[0] $record.Rect[1] $record.Rect[2] $record.Rect[3]
        $record.Initial = [WizWindowHelper]::GetBounds($record.Handle)
        $record.InitialTitleBar = [bool]$record.TitleBar
        $record.Ready = $true
    }
    if ($script:Arrange.ToolbarHandle -ne [IntPtr]::Zero) { [WizWindowHelper]::RaiseTopmost($script:Arrange.ToolbarHandle) }
    $script:Arrange.Toolbar.Activate() | Out-Null
}

function Close-ArrangeFrames {
    if (-not $script:Arrange) { return }
    foreach ($record in $script:Arrange.Records) {
        if ($record.Frame) { $record.Frame.Close(); $record.Frame = $null }
    }
    [ArrangeSnap]::Clear()
}

function New-ArrangeToolbar {
    $screenItems = for ($i = 0; $i -lt $script:Arrange.Screens.Count; $i++) {
        $s = $script:Arrange.Screens[$i]
        $label = if ($s[8]) { "Main screen, $($s[2]) × $($s[3])" } else { "Screen $($i + 1), $($s[2]) × $($s[3])" }
        "<MenuItem Header=`"$(Escape-Xml $label)`" Tag=`"$i`"/>"
    }
    $body = @"
    <StackPanel>
        <TextBlock TextWrapping="Wrap" Foreground="{StaticResource MutedBrush}" Text="Drag a gold frame to move it, and drag its edges or corners to resize it. Right-click a frame for set sizes and the title bar. A running game moves when you press Done; a new size is used from that account's next launch."/>
        <StackPanel Orientation="Horizontal" Margin="0,16,0,0">
            <Button Name="TileBtn" Style="{StaticResource SecondaryButton}" Padding="12,7" ToolTip="Lay the frames side by side, filling a screen">
                <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE8A9;" FontFamily="{StaticResource IconFont}" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock Text="Tile" Margin="8,0,0,0" VerticalAlignment="Center"/>
                </StackPanel>
                <Button.ContextMenu>
                    <ContextMenu>
                        $($screenItems -join "`n")
                    </ContextMenu>
                </Button.ContextMenu>
            </Button>
            <Button Name="TitleBarsBtn" Style="{StaticResource SecondaryButton}" Padding="12,7" Margin="8,0,0,0">
                <TextBlock Name="TitleBarsText" Text="Hide title bars"/>
            </Button>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
            <Button Name="CancelBtn" Content="Cancel" Style="{StaticResource SecondaryButton}"/>
            <Button Name="DoneBtn" Content="Done" Style="{StaticResource PrimaryButton}" Margin="8,0,0,0"/>
        </StackPanel>
    </StackPanel>
"@
    $dlg = New-ThemedDialogWindow -title 'Arrange windows' -bodyXaml $body -width 470
    $dlg.Topmost = $true
    $script:Arrange.Toolbar = $dlg
    $script:Arrange.TitleBarsText = $dlg.FindName('TitleBarsText')
    $dlg.Add_SourceInitialized({ $script:Arrange.ToolbarHandle = (New-Object System.Windows.Interop.WindowInteropHelper($this)).Handle })
    $dlg.Add_ContentRendered({ Invoke-ArrangeStep 'open the frames' { Open-ArrangeFrames } })
    $dlg.Add_KeyDown({ if ($_.Key -eq [System.Windows.Input.Key]::Enter) { Complete-Arrange 'Done' } })
    $dlg.FindName('DoneBtn').Add_Click({ Complete-Arrange 'Done' })
    $dlg.FindName('CancelBtn').Add_Click({ Complete-Arrange 'Cancel' })

    $tile = $dlg.FindName('TileBtn')
    foreach ($item in $tile.ContextMenu.Items) {
        $item.Add_Click({ Invoke-ArrangeStep 'tile the frames' { Invoke-ArrangeTile $script:Arrange.Screens[[int]$this.Tag] } })
    }
    $tile.Add_Click({
        if ($script:Arrange.Screens.Count -eq 1) {
            Invoke-ArrangeStep 'tile the frames' { Invoke-ArrangeTile $script:Arrange.Screens[0] }
            return
        }
        $menu = $this.ContextMenu
        $menu.PlacementTarget = $this
        $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
        $menu.IsOpen = $true
    })
    $dlg.FindName('TitleBarsBtn').Add_Click({
        Invoke-ArrangeStep 'change the title bars' {
            $show = @($script:Arrange.Records | Where-Object { -not $_.TitleBar }).Count -gt 0
            foreach ($record in $script:Arrange.Records) {
                if ($record.Handle -eq [IntPtr]::Zero) { continue }
                $record.TitleBar = $show
                $record.Clear = $false
                $bounds = [WizWindowHelper]::GetBounds($record.Handle)
                Set-ArrangeFrameBounds $record $bounds[0] $bounds[1] $bounds[2] $bounds[3]
            }
            Update-ArrangeToolbar
        }
    })
    Update-ArrangeToolbar
    return $dlg
}

# Done: saves the frames that changed and moves their running games.
function Save-ArrangedWindows {
    $windows = @{}
    $moved = New-Object System.Collections.Generic.List[string]
    foreach ($record in $script:Arrange.Records) {
        $final = $record.Final
        if (-not $final) { continue }
        $changed = $record.Touched -or $record.Clear -or ([bool]$record.TitleBar -ne $record.InitialTitleBar) -or (($final -join ',') -ne ($record.Initial -join ','))
        if (-not $changed) { continue }
        if ($record.Clear) { $windows[$record.Name] = $null; continue }
        $windows[$record.Name] = @{ X = $final[0]; Y = $final[1]; Width = $final[2]; Height = $final[3]; TitleBar = [bool]$record.TitleBar }
        if ($record.Game -eq [IntPtr]::Zero -or -not [WizWindowHelper]::Exists($record.Game)) { continue }
        # A running game keeps the size it is drawing at, so its picture and
        # clicks stay right; only its place and title bar change now.
        [WizWindowHelper]::RestoreWindow($record.Game)
        $drawing = [WizWindowHelper]::GetDrawingSize($record.Game)
        $after = [WizWindowHelper]::PlaceGameWindow($record.Game, $final[0], $final[1], $drawing[0], $drawing[1], [bool]$record.TitleBar)
        if ($after[0] -ne $drawing[0] -or $after[1] -ne $drawing[1]) {
            Write-Log -Level WARN -Context @{ account = $record.Name; drawing = ($drawing -join 'x'); after = ($after -join 'x') } "'$($record.Name)' changed size while being moved. If its picture looks stretched, close it and launch it again."
        }
        $moved.Add($record.Name)
    }
    if (-not $windows.Count) {
        Write-Log -Level INFO -Context @{ frames = @($script:Arrange.Records).Count } 'No window changes to save.'
        return
    }
    Save-AccountWindows $windows
    $saved = @($windows.Keys | Where-Object { $null -ne $windows[$_] })
    $cleared = @($windows.Keys | Where-Object { $null -eq $windows[$_] })
    $parts = @()
    if ($saved.Count) { $parts += "Saved the window for $($saved -join ', ')" }
    if ($cleared.Count) { $parts += "$($cleared -join ', ') back to the game's own size" }
    $note = if ($moved.Count) { ' Running games were moved; a new size is used from the next launch.' } else { '' }
    Write-Log -Level INFO -Context @{ saved = $saved.Count; cleared = $cleared.Count; moved = $moved.Count } "$($parts -join '; ').$note"
}

function Show-ArrangeWindows([object[]]$accounts) {
    if (-not $script:ArrangeSnapHook) {
        $script:ArrangeSnapHook = [Delegate]::CreateDelegate([System.Windows.Interop.HwndSourceHook], [ArrangeSnap].GetMethod('Hook'))
    }
    # The main screen first, then left to right and top to bottom.
    $screens = @([WizWindowHelper]::GetScreens() | Sort-Object @{ Expression = { $_[8] }; Descending = $true }, @{ Expression = { $_[0] } }, @{ Expression = { $_[1] } })
    $main = $screens[0]
    $records = New-Object System.Collections.Generic.List[object]
    foreach ($account in $accounts) {
        $record = @{
            Name = [string]$account.Name; Game = [IntPtr]::Zero; GameDrawing = $null; Rect = $null; TitleBar = $true
            Touched = $false; Clear = $false; Ready = $false; Frame = $null; Handle = [IntPtr]::Zero
            Initial = $null; InitialTitleBar = $true; Final = $null; TitleBarItem = $null
            SizeText = $null; NoteText = $null; TitleStrip = $null
        }
        # A saved layout comes first, even over a running game: it can hold a
        # new size that game has not started with yet, and must not be lost by
        # arranging again before the next launch.
        $layout = Get-AccountWindow $account
        if ($layout) {
            $record.Rect = [int[]]@($layout.X, $layout.Y, $layout.Width, $layout.Height)
            $record.TitleBar = [bool]$layout.TitleBar
        }
        $game = Get-AccountGameWindow $account
        if ($game -ne [IntPtr]::Zero) {
            $record.Game = $game
            if (-not [WizWindowHelper]::IsMinimized($game)) {
                $record.GameDrawing = [WizWindowHelper]::GetDrawingSize($game)
                if (-not $record.Rect) {
                    $bounds = [WizWindowHelper]::GetVisibleBounds($game)
                    $record.Rect = [int[]]$bounds[0..3]
                    $record.TitleBar = [bool]$bounds[4]
                }
            }
        }
        $records.Add($record)
    }
    # Frames with nowhere to be yet take their place in a tile on the main screen.
    $tiles = Get-WallLayout $records.Count ([int[]]@($main[4], $main[5], $main[6], $main[7]))
    for ($i = 0; $i -lt $records.Count; $i++) {
        if (-not $records[$i].Rect) { $records[$i].Rect = $tiles[$i]; $records[$i].Touched = $true }
    }

    $script:Arrange = @{ Records = $records; Screens = $screens; Toolbar = $null; ToolbarHandle = [IntPtr]::Zero; TitleBarsText = $null; Result = $null }
    try {
        (New-ArrangeToolbar).ShowDialog() | Out-Null
    } finally {
        Close-ArrangeFrames
    }
    if ($script:Arrange.Result -eq 'Done') {
        Save-ArrangedWindows
    } else {
        Write-Log -Level DEBUG -Context @{ frames = $records.Count } 'Arrange windows was cancelled; nothing changed.'
    }
}

# ---------- Main window events ----------

$window.Add_SourceInitialized({
    [WizWindowHelper]::SetRoundedCorners((New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle)
})
# A maximized borderless window reaches past the screen edges by its resize
# border, so the frame is pulled in while maximized.
$window.Add_StateChanged({
    $inset = if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) { 7 } else { 0 }
    $WindowFrame.Margin = New-Object System.Windows.Thickness($inset)
})
$MinimizeButton.Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
$CloseButton.Add_Click({ $window.Close() })

$DiscordButton.ToolTip = "Join our guild Discord: $DiscordInviteUrl"
$DiscordButton.Add_Click({
    try {
        Start-Process $DiscordInviteUrl
    } catch {
        # Any error: opening a link must never take the launcher down, and the
        # full cause is kept in the log.
        Write-Log -Level ERROR -Source 'DiscordButton.Click' -Context @{ url = $DiscordInviteUrl } -ErrorRecord $_ "Could not open the Discord invite. The link is $DiscordInviteUrl"
    }
})

$SetupButton.Add_Click({ Show-SetupDialog })

# ---------- Update button ----------

# Looks for a newer release and shows the Update button when there is one.
function Show-LauncherUpdate {
    $script:PendingUpdate = Get-LauncherUpdate
    if (-not $script:PendingUpdate) { return }
    $number = $script:PendingUpdate.Tag -replace '^[vV]', ''
    $UpdateButtonText.Text = "Update to $number"
    $UpdateButton.ToolTip = "Download version $number and restart DeathlyLauncher. Your accounts and settings are kept."
    $UpdateButton.Visibility = [System.Windows.Visibility]::Visible
    Write-Log -Level INFO -Source 'Show-LauncherUpdate' -Context @{ version = $LauncherVersion; latest = $script:PendingUpdate.Tag } "DeathlyLauncher $number is available. Click 'Update to $number' at the top to install it."
}

$UpdateButton.Add_Click({
    $release = $script:PendingUpdate
    if (-not $release) { return }
    # Updating closes this window, which would abandon a login half typed.
    if ($script:Launching -or $script:ClosingGames) {
        Write-Log -Level WARN -Source 'UpdateButton.Click' 'Wait for the games to finish starting or closing, then update.'
        return
    }
    $label = $UpdateButtonText.Text
    $UpdateButton.IsEnabled = $false
    $UpdateButtonText.Text = 'Downloading...'
    try {
        Write-Log -Level INFO -Source 'UpdateButton.Click' -Context @{ version = $LauncherVersion; latest = $release.Tag } "Downloading DeathlyLauncher $($release.Tag)..."
        $setup = Save-LauncherUpdateFile $release
        Set-LauncherUpdateAttempted $release.Tag
        Write-Log -Level INFO -Source 'UpdateButton.Click' -Context @{ latest = $release.Tag } "Installing DeathlyLauncher $($release.Tag). It reopens by itself in a moment."
        # Plain Start-Process, on purpose: it starts the setup file through the
        # Windows shell, which passes on none of this process's handles. Started
        # any other way, setup would hold DeathlyLauncher.exe's error pipe open,
        # that program would never exit, and its file could never be replaced.
        Start-Process -FilePath $setup -ArgumentList '/update', "/wait:$PID"
        $window.Close()
    } catch {
        # Deliberately any error: no connection, a download that fails its
        # checks, a setup file Windows will not start. The player keeps the
        # version they have and is told where to get the new one by hand.
        Write-Log -Level ERROR -Source 'UpdateButton.Click' -Context @{ latest = $release.Tag } -ErrorRecord $_ "The update could not be installed, so this version keeps running. You can download it yourself from $LauncherUpdatePageUrl"
        $UpdateButtonText.Text = $label
        $UpdateButton.IsEnabled = $true
    }
})

$CloseGamesButton.Add_Click({
    try {
        Invoke-CloseAllGames
    } catch {
        # Any error: closing games must never take the launcher down.
        Write-Log -Level ERROR -Source 'CloseGamesButton.Click' -Context @{ step = 'close every game'; timeoutSeconds = $CloseGamesTimeoutSeconds } -ErrorRecord $_ 'Closing the games stopped because of an error. Some may still be open.'
    }
})

$ArrangeButton.Add_Click({
    $accounts = @()
    try {
        # Returned as one array already, like Get-CheckedAccounts; @() would nest it.
        $accounts = Get-ArrangeAccounts
        if (-not $accounts.Count) {
            Write-Log -Level WARN -Source 'ArrangeButton.Click' -Context @{ ticked = @(Get-CheckedAccountNames (Load-Config)).Count } 'Tick the Wizard101 accounts to arrange, or start their games first.'
            return
        }
        Show-ArrangeWindows $accounts
    } catch {
        # Any error: arranging is an extra, and must never take the launcher down.
        # The frames are already closed by Show-ArrangeWindows.
        Write-Log -Level ERROR -Source 'ArrangeButton.Click' -Context @{ accounts = (@($accounts | ForEach-Object { $_.Name }) -join ', ') } -ErrorRecord $_ 'Arrange windows stopped because of an error. Layouts not yet saved were left as they were.'
    }
})

$LogsButton.Add_Click({
    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$LogDir`""
})

$addAccount = {
    $result = Show-AddAccountDialog
    if (-not $result) { return }
    $accounts = Load-Accounts
    if ($accounts | Where-Object { $_.Name -eq $result.Name }) {
        Write-Log -Level WARN -Source 'AddAccount' -Context @{ account = $result.Name } "An account named '$($result.Name)' already exists."
        return
    }
    $accounts += [pscustomobject]@{
        Name              = $result.Name
        Username          = $result.Username
        EncryptedPassword = Protect-PasswordText $result.Password
        Game              = $result.Game
        Region            = $result.Region
        ClientType        = $result.ClientType
    }
    Save-Accounts $accounts
    Refresh-AccountList
    Write-Log -Level INFO -Source 'AddAccount' -Context @{ account = $result.Name; game = $result.Game; region = $result.Region; clientType = $result.ClientType } "Account '$($result.Name)' saved. Tick it to include it in the next launch."
}
$AddButton.Add_Click($addAccount)
$EmptyAddButton.Add_Click($addAccount)

# Clicking Select all while some are ticked ticks all; while all are ticked, clears all.
$SelectAllBox.Add_Click({
    $checkAll = [bool]$SelectAllBox.IsChecked
    foreach ($box in $script:RowChecks) { $box.IsChecked = $checkAll }
    if ($checkAll) {
        Save-CheckedAccountNames @($script:RowChecks | ForEach-Object { [string]$_.Tag })
    } else {
        Save-CheckedAccountNames @()
    }
    Update-LaunchState
})

$ActivityButton.Add_Click({
    if ($ActivityPanel.Visibility -eq [System.Windows.Visibility]::Visible) {
        $ActivityPanel.Visibility = [System.Windows.Visibility]::Collapsed
        $ActivityChevron.Text = [string][char]0xE70D
    } else {
        $ActivityPanel.Visibility = [System.Windows.Visibility]::Visible
        $ActivityChevron.Text = [string][char]0xE70E
        $LogBox.ScrollToEnd()
    }
})

$EventsButton.Add_Click({
    if ($EventsPanel.Visibility -eq [System.Windows.Visibility]::Visible) {
        $EventsPanel.Visibility = [System.Windows.Visibility]::Collapsed
        $EventsChevron.Text = [string][char]0xE70D
    } else {
        $EventsPanel.Visibility = [System.Windows.Visibility]::Visible
        $EventsChevron.Text = [string][char]0xE70E
    }
})

# The waits below can run for minutes on the Steam path, and this GUI is
# single-threaded, so a plain Start-Sleep would freeze the window and hide the
# log messages. Wait-Responsive sleeps while still pumping the WPF dispatcher,
# which is the WPF equivalent of DoEvents.
function Wait-Responsive([int]$milliseconds) {
    $until = (Get-Date).AddMilliseconds($milliseconds)
    while ((Get-Date) -lt $until) {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [System.Windows.Threading.DispatcherOperationCallback]{ param($f) $f.Continue = $false; return $null },
            $frame) | Out-Null
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 50
    }
}

# The game's client windows, by window class. A generic class (Pirate101's
# "Client") only counts on a window owned by the game's own process.
function Find-GameWindows($game) {
    $handles = New-Object 'System.Collections.Generic.List[IntPtr]'
    $pids = $null
    if ($game.WindowClassNeedsProcess) {
        $pids = @(Get-Process -Name $game.ProcessNames -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    }
    foreach ($class in $game.WindowClasses) {
        foreach ($h in [WizWindowHelper]::FindWindowsByClassName($class)) {
            $hp = [IntPtr]$h
            if ($null -ne $pids -and $pids -notcontains [WizWindowHelper]::GetProcessIdOf($hp)) { continue }
            if (-not $handles.Contains($hp)) { $handles.Add($hp) }
        }
    }
    # Emitted unrolled on purpose; callers wrap in @() so 0 and 1 results behave.
    return $handles.ToArray()
}

function Find-WindowsByProcesses([string[]]$processNames) {
    $handles = New-Object 'System.Collections.Generic.List[IntPtr]'
    $pids = @(Get-Process -Name $processNames -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($pids.Count) {
        foreach ($h in [WizWindowHelper]::FindVisibleWindowsByProcessIds([int[]]$pids)) {
            $hp = [IntPtr]$h
            if ($TransientWindowClasses -contains [WizWindowHelper]::GetClassNameOf($hp)) { continue }
            if (-not $handles.Contains($hp)) { $handles.Add($hp) }
        }
    }
    return $handles.ToArray()
}

function Get-GameWindowSnapshot($game) {
    $all = @(Find-GameWindows $game) + @(Find-WindowsByProcesses $game.ProcessNames)
    return , ([System.Collections.Generic.HashSet[IntPtr]]::new([IntPtr[]]$all))
}

# Polls for a window that was not open before the launch, so a client or
# launcher already running is never mistaken for the one just started.
#
# The window CLASS is authoritative and is polled for the whole timeout. The
# game client puts up a transient "SplashWnd" - already titled "Wizard101" -
# about four seconds before the real login window exists, so matching on the
# owning process first would grab the splash, pass the title check instantly and
# type the credentials into a window that is about to be destroyed. That is
# exactly what broke both logins. Process matching is a last resort, used only
# if no class match ever appears.
function Wait-ForNewGameWindow($game, $before, [int]$timeoutSeconds) {
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        foreach ($h in @(Find-GameWindows $game)) {
            if (-not $before.Contains([IntPtr]$h)) { return [IntPtr]$h }
        }
        Wait-Responsive 200
    }
    foreach ($h in @(Find-WindowsByProcesses $game.ProcessNames)) {
        if (-not $before.Contains([IntPtr]$h)) {
            Write-Log -Level WARN -Context @{ game = $game.Name; windowClasses = ($game.WindowClasses -join ','); timeoutSeconds = $timeoutSeconds } "No '$($game.WindowClasses -join ''', ''')' window appeared - falling back to a window owned by the game process."
            return [IntPtr]$h
        }
    }
    return [IntPtr]::Zero
}

# Posts the credentials straight to the window's message queue (WM_CHAR) rather
# than simulating global keystrokes. Each field is cleared with backspaces first
# so a pre-filled "remember me" value is replaced, not appended to.
function Send-CredentialsToWindow($handle, $account) {
    $plainPwd = Unprotect-PasswordText $account.EncryptedPassword
    try {
        $clearField = [string][char]8 * 40
        [WizWindowHelper]::SendChars($handle, $clearField)
        [WizWindowHelper]::SendChars($handle, $account.Username)
        # Tab and Enter go as whole key presses: a Tab sent as WM_CHAR alone
        # leaves the focus on the account box, and the password lands there.
        [WizWindowHelper]::PressKey($handle, 9)
        [WizWindowHelper]::SendChars($handle, $clearField)
        [WizWindowHelper]::SendChars($handle, $plainPwd)
        [WizWindowHelper]::PressKey($handle, 13)
    } finally {
        $plainPwd = $null
    }
}

# Waits for the game client to finish loading, then fills its login screen.
function Send-LoginToWindow($handle, $account, [int]$titleTimeoutSeconds) {
    $game = Get-AccountGame $account
    $titleDeadline = (Get-Date).AddSeconds($titleTimeoutSeconds)
    while ((Get-Date) -lt $titleDeadline -and [WizWindowHelper]::GetWindowTitle($handle) -ne $game.ReadyTitle) {
        Wait-Responsive 200
    }
    if ([WizWindowHelper]::GetWindowTitle($handle) -ne $game.ReadyTitle) {
        Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $titleTimeoutSeconds; windowTitle = [WizWindowHelper]::GetWindowTitle($handle) } "'$($account.Name)' is still loading after $titleTimeoutSeconds seconds - filling the login anyway."
    }
    Wait-Responsive 1500

    Send-CredentialsToWindow $handle $account
    [WizWindowHelper]::SetTitle($handle, "[$($account.Name)] $($game.Name)") | Out-Null
    # Usually the process already remembered at start; recorded again in case the
    # window belongs to another one (Steam can start the game a second way).
    Register-RunningGame $account ([int][WizWindowHelper]::GetProcessIdOf($handle))
    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name } "Auto-filled login for '$($account.Name)'."
}

# ---------- Update detection ----------
# How an update is spotted is described with the settings near the top of this
# file. Everything here runs on the UI thread, so waits use Wait-Responsive.

function Get-UpdateCheckEnabled($config) {
    $value = $config.UpdateCheck
    if ($null -eq $value) { return $true }
    if ($value -is [bool]) { return $value }
    return -not ("$value" -match '^\s*(false|0|no|off)\s*$')
}

# WizardGraphicalClient.exe lives in <install>\Bin.
function Get-InstallRoot([string]$clientPath) {
    return Split-Path (Split-Path $clientPath -Parent) -Parent
}

# The installed version, e.g. "r806919.Wizard_1_610", or $null if unreadable.
function Get-InstalledRevision([string]$binDir) {
    $file = Join-Path $binDir 'revision.dat'
    if (-not (Test-Path $file)) { return $null }
    try {
        $text = ([IO.File]::ReadAllText($file)).Trim()
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        # e.g. the game or its patcher has it open. The caller reports the version
        # as unconfirmed and logs in anyway.
        Write-Log -Level DEBUG -Context @{ file = $file } -ErrorRecord $_ 'revision.dat could not be read.'
        return $null
    }
    if ($text -match '^r\d+\.\S+$') { return $text }
    return $null
}

# The game and launcher keep their logs open while running, so logs are read
# with sharing allowed rather than with Get-Content. Lines are emitted one by
# one; callers wrap the call in @().
#
# Only the last $tailBytes of the file are read. Callers want the lines written
# in the last few seconds, and the game's log is never rotated: a Steam copy's
# WizardClient.log can grow to gigabytes, and reading it whole every poll ran
# PowerShell out of memory (System.OutOfMemoryException from ReadToEnd).
function Read-SharedTextLines([string]$path, [long]$tailBytes = 4MB) {
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        $stream = New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
        try {
            # The byte-order mark is only seen at the start of the file, so the
            # encoding is worked out before seeking past it.
            $bom = New-Object byte[] 3
            $bomLength = $stream.Read($bom, 0, 3)
            $encoding = [Text.Encoding]::UTF8
            $charSize = 1
            if ($bomLength -ge 2 -and $bom[0] -eq 0xFF -and $bom[1] -eq 0xFE) { $encoding = [Text.Encoding]::Unicode; $charSize = 2 }
            elseif ($bomLength -ge 2 -and $bom[0] -eq 0xFE -and $bom[1] -eq 0xFF) { $encoding = [Text.Encoding]::BigEndianUnicode; $charSize = 2 }
            $skipFirst = $false
            if ($stream.Length -gt $tailBytes) {
                $start = $stream.Length - $tailBytes
                $start -= $start % $charSize
                $stream.Seek($start, [IO.SeekOrigin]::Begin) | Out-Null
                # Landed mid-line: that partial line is dropped.
                $skipFirst = $true
            } else {
                $stream.Seek(0, [IO.SeekOrigin]::Begin) | Out-Null
            }
            $reader = New-Object IO.StreamReader($stream, $encoding, (-not $skipFirst))
            if ($skipFirst) { $reader.ReadLine() | Out-Null }
            while ($null -ne ($line = $reader.ReadLine())) { $lines.Add($line) }
        } finally {
            $stream.Dispose()
        }
    } catch [System.IO.IOException], [System.UnauthorizedAccessException] {
        # Polled every couple of seconds while a game starts: a log that does not
        # exist yet, or is briefly locked, is the normal case. Logging each poll
        # would bury everything else, so it stays quiet.
        return
    }
    $lines
}

# Log lines written since a given moment. Game and launcher logs both start each
# line with a timestamp such as "09/15/26 00:06:04", so lines left over from an
# earlier run - or from another copy sharing the log - are skipped.
function Get-LogLinesSince([string[]]$paths, [datetime]$since) {
    $cutoff = $since.AddSeconds(-2)
    $culture = [Globalization.CultureInfo]::InvariantCulture
    foreach ($path in $paths) {
        if (-not $path -or -not (Test-Path $path)) { continue }
        foreach ($line in @(Read-SharedTextLines $path)) {
            if ($line.Length -lt 17) { continue }
            $stamp = [datetime]::MinValue
            if (-not [datetime]::TryParseExact($line.Substring(0, 17), 'MM/dd/yy HH:mm:ss', $culture, [Globalization.DateTimeStyles]::None, [ref]$stamp)) { continue }
            if ($stamp -ge $cutoff) { $line }
        }
    }
}

# The game's own log: Wizard101 Bin\WizardClient.log, Pirate101 Bin\Logs\Captains.log.
function Get-ClientLogLinesSince($game, [string]$binDir, [datetime]$since) {
    $logDir = if ($game.ClientLogDir) { Join-Path $binDir $game.ClientLogDir } else { $binDir }
    $paths = @(Get-ChildItem -Path $logDir -Filter $game.ClientLogFilter -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    if ($paths.Count) { Get-LogLinesSince $paths $since }
}

# Compares the installed version with the one the update server reported to
# this launch of the game. Returns @{ State; Installed; Server } where State is
# 'Current', 'Outdated' or 'Unknown'. Waits up to $timeoutSeconds for the game
# to write the server's answer.
function Test-ClientUpToDate($game, [string]$binDir, [datetime]$since, [int]$timeoutSeconds) {
    $installed = Get-InstalledRevision $binDir
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
    while ($true) {
        $server = $null
        foreach ($line in @(Get-ClientLogLinesSince $game $binDir $since)) {
            if ($line -match $OutOfDatePattern) {
                return @{ State = 'Outdated'; Installed = $installed; Server = 'a newer version' }
            }
            if ($line -match $ServerRevisionPattern) { $server = $Matches[1] }
        }
        if ($server) {
            if (-not $installed)        { return @{ State = 'Unknown';  Installed = $null;      Server = $server } }
            if ($server -eq $installed) { return @{ State = 'Current';  Installed = $installed; Server = $server } }
            return @{ State = 'Outdated'; Installed = $installed; Server = $server }
        }
        if ((Get-Date) -ge $deadline) { return @{ State = 'Unknown'; Installed = $installed; Server = $null } }
        Wait-Responsive 500
    }
}

# After the login is typed into the game: watches its log for the login
# server's answer. Returns 'Accepted', 'OutOfDate', 'Rejected:<code>' or
# 'NoAnswer'. Returns as soon as the answer is in, so a normal login adds no wait.
function Wait-ForLoginResult($game, [string]$binDir, [datetime]$since, [int]$timeoutSeconds) {
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
    $refusedAt = $null
    while ($true) {
        $code = $null
        foreach ($line in @(Get-ClientLogLinesSince $game $binDir $since)) {
            if ($line -match $OutOfDatePattern) { return 'OutOfDate' }
            if ($line -match $LoginResponsePattern) { $code = [int]$Matches[1] }
        }
        if ($null -ne $code) {
            if ($code -eq 0) { return 'Accepted' }
            # Give the game a moment to log why, in case it is an out-of-date refusal.
            if (-not $refusedAt) { $refusedAt = Get-Date }
            elseif (((Get-Date) - $refusedAt).TotalSeconds -ge 2) { return "Rejected:$code" }
        } elseif ((Get-Date) -ge $deadline) {
            return 'NoAnswer'
        }
        Wait-Responsive 500
    }
}

# Closes a game copy that was started by this launch but will not be used. It
# is only on the login screen, so forcing it closed if it lingers loses nothing.
function Stop-GameProcess($process) {
    if (-not $process) { return }
    try {
        $process.CloseMainWindow() | Out-Null
    } catch [System.InvalidOperationException] {
        # It has already exited, which is what this was for.
        return
    }
    $deadline = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $deadline) {
        $process.Refresh()
        if ($process.HasExited) { return }
        Wait-Responsive 250
    }
    # The error is kept, not thrown away: it only matters if the game is still
    # running afterwards, because then the update cannot replace its files.
    $stopErrors = $null
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue -ErrorVariable stopErrors
    Wait-Responsive 1000
    $process.Refresh()
    if (-not $process.HasExited) {
        Write-Log -Level WARN -Context @{ pid = $process.Id; process = $process.ProcessName; waitedSeconds = 9 } -ErrorRecord (@($stopErrors) | Select-Object -First 1) 'A game window would not close, so the update may not be able to replace its files.'
    }
}

function Stop-GameWindow($handle) {
    $gamePid = [WizWindowHelper]::GetProcessIdOf($handle)
    if ($gamePid -gt 0) { Stop-GameProcess (Get-Process -Id $gamePid -ErrorAction SilentlyContinue) }
}

function Get-ClientsFromInstall($game, [string]$installRoot) {
    Get-Process -Name $game.ProcessNames -ErrorAction SilentlyContinue | Where-Object { Test-ProcessUnder $_ $installRoot }
}

# Game copies from this install that were started by the current launch.
function Stop-ClientsStartedSince($game, [string]$installRoot, [datetime]$since) {
    foreach ($p in @(Get-ClientsFromInstall $game $installRoot)) {
        $startedAt = $null
        # .StartTime of a process this user may not read comes back empty rather
        # than failing (measured), so there is nothing to catch.
        $startedAt = $p.StartTime
        if ($startedAt -and $startedAt -ge $since.AddSeconds(-2)) { Stop-GameProcess $p }
    }
}

# ---------- Closing games ----------
# Close games shuts every Wizard101 and Pirate101 game on this PC - the Steam
# copy and games opened without DeathlyLauncher too - and a row's Close game
# shuts just that account's game. Each game is first asked to close, as its X
# would; at the login screen that is enough (measured). One still running after
# $CloseGamesTimeoutSeconds is forced closed: in the world the game may ask
# "quit?" first, and nobody is there to answer. The games are asked all at once,
# so closing six takes no longer than closing one.

# Every open game: one entry per game process, with its window and, when
# DeathlyLauncher knows it, the account it is playing.
function Get-OpenGames {
    $known = @{}
    foreach ($entry in @(Get-RunningGames)) { $known[[int]$entry.pid] = [string]$entry.account }
    $open = New-Object System.Collections.Generic.List[object]
    $seen = New-Object 'System.Collections.Generic.HashSet[int]'
    # Wizard101 first, then Pirate101.
    foreach ($name in @($Games.Keys | Sort-Object -Descending)) {
        $game = $Games[$name]
        foreach ($h in @(Find-GameWindows $game)) {
            $hp = [IntPtr]$h
            if (-not [WizWindowHelper]::IsShown($hp)) { continue }
            $gamePid = [WizWindowHelper]::GetProcessIdOf($hp)
            if ($gamePid -le 0 -or -not $seen.Add($gamePid)) { continue }
            $account = $known[$gamePid]
            if (-not $account -and (Get-GameWindowTitle $hp) -match '^\[(.+)\] ') { $account = $Matches[1] }
            $open.Add([pscustomobject]@{ Game = $game.Name; ProcessId = $gamePid; Handle = $hp; Account = $account })
        }
    }
    return , $open.ToArray()
}

# "Main, Alt, 1 other Wizard101 game and 1 Pirate101 game": accounts by name,
# games DeathlyLauncher doesn't know counted per game.
function Format-OpenGames($open) {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($g in @($open | Where-Object { $_.Account })) { $parts.Add([string]$g.Account) }
    foreach ($gameName in @($open | Where-Object { -not $_.Account } | ForEach-Object { $_.Game } | Select-Object -Unique)) {
        $count = @($open | Where-Object { -not $_.Account -and $_.Game -eq $gameName }).Count
        $other = if (@($open | Where-Object { $_.Account -and $_.Game -eq $gameName }).Count) { 'other ' } else { '' }
        $parts.Add("$count $other$gameName game$(if ($count -ne 1) { 's' })")
    }
    if ($parts.Count -le 1) { return ($parts -join '') }
    return (($parts[0..($parts.Count - 2)]) -join ', ') + ' and ' + $parts[$parts.Count - 1]
}

# Closes $open (entries from Get-OpenGames) as described above, with the rest
# of the launcher locked meanwhile. Returns the games that closed when asked,
# those that had to be forced, and any that would not close.
function Close-Games($open, [string]$source) {
    $result = [pscustomobject]@{
        Closed = New-Object System.Collections.Generic.List[object]
        Forced = New-Object System.Collections.Generic.List[object]
        Failed = New-Object System.Collections.Generic.List[object]
    }
    $script:ClosingGames = $true
    Update-LaunchState
    try {
        $processes = @{}
        foreach ($g in $open) {
            # Finding nothing means it has already closed.
            $process = Get-Process -Id $g.ProcessId -ErrorAction SilentlyContinue
            if ($process) { $processes[$g.ProcessId] = $process }
            [WizWindowHelper]::RequestClose($g.Handle) | Out-Null
        }
        $deadline = (Get-Date).AddSeconds($CloseGamesTimeoutSeconds)
        while ((Get-Date) -lt $deadline -and @($processes.Values | Where-Object { $_.Refresh(); -not $_.HasExited }).Count) {
            Wait-Responsive 250
        }
        foreach ($g in $open) {
            $process = $processes[$g.ProcessId]
            if (-not $process -or $process.HasExited) { $result.Closed.Add($g); continue }
            $stopErrors = $null
            Stop-Process -Id $g.ProcessId -Force -ErrorAction SilentlyContinue -ErrorVariable stopErrors
            $gone = (Get-Date).AddSeconds(3)
            while ((Get-Date) -lt $gone -and -not $process.HasExited) { Wait-Responsive 100; $process.Refresh() }
            $what = if ($g.Account) { "The game for '$($g.Account)'" } else { "A $($g.Game) game (process $($g.ProcessId))" }
            $context = @{ game = $g.Game; account = $g.Account; pid = $g.ProcessId; waitedSeconds = $CloseGamesTimeoutSeconds }
            if ($process.HasExited) {
                $result.Forced.Add($g)
                Write-Log -Level WARN -Source $source -Context $context "$what did not close when asked, so it was forced closed."
            } else {
                $result.Failed.Add($g)
                Write-Log -Level ERROR -Source $source -Context $context -ErrorRecord (@($stopErrors) | Select-Object -First 1) "$what could not be closed. Close it from the Task Manager."
            }
        }
    } finally {
        $script:ClosingGames = $false
        Update-LaunchState
    }
    # Added one by one: "+" on these typed lists fails ("Argument types do not match").
    $done = New-Object System.Collections.Generic.List[object]
    foreach ($g in $result.Closed) { $done.Add($g) }
    foreach ($g in $result.Forced) { $done.Add($g) }
    if ($done.Count) {
        Write-Log -Source $source -Context @{ closed = $result.Closed.Count; forced = $result.Forced.Count; failed = $result.Failed.Count } "Closed $(Format-OpenGames $done)."
    }
    return $result
}

function Invoke-CloseAllGames {
    $open = Get-OpenGames
    if (-not $open.Count) {
        Write-Log -Source 'CloseGamesButton.Click' 'No Wizard101 or Pirate101 games are open.'
        return
    }
    $count = if ($open.Count -eq 1) { '1 game' } else { "$($open.Count) games" }
    $confirmed = Show-ConfirmDialog 'Close games' "Close $count`: $(Format-OpenGames $open)? A character in a battle leaves it, as if you had quit." 'Close games'
    if (-not $confirmed) { return }
    Close-Games $open 'CloseGamesButton.Click' | Out-Null
}

# A row's Close game: just that account's game, found the same way as for
# "already running" (running.json, then its window title).
function Invoke-CloseAccountGame($account) {
    $handle = Get-AccountGameWindow $account
    if ($handle -eq [IntPtr]::Zero) {
        Write-Log -Source 'CloseGame' -Context @{ account = $account.Name } "'$($account.Name)' has no game open."
        return
    }
    $confirmed = Show-ConfirmDialog 'Close game' "Close the game for '$($account.Name)'? A character in a battle leaves it, as if you had quit." 'Close game'
    if (-not $confirmed) { return }
    $open = @([pscustomobject]@{ Game = (Get-AccountGame $account).Name; ProcessId = [WizWindowHelper]::GetProcessIdOf($handle); Handle = $handle; Account = [string]$account.Name })
    Close-Games $open 'CloseGame' | Out-Null
}

# Updates an install through its official Wizard101 launcher by logging in
# there. The launcher downloads the update and then starts the game, already
# logged in, so nothing is typed into the game afterwards.
function Invoke-UpdateThenLogin($account, $config, [string]$clientPath) {
    $game = Get-AccountGame $account
    # $clientPath is the account's own install, so an EU account is updated by
    # the EU install's launcher, which signs in to the EU servers. Only a launcher
    # running from that install is filled in (Wait-ForLauncherDialog below).
    $installRoot = Get-InstallRoot $clientPath
    $key = $installRoot.ToLowerInvariant()
    if ($script:UpdateAttempted.ContainsKey($key)) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; updatesThisLaunch = $script:UpdateAttempted.Count } "Skipped '$($account.Name)': this $($game.Name) install was just sent through an update and still looks out of date. Open $($game.Name) through its official launcher to check."
        return
    }
    $script:UpdateAttempted[$key] = $true

    if (@(Get-ClientsFromInstall $game $installRoot).Count) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; openClients = @(Get-ClientsFromInstall $game $installRoot).Count } "$($game.Name) needs an update, but other game windows from the same install are still open and the update can't replace files they are using. Close them, then launch '$($account.Name)' again."
        return
    }

    if (Test-SteamAccount $account) {
        Start-Process "steam://rungameid/$(Get-SteamAppId $config)" | Out-Null
    } else {
        $starter = Join-Path $installRoot $game.Starter
        if (-not (Test-Path $starter)) {
            Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; launcher = $starter } "Could not find the official $($game.Name) launcher at $starter. Open $($game.Name) normally to update it."
            return
        }
        Start-Process -FilePath $starter -WorkingDirectory $installRoot | Out-Null
    }
    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; viaSteam = [bool](Test-SteamAccount $account) } "Opened the official $($game.Name) launcher to download the update for '$($account.Name)'..."

    $dialog = Wait-ForLauncherDialog $game $SteamWindowTimeoutSeconds $installRoot
    if ($dialog -eq [IntPtr]::Zero) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; installRoot = $installRoot; timeoutSeconds = $SteamWindowTimeoutSeconds } "The official launcher did not appear for '$($account.Name)'. Open $($game.Name) normally to update it."
        return
    }
    Invoke-LauncherLogin $dialog $account $config $UpdateClientTimeoutSeconds $installRoot
}

# For when the game never showed its login screen: if its log shows it is out
# of date, closes what is left of it and updates. Returns $true if it did.
function Invoke-UpdateIfGameReportedOutdated($account, $config, [string]$clientPath, [datetime]$launchedAt) {
    if (-not (Get-UpdateCheckEnabled $config)) { return $false }
    $game = Get-AccountGame $account
    $check = Test-ClientUpToDate $game (Split-Path $clientPath -Parent) $launchedAt 0
    if ($check.State -ne 'Outdated') { return $false }
    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installedRevision = $check.Installed; serverRevision = $check.Server } "$($game.Name) has been updated (installed $($check.Installed), current $($check.Server)). Updating '$($account.Name)' first..."
    Stop-ClientsStartedSince $game (Get-InstallRoot $clientPath) $launchedAt
    Invoke-UpdateThenLogin $account $config $clientPath
    return $true
}

# Runs once the game's login screen is up after a quick start, regular or
# Steam: checks for an update before typing anything, logs in, then watches for
# an out-of-date refusal in case the version check could not tell.
function Complete-QuickLogin($handle, $account, $config, [string]$clientPath, [datetime]$launchedAt) {
    $checkUpdates = Get-UpdateCheckEnabled $config
    $binDir = Split-Path $clientPath -Parent
    $game = Get-AccountGame $account

    if ($checkUpdates) {
        $check = Test-ClientUpToDate $game $binDir $launchedAt $UpdateCheckTimeoutSeconds
        if ($check.State -eq 'Outdated') {
            Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; installedRevision = $check.Installed; serverRevision = $check.Server } "$($game.Name) has been updated (installed $($check.Installed), current $($check.Server)). Closing the old game without logging in and updating '$($account.Name)' first..."
            Stop-GameWindow $handle
            Invoke-UpdateThenLogin $account $config $clientPath
            return
        }
        if ($check.State -eq 'Unknown') {
            Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; waitedSeconds = $UpdateCheckTimeoutSeconds; installedRevision = $check.Installed } "Could not confirm the game version for '$($account.Name)'. Logging in anyway."
        }
    }

    Send-LoginToWindow $handle $account $RegularTitleTimeoutSeconds
    if (-not $checkUpdates) { return }

    $result = Wait-ForLoginResult $game $binDir $launchedAt $LoginResultTimeoutSeconds
    if ($result -eq 'OutOfDate') {
        Write-Log -Level WARN -Context @{ account = $account.Name; game = $game.Name; loginResult = $result } "The login server says this copy of $($game.Name) is out of date. Closing it and updating '$($account.Name)'..."
        Stop-GameWindow $handle
        Invoke-UpdateThenLogin $account $config $clientPath
    } elseif ($result -like 'Rejected:*') {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; loginResult = $result } "The login server refused '$($account.Name)' (error $($result.Substring(9))). Check the username and password with Reveal Password."
    }
}

function Auto-FillLogin($account, $config) {
    $game = Get-AccountGame $account
    # Steam accounts never come here, so this is always the regular client (for
    # EU, the separate EU install).
    $region = Get-AccountRegion $account
    $clientPath = Resolve-ClientPath $config 'Regular' $game.Name $region
    if (-not $clientPath) {
        Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; region = $region } "Could not find the $($game.Name) $region client for '$($account.Name)'. Use Configure Paths."
        return
    }
    $workDir = Split-Path $clientPath -Parent
    $before = Get-GameWindowSnapshot $game
    Set-AccountResolution $account $clientPath

    $launchedAt = Get-Date
    $client = Start-Process -FilePath $clientPath -WorkingDirectory $workDir -PassThru -ArgumentList @(
        '-L', (Get-LoginServer $account $config), $config.LoginPort, '-A', 'English'
    )
    # Remembered from the moment it starts, so a second Launch is refused even
    # while this one is still on its login screen.
    Register-RunningGame $account $client.Id
    Write-Log -Level INFO -Context @{ account = $account.Name; game = $game.Name; region = $region; loginServer = (Get-LoginServer $account $config); port = $config.LoginPort } "Launched '$($account.Name)' ($(Get-AccountLabel $account)), waiting for login screen..."

    $handle = Wait-ForNewGameWindow $game $before $RegularWindowTimeoutSeconds
    if ($handle -eq [IntPtr]::Zero) {
        if (-not (Invoke-UpdateIfGameReportedOutdated $account $config $clientPath $launchedAt)) {
            Write-Log -Level ERROR -Context @{ account = $account.Name; game = $game.Name; timeoutSeconds = $RegularWindowTimeoutSeconds; waitedSeconds = [int]((Get-Date) - $launchedAt).TotalSeconds } "Could not detect the game window for '$($account.Name)'. Log in manually."
        }
        return
    }
    Set-AccountWindowPlacement $handle $account
    Complete-QuickLogin $handle $account $config $clientPath $launchedAt
}

$LaunchButton.Add_Click({
    # The button is off while games are closing; a click queued just before still ends here.
    if ($script:ClosingGames) { return }
    $toLaunch = Get-CheckedAccounts
    if (-not $toLaunch.Count) { Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ ticked = 0 } 'Tick at least one account to launch.'; return }

    # Launching pumps the dispatcher while it waits, so the controls stay
    # clickable unless they are explicitly locked - that would start a second
    # launch on top of the one in progress.
    $script:Launching = $true
    Update-LaunchState
    try {
        $config = Load-Config
        $UpdateAttempted.Clear()
        $steamLaunched = $false
        foreach ($account in $toLaunch) {
            if ($null -eq (Get-AccountPassword $account)) {
                Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ account = $account.Name; reason = 'password not decryptable by this Windows user' } "Skipped '$($account.Name)': $UnreadablePasswordHint"
                continue
            }
            # Each account is its own operation: one that fails unexpectedly is an
            # ERROR with its context, and the rest still launch, rather than the
            # whole launcher stopping.
            try {
                # Never the same account twice on this computer.
                $running = Find-RunningAccount $account
                if ($running) {
                    $as = if ($running.As -and $running.As -ne [string]$account.Name) { " (saved here as '$($running.As)')" } else { '' }
                    Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{
                        account = $account.Name; game = (Get-AccountGame $account).Name; region = (Get-AccountRegion $account)
                        pid = $running.ProcessId; detectedBy = $running.By; runningAs = $running.As
                    } "Skipped '$($account.Name)': that account is already running on this computer$as. Close its game first to launch it again."
                    continue
                }
                if (Test-SteamAccount $account) {
                    if ($steamLaunched) {
                        Write-Log -Level WARN -Source 'LaunchButton.Click' -Context @{ account = $account.Name; clientType = 'Steam' } "Skipped '$($account.Name)': Steam only runs one copy of the game at a time. Launch it after closing the other Steam client."
                        continue
                    }
                    Start-SteamAccount $account $config
                    $steamLaunched = $true
                } else {
                    Auto-FillLogin $account $config
                }
            } catch {
                Write-Log -Level ERROR -Source 'LaunchButton.Click' -Context @{
                    account = $account.Name; game = (Get-AccountGame $account).Name; region = (Get-AccountRegion $account); steam = [bool](Test-SteamAccount $account)
                } -ErrorRecord $_ "Launching '$($account.Name)' failed unexpectedly. The other accounts carry on."
            }
        }
    } finally {
        $script:Launching = $false
        Update-LaunchState
    }
})

# ---------- Startup ----------

$script:Launching = $false
$script:ClosingGames = $false
$script:RowChecks = New-Object System.Collections.Generic.List[object]
$script:RowBadges = @{}
$startupConfig = Load-Config
# The Deathly Gold look, or the normal one while Deathly Gold is locked.
$startupLook = Get-LookConfig
$script:LogoImage = Get-LogoImage (Get-LogoImagePath $startupLook)
Set-LogoFill $HeaderLogo
Set-LogoFill $EmptyLogo
Set-BackgroundPicture (Get-BackgroundImagePath $startupLook)
Set-SurfaceTranslucency ([bool](Get-BackgroundImagePath $startupLook))
Set-AppScale (Get-AppScale $startupConfig) $true

# Taskbar and Alt+Tab icon: a chosen logo picture first, then the icon built by
# Build-Setup.ps1, then the guild logo.
foreach ($iconFile in @((Get-PicturePath $startupLook.LogoImage), $IconPath, $LogoPath) | Where-Object { $_ }) {
    if (-not (Test-Path $iconFile)) { continue }
    try {
        $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($iconFile)))
        break
    } catch {
        # Any error, like the pictures: the first candidate is the player's own
        # logo, a saved setting, so it must fall through rather than crash every start.
        Write-Log -Level WARN -Source 'Startup' -Context @{ icon = $iconFile } -ErrorRecord $_ 'A window icon could not be used, so the next one is tried.'
    }
}

if (-not (Test-Path $ConfigPath)) {
    Write-Log -Level INFO -Source 'Startup' "First run - configure your client paths."
    Show-SetupDialog
}
# Accounts from older versions move out of the program folder before they are listed.
$accountsMove = $null
try {
    $accountsMove = Move-AccountsToProfile
} catch {
    # Whatever Move-AccountsToProfile does not handle itself: the accounts stay
    # where they are and the launcher still starts with those in the profile.
    $accountsMove = [pscustomobject]@{ Level = 'ERROR'; Message = 'Could not move accounts.json out of the program folder.'; Context = @{ file = $LegacyAccountsPath }; Error = $_ }
}
Refresh-AccountList
Write-Log -Source 'Startup' -Context @{ accounts = @($script:Accounts).Count } 'DeathlyLauncher ready.'
# After "ready", so the result of the move is what stays in the status bar.
if ($accountsMove) {
    Write-Log -Level $accountsMove.Level -Source 'Move-AccountsToProfile' -Context $accountsMove.Context -ErrorRecord $accountsMove.Error $accountsMove.Message
}

# After the window is on screen, so a slow or unreachable API delays nothing
# the player sees. Update-EventsCache pumps the dispatcher while it waits.
$window.Add_ContentRendered({
    Refresh-EventsList (Update-EventsCache)
    # Also after the window is up, and for the same reason: they ask GitHub
    # and Discord.
    Show-LauncherUpdate
    Update-GoldMembership
})

$window.ShowDialog() | Out-Null

} catch {
    # The one place the whole launcher stops, so the one FATAL. Deliberately any
    # error: nothing gets past here unrecorded.
    Write-LogEvent -Level FATAL -Source 'DeathlyLauncher' -Message 'DeathlyLauncher stopped because of an unhandled error.' -ErrorRecord $_ -Context @{
        windowOpen = [bool]($window -and $window.IsVisible)
        launching  = [bool]$script:Launching
    }
    $errorText = $_ | Out-String
    $errorText += "`r`n" + ($_.Exception | Out-String)
    $errorText += "`r`nAt: " + $_.ScriptStackTrace
    Add-Type -AssemblyName PresentationFramework
    [System.Windows.MessageBox]::Show("DeathlyLauncher stopped because of an error. The details were saved in:`r`n$LogDir`r`n`r`n$errorText", 'DeathlyLauncher Error') | Out-Null
}

# DeathlyLauncher.exe treats any other exit code as a failed start. A crash above
# has already been shown and logged.
exit 0

#Requires -Version 5.1
<#
    QuickLauncher for Wizard101 and Pirate101
    - Stores accounts in the Windows profile (%APPDATA%\DeathlyLauncher), with
      passwords encrypted via Windows DPAPI
      (ConvertFrom-SecureString), so the encrypted blob can only be
      decrypted by the same Windows user on the same machine.
    - Supports Wizard101 on the US or EU servers, and Pirate101 (US servers only).
    - Supports launching the regular (KingsIsle) client or, for Wizard101 US,
      the Steam client.
    - Supports launching multiple accounts at once (multi-boxing), like MilkLauncher.

    Login is NOT automated. Two different injection techniques were tried
    (global SendKeys, and MilkLauncher's own SendMessageW/WM_CHAR technique)
    and both got this account flagged/rejected or locked by KingsIsle's
    anti-fraud system, and the login field doesn't accept clipboard paste
    either. So credentials are never auto-typed or auto-submitted: use the
    "Reveal password" menu option to read a saved password and type it in
    yourself.
#>

param(
    [switch]$Setup
)

$ErrorActionPreference = 'Stop'

$ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigPath   = Join-Path $ScriptDir 'config.json'
# Accounts live in the Windows user's profile, not next to the scripts, so
# sharing or zipping this folder never includes them (same file as
# DeathlyLauncher.ps1). Older versions kept them in the folder; see
# Move-AccountsToProfile.
$AccountsPath       = Join-Path $env:APPDATA 'DeathlyLauncher\accounts.json'
$LegacyAccountsPath = Join-Path $ScriptDir 'accounts.json'

$DefaultRegularPath = 'C:\ProgramData\KingsIsle Entertainment\Wizard101\Bin\WizardGraphicalClient.exe'
$DefaultSteamPaths   = @(
    'C:\Program Files (x86)\Steam\steamapps\common\Wizard101\Bin\WizardGraphicalClient.exe',
    'C:\Program Files\Steam\steamapps\common\Wizard101\Bin\WizardGraphicalClient.exe'
)
$DefaultPiratePath  = 'C:\ProgramData\KingsIsle Entertainment\Pirate101\Bin\Pirate.exe'
# Wizard101 EU is its own install, with its own servers and game version.
$DefaultEuPath      = 'C:\ProgramData\KingsIsle Entertainment\Wizard101(EN)\Bin\WizardGraphicalClient.exe'

# Login servers per game and region (same table as DeathlyLauncher.ps1).
# Pirate101 only has US servers. Accounts saved before the Game/Region fields
# existed are Wizard101 US. The EU server is the one in the Wizard101(EN)
# install's PatchConfig.xml.
$LoginServers = @{
    Wizard101 = @{ US = 'login.us.wizard101.com'; EU = 'login-en.eu.wizard101.com' }
    Pirate101 = @{ US = 'login.us.pirate101.com' }
}

# ---------- Storage helpers ----------

function Load-Config {
    if (Test-Path $ConfigPath) {
        return Get-Content $ConfigPath -Raw | ConvertFrom-Json
    }
    return [pscustomobject]@{
        RegularClientPath = ''
        SteamClientPath   = ''
        PirateClientPath  = ''
        EuClientPath      = ''
        LoginPort         = 12000
        SteamAppId        = 799960
    }
}

function Save-Config($config) {
    $config | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Load-Accounts {
    if (Test-Path $AccountsPath) {
        $data = Get-Content $AccountsPath -Raw | ConvertFrom-Json
        if ($null -eq $data) { return , @() }
        # The leading comma prevents PowerShell from unrolling a 1-element array
        # back into a bare object when the function's output is captured.
        return , @($data)
    }
    return , @()
}

function Save-Accounts($accounts) {
    # -InputObject (not pipe) prevents PowerShell from unwrapping a single-element
    # array into a bare JSON object instead of a JSON array.
    $json = ConvertTo-Json -InputObject @($accounts) -Depth 4
    New-Item -ItemType Directory -Force -Path (Split-Path $AccountsPath -Parent) | Out-Null
    Set-Content -Path $AccountsPath -Value $json -Encoding UTF8
}

# ---------- Account game / server helpers ----------

function Get-AccountGame($account) {
    foreach ($name in $LoginServers.Keys) { if ($name -eq $account.Game) { return $name } }
    return 'Wizard101'
}

function Get-AccountRegion($account) {
    foreach ($region in $LoginServers[(Get-AccountGame $account)].Keys) { if ($region -eq $account.Region) { return $region } }
    return 'US'
}

# ---------- Accounts already running ----------
# Shared with DeathlyLauncher through running.json: the same account (the same
# login on the same game server) is never launched twice on this computer. See
# DeathlyLauncher.ps1 for how it works. Get-AccountIdentity must build exactly
# the key DeathlyLauncher builds, or the two would not recognise each other's games.
$RunningPath = Join-Path $env:LOCALAPPDATA 'DeathlyLauncher\running.json'

function Get-AccountIdentity($account) {
    $key = '{0}|{1}|{2}' -f (Get-AccountGame $account), (Get-AccountRegion $account), ([string]$account.Username).Trim().ToLowerInvariant()
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') })
    } finally {
        $sha.Dispose()
    }
}

function Get-RunningGames {
    if (-not (Test-Path -LiteralPath $RunningPath)) { return }
    try {
        $raw = [IO.File]::ReadAllText($RunningPath)
        $data = if ($raw.Trim()) { $raw | ConvertFrom-Json } else { $null }
    } catch [System.IO.IOException], [System.UnauthorizedAccessException], [System.ArgumentException] {
        Write-Host "running.json could not be read ($($_.Exception.Message)), so games started earlier are not recognised as running." -ForegroundColor Yellow
        return
    }
    foreach ($entry in @($data)) {
        if (-not $entry -or -not $entry.pid) { continue }
        $process = Get-Process -Id ([int]$entry.pid) -ErrorAction SilentlyContinue
        if ($process -and $process.StartTime -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq [string]$entry.started) {
            $entry
        }
    }
}

function Register-RunningGame($account, [int]$processId) {
    if ($processId -le 0) { return }
    # The game already closed: there is nothing to remember.
    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
    if (-not $process -or -not $process.StartTime) { return }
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
        Write-Host "Could not remember that '$($account.Name)' is running ($($_.Exception.Message)), so launching it again will not be blocked." -ForegroundColor Yellow
    }
}

# QuickLauncher has no window helpers, so it goes by the remembered processes only.
function Find-RunningAccount($account) {
    $identity = Get-AccountIdentity $account
    foreach ($entry in @(Get-RunningGames)) {
        if ($entry.identity -eq $identity) {
            return [pscustomobject]@{ By = 'process'; ProcessId = [int]$entry.pid; As = [string]$entry.account }
        }
    }
    return $null
}

# Steam launching is only set up for Wizard101 US. Any other account runs its
# regular client, even if accounts.json says Steam.
function Test-SteamAccount($account) {
    return $account.ClientType -eq 'Steam' -and (Get-AccountGame $account) -eq 'Wizard101' -and (Get-AccountRegion $account) -eq 'US'
}

# e.g. "Wizard101 EU, Regular"
function Get-AccountLabel($account) {
    $clientType = if (Test-SteamAccount $account) { 'Steam' } else { 'Regular' }
    return "$(Get-AccountGame $account) $(Get-AccountRegion $account), $clientType"
}

# ---------- Crypto helpers (Windows DPAPI, per-user) ----------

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
        # FormatException: the saved value is damaged. The menu shows the account
        # as unreadable; anything else is a real fault and is not hidden.
        return $null
    }
}

# ---------- Accounts file location ----------
# Older versions kept accounts.json next to the scripts, where sharing or
# zipping the folder would include it. It is moved into the Windows profile
# ($AccountsPath), but only when it belongs to this Windows user: if none of its
# passwords decrypt here, it came with someone else's copy and is left alone.
# Returns a message to show, or $null when there was nothing to report.
function Move-AccountsToProfile {
    if (-not (Test-Path -LiteralPath $LegacyAccountsPath)) { return $null }

    $legacy = @()
    try {
        $data = Get-Content -LiteralPath $LegacyAccountsPath -Raw | ConvertFrom-Json
        if ($null -ne $data) { $legacy = @($data) }
    } catch [System.Management.Automation.ItemNotFoundException], [System.IO.IOException], [System.UnauthorizedAccessException], [System.ArgumentException] {
        # Unreadable, or not valid JSON (ConvertFrom-Json throws ArgumentException).
        return "accounts.json in the program folder could not be read ($($_.Exception.GetType().Name): $($_.Exception.Message)), so it was left where it is."
    }
    if (-not $legacy.Count) {
        Remove-Item -LiteralPath $LegacyAccountsPath -Force
        return $null
    }
    if (-not @($legacy | Where-Object { $null -ne (Get-AccountPassword $_) }).Count) {
        return "accounts.json in the program folder was saved by another Windows user or on another PC, so it was not imported. Delete it if it isn't yours."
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
            return "accounts.json could not be copied to $AccountsPath, so it was left in the program folder."
        }
    }
    Remove-Item -LiteralPath $LegacyAccountsPath -Force
    return "Moved $added account(s) from the program folder to $AccountsPath."
}

# ---------- Client path resolution ----------

function Resolve-ClientPath($config, [string]$clientType, [string]$game = 'Wizard101', [string]$region = 'US') {
    if ($game -eq 'Pirate101') {
        if ($config.PirateClientPath -and (Test-Path $config.PirateClientPath)) {
            return $config.PirateClientPath
        }
        if (Test-Path $DefaultPiratePath) { return $DefaultPiratePath }
        return $null
    }
    # EU is a different game version, so it never falls back to the US copy.
    if ($region -eq 'EU') {
        if ($config.EuClientPath -and (Test-Path $config.EuClientPath)) {
            return $config.EuClientPath
        }
        if (Test-Path $DefaultEuPath) { return $DefaultEuPath }
        return $null
    }
    if ($clientType -eq 'Steam') {
        if ($config.SteamClientPath -and (Test-Path $config.SteamClientPath)) {
            return $config.SteamClientPath
        }
        foreach ($p in $DefaultSteamPaths) {
            if (Test-Path $p) { return $p }
        }
        return $null
    } else {
        if ($config.RegularClientPath -and (Test-Path $config.RegularClientPath)) {
            return $config.RegularClientPath
        }
        if (Test-Path $DefaultRegularPath) { return $DefaultRegularPath }
        return $null
    }
}

function Run-Setup {
    $config = Load-Config

    Write-Host "`n--- Configure client paths ---" -ForegroundColor Cyan
    $regular = Resolve-ClientPath $config 'Regular'
    Write-Host "Detected regular Wizard101 client: $(if ($regular) { $regular } else { '(not found)' })"
    $regularInput = Read-Host "Path to regular WizardGraphicalClient.exe (Enter to keep detected/default)"
    if ($regularInput) { $config.RegularClientPath = $regularInput }
    elseif ($regular)  { $config.RegularClientPath = $regular }

    $steam = Resolve-ClientPath $config 'Steam'
    Write-Host "Detected Steam Wizard101 client: $(if ($steam) { $steam } else { '(not found)' })"
    $steamInput = Read-Host "Path to Steam WizardGraphicalClient.exe (Enter to keep detected/default)"
    if ($steamInput) { $config.SteamClientPath = $steamInput }
    elseif ($steam)  { $config.SteamClientPath = $steam }

    $eu = Resolve-ClientPath $config 'Regular' 'Wizard101' 'EU'
    Write-Host "Detected Wizard101 EU client: $(if ($eu) { $eu } else { '(not found)' })"
    $euInput = Read-Host "Path to Wizard101 EU WizardGraphicalClient.exe, in Wizard101(EN) (Enter to keep detected/default)"
    # Config files saved before EU support have no EuClientPath yet.
    if ($euInput) { $config | Add-Member -NotePropertyName EuClientPath -NotePropertyValue $euInput -Force }
    elseif ($eu)  { $config | Add-Member -NotePropertyName EuClientPath -NotePropertyValue $eu -Force }

    $pirate = Resolve-ClientPath $config 'Regular' 'Pirate101'
    Write-Host "Detected Pirate101 client: $(if ($pirate) { $pirate } else { '(not found)' })"
    $pirateInput = Read-Host "Path to Pirate101 Pirate.exe (Enter to keep detected/default)"
    # Config files saved before Pirate101 support have no PirateClientPath yet.
    if ($pirateInput) { $config | Add-Member -NotePropertyName PirateClientPath -NotePropertyValue $pirateInput -Force }
    elseif ($pirate)  { $config | Add-Member -NotePropertyName PirateClientPath -NotePropertyValue $pirate -Force }

    Save-Config $config
    Write-Host "Configuration saved to $ConfigPath" -ForegroundColor Green
}

# ---------- Account management ----------

function Add-Account {
    Write-Host "`n--- Add account ---" -ForegroundColor Cyan
    $name = Read-Host "Display name (e.g. 'Main', 'Farmer1')"
    if (-not $name) { Write-Host "Cancelled."; return }

    $accounts = Load-Accounts
    if ($accounts | Where-Object { $_.Name -eq $name }) {
        Write-Host "An account named '$name' already exists." -ForegroundColor Yellow
        return
    }

    $gameChoice = Read-Host "Game - (W)izard101 or (P)irate101 [W]"
    $game = if ($gameChoice -match '^[Pp]') { 'Pirate101' } else { 'Wizard101' }

    # Pirate101 only has US servers, and Steam is Wizard101 US only.
    $region = 'US'
    if ($game -eq 'Wizard101') {
        $regionChoice = Read-Host "Server - (U)S or (E)U [U]"
        if ($regionChoice -match '^[Ee]') { $region = 'EU' }
    }
    $clientType = 'Regular'
    if ($game -eq 'Wizard101' -and $region -eq 'US') {
        $clientChoice = Read-Host "Client type - (R)egular or (S)team [R]"
        if ($clientChoice -match '^[Ss]') { $clientType = 'Steam' }
    }

    $username = Read-Host "$game username"
    $securePwd = Read-Host "$game password" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePwd)
    $plainPwd = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

    $encryptedPwd = Protect-PasswordText $plainPwd
    $plainPwd = $null

    $accounts += [pscustomobject]@{
        Name              = $name
        Username          = $username
        EncryptedPassword = $encryptedPwd
        Game              = $game
        Region            = $region
        ClientType        = $clientType
    }
    Save-Accounts $accounts
    Write-Host "Account '$name' ($game $region, $clientType) saved (password encrypted with your Windows user profile)." -ForegroundColor Green
}

function Remove-Account {
    $accounts = Load-Accounts
    if (-not $accounts.Count) { Write-Host "No saved accounts."; return }
    List-Accounts
    $name = Read-Host "`nName of account to remove"
    $remaining = $accounts | Where-Object { $_.Name -ne $name }
    if ($remaining.Count -eq $accounts.Count) {
        Write-Host "No account named '$name'." -ForegroundColor Yellow
        return
    }
    Save-Accounts $remaining
    Write-Host "Removed '$name'." -ForegroundColor Green
}

function List-Accounts {
    $accounts = Load-Accounts
    if (-not $accounts.Count) { Write-Host "No saved accounts."; return }
    Write-Host "`nSaved accounts:" -ForegroundColor Cyan
    $i = 1
    foreach ($a in $accounts) {
        $note = if ($null -eq (Get-AccountPassword $a)) { '  - password unreadable here' } else { '' }
        Write-Host ("  [{0}] {1}  (user: {2}, {3}){4}" -f $i, $a.Name, $a.Username, (Get-AccountLabel $a), $note)
        $i++
    }
}

function Reveal-Password {
    $accounts = Load-Accounts
    if (-not $accounts.Count) { Write-Host "No saved accounts."; return }
    List-Accounts
    $name = Read-Host "`nName of account to reveal password for"
    $account = $accounts | Where-Object { $_.Name -eq $name }
    if (-not $account) { Write-Host "No account named '$name'." -ForegroundColor Yellow; return }
    $plainPwd = Get-AccountPassword $account
    if ($null -eq $plainPwd) {
        Write-Host "The password for '$name' can't be decrypted here: it was saved by another Windows user or on another PC. Remove the account and add it again." -ForegroundColor Yellow
        return
    }
    Write-Host "Password for '$name': $plainPwd" -ForegroundColor Cyan
    $plainPwd = $null
}

# ---------- Launching ----------

function Launch-One($account, $config) {
    # Never the same account twice on this computer (shared with DeathlyLauncher).
    $running = Find-RunningAccount $account
    if ($running) {
        $as = if ($running.As -and $running.As -ne [string]$account.Name) { " (saved as '$($running.As)')" } else { '' }
        Write-Host "Skipped '$($account.Name)': that account is already running on this computer$as. Close its game first to launch it again." -ForegroundColor Yellow
        return
    }
    if (Test-SteamAccount $account) {
        # Steam accounts can't log in with username/password (the login server
        # rejects it); they need the session token Steam's own launcher gets.
        # Steam signs in as whichever Steam user is logged in.
        $appId = if ($config.SteamAppId) { $config.SteamAppId } else { 799960 }
        Start-Process "steam://rungameid/$appId" | Out-Null
        Write-Host "Launched '$($account.Name)' via Steam (signs in as the Steam account currently logged in to Steam)." -ForegroundColor Green
        return
    }

    $game = Get-AccountGame $account
    $region = Get-AccountRegion $account
    # EU Wizard101 runs from its own install, never the US one.
    $clientPath = Resolve-ClientPath $config 'Regular' $game $region
    if (-not $clientPath) {
        Write-Host "Could not find the $game $region client for '$($account.Name)'. Run setup first (-Setup)." -ForegroundColor Red
        return
    }

    $workDir = Split-Path $clientPath -Parent
    # config.json can replace a server: "LoginServers": { "Wizard101": { "EU": "..." } }
    $loginServer = $config.LoginServers.$game.$region
    if (-not $loginServer) { $loginServer = $LoginServers[$game][$region] }
    $loginPort = if ($config.LoginPort) { $config.LoginPort } else { 12000 }

    # Plain launch only. Two different automated-injection techniques (global
    # SendKeys, and MilkLauncher's own SendMessageW/WM_CHAR technique) both
    # got this account flagged/locked by KingsIsle's anti-fraud system, and
    # the login field doesn't accept clipboard paste either - so credentials
    # are never auto-submitted. Use "6) Reveal password" to read it, then
    # type it into the login screen yourself.
    $client = Start-Process -FilePath $clientPath -WorkingDirectory $workDir -PassThru -ArgumentList @(
        '-L', $loginServer, $loginPort,
        '-A', 'English'
    )
    Register-RunningGame $account $client.Id
    Write-Host "Launched '$($account.Name)' ($(Get-AccountLabel $account)). Username: $($account.Username)" -ForegroundColor Green
}



function Launch-Menu {
    $accounts = Load-Accounts
    $config = Load-Config
    if (-not $accounts.Count) { Write-Host "No saved accounts. Add one first."; return }

    List-Accounts
    $selection = Read-Host "`nEnter number(s) to launch (comma-separated for multiple, e.g. 1,3)"
    if (-not $selection) { return }

    $indexes = $selection -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ - 1 }
    foreach ($idx in $indexes) {
        if ($idx -ge 0 -and $idx -lt $accounts.Count) {
            Launch-One $accounts[$idx] $config
        }
    }
}

# ---------- Main menu ----------

function Show-Menu {
    Write-Host "`n=== Wizard101 / Pirate101 QuickLauncher ===" -ForegroundColor Cyan
    Write-Host "1) Launch account(s)"
    Write-Host "2) Add account"
    Write-Host "3) Remove account"
    Write-Host "4) List accounts"
    Write-Host "5) Configure client paths"
    Write-Host "6) Reveal password"
    Write-Host "0) Exit"
}

# Accounts from older versions move out of the program folder first.
try { $accountsMove = Move-AccountsToProfile } catch { $accountsMove = "Could not move accounts.json out of the program folder: $($_.Exception.Message)" }
if ($accountsMove) { Write-Host $accountsMove -ForegroundColor Yellow }

if ($Setup) {
    Run-Setup
    return
}

if (-not (Test-Path $ConfigPath)) {
    Write-Host "First run detected - let's configure your client paths." -ForegroundColor Yellow
    Run-Setup
}

while ($true) {
    Show-Menu
    $choice = Read-Host "`nChoice"
    switch ($choice) {
        '1' { Launch-Menu }
        '2' { Add-Account }
        '3' { Remove-Account }
        '4' { List-Accounts }
        '5' { Run-Setup }
        '6' { Reveal-Password }
        '0' { return }
        default { Write-Host "Invalid choice." -ForegroundColor Yellow }
    }
}

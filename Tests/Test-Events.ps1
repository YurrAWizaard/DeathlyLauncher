# Checks the Events cache logic from DeathlyLauncher.ps1 -- the once-a-day
# gate, the cache round-trip, and the "network failed, show what we had"
# fallback. Run it with:  powershell -NoProfile -File Tests\Test-Events.ps1
# (5.1, what the launcher itself runs under - 7 loads assemblies 5.1 does not,
# and hid a missing System.Net.Http here for as long as it was run with pwsh.)
#
# Only the functions above New-EventsHeader are tested: everything below it
# builds WPF elements, which need a real window (and Windows). The half that
# has actual branching is the half that runs here, and it runs anywhere.

$ErrorActionPreference = 'Stop'
$script:Failures = 0

function Assert-That([bool]$condition, [string]$what) {
    if ($condition) { Write-Host "  ok    $what" }
    else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:Failures++ }
}

# Pull in just the pure half of the Events section, so this never has to load
# PresentationFramework.
$source = Get-Content (Join-Path $PSScriptRoot '..\DeathlyLauncher.ps1') -Raw
$start = $source.IndexOf('# ---------- Events ----------')
$end = $source.IndexOf('function New-EventsHeader')
if ($start -lt 0 -or $end -le $start) { throw 'Could not find the Events section to test.' }
. ([scriptblock]::Create($source.Substring($start, $end - $start)))

# Wait-Responsive lives further down the real script, next to the launch code
# that needs a dispatcher. Here there is no window to keep alive.
function Wait-Responsive([int]$milliseconds) { Start-Sleep -Milliseconds $milliseconds }

# Write-Log needs $LogBox and the log file. Recorded instead, so the tests can
# also check that a failure is reported rather than swallowed.
$script:Logged = New-Object System.Collections.Generic.List[object]
function Write-Log {
    param(
        [Parameter(Mandatory, Position = 0)] [AllowEmptyString()] [string]$Message,
        [string]$Level = 'INFO',
        [string]$Source,
        [hashtable]$Context,
        $ErrorRecord
    )
    $script:Logged.Add([pscustomobject]@{ Level = $Level; Source = $Source; Message = $Message; Error = "$ErrorRecord" })
}
function Get-LoggedLevels([string]$source) {
    return @($script:Logged | Where-Object { $_.Source -eq $source } | ForEach-Object { $_.Level })
}
function Get-LoggedErrors([string]$source) {
    return @($script:Logged | Where-Object { $_.Source -eq $source } | ForEach-Object { $_.Error })
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("events-test-" + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($tmp)
try {
    $EventsCachePath           = Join-Path $tmp 'events.json'
    $EventsCacheMaxAgeHours    = 24
    $EventsFetchTimeoutSeconds = 2
    $EventsApiUrl              = 'https://127.0.0.1:9/api/events'   # refused instantly

    Write-Host 'Test-EventsCacheFresh'
    Assert-That (-not (Test-EventsCacheFresh $null)) 'no cache at all is not fresh'
    Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ events = @() }))) 'a cache with no timestamp is not fresh'
    Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = 'not a date' }))) 'an unparseable timestamp is not fresh'
    Assert-That (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-1).ToString('o') })) 'an hour old is fresh'
    Assert-That (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-23.5).ToString('o') })) '23.5 hours old is still fresh'
    Assert-That (-not (Test-EventsCacheFresh ([pscustomobject]@{ fetchedAt = (Get-Date).ToUniversalTime().AddHours(-25).ToString('o') }))) '25 hours old is stale'

    Write-Host 'Join-EventWeeks'
    $raid    = [pscustomobject]@{ kind = 'raid';    name = 'Blighted Veil Raid'; unix_ts = 1789946100 }
    $goldkey = [pscustomobject]@{ kind = 'goldkey'; name = 'Darkmoor Gold Key';  unix_ts = 1790200800 }
    $thisWeek = [pscustomobject]@{ week_start = 1789344000; week_end = 1789948799; events = @($raid) }
    $nextWeek = [pscustomobject]@{ week_start = 1789948800; week_end = 1790553599; events = @($goldkey) }
    $joined = @(Join-EventWeeks $thisWeek $nextWeek)
    Assert-That ($joined.Count -eq 2) 'next week is added after this week'
    Assert-That ($joined[0].name -eq 'Blighted Veil Raid' -and $joined[1].name -eq 'Darkmoor Gold Key') 'this week comes first'
    $joined = @(Join-EventWeeks $thisWeek $thisWeek)
    Assert-That ($joined.Count -eq 1) 'a server that ignores week_offset (same week_start twice) is not listed twice'
    $noWeek = [pscustomobject]@{ events = @($goldkey) }
    Assert-That (@(Join-EventWeeks $thisWeek $noWeek).Count -eq 1) 'an answer with no week_start is not trusted as next week'
    $emptyNext = [pscustomobject]@{ week_start = 1789948800; week_end = 1790553599; events = @() }
    Assert-That (@(Join-EventWeeks $thisWeek $emptyNext).Count -eq 1) 'nothing posted for next week yet leaves this week alone'
    $emptyThis = [pscustomobject]@{ week_start = 1789344000; week_end = 1789948799; events = @() }
    $joined = @(Join-EventWeeks $emptyThis $nextWeek)
    Assert-That ($joined.Count -eq 1 -and $joined[0].name -eq 'Darkmoor Gold Key') 'this week over, next week posted: next week is shown'
    Assert-That (@(Join-EventWeeks ([pscustomobject]@{ week_start = 1 }) $null).Count -eq 0) 'no events property at all is an empty list, not a null row'

    Write-Host 'Get-CachedEvents / Save-EventsCache'
    Assert-That ($null -eq (Get-CachedEvents)) 'no file yet reads as no cache'
    Save-EventsCache @(
        [pscustomobject]@{ kind = 'raid'; name = 'Cabal''s Revenge Raid'; unix_ts = 1789430400; guild = 'Deathly Warriors'; duration = '1.5h'; link = 'https://discord.com/channels/1/2/3' }
    )
    $cached = Get-CachedEvents
    Assert-That ($null -ne $cached) 'what was saved reads back'
    Assert-That (@($cached.events).Count -eq 1) 'one event round-tripped'
    Assert-That ($cached.events[0].name -eq "Cabal's Revenge Raid") 'an apostrophe survives the round-trip'
    Assert-That (Test-EventsCacheFresh $cached) 'a just-written cache is fresh'
    # ReadAllBytes, not Get-Content -Encoding Byte: that spelling is 5.1-only
    # and this file should run under both 5.1 and 7.
    $head = [IO.File]::ReadAllBytes($EventsCachePath)[0..2] -join ','
    Assert-That ($head -ne '239,187,191') 'written without a BOM'

    Write-Host 'Update-EventsCache'
    $before = (Get-Item $EventsCachePath).LastWriteTimeUtc
    $result = Update-EventsCache
    Assert-That (@($result).Count -eq 1) 'a fresh cache is returned as-is'
    Assert-That ((Get-Item $EventsCachePath).LastWriteTimeUtc -eq $before) 'a fresh cache is not rewritten (so no call was made)'

    # Age the cache past the limit, with an unreachable API behind it.
    $stale = Get-CachedEvents
    $stale.fetchedAt = (Get-Date).ToUniversalTime().AddDays(-3).ToString('o')
    [IO.File]::WriteAllText($EventsCachePath, (ConvertTo-Json -InputObject $stale -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    $script:Logged.Clear()
    $result = Update-EventsCache
    Assert-That (@($result).Count -eq 1) 'a failed fetch still returns the stale events'
    Assert-That ($result[0].name -eq "Cabal's Revenge Raid") 'and they are the ones that were cached'
    Assert-That ((Get-LoggedLevels 'Update-EventsCache') -contains 'WARN') 'and the failure is logged as a WARN'
    # Every failure is a WARN, so a fetch that never even starts looks just
    # like an unreachable server unless the reason is checked.
    Assert-That (-not ((Get-LoggedErrors 'Update-EventsCache') -match 'Cannot find type')) 'and it failed on the network, not on a missing type'

    Remove-Item $EventsCachePath
    $result = Update-EventsCache
    Assert-That (@($result).Count -eq 0) 'a failed fetch with no cache returns an empty list, not an error'

    Write-Host 'Bad cache file'
    [IO.File]::WriteAllText($EventsCachePath, '{ this is not json')
    $script:Logged.Clear()
    Assert-That ($null -eq (Get-CachedEvents)) 'a corrupt cache reads as no cache'
    Assert-That ((Get-LoggedLevels 'Get-CachedEvents') -contains 'WARN') 'and says so as a WARN'
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
if ($script:Failures -gt 0) { Write-Host "$script:Failures check(s) failed." -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed.' -ForegroundColor Green

<# :
@echo off
rem SkillStrike Check. Double-click this file to start it.
rem This file is a launcher and a PowerShell program in one. It only reads. It changes nothing.
set "SSC_SELF=%~f0"
rem With SSC_TEXT set, print the report in this console. If not, open the window.
if not defined SSC_TEXT start "SkillStrike Check" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([System.IO.File]::ReadAllText($env:SSC_SELF))"
if defined SSC_TEXT powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([System.IO.File]::ReadAllText($env:SSC_SELF))"
exit /b
#>

# =====================================================================================
# SkillStrike Check
#
# Shows why FS Golf does not show SkillStrike in its menu.
# The tool reads two things on this PC:
#   1. The newest FS Golf log file (what FS Golf decided at its last start, and why).
#   2. The Windows registry value SS_Enabled of the current Windows user.
# The tool writes nothing. It sends no data from this PC. It does not use the internet.
#
# Keep this file plain ASCII with CRLF line ends. cmd.exe and Windows PowerShell 5.1
# both read it.
# =====================================================================================

$SscVersion = '1.0.0'

$SscStatusLabel = @{ ok = 'OK'; fail = 'PROBLEM'; warn = 'CHECK'; info = 'INFO'; unknown = 'UNKNOWN' }
$SscStatusColor = @{ ok = '#1A7F37'; fail = '#CF222E'; warn = '#9A6700'; info = '#0969DA'; unknown = '#57606A' }

# State that the window event handlers share.
$SSC = @{ Result = $null }

# -------------------------------------------------------------------------------------
# Small helpers
# -------------------------------------------------------------------------------------

function Get-SscMatch {
    param([string]$Text, [string]$Pattern)
    $found = [regex]::Matches($Text, $Pattern)
    if ($found.Count -gt 0) { return $found[$found.Count - 1] }
    return $null
}

function Get-SscJsonValue {
    param([string]$Json, [string]$Name)
    $m = [regex]::Match($Json, '"' + [regex]::Escape($Name) + '"\s*:\s*"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function Get-SscAgo {
    param([datetime]$When)
    $span = [datetime]::Now - $When
    if ($span.TotalMinutes -lt 2) { return 'a moment ago' }
    if ($span.TotalHours -lt 2) { return ('{0} minutes ago' -f [int]$span.TotalMinutes) }
    if ($span.TotalDays -lt 2) { return ('{0} hours ago' -f [int]$span.TotalHours) }
    return ('{0} days ago' -f [int]$span.TotalDays)
}

function Get-SscPlace {
    param([string]$City, [string]$Region, [string]$Country)
    $parts = @()
    foreach ($p in @($City, $Region, $Country)) { if ($p) { $parts += $p } }
    if ($parts.Count -eq 0) { return 'an unknown place' }
    return ($parts -join ', ')
}

function New-SscCheck {
    param([string]$Status, [string]$Title, [string[]]$Lines = @(), [string[]]$Fix = @())
    return [pscustomobject]@{ Status = $Status; Title = $Title; Lines = @($Lines); Fix = @($Fix) }
}

# Reads a text file that another program can have open. Reads the first 32 MB at most.
function Read-SscText {
    param([string]$Path, [int]$MaxBytes = 33554432)
    $stream = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete'))
    try {
        $length = [int][Math]::Min([long]$stream.Length, [long]$MaxBytes)
        $buffer = New-Object byte[] $length
        $done = 0
        while ($done -lt $length) {
            $n = $stream.Read($buffer, $done, $length - $done)
            if ($n -le 0) { break }
            $done += $n
        }
        return [System.Text.Encoding]::UTF8.GetString($buffer, 0, $done)
    }
    finally { $stream.Dispose() }
}

# -------------------------------------------------------------------------------------
# What is on this PC
# -------------------------------------------------------------------------------------

# Finds the FS Golf data folder that has the newest log. Returns $null when there is none.
function Find-SscInstall {
    $root = $env:LOCALAPPDATA + 'Low\Full Swing'
    $found = @()
    if (Test-Path -LiteralPath $root) {
        foreach ($dir in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
            $logDir = Join-Path $dir.FullName 'Log'
            if (-not (Test-Path -LiteralPath $logDir)) { continue }
            $logs = @(Get-ChildItem -LiteralPath $logDir -Filter 'FSGLog-*.FSGLog' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
            if ($logs.Count -gt 0) {
                $found += [pscustomobject]@{ Product = $dir.Name; LogDir = $logDir; Logs = $logs; Newest = $logs[0].LastWriteTime }
            }
        }
    }
    if ($found.Count -eq 0) { return $null }
    return ($found | Sort-Object Newest -Descending | Select-Object -First 1)
}

# Reads SS_Enabled of the current Windows user. Unity adds a hash to the value name.
function Get-SscRegistry {
    param([string]$Product)
    $result = [pscustomobject]@{ KeyFound = $false; KeyPath = ''; ValueName = ''; Value = $null }
    $base = 'HKCU:\Software\Full Swing'
    $names = @()
    if ($Product) { $names += $Product }
    if (Test-Path -LiteralPath $base) {
        $names += @(Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName })
    }
    foreach ($name in @($names | Select-Object -Unique)) {
        $path = Join-Path $base $name
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $key = Get-Item -LiteralPath $path
        if (-not $result.KeyFound) {
            $result.KeyFound = $true
            $result.KeyPath = 'HKEY_CURRENT_USER\Software\Full Swing\' + $name
        }
        foreach ($valueName in $key.GetValueNames()) {
            if ($valueName -match '^SS_Enabled(_h\d+)?$') {
                $result.KeyPath = 'HKEY_CURRENT_USER\Software\Full Swing\' + $name
                $result.ValueName = $valueName
                $result.Value = [int]$key.GetValue($valueName)
                return $result
            }
        }
    }
    return $result
}

function Get-SscLogStart {
    param($File)
    $m = [regex]::Match($File.Name, 'FSGLog-(\d{4})_(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})')
    if ($m.Success) {
        try {
            return New-Object datetime([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value, [int]$m.Groups[4].Value, [int]$m.Groups[5].Value, [int]$m.Groups[6].Value)
        }
        catch { }
    }
    return $File.LastWriteTime
}

# Finds the lines that FS Golf writes about the SkillStrike menu decision.
function Get-SscLogFacts {
    param([string]$Text)
    $f = @{
        Version = ''; Channel = ''
        Owner = $null; ConnAtInit = $null; SdkNotReady = $false; OwnerAbsent = $false; OnlineProblem = ''
        NetAtPermission = $null; Access = ''
        SimId = $null
        GeoRan = $false; GeoOk = $null; GeoRegion = ''; GeoCountry = ''; GeoCountryCode = ''; GeoCity = ''; GeoError = ''
        StationSeen = $false; StationId = ''; StationState = ''; StationCountry = ''; Money = ''
        StationError = ''; StationGaveUp = $false; PermissionTimedOut = $false
        MenuSeen = $false; MenuEnabled = $null; MenuServerOk = $null; MenuTestAll = $null
        TileActive = $null
        LaunchMonitor = $false
    }

    $m = Get-SscMatch $Text 'Analytics SDK initialized for [^\r\n]*? v(?<ver>\d[\d.]*\d)(?: \((?<chan>[^)\r\n]*)\))?'
    if ($m) { $f.Version = $m.Groups['ver'].Value; $f.Channel = $m.Groups['chan'].Value }

    $m = Get-SscMatch $Text '\[Bootstrap\] OnlineSystem initialized: (?:True|False), connectivity at init: (?<conn>True|False), has authenticated sim owner: (?<owner>True|False)'
    if ($m) { $f.Owner = ($m.Groups['owner'].Value -eq 'True'); $f.ConnAtInit = ($m.Groups['conn'].Value -eq 'True') }
    if ($Text.Contains('[Online System] GameSDKManager is not initialized')) { $f.SdkNotReady = $true }
    if ($Text.Contains('[Online System] SimOwner is not present')) { $f.OwnerAbsent = $true }
    if ($Text.Contains('[Bootstrap] OnlineSystem initialization timed out')) { $f.OnlineProblem = 'timed out' }
    elseif ($Text.Contains('[Bootstrap] OnlineSystem initialization failed')) { $f.OnlineProblem = 'failed' }

    $m = Get-SscMatch $Text 'Skill Strike: Permission check: GameModeAccess: (?<access>\S+) registry: -?\d+ internet connection: (?<net>True|False)'
    if ($m) { $f.Access = $m.Groups['access'].Value; $f.NetAtPermission = ($m.Groups['net'].Value -eq 'True') }

    $m = Get-SscMatch $Text 'Skill Strike: Retrieved sim id as (?<id>-?\d+)'
    if ($m) { $f.SimId = [int]$m.Groups['id'].Value }

    # IP location check. FS Golf runs it only when no sim owner is signed in.
    $m = Get-SscMatch $Text 'GEO CHECK: JSON response: (?<json>\{[^\r\n]*\})'
    if ($m) {
        $json = $m.Groups['json'].Value
        $f.GeoRan = $true
        $f.GeoRegion = Get-SscJsonValue $json 'regionName'
        $f.GeoCountry = Get-SscJsonValue $json 'country'
        $f.GeoCountryCode = Get-SscJsonValue $json 'countryCode'
        $f.GeoCity = Get-SscJsonValue $json 'city'
        $stateOk = ($Text.IndexOf('GEO CHECK: State found and is valid', $m.Index) -ge 0)
        $countryOk = ($Text.IndexOf('GEO CHECK: Country found and is valid', $m.Index) -ge 0)
        $f.GeoOk = ($stateOk -and $countryOk)
    }
    else {
        $m = Get-SscMatch $Text 'GEO CHECK: failed: (?<err>[^\r\n]*)'
        if ($m) { $f.GeoRan = $true; $f.GeoOk = $false; $f.GeoError = $m.Groups['err'].Value.Trim() }
        elseif ($Text.Contains('GEO CHECK: Failed to parse JSON') -or $Text.Contains('GEO CHECK: Data is null')) {
            $f.GeoRan = $true; $f.GeoOk = $false; $f.GeoError = 'the location service gave an answer that FS Golf could not read'
        }
        elseif ($Text.Contains('Skill Strike location check timed out')) {
            $f.GeoRan = $true; $f.GeoOk = $false; $f.GeoError = 'the location service did not answer in time'
        }
        elseif ($Text.Contains('Skill Strike location check failed')) {
            $f.GeoRan = $true; $f.GeoOk = $false; $f.GeoError = 'the location check stopped with an error'
        }
    }

    # Server check (station config). FS Golf can run it only with a sim owner.
    $m = Get-SscMatch $Text 'Skill Strike: GetStationConfigResponse:(?<body>(?:\r?\n {2}[^\r\n]*)+)'
    if ($m) {
        $body = $m.Groups['body'].Value
        $f.StationSeen = $true
        $x = [regex]::Match($body, 'StationId: (?<v>[^\r\n]*)');       if ($x.Success) { $f.StationId = $x.Groups['v'].Value.Trim() }
        $x = [regex]::Match($body, 'State: (?<v>[^\r\n]*)');           if ($x.Success) { $f.StationState = $x.Groups['v'].Value.Trim() }
        $x = [regex]::Match($body, 'Country: (?<v>[^\r\n]*)');         if ($x.Success) { $f.StationCountry = $x.Groups['v'].Value.Trim() }
        $x = [regex]::Match($body, 'MoneyCapability: (?<v>[^\r\n]*)'); if ($x.Success) { $f.Money = $x.Groups['v'].Value.Trim() }
    }
    $m = Get-SscMatch $Text 'Skill Strike: Station config check error: (?<err>[^\r\n]*)'
    if ($m) {
        $err = $m.Groups['err'].Value.Trim()
        if ($err.Length -gt 240) { $err = $err.Substring(0, 240) + '...' }
        $f.StationError = $err
    }
    if ($Text.Contains('Skill Strike: Station config check failed through retries')) { $f.StationGaveUp = $true }
    if ($Text.Contains('Skill Strike Permission Determination timed out')) { $f.PermissionTimedOut = $true }

    $m = Get-SscMatch $Text 'Setting Main Menu, gamemodeaccess_TEST_ALL: (?<test>True|False) fsBetsEnabled: (?<en>-?\d+) persistent location: (?<loc>True|False)'
    if ($m) {
        $f.MenuSeen = $true
        $f.MenuTestAll = ($m.Groups['test'].Value -eq 'True')
        $f.MenuEnabled = [int]$m.Groups['en'].Value
        $f.MenuServerOk = ($m.Groups['loc'].Value -eq 'True')
    }
    $m = Get-SscMatch $Text 'Setting skill strike tile active (?<a>True|False)'
    if ($m) { $f.TileActive = ($m.Groups['a'].Value -eq 'True') }

    if ([regex]::IsMatch($Text, '\[SimConn\][^\r\n]*(?:-> using LM|SensorMode: LM)')) { $f.LaunchMonitor = $true }

    return $f
}

# -------------------------------------------------------------------------------------
# The checks
# -------------------------------------------------------------------------------------

function Get-SscResult {
    $user = $env:USERNAME
    $checks = New-Object System.Collections.ArrayList
    $product = ''
    $logFile = $null
    $facts = $null
    $newestLog = $null
    $logProblem = ''

    try {
        if ($env:SSC_LOG_FILE) {
            $logFile = Get-Item -LiteralPath $env:SSC_LOG_FILE
            $newestLog = $logFile
            $facts = Get-SscLogFacts (Read-SscText $logFile.FullName)
        }
        else {
            $install = Find-SscInstall
            if ($install) {
                $product = $install.Product
                $newestLog = $install.Logs[0]
                foreach ($candidate in @($install.Logs | Select-Object -First 5)) {
                    $candidateFacts = Get-SscLogFacts (Read-SscText $candidate.FullName)
                    if ($null -eq $logFile) { $logFile = $candidate; $facts = $candidateFacts }
                    if ($null -ne $candidateFacts.TileActive) { $logFile = $candidate; $facts = $candidateFacts; break }
                }
            }
        }
    }
    catch {
        $logProblem = $_.Exception.Message
        if ($null -eq $facts) { $logFile = $null }
    }

    $reg = Get-SscRegistry $product
    $hasLog = ($null -ne $facts)
    $tile = $null
    if ($hasLog) { $tile = $facts.TileActive }
    $causes = @()

    # ---- 1. The SkillStrike setting on this PC ------------------------------------------
    if (-not $reg.KeyFound) {
        $check = New-SscCheck 'unknown' 'SkillStrike setting on this PC' @(
            ('The Windows user "{0}" has no FS Golf settings in the registry.' -f $user),
            'FS Golf keeps this setting for each Windows user. Start this tool as the Windows user that runs FS Golf.')
    }
    elseif ($null -eq $reg.Value) {
        $check = New-SscCheck 'ok' 'SkillStrike setting on this PC' @(
            'The registry value SS_Enabled is not set. FS Golf then uses its default, and the default is ON.')
    }
    elseif ($reg.Value -eq 1) {
        $check = New-SscCheck 'ok' 'SkillStrike setting on this PC' @('SkillStrike is turned ON on this PC (registry value SS_Enabled = 1).')
    }
    else {
        $check = New-SscCheck 'fail' 'SkillStrike setting on this PC' @(
            ('SkillStrike is turned OFF on this PC (registry value SS_Enabled = {0}).' -f $reg.Value),
            'FS Golf does not show SkillStrike while this value is not 1.') @(
            'Ask support to turn SkillStrike on for this simulator.',
            ('The value is {0}\{1}. The value must be 1.' -f $reg.KeyPath, $reg.ValueName),
            'Then restart FS Golf.')
    }
    if ($hasLog -and $facts.MenuSeen -and ($null -ne $reg.Value)) {
        if (($facts.MenuEnabled -eq 1) -ne ($reg.Value -eq 1)) {
            $check.Lines += ('At the last start of FS Golf the setting was {0}. It is {1} now. Restart FS Golf to use the new value.' -f $facts.MenuEnabled, $reg.Value)
        }
    }
    [void]$checks.Add($check)
    if ($hasLog -and $facts.MenuSeen -and ($facts.MenuEnabled -ne 1)) { $causes += 'SkillStrike was turned off on this PC.' }

    if ($hasLog) {
        $disabled = ($facts.MenuSeen -and ($facts.MenuEnabled -ne 1))

        # ---- 2. Sim owner ----------------------------------------------------------------
        $problemStatus = 'fail'
        if ($tile -eq $true) { $problemStatus = 'warn' }
        $ownerFix = @(
            'Open FS Launcher.',
            'Sign in with the sim owner account.',
            'Start FS Golf from FS Launcher.')
        if ($facts.Owner -eq $true) {
            $lines = @('A sim owner was signed in when FS Golf started.')
            $status = 'ok'
            $fix = @()
            if ($facts.SimId -eq -1) {
                $status = $problemStatus
                $lines += 'But FS Golf did not get the simulator id from FS Launcher (sim id = -1). The server check cannot work without the id.'
                $fix = @('Restart FS Launcher and FS Golf.', 'If the sim id is -1 again, send the report to support.')
                $causes += 'FS Golf did not get the simulator id from FS Launcher.'
            }
            $check = New-SscCheck $status 'Sim owner sign-in (FS Launcher)' $lines $fix
        }
        elseif ($facts.Owner -eq $false) {
            $lines = @('No sim owner was signed in when FS Golf started.')
            if ($facts.ConnAtInit -eq $false) { $lines += 'FS Golf had no internet connection at start. FS Golf asks for the sim owner only when it is online.' }
            elseif ($facts.SdkNotReady) { $lines += 'FS Golf did not get a connection to FS Launcher. This occurs when FS Golf starts without FS Launcher.' }
            elseif ($facts.OwnerAbsent) { $lines += 'FS Launcher reported no sim owner.' }
            $lines += 'Without a sim owner FS Golf cannot ask the server. FS Golf then decides with the IP location check only.'
            $check = New-SscCheck $problemStatus 'Sim owner sign-in (FS Launcher)' $lines $ownerFix
            if (-not $disabled) { $causes += 'No sim owner was signed in through FS Launcher.' }
        }
        elseif ($facts.OnlineProblem) {
            $check = New-SscCheck $problemStatus 'Sim owner sign-in (FS Launcher)' @(
                ('The online start of FS Golf {0}. FS Golf did not get the sim owner.' -f $facts.OnlineProblem)) @(
                'Make sure that the PC has internet and that FS Launcher runs.', 'Then restart FS Golf.')
            if (-not $disabled) { $causes += 'The online start of FS Golf did not complete.' }
        }
        else {
            $check = New-SscCheck 'unknown' 'Sim owner sign-in (FS Launcher)' @('The log does not show if a sim owner was signed in.')
        }
        [void]$checks.Add($check)

        # ---- 3. Location -----------------------------------------------------------------
        $lines = @()
        $fix = @()
        $status = 'unknown'
        if ($facts.StationSeen) {
            $where = Get-SscPlace '' $facts.StationState $facts.StationCountry
            if ($facts.Money -eq 'RealMoney') {
                $status = 'ok'
                $lines += ('The server allows SkillStrike for this simulator (station id {0}).' -f $facts.StationId)
                if ($facts.StationState -or $facts.StationCountry) { $lines += ('Location in the server records: {0}.' -f $where) }
            }
            elseif ($facts.Money -eq 'PointsOnly') {
                $status = 'fail'
                $lines += ('The server reports that SkillStrike is not available at the location of this simulator (station id {0}).' -f $facts.StationId)
                if ($facts.StationState -or $facts.StationCountry) { $lines += ('Location in the server records: {0}.' -f $where) }
                $fix = @('If the location in the server records is wrong, send the report to support.', 'If the location is correct, SkillStrike is not available there.')
                if (-not $disabled) { $causes += 'The server reports that SkillStrike is not available at the location of this simulator.' }
            }
            else {
                $status = 'fail'
                $lines += ('The server does not know this simulator (station id {0}, answer "{1}").' -f $facts.StationId, $facts.Money)
                $fix = @('Send the report to support. Support must register this simulator.')
                if (-not $disabled) { $causes += 'The server does not know this simulator.' }
            }
        }
        elseif ($facts.Owner -eq $true -and ($facts.StationError -or $facts.StationGaveUp -or $facts.PermissionTimedOut)) {
            $status = 'fail'
            $lines += 'FS Golf asked the server about this simulator and got no usable answer.'
            if ($facts.StationError) { $lines += ('Error in the log: {0}' -f $facts.StationError) }
            $fix = @('Make sure that the PC has internet.', 'Restart FS Golf.', 'If the problem stays, send the report to support.')
            if (-not $disabled) { $causes += 'FS Golf got no usable answer from the server.' }
        }

        if ($facts.GeoRan) {
            if ($facts.GeoOk -eq $true) {
                if ($status -eq 'unknown') { $status = 'ok' }
                $lines += ('The IP location check passed: {0}.' -f (Get-SscPlace $facts.GeoCity $facts.GeoRegion $facts.GeoCountry))
            }
            elseif ($facts.GeoError) {
                if ($status -ne 'ok') { $status = 'fail' }
                $lines += ('The IP location check failed: {0}.' -f $facts.GeoError)
                if ($fix.Count -eq 0) { $fix = @('Make sure that the PC has internet.', 'Sign in the sim owner in FS Launcher. FS Golf then asks the server and does not need the IP location check.') }
                if (-not $disabled) { $causes += 'The IP location check failed.' }
            }
            else {
                if ($status -ne 'ok') { $status = 'fail' }
                $place = Get-SscPlace $facts.GeoCity $facts.GeoRegion $facts.GeoCountry
                $lines += ('The IP location check found this PC in {0}. SkillStrike is not available there.' -f $place)
                if ($fix.Count -eq 0) {
                    $fix = @(
                        'Sign in the sim owner in FS Launcher. FS Golf then uses the location in the server records, not the internet address.',
                        ('If the simulator is not in {0}: a VPN or the internet provider can give a wrong location.' -f $(if ($facts.GeoRegion) { $facts.GeoRegion } else { 'that place' })))
                }
                if (-not $disabled) { $causes += ('The IP location check found this PC in {0}, where SkillStrike is not available.' -f $place) }
            }
        }

        if ($lines.Count -eq 0) {
            if ($disabled) { $status = 'info'; $lines += 'FS Golf did not do the location check, because SkillStrike was turned off on this PC.' }
            elseif ($facts.Owner -eq $true) { $lines += 'The log has no answer from the server about this simulator.' }
            else { $lines += 'The log has no location result. FS Golf did not complete the location check.' }
            if ($facts.NetAtPermission -eq $false -or $facts.ConnAtInit -eq $false) { $lines += 'FS Golf had no internet connection at start.' }
        }
        [void]$checks.Add((New-SscCheck $status 'Location of the simulator' $lines $fix))

        # ---- 4. Internet at start --------------------------------------------------------
        $net = $facts.ConnAtInit
        if ($null -eq $net) { $net = $facts.NetAtPermission }
        if ($net -eq $false) {
            [void]$checks.Add((New-SscCheck $problemStatus 'Internet when FS Golf started' @(
                'FS Golf had no internet connection at start.',
                'FS Golf needs internet for the sim owner check and for the location check.') @(
                'Connect the PC to the internet.', 'Then restart FS Golf.')))
            if (-not $disabled) { $causes = @('FS Golf had no internet connection at start.') + $causes }
        }
        elseif ($net -eq $true) {
            [void]$checks.Add((New-SscCheck 'ok' 'Internet when FS Golf started' @('FS Golf was online at start.')))
        }

        # ---- 5. Launch monitor hardware --------------------------------------------------
        if ($facts.LaunchMonitor) {
            [void]$checks.Add((New-SscCheck 'info' 'Launch monitor hardware' @(
                'FS Golf found launch monitor (KIT) hardware. FS Golf does not show SkillStrike on that hardware.')))
            if ($tile -eq $false -and -not $disabled) { $causes = @('This is launch monitor (KIT) hardware. FS Golf does not show SkillStrike on it.') }
        }
    }

    # ---- Details of the log --------------------------------------------------------------
    $logLines = @()
    if ($hasLog) {
        $start = Get-SscLogStart $logFile
        $logLines += ('FS Golf start: {0} ({1}).' -f $start.ToString('yyyy-MM-dd HH:mm'), (Get-SscAgo $start))
        if ($facts.Version) {
            $versionText = 'FS Golf version: ' + $facts.Version
            if ($facts.Channel) { $versionText += ' (' + $facts.Channel + ')' }
            $logLines += ($versionText + '.')
        }
        if ($null -ne $facts.SimId) { $logLines += ('Simulator id: {0}.' -f $facts.SimId) }
        if ($facts.MenuSeen) {
            $logLines += ('Values at the menu decision: setting = {0}, server check passed = {1}, test access = {2}.' -f $facts.MenuEnabled, $facts.MenuServerOk, $facts.MenuTestAll)
        }
        $logLines += ('Log file: {0}' -f $logFile.FullName)
        if ($newestLog -and ($newestLog.FullName -ne $logFile.FullName)) {
            $logLines += ('The newest log ({0}) has no menu decision. This result is from an older start.' -f $newestLog.Name)
        }
    }
    elseif ($logProblem) { $logLines += ('The tool could not read the FS Golf log: {0}' -f $logProblem) }
    else {
        $logLines += ('No FS Golf log found for the Windows user "{0}".' -f $user)
        $logLines += ('The tool looked in {0}Low\Full Swing.' -f $env:LOCALAPPDATA)
    }
    [void]$checks.Add((New-SscCheck 'info' 'Where this result comes from' $logLines))

    # ---- The result in one line ----------------------------------------------------------
    $banner = @{ Kind = 'unknown'; Title = ''; Lines = @() }
    if (-not $hasLog) {
        $banner.Title = 'No FS Golf log found on this PC'
        $banner.Lines = @('Start FS Golf one time with this Windows user. Wait for the main menu. Then select "Check again".')
    }
    elseif ($null -eq $tile) {
        $banner.Kind = 'warn'
        $banner.Title = 'FS Golf did not get to the main menu at its last start'
        $banner.Lines = @('The log has no menu decision. Start FS Golf, wait for the main menu, then select "Check again".')
    }
    elseif ($tile -eq $true) {
        if ($null -ne $reg.Value -and $reg.Value -ne 1) {
            $banner.Kind = 'warn'
            $banner.Title = 'FS Golf showed SkillStrike at its last start, but SkillStrike is turned off now'
            $banner.Lines = @('FS Golf will not show SkillStrike at the next start. See "SkillStrike setting on this PC".')
        }
        else {
            $banner.Kind = 'ok'
            $banner.Title = 'FS Golf showed SkillStrike at its last start'
            $banner.Lines = @('If SkillStrike is not in the menu now, restart FS Golf and select "Check again".')
            if (@($checks | Where-Object { $_.Status -eq 'warn' }).Count -gt 0) { $banner.Lines += 'Look at the items marked CHECK. They can hide SkillStrike at a later start.' }
        }
    }
    else {
        $banner.Kind = 'fail'
        $banner.Title = 'FS Golf did not show SkillStrike at its last start'
        if ($causes.Count -eq 0) { $causes = @('This tool did not find the cause. Select "Copy report" and send the report to support.') }
        $banner.Lines = @($causes | Select-Object -Unique)
        $banner.Lines += 'Correct the items marked PROBLEM. Then restart FS Golf and select "Check again".'
    }

    return @{
        Time = [datetime]::Now; User = $user; Computer = $env:COMPUTERNAME
        Checks = $checks; Banner = $banner; Facts = $facts; LogFile = $logFile
    }
}

function Get-SscReport {
    $r = $SSC.Result
    $out = New-Object System.Collections.ArrayList
    [void]$out.Add('SkillStrike Check ' + $SscVersion + ' - report')
    [void]$out.Add(('Time: {0}   PC: {1}   Windows user: {2}' -f $r.Time.ToString('yyyy-MM-dd HH:mm'), $r.Computer, $r.User))
    [void]$out.Add('')
    [void]$out.Add('RESULT: ' + $r.Banner.Title)
    foreach ($line in $r.Banner.Lines) { [void]$out.Add('  - ' + $line) }
    foreach ($check in $r.Checks) {
        [void]$out.Add('')
        [void]$out.Add(('[{0}] {1}' -f $SscStatusLabel[$check.Status], $check.Title))
        foreach ($line in $check.Lines) { [void]$out.Add('  ' + $line) }
        if ($check.Fix.Count -gt 0) {
            [void]$out.Add('  What to do:')
            $i = 1
            foreach ($line in $check.Fix) { [void]$out.Add(('    {0}. {1}' -f $i, $line)); $i++ }
        }
    }
    return ($out -join "`r`n")
}

# -------------------------------------------------------------------------------------
# Text mode (set SSC_TEXT=1). Prints the report and stops. No window.
# -------------------------------------------------------------------------------------

function Start-SscTextMode {
    $SSC.Result = Get-SscResult
    Write-Output (Get-SscReport)
}

# -------------------------------------------------------------------------------------
# The window
# -------------------------------------------------------------------------------------

function ConvertTo-SscXml {
    param([string]$Text)
    if (-not $Text) { return '' }
    return [System.Security.SecurityElement]::Escape($Text)
}

function New-SscRowElement {
    param($Check)
    $color = $SscStatusColor[$Check.Status]
    $label = $SscStatusLabel[$Check.Status]
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Background="White" BorderBrush="#D0D7DE" BorderThickness="1" CornerRadius="8" Padding="14,12" Margin="0,0,0,10">')
    [void]$sb.Append('<Grid><Grid.ColumnDefinitions><ColumnDefinition Width="108"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>')
    [void]$sb.Append(('<Border Grid.Column="0" Background="{0}" CornerRadius="4" Padding="6,4" Width="92" VerticalAlignment="Top" HorizontalAlignment="Left">' -f $color))
    [void]$sb.Append(('<TextBlock Foreground="White" FontWeight="SemiBold" FontSize="12" HorizontalAlignment="Center">{0}</TextBlock></Border>' -f $label))
    [void]$sb.Append('<StackPanel Grid.Column="1">')
    [void]$sb.Append(('<TextBlock FontWeight="SemiBold" FontSize="15" Foreground="#1F2328" TextWrapping="Wrap">{0}</TextBlock>' -f (ConvertTo-SscXml $Check.Title)))
    foreach ($line in $Check.Lines) {
        [void]$sb.Append(('<TextBlock Foreground="#1F2328" TextWrapping="Wrap" Margin="0,4,0,0">{0}</TextBlock>' -f (ConvertTo-SscXml $line)))
    }
    if ($Check.Fix.Count -gt 0) {
        [void]$sb.Append('<Border Background="#FFF8C5" BorderBrush="#D4A72C" BorderThickness="1" CornerRadius="6" Padding="10,8" Margin="0,10,0,0"><StackPanel>')
        [void]$sb.Append('<TextBlock FontWeight="SemiBold" Foreground="#1F2328">What to do</TextBlock>')
        $i = 1
        foreach ($line in $Check.Fix) {
            [void]$sb.Append(('<TextBlock Foreground="#1F2328" TextWrapping="Wrap" Margin="0,3,0,0">{0}. {1}</TextBlock>' -f $i, (ConvertTo-SscXml $line)))
            $i++
        }
        [void]$sb.Append('</StackPanel></Border>')
    }
    [void]$sb.Append('</StackPanel></Grid></Border>')
    return [System.Windows.Markup.XamlReader]::Parse($sb.ToString())
}

function Show-SscResult {
    $r = $SSC.Result
    $ui = $SSC.Ui
    $brush = New-Object System.Windows.Media.BrushConverter
    $ui.Banner.Background = $brush.ConvertFromString($SscStatusColor[$r.Banner.Kind])
    $ui.BannerTitle.Text = $r.Banner.Title
    $ui.BannerLines.Children.Clear()
    $many = ($r.Banner.Lines.Count -gt 1)
    foreach ($line in $r.Banner.Lines) {
        $text = New-Object System.Windows.Controls.TextBlock
        if ($many) { $text.Text = [string][char]0x2022 + ' ' + $line } else { $text.Text = $line }
        $text.TextWrapping = 'Wrap'
        $text.Foreground = $brush.ConvertFromString('#FFFFFF')
        $text.Margin = New-Object System.Windows.Thickness(0, 4, 0, 0)
        [void]$ui.BannerLines.Children.Add($text)
    }
    $ui.Rows.Children.Clear()
    foreach ($check in $r.Checks) { [void]$ui.Rows.Children.Add((New-SscRowElement $check)) }
    $ui.Footer.Text = ('Version {0}   |   PC {1}   |   Windows user {2}   |   {3}' -f $SscVersion, $r.Computer, $r.User, $r.Time.ToString('HH:mm:ss'))
}

function Save-SscSnapshot {
    param([string]$Path)
    $element = $SSC.Ui.Root
    $width = [int][Math]::Ceiling($element.ActualWidth)
    $height = [int][Math]::Ceiling($element.ActualHeight)
    $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($width, $height, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($element)
    $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    [void]$encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $file = [System.IO.File]::Create($Path)
    try { $encoder.Save($file) } finally { $file.Dispose() }
}

function Start-SscWindow {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SkillStrike Check" Width="820" Height="800" MinWidth="600" MinHeight="480"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="14">
  <Grid x:Name="Root" Background="#F6F8FA">
    <Grid Margin="20">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <StackPanel Grid.Row="0" Margin="0,0,0,14">
        <TextBlock Text="SkillStrike Check" FontSize="24" FontWeight="SemiBold" Foreground="#1F2328"/>
        <TextBlock TextWrapping="Wrap" Foreground="#57606A" Margin="0,4,0,0"
                   Text="This tool shows why SkillStrike is not in the FS Golf menu. It only reads. It changes nothing on this PC."/>
      </StackPanel>
      <Border x:Name="Banner" Grid.Row="1" CornerRadius="8" Padding="16,14" Margin="0,0,0,14" Background="#57606A">
        <StackPanel>
          <TextBlock x:Name="BannerTitle" FontSize="18" FontWeight="SemiBold" TextWrapping="Wrap" Foreground="White"/>
          <StackPanel x:Name="BannerLines" Margin="0,2,0,0"/>
        </StackPanel>
      </Border>
      <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto" Focusable="False">
        <StackPanel x:Name="Rows" Margin="0,0,6,0"/>
      </ScrollViewer>
      <Grid Grid.Row="3" Margin="0,12,0,0">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <StackPanel Orientation="Horizontal">
          <Button x:Name="BtnAgain" Content="Check again" Padding="16,8" Margin="0,0,10,0" FontWeight="SemiBold"/>
          <Button x:Name="BtnCopy" Content="Copy report" Padding="16,8" Margin="0,0,10,0"/>
          <Button x:Name="BtnLog" Content="Open log folder" Padding="16,8" Margin="0,0,10,0"/>
          <TextBlock x:Name="Message" VerticalAlignment="Center" Foreground="#1A7F37" FontWeight="SemiBold"/>
        </StackPanel>
        <Button x:Name="BtnClose" Content="Close" Padding="16,8" HorizontalAlignment="Right"/>
        <TextBlock x:Name="Footer" Grid.Row="1" Foreground="#57606A" FontSize="12" Margin="0,10,0,0" TextWrapping="Wrap"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
'@

    $window = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $SSC.Ui = @{ Window = $window }
    foreach ($name in @('Root', 'Banner', 'BannerTitle', 'BannerLines', 'Rows', 'BtnAgain', 'BtnCopy', 'BtnLog', 'BtnClose', 'Message', 'Footer')) {
        $SSC.Ui[$name] = $window.FindName($name)
    }

    $runChecks = {
        $SSC.Ui.Message.Text = ''
        $SSC.Result = Get-SscResult
        Show-SscResult
    }

    $SSC.Ui.BtnAgain.Add_Click({ & $runChecks }.GetNewClosure())
    $SSC.Ui.BtnCopy.Add_Click({
        try {
            [System.Windows.Clipboard]::SetText((Get-SscReport))
            $SSC.Ui.Message.Text = 'The report is on the clipboard. Paste it into an email or a chat.'
        }
        catch { $SSC.Ui.Message.Text = 'The copy did not work. Try again.' }
    })
    $SSC.Ui.BtnLog.Add_Click({
        $folder = $env:LOCALAPPDATA + 'Low\Full Swing'
        if ($SSC.Result.LogFile) { $folder = $SSC.Result.LogFile.DirectoryName }
        if (Test-Path -LiteralPath $folder) { Start-Process explorer.exe -ArgumentList ('"' + $folder + '"') }
        else { $SSC.Ui.Message.Text = 'There is no FS Golf log folder on this PC.' }
    })
    $SSC.Ui.BtnClose.Add_Click({ $SSC.Ui.Window.Close() })
    $window.Add_ContentRendered({
        $SSC.Ui.Window.Activate() | Out-Null
        if ($env:SSC_SNAPSHOT) {
            # For a picture of the window in a test. The window closes after it.
            try { $SSC.Ui.Window.UpdateLayout(); Save-SscSnapshot $env:SSC_SNAPSHOT } catch { }
            $SSC.Ui.Window.Close()
        }
    })

    & $runChecks
    [void]$window.ShowDialog()
}

# -------------------------------------------------------------------------------------
# Start
# -------------------------------------------------------------------------------------

try {
    if ($env:SSC_TEXT) { Start-SscTextMode }
    else { Start-SscWindow }
}
catch {
    $problem = 'SkillStrike Check stopped with an error:' + "`r`n`r`n" + $_.Exception.Message + "`r`n" + $_.ScriptStackTrace
    if ($env:SSC_TEXT -or $env:SSC_SNAPSHOT) { Write-Output $problem }
    else {
        try {
            Add-Type -AssemblyName PresentationFramework
            [void][System.Windows.MessageBox]::Show($problem, 'SkillStrike Check')
        }
        catch { Write-Output $problem; Start-Sleep -Seconds 20 }
    }
}

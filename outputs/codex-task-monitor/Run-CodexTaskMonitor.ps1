[CmdletBinding()]
param(
    [string]$ConfigPath
)

$ErrorActionPreference = "Stop"

function Read-JsonFile {
    param([string]$Path)

    Read-CodexMonitorJsonFile -Path $Path -Description "monitor state file" -RetryOnInvalidJson
}

function Write-JsonFile {
    param(
        [string]$Path,
        [object]$Value
    )

    $json = $Value | ConvertTo-Json -Depth 6
    Write-CodexMonitorFileAtomically -Path $Path -Content $json
}

function Write-MonitorLog {
    param(
        [object]$Config,
        [string]$Message
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $directory = Split-Path -Parent $Config.logPath
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory | Out-Null
    }

    $line = "[{0}] {1}{2}" -f $timestamp, $Message, [Environment]::NewLine
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $bytes = $utf8.GetBytes($line)
    $stream = [System.IO.File]::Open($Config.logPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
    try {
        $stream.Write($bytes, 0, $bytes.Length)
    }
    finally {
        $stream.Dispose()
    }
}

function Get-RecentSessionFiles {
    param([object]$Config)

    if (-not (Test-Path -LiteralPath $Config.sessionsRoot)) {
        return @()
    }

    return @(Get-ChildItem -LiteralPath $Config.sessionsRoot -Recurse -Filter *.jsonl -File |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First ([int]$Config.recentFilesToScan))
}

function Read-MainSessionTail {
    param(
        [IO.FileStream]$Stream,
        [int]$LineCount
    )

    $headerReader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8, $true, 4096, $true)
    try {
        $headerLine = $headerReader.ReadLine()
    }
    finally {
        $headerReader.Dispose()
    }

    if ($headerLine -match '"subagent"') {
        $header = $headerLine | ConvertFrom-Json -ErrorAction Stop
        $source = $header.payload.source
        if ($header.type -eq "session_meta" -and $null -ne $source -and
            ($source -eq "subagent" -or $source.PSObject.Properties["subagent"])) {
            return
        }
    }

    $position = $stream.Length
    $linesToFind = $LineCount
    $skipTrailingNewlines = $true
    $blocks = [IO.BinaryReader]::new($stream, [Text.Encoding]::UTF8, $true)
    try {
        while ($position -gt 0 -and $linesToFind -gt 0) {
            $size = [int][Math]::Min(65536, $position)
            $position -= $size
            $stream.Position = $position
            $bytes = $blocks.ReadBytes($size)
            $index = $bytes.Length - 1

            if ($skipTrailingNewlines) {
                while ($index -ge 0 -and ($bytes[$index] -eq 10 -or $bytes[$index] -eq 13)) {
                    $index--
                }
                $skipTrailingNewlines = $index -lt 0
            }

            while ($index -ge 0 -and $linesToFind -gt 0) {
                $index = [Array]::LastIndexOf($bytes, [byte]10, $index)
                if ($index -lt 0) { break }
                $linesToFind--
                if ($linesToFind -eq 0) { $position += $index + 1 }
                $index--
            }
        }
    }
    finally {
        $blocks.Dispose()
    }

    $stream.Position = $position
    $reader = [IO.StreamReader]::new($stream)
    try {
        $content = $reader.ReadToEnd()
    }
    finally {
        $reader.Dispose()
    }
    $content.TrimEnd([char[]]@([char]13, [char]10)) -split '\r?\n' |
        Select-Object -Last $LineCount
}

function Get-TaskCompleteEvents {
    param(
        [object]$Config,
        [hashtable]$Cache = @{}
    )

    $events = @()
    $recentPaths = @{}
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete

    foreach ($file in Get-RecentSessionFiles -Config $Config) {
        $path = $file.FullName
        $recentPaths[$path] = $true
        try {
            # Use the open handle's length because an active writer can leave directory metadata stale.
            $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
            try {
                $length = $stream.Length
                $cached = $Cache[$path]
                if ($cached -and $cached.Length -eq $length -and $cached.LastWrite -eq $file.LastWriteTimeUtc -and
                    $cached.Created -eq $file.CreationTimeUtc) {
                    $events += $cached.Events
                    continue
                }

                $lines = Read-MainSessionTail -Stream $stream -LineCount ([int]$Config.tailLinesPerFile)
            }
            finally {
                $stream.Dispose()
            }
        }
        catch {
            # Codex can still be appending to the newest session file. Skip it for
            # this polling pass instead of killing the whole background monitor.
            continue
        }

        $fileEvents = @(foreach ($line in $lines) {
            if ($line -notmatch '"type"\s*:\s*"task_complete"') {
                continue
            }

            try {
                $record = $line | ConvertFrom-Json -ErrorAction Stop
            }
            catch {
                continue
            }

            $payload = $record.payload
            if ($record.type -cne "event_msg" -or $payload.type -cne "task_complete" -or -not $payload.turn_id) {
                continue
            }
            if ($payload.root_turn_id -and $payload.turn_id -cne $payload.root_turn_id) {
                continue
            }
            $completedAt = 0L
            if (-not [int64]::TryParse([string]$payload.completed_at, [ref]$completedAt)) {
                continue
            }

            [pscustomobject]@{
                TurnId      = $payload.turn_id
                CompletedAt = $completedAt
                LoggedAt    = $record.timestamp
                FilePath    = $file.FullName
                SourceLine  = $line
            }
        })
        $Cache[$path] = @{
            Length = $length
            LastWrite = $file.LastWriteTimeUtc
            Created = $file.CreationTimeUtc
            Events = $fileEvents
        }
        $events += $fileEvents
    }

    foreach ($path in @($Cache.Keys)) {
        if (-not $recentPaths.ContainsKey($path)) {
            $Cache.Remove($path)
        }
    }

    return @($events | Sort-Object CompletedAt, TurnId -Unique)
}

function Get-NotificationPreview {
    param([string]$SourceLine)

    try {
        $payload = ($SourceLine | ConvertFrom-Json -ErrorAction Stop).payload
    }
    catch {
        return ""
    }

    $message = ([string]$payload.last_agent_message).Trim()
    if (-not $message) { return "" }

    $firstParagraph = ($message -split '\r?\n[^\S\r\n]*\r?\n', 2)[0].Trim()
    $text = [Globalization.StringInfo]::new($firstParagraph)
    if ($text.LengthInTextElements -gt 160) {
        return $text.SubstringByTextElements(0, 159) + '…'
    }

    return $firstParagraph
}

function New-InitialState {
    param([object]$Config)

    $currentMax = 0
    $events = Get-TaskCompleteEvents -Config $Config
    if ($events.Count -gt 0) {
        $currentMax = ($events | Measure-Object -Property CompletedAt -Maximum).Maximum
    }

    return [pscustomobject]@{
        lastSeenCompletedAt = [int64]$currentMax
        notifiedTurnIds = @()
        startedAt = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    }
}

function Trim-NotifiedTurnIds {
    param([object[]]$TurnIds)

    if ($TurnIds.Count -le 200) {
        return @($TurnIds)
    }

    return @($TurnIds | Select-Object -Last 200)
}

if (-not $ConfigPath) {
    $ConfigPath = Join-Path $PSScriptRoot "CodexTaskMonitor.config.json"
}

$coreScriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "CodexMonitor.Core.ps1"
. $coreScriptPath
. (Join-Path $PSScriptRoot "DesktopApprovalNotifications.ps1")
$config = Get-CodexMonitorConfigFromPath -Path $ConfigPath

$pidDirectory = Split-Path -Parent $config.pidPath
if ($pidDirectory -and -not (Test-Path -LiteralPath $pidDirectory)) {
    New-Item -ItemType Directory -Path $pidDirectory | Out-Null
}

Set-Content -LiteralPath $config.pidPath -Value $PID -Encoding ASCII

$state = Read-JsonFile -Path $config.statePath
if ($null -eq $state) {
    $state = New-InitialState -Config $config
    Write-JsonFile -Path $config.statePath -Value $state
}

Write-MonitorLog -Config $config -Message ("Monitor started. PID={0}" -f $PID)

$sessionCache = @{}
$approvalLogRoot = Get-CodexDesktopLogRoot
$approvalOffsets = @{}
$approvalRequests = @{}
$approvalMonitorStartedAt = [DateTimeOffset]::UtcNow
$startupTime = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$firstPoll = $true
try {
    while ($true) {
        Send-CodexDesktopApprovalNotifications -Config $config -LogRoot $approvalLogRoot -Offsets $approvalOffsets -Requests $approvalRequests -StartedAt $approvalMonitorStartedAt

        # Reload persisted state each cycle so manual state corrections or recovery
        # after test events take effect without requiring a full process restart.
        $latestState = Read-JsonFile -Path $config.statePath
        if ($null -ne $latestState) {
            $state = $latestState
        }

        $events = Get-TaskCompleteEvents -Config $config -Cache $sessionCache
        $knownTurnIds = @($state.notifiedTurnIds)
        $newEvents = @(
            $events |
            Where-Object {
                ($_.CompletedAt -gt [int64]$state.lastSeenCompletedAt) -or
                ($_.CompletedAt -eq [int64]$state.lastSeenCompletedAt -and $_.TurnId -notin $knownTurnIds)
            } |
            Sort-Object CompletedAt, TurnId
        )

        if ($firstPoll) {
            $firstPoll = $false
            $backlog = @($newEvents | Where-Object CompletedAt -lt $startupTime |
                Sort-Object CompletedAt, LoggedAt, TurnId)
            if ($backlog.Count -gt 1) {
                $latest = $backlog[-1]
                # Keep the latest event eligible for retry and retire older events before sending.
                $knownTurnIds += @($backlog | Where-Object {
                    $_.CompletedAt -eq $latest.CompletedAt -and $_.TurnId -cne $latest.TurnId
                } | ForEach-Object TurnId)
                $state.lastSeenCompletedAt = $latest.CompletedAt
                $state.notifiedTurnIds = $knownTurnIds
                Write-JsonFile -Path $config.statePath -Value $state
                $newEvents = @($latest) + @($newEvents | Where-Object CompletedAt -ge $startupTime)
            }
        }

        foreach ($event in $newEvents) {
            try {
                $preview = Get-NotificationPreview -SourceLine $event.SourceLine
                $completedAt = [DateTimeOffset]::FromUnixTimeSeconds($event.CompletedAt).ToOffset([TimeSpan]::FromHours(8))
                $subtitle = "完成时间 " + $completedAt.ToString("yyyy-MM-dd HH:mm", [Globalization.CultureInfo]::InvariantCulture) + " 中国时间（UTC+8）"
                & $config.barkScriptPath -Title "Codex 任务已完成" -Subtitle $subtitle -Body $preview | Out-Null
                Write-MonitorLog -Config $config -Message ("Sent Bark for turn {0}" -f $event.TurnId)

                $knownTurnIds += $event.TurnId
                $state.lastSeenCompletedAt = [int64]$event.CompletedAt
                $state.notifiedTurnIds = Trim-NotifiedTurnIds -TurnIds $knownTurnIds
                Write-JsonFile -Path $config.statePath -Value $state
            }
            catch {
                Write-MonitorLog -Config $config -Message ("Failed Bark for turn {0}: {1}" -f $event.TurnId, $_.Exception.Message)
            }
        }

        Start-Sleep -Seconds ([int]$config.pollSeconds)
    }
}
finally {
    if (Test-Path -LiteralPath $config.pidPath) {
        Remove-Item -LiteralPath $config.pidPath -Force
    }
    Write-MonitorLog -Config $config -Message "Monitor stopped."
}

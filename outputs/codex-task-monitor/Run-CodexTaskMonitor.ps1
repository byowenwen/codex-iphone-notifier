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

    if (Test-CodexSubagentHeader $headerLine) { return }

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
    $reader = [IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true,4096,$true)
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
        [hashtable]$Cache = @{},
        [string[]]$ChangedPaths,
        [switch]$Delta
    )

    $full = -not $PSBoundParameters.ContainsKey('ChangedPaths')
    $paths = @{}
    if ($full) {
        foreach ($file in Get-RecentSessionFiles -Config $Config) { $paths[$file.FullName] = $file }
        foreach ($key in @($Cache.Keys)) {
            if (-not $paths.ContainsKey($key)) { $Cache.Remove($key) }
        }
    } else {
        foreach ($path in $ChangedPaths) {
            if ($path -and [IO.File]::Exists($path)) { $paths[$path] = [IO.FileInfo]::new($path) }
        }
    }
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $events = foreach ($file in $paths.Values) {
        $path = $file.FullName
        try {
            $stream = [IO.File]::Open($path, 'Open', 'Read', $share)
            try {
                $length = $stream.Length
                $entry = $Cache[$path]
                if ($entry -and $entry.Created -eq $file.CreationTimeUtc -and
                    $length -eq $entry.Length -and $entry.LastWrite -eq $file.LastWriteTimeUtc) {
                    if (-not $Delta) { $entry.Events }
                    continue
                }
                $append = $entry -and $entry.Created -eq $file.CreationTimeUtc -and $length -gt $entry.Length -and $entry.Offset -gt 0
                if ($append) {
                    $project = $entry.Project
                    $isChild = $entry.IsChild
                    $offset = $entry.Offset
                } else {
                    $reader = [IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true,4096,$true)
                    try { $header = $reader.ReadLine() } finally { $reader.Dispose() }
                    if (-not $header -or -not $header.TrimEnd().EndsWith('}')) { continue }
                    $isChild = Test-CodexSubagentHeader $header
                    $project = ''
                    if (-not $isChild -and $header.Contains('"cwd"')) {
                        try {
                            $cwd = [string]($header | ConvertFrom-Json -ErrorAction Stop).payload.cwd
                            $project = ($cwd.TrimEnd('\','/') -split '[/\\]')[-1]
                            if ($project -match ':$') { $project = '' }
                        } catch { $project = '' }
                    }
                    $offset = 0L
                }
                $lines = @()
                if (-not $isChild) {
                    if ($append) {
                        $stream.Position = $offset
                        $reader = [IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$false,65536,$true)
                        try {
                            $lines = @(while ($null -ne ($line = $reader.ReadLine())) {
                                if ($line.Contains('"task_complete"')) { $line }
                            })
                        } finally { $reader.Dispose() }
                    } else {
                        $stream.Position = 0
                        $lines = Read-MainSessionTail -Stream $stream -LineCount ([int]$Config.tailLinesPerFile)
                    }
                }
                # Do not consume an unfinished record. Replaying a complete prefix is safe by turn ID.
                if ($length -gt 0) {
                    $stream.Position = $length - 1
                    if ($stream.ReadByte() -eq 10) { $offset = $length }
                }
            } finally { $stream.Dispose() }
        } catch { continue }

        $added = @(foreach ($line in $lines) {
            if (-not $line.Contains('"task_complete"')) { continue }
            $completion = ConvertFrom-CodexCompletion $line
            if ($completion) {
                [pscustomobject]@{
                    TurnId = $completion.TurnId
                    CompletedAt = $completion.CompletedAt
                    LoggedAt = $completion.LoggedAt
                    Project = $project
                    FilePath = $path
                    SourceLine = $line
                }
            }
        })
        $recent = @()
        if (-not $Delta) {
            $recent = $added
            if ($append) {
                $recent = @(($entry.Events + $added) | Sort-Object CompletedAt,TurnId -Unique | Select-Object -Last $Config.tailLinesPerFile)
            }
        }
        $Cache[$path] = @{
            Length = $length; Offset = $offset; Project = $project; IsChild = $isChild
            Created = $file.CreationTimeUtc; LastWrite = $file.LastWriteTimeUtc; Events = $recent
        }
        if ($Delta) { $added } else { $recent }
    }
    return @($events | Where-Object { $_ } | Sort-Object CompletedAt, TurnId -Unique)
}

function New-LogWatcher {
    param([string]$Root,[string]$Filter,[string]$Prefix)
    if (-not [IO.Directory]::Exists($Root)) { return }
    $watcher = [IO.FileSystemWatcher]::new($Root,$Filter)
    try {
        $watcher.IncludeSubdirectories = $true
        $watcher.NotifyFilter = [IO.NotifyFilters]'FileName, LastWrite, Size'
        foreach ($kind in 'Created','Changed','Renamed','Error') {
            $null = Register-ObjectEvent -InputObject $watcher -EventName $kind -SourceIdentifier "$Prefix.$kind"
        }
        $watcher.EnableRaisingEvents = $true
        return $watcher
    } catch {
        $watcher.Dispose()
        Get-EventSubscriber | Where-Object SourceIdentifier -like "$Prefix.*" | Unregister-Event
    }
}


if (-not $ConfigPath) {
    $ConfigPath = Join-Path $PSScriptRoot "CodexTaskMonitor.config.json"
}

$coreScriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "CodexMonitor.Core.ps1"
. $coreScriptPath
Import-Module (Join-Path $PSScriptRoot "CompletionEvents.psm1")
. (Join-Path $PSScriptRoot "DesktopApprovalNotifications.ps1")
$config = Get-CodexMonitorConfigFromPath -Path $ConfigPath

$pidDirectory = Split-Path -Parent $config.pidPath
if ($pidDirectory -and -not (Test-Path -LiteralPath $pidDirectory)) {
    New-Item -ItemType Directory -Path $pidDirectory | Out-Null
}

Set-Content -LiteralPath $config.pidPath -Value $PID -Encoding ASCII

. (Join-Path $PSScriptRoot "NotificationDelivery.ps1")
$startupTime = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$state = Read-JsonFile -Path $config.statePath
$fresh = $null -eq $state
$state = New-DeliveryState $state
$state.startedAt = $startupTime
$sessionCache = @{}
$sources = @{}
$approvalLogRoot = Get-CodexDesktopLogRoot
if (-not [IO.Directory]::Exists($approvalLogRoot)) {
    Write-MonitorLog -Config $config -Message '未找到 Codex 桌面日志，待确认提醒暂不可用。'
}
$approvalOffsets = @{}
$approvalRequests = @{}
$approvalMonitorStartedAt = [DateTimeOffset]::UtcNow
$firstPoll = $true
$nextScan = 0L
$nextApprovalScan = 0L
$prefix = "Notifier.$PID"
$sessionWatcher = $null
$approvalWatcher = $null
$prefStamp = -1L
$languagePath = Join-Path $PSScriptRoot 'window-settings.json'
$languageStamp = -1L
$prefPath = (Get-CodexMonitorPaths).BarkConfig
Write-MonitorLog -Config $config -Message ("Monitor started. PID={0}" -f $PID)
try {
    while ($true) {
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $stamp = [IO.File]::GetLastWriteTimeUtc($prefPath).Ticks
        if ($stamp -ne $prefStamp) {
            $settings = Get-CodexBarkConfigFromPath -Path $prefPath -SkipWriteBack
            $preferences = Get-NotificationPreferences $settings
            $prefStamp = $stamp
        }
        $updated = [IO.File]::GetLastWriteTimeUtc($languagePath).Ticks
        if ($updated -ne $languageStamp -or -not $preferences.Language) {
            $language = 'zh-CN'
            try {
                if ((Read-JsonFile -Path $languagePath).language -eq 'en-US') { $language = 'en-US' }
            } catch {}
            $preferences['Language'] = $language
            $languageStamp = $updated
        }
        $changed = @{}
        $approvalChanges = @{}
        $checkApproval = $now -ge $nextApprovalScan
        $scan = $now -ge $nextScan
        foreach ($signal in @(Get-Event)) {
            $name = $signal.SourceIdentifier
            if ($name -notlike "$prefix.*") { continue }
            if ($name -like '*.approval.Error') { $checkApproval = $true }
            elseif ($name -like '*.approval.*') { $approvalChanges[$signal.SourceEventArgs.FullPath] = $true }
            elseif ($name -like '*.Error') { $scan = $true }
            else { $changed[$signal.SourceEventArgs.FullPath] = $true }
            Remove-Event -EventIdentifier $signal.EventIdentifier -ErrorAction SilentlyContinue
        }
        if ($checkApproval) {
            $approvalChanges.Clear()
            if (-not $approvalWatcher) { $approvalWatcher = New-LogWatcher $approvalLogRoot 'codex-desktop-*.log' "$prefix.approval" }
            $nextApprovalScan = $now + $(if ($approvalWatcher) { 30 } else { 6 })
        }
        if ($approvalChanges.Count) { $checkApproval = $true }
        if ($checkApproval -or $approvalRequests.Count) {
            Send-CodexDesktopApprovalNotifications -Config $config -LogRoot $approvalLogRoot -Offsets $approvalOffsets -Requests $approvalRequests -StartedAt $approvalMonitorStartedAt -Preferences $preferences -ChangedPaths @($approvalChanges.Keys) -SkipRead:(-not $checkApproval)
        }

        $events = @()
        if ($changed.Count) {
            $events = @(Get-TaskCompleteEvents -Config $config -Cache $sessionCache -ChangedPaths @($changed.Keys) -Delta)
        }
        if ($scan) {
            if (-not $sessionWatcher) { $sessionWatcher = New-LogWatcher $config.sessionsRoot '*.jsonl' "$prefix.session" }
            $events += @(Get-TaskCompleteEvents -Config $config -Cache $sessionCache -Delta)
            $nextScan = $now + $(if ($sessionWatcher) { 60 } else { 10 })
        }
        if ($firstPoll -or $events.Count) {
            $dirty = Add-CompletionBatch -State $state -Events $events -Preferences $preferences -StartupTime $startupTime -Fresh:$fresh -Startup:$firstPoll
            if ($firstPoll -or $dirty) {
                Write-JsonFile -Path $config.statePath -Value $state
                foreach ($event in $events) {
                    if ($event.TurnId -in $state.pending.TurnId) { $sources[$event.TurnId] = $event }
                }
            }
            $firstPoll = $false
            $fresh = $false
        }
        if ($state.pending.Count) {
            Invoke-CompletionQueue $config $state $preferences $sources $now
        }
        Start-Sleep -Seconds ([int]$config.pollSeconds)
    }
}
finally {
    foreach ($watcher in $sessionWatcher,$approvalWatcher) { if ($watcher) { $watcher.Dispose() } }
    Get-EventSubscriber | Where-Object SourceIdentifier -like "$prefix.*" | Unregister-Event
    if (Test-Path -LiteralPath $config.pidPath) {
        Remove-Item -LiteralPath $config.pidPath -Force
    }
    Write-MonitorLog -Config $config -Message "Monitor stopped."
}

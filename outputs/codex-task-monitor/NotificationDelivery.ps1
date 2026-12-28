# The on-disk queue contains references only. Never persist chat text or the Bark URL here.
function New-DeliveryState {
    param($State)
    if (-not $State) {
        $State = [pscustomobject]@{
            lastSeenCompletedAt = 0L
            notifiedTurnIds = @()
            startedAt = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        }
    }
    foreach ($name in 'pending','seenTurnIds') {
        if (-not $State.PSObject.Properties[$name]) {
            $State | Add-Member -NotePropertyName $name -NotePropertyValue @()
        }
    }
    return $State
}

function Add-CompletionBatch {
    param($State, $Events, $Preferences, [long]$StartupTime, [switch]$Fresh, [switch]$Startup)
    $seen = @{}
    foreach ($id in @($State.seenTurnIds) + @($State.notifiedTurnIds) + @($State.pending.TurnId)) {
        if ($id) { $seen[$id] = $true }
    }
    $new = @(foreach ($event in $Events) {
        if (-not $event -or $seen[$event.TurnId]) { continue }
        if ($event.CompletedAt -lt $State.lastSeenCompletedAt -and $event.CompletedAt -lt $StartupTime) { continue }
        $seen[$event.TurnId] = $true
        $event
    })
    if (-not $new.Count) { return $false }
    $ordered = @($new | Sort-Object CompletedAt,LoggedAt,TurnId)
    $State.lastSeenCompletedAt = [math]::Max([long]$State.lastSeenCompletedAt,[long]$ordered[-1].CompletedAt)
    $State.seenTurnIds = @((@($State.seenTurnIds) + @($ordered.TurnId)) | Select-Object -Last 512)
    if ($Fresh -or -not $Preferences.CompletionEnabled -or (Test-QuietTime $Preferences)) { return $true }

    $lastOld = $null
    if ($Startup -and $Preferences.StartupPolicy -eq 'latest') {
        $lastOld = $ordered | Where-Object CompletedAt -lt $StartupTime | Select-Object -Last 1
    }
    foreach ($event in $ordered) {
        if ($event.CompletedAt -lt $StartupTime -and $event.TurnId -ne $lastOld.TurnId) { continue }
        $when = [DateTimeOffset]::FromUnixTimeSeconds($event.CompletedAt).LocalDateTime
        if (Test-QuietTime $Preferences $when) { continue }
        $State.pending = @($State.pending) + @([pscustomobject]@{
            TurnId = $event.TurnId; CompletedAt = $event.CompletedAt
            FilePath = $event.FilePath; Attempts = 0; RetryAt = 0L
        })
    }
    return $true
}

function Get-RetryEvent {
    param($Item, $Config)
    $base = [IO.Path]::GetFullPath($Config.sessionsRoot).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    $path = [IO.Path]::GetFullPath($Item.FilePath)
    if (-not $path.StartsWith($base, [StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetExtension($path) -ne '.jsonl') { return }
    $stream = [IO.File]::Open($path,'Open','Read',([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    $reader = [IO.StreamReader]::new($stream)
    try {
        $header = $reader.ReadLine()
        if (Test-CodexSubagentHeader $header) { return }
        $project = ''
        try { $project = (([string]($header | ConvertFrom-Json).payload.cwd).TrimEnd('\','/') -split '[/\\]')[-1] } catch {}
        while ($null -ne ($line = $reader.ReadLine())) {
            if (-not $line.Contains('"task_complete"') -or -not $line.Contains($Item.TurnId)) { continue }
            $event = ConvertFrom-CodexCompletion $line
            if ($event -and $event.TurnId -eq $Item.TurnId -and $event.CompletedAt -eq $Item.CompletedAt) {
                return [pscustomobject]@{ Project=$project; SourceLine=$line; CompletedAt=$event.CompletedAt }
            }
        }
    } finally { $reader.Dispose() }
}

function Get-CompletionMessage {
    param($Event, $Preferences)
    $payload = ($Event.SourceLine | ConvertFrom-Json).payload
    $english = $Preferences.Language -eq 'en-US'
    $title = if ($english) { 'Codex task complete' } else { 'Codex 任务已完成' }
    $subtitle = ''
    if ($Preferences.ShowTime) {
        $time = [DateTimeOffset]::FromUnixTimeSeconds($Event.CompletedAt).ToOffset([TimeSpan]::FromHours(8))
        $stamp = $time.ToString('yyyy-MM-dd HH:mm',[Globalization.CultureInfo]::InvariantCulture)
        $subtitle = if ($english) { "Completed $stamp (UTC+8)" } else { "完成时间 $stamp 中国时间（UTC+8）" }
    }
    $details = @()
    if ($Preferences.ShowProject -and $Event.Project) {
        $details += $(if ($english) { "Project $($Event.Project)" } else { "项目 $($Event.Project)" })
    }
    if ($Preferences.ShowDuration) {
        $seconds = $null
        if ($null -ne $payload.duration_ms -and $payload.duration_ms -ge 0) {
            $seconds = [math]::Floor($payload.duration_ms / 1000)
        } elseif ($payload.started_at -and $payload.started_at -le $Event.CompletedAt) {
            $seconds = $Event.CompletedAt - $payload.started_at
        }
        if ($null -ne $seconds) {
            $minutes = [math]::Floor($seconds / 60)
            $duration = if ($minutes) { "$minutes 分 $($seconds % 60) 秒" } else { "$seconds 秒" }
            if ($english) {
                $details += $(if ($minutes) { "Duration ${minutes}m $($seconds % 60)s" } else { "Duration ${seconds}s" })
            } else { $details += "耗时 $duration" }
        }
    }
    $body = $details -join ' · '
    if ($Preferences.ShowSummary -and $payload.last_agent_message) {
        $text = (([string]$payload.last_agent_message).Trim() -split '\r?\n[^\S\r\n]*\r?\n',2)[0].Trim()
        $info = [Globalization.StringInfo]::new($text)
        if ($info.LengthInTextElements -gt $Preferences.SummaryLength) {
            $text = $info.SubstringByTextElements(0, $Preferences.SummaryLength - 1) + '…'
        }
        if ($body -and $text) { $body += [Environment]::NewLine }
        $body += $text
    }
    return @{ Title=$title; Subtitle=$subtitle; Body=$body }
}

function Invoke-CompletionQueue {
    param($Config, $State, $Preferences, [hashtable]$Sources, [long]$Now)
    $quiet = Test-QuietTime $Preferences
    foreach ($item in @($State.pending)) {
        $id = $item.TurnId
        $remove = $quiet -or -not $Preferences.CompletionEnabled
        $message = $null
        if (-not $remove) {
            if ($item.RetryAt -gt $Now) { continue }
            try {
                if (-not $Sources[$id]) { $Sources[$id] = Get-RetryEvent $item $Config }
                if (-not $Sources[$id]) { throw 'Record unavailable' }
                $payload = Get-CompletionMessage $Sources[$id] $Preferences
                & $Config.barkScriptPath @payload -ExactContent | Out-Null
                $remove = $true
                $State.notifiedTurnIds = @((@($State.notifiedTurnIds) + $id) | Select-Object -Last 200)
                $message = "Sent Bark for turn $id"
            } catch {
                $item.Attempts++
                $remove = $item.Attempts -ge 7
                $delay = [int][math]::Min(300.0, 10 * [math]::Pow(2, $item.Attempts-1))
                $item.RetryAt = $Now + $delay
                $result = if ($remove) { 'retry limit reached' } else { "retry in $delay s" }
                $message = "Failed Bark for turn $id ($result)"
            }
        }
        if ($remove) {
            $Sources.Remove($id)
            $State.pending = @($State.pending | Where-Object TurnId -ne $id)
        }
        Write-JsonFile -Path $Config.statePath -Value $State
        if ($message) { Write-MonitorLog -Config $Config -Message $message }
    }
}

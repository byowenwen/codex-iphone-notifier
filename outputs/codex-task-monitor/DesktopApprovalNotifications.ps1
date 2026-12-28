function Get-CodexDesktopLogRoot {
    $local = Join-Path ([Environment]::GetFolderPath("UserProfile")) "AppData\Local"
    $storeLogs = Join-Path $local "Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Local\Codex\Logs"
    if ([IO.Directory]::Exists($storeLogs)) { return $storeLogs }
    return (Join-Path $local "Codex\Logs")
}

function Read-CodexDesktopApprovalEvents {
    param(
        [string]$LogRoot,
        [hashtable]$Offsets,
        [DateTimeOffset]$StartedAt,
        [string[]]$ChangedPaths
    )

    $today = [DateTime]::UtcNow.Date
    $directories = @($today.AddDays(-1), $today) | ForEach-Object {
        Join-Path $LogRoot $_.ToString("yyyy\\MM\\dd")
    }
    $logFiles = if ($ChangedPaths) {
        foreach ($path in $ChangedPaths) {
            $info = [IO.FileInfo]::new($path)
            if ($info.Exists -and $info.DirectoryName -in $directories) { $info }
        }
    } else { foreach ($directory in $directories) {
        if ([IO.Directory]::Exists($directory)) {
            Get-ChildItem -LiteralPath $directory -File -Filter "codex-desktop-*.log" -ErrorAction SilentlyContinue
        }
    } }

    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    foreach ($file in $logFiles) {
        $desktop = [regex]::Match($file.Name, '^codex-desktop-([0-9a-f-]{36})-')
        if (-not $desktop.Success) { continue }

        $path = $file.FullName
        try {
            $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
            try {
                $length = $stream.Length
                $previous = $Offsets[$path]
                $offset = if ($previous -and $previous.Created -eq $file.CreationTimeUtc -and $previous.Offset -le $length) {
                    $previous.Offset
                } else {
                    [Math]::Max(0L, $length - 65536L)
                }
                if ($offset -eq $length) { continue }
                $stream.Position = $offset
                $reader = [IO.BinaryReader]::new($stream)
                try {
                    $bytes = $reader.ReadBytes([int][Math]::Min(262144L, $length - $offset))
                }
                finally {
                    $reader.Dispose()
                }
            }
            finally {
                $stream.Dispose()
            }
        }
        catch {
            continue
        }

        $lastNewline = [Array]::LastIndexOf($bytes, [byte]10)
        if ($lastNewline -lt 0) {
            if ($bytes.Length -eq 262144) {
                $Offsets[$path] = @{ Created = $file.CreationTimeUtc; Offset = $offset + $bytes.Length }
            }
            continue
        }
        $Offsets[$path] = @{ Created = $file.CreationTimeUtc; Offset = $offset + $lastNewline + 1 }
        foreach ($line in ([Text.Encoding]::UTF8.GetString($bytes, 0, $lastNewline + 1) -split '\r?\n')) {
            if (-not $line.Contains("mcpServer/elicitation/request")) { continue }
            if ($line -match '^(?<at>\S+) info \[electron-message-handler\] \[windows-review-request\] reveal requested .*?\bhostId=local method=mcpServer/elicitation/request requestId=(?<id>\S+)') {
                $kind = "requested"
            }
            elseif ($line -match '^(?<at>\S+) info \[host-app-server-manager\] Sending server response id=(?<id>\S+) method=mcpServer/elicitation/request(?:\s|$)') {
                $kind = "resolved"
            }
            elseif ($line.Contains('[windows-review-request]') -and $line.Contains('reveal requested')) {
                if (-not $script:warnedApprovalFormat) {
                    $script:warnedApprovalFormat = $true
                    Write-MonitorLog -Config $Config -Message '未识别的 Codex 审批日志格式，请检查待确认提醒。'
                }
                continue
            }
            else {
                continue
            }

            $at = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse($Matches.at, [ref]$at) -or $at -lt $StartedAt) { continue }
            [pscustomobject]@{
                Key = $desktop.Groups[1].Value + "/" + $Matches.id.Trim('"')
                At = $at
                Kind = $kind
            }
        }
    }
}

function Send-CodexDesktopApprovalNotifications {
    param(
        [object]$Config,
        [string]$LogRoot,
        [hashtable]$Offsets,
        [hashtable]$Requests,
        [DateTimeOffset]$StartedAt,
        $Preferences,
        [string[]]$ChangedPaths,
        [switch]$SkipRead
    )

    $now = [DateTimeOffset]::UtcNow
    $muted = -not $Preferences.ApprovalEnabled -or (Test-QuietTime $Preferences)
    if (-not $SkipRead) {
        $events = Read-CodexDesktopApprovalEvents -LogRoot $LogRoot -Offsets $Offsets -StartedAt $StartedAt -ChangedPaths $ChangedPaths | Sort-Object At
        foreach ($event in $events) {
            if ($event.Kind -eq 'resolved') {
                $Requests[$event.Key] = @{ Sent = $true; Until = $now.AddMinutes(30) }
            } elseif (-not $Requests.ContainsKey($event.Key)) {
                $Requests[$event.Key] = @{ Sent = ($muted -or (Test-QuietTime $Preferences $event.At.LocalDateTime))
                    RetryAt = $event.At; Until = $now.AddMinutes(30); Attempts = 0 }
            }
        }
    }
    foreach ($key in @($Requests.Keys)) {
        $request = $Requests[$key]
        if ($now -ge $request.Until) { $Requests.Remove($key); continue }
        if ($muted) { $request.Sent = $true }
        if ($request.Sent -or $request.RetryAt -gt $now) { continue }
        try {
            $english = $Preferences.Language -eq 'en-US'
            $title = if ($english) { 'Codex needs approval' } else { 'Codex 等待确认' }
            $body = if ($english) { 'Return to Codex to review a computer action.' } else { '电脑操作需要你确认，请回到 Codex 查看。' }
            & $Config.barkScriptPath -Title $title -Body $body -ExactContent | Out-Null
            $request.Sent = $true
            Write-MonitorLog -Config $Config -Message "Sent Bark for pending computer approval"
        }
        catch {
            $request.Attempts++
            $request.RetryAt = $now.AddSeconds([math]::Min(300.0,10 * [math]::Pow(2,$request.Attempts-1)))
            $request.Sent = $request.Attempts -ge 7
            Write-MonitorLog -Config $Config -Message "Bark delivery for pending computer approval failed"
        }
    }
}

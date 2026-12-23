# Keep only today's turn IDs and file offsets in each long-lived dashboard/GUI process.
$sessionCache = @{}
$cacheDay = $null

function Test-CodexSubagentHeader {
    param([string]$Line)
    if ($Line -notmatch '"subagent"') { return $false }
    try { $header = $Line | ConvertFrom-Json -ErrorAction Stop }
    catch { return $true } # Ignore an incomplete subagent header until the next append.
    $source = $header.payload.source
    return ($header.type -eq 'session_meta' -and $null -ne $source -and
        ($source -eq 'subagent' -or $null -ne $source.PSObject.Properties['subagent']))
}

function ConvertFrom-CodexCompletion {
    param([string]$Line)
    if ($Line -notmatch '"type"\s*:\s*"task_complete"') { return }
    try { $record = $Line | ConvertFrom-Json -ErrorAction Stop }
    catch { return }
    $payload = $record.payload
    if ($record.type -cne 'event_msg' -or $payload.type -cne 'task_complete' -or -not $payload.turn_id) { return }
    if ($payload.root_turn_id -and $payload.turn_id -cne $payload.root_turn_id) { return }
    $completedAt = 0L
    if (-not [long]::TryParse([string]$payload.completed_at, [ref]$completedAt)) { return }
    [pscustomobject]@{
        TurnId = $payload.turn_id
        CompletedAt = $completedAt
        LoggedAt = $record.timestamp
    }
}

function Get-TodayTaskCompleteCount {
    param([string]$SessionsRoot)
    $today = [DateTime]::Today
    $start = ([DateTimeOffset]$today).ToUnixTimeSeconds()
    $end = ([DateTimeOffset]$today.AddDays(1)).ToUnixTimeSeconds()
    if ($script:cacheDay -ne $start) {
        $script:sessionCache.Clear()
        $script:cacheDay = $start
    }
    if (-not [IO.Directory]::Exists($SessionsRoot)) { return 0 }

    $ids = [Collections.Generic.HashSet[string]]::new()
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    foreach ($file in Get-ChildItem -LiteralPath $SessionsRoot -Recurse -File -Filter '*.jsonl' -ErrorAction SilentlyContinue) {
        $path = $file.FullName
        $entry = $script:sessionCache[$path]
        if (-not $entry -and $file.LastWriteTime -lt $today) { continue }
        try {
            $stream = [IO.File]::Open($path, 'Open', 'Read', $share)
            try {
                $length = $stream.Length
                if (-not $entry -or $file.CreationTimeUtc -ne $entry.Created -or $length -lt $entry.Length -or
                    ($length -eq $entry.Length -and $file.LastWriteTimeUtc -ne $entry.Modified)) {
                    $entry = @{ Created = $file.CreationTimeUtc; Offset = 0L; Length = -1L
                        Ids = [Collections.Generic.HashSet[string]]::new(); Subagent = $false }
                    $script:sessionCache[$path] = $entry
                }
                if ($length -ne $entry.Length -and -not $entry.Subagent) {
                    $stream.Position = $entry.Offset
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8, $true, 65536, $true)
                    try {
                        $first = $entry.Offset -eq 0
                        while ($null -ne ($line = $reader.ReadLine())) {
                            if ($first) {
                                $first = $false
                                if (Test-CodexSubagentHeader $line) {
                                    # A writer might still be finishing a partial header.
                                    $entry.Subagent = $line.TrimEnd().EndsWith('}')
                                    break
                                }
                            }
                            if (-not $line.Contains('"task_complete"')) { continue }
                            $event = ConvertFrom-CodexCompletion $line
                            if ($event -and $event.CompletedAt -ge $start -and $event.CompletedAt -lt $end) {
                                $null = $entry.Ids.Add($event.TurnId)
                            }
                        }
                    }
                    finally { $reader.Dispose() }
                    # Only advance past a complete newline. A concurrent append is safe to replay.
                    if ($length -gt 0) {
                        $stream.Position = $length - 1
                        if ($stream.ReadByte() -eq 10) { $entry.Offset = $length }
                    }
                    $entry.Length = $length
                    $entry.Modified = $file.LastWriteTimeUtc
                }
            }
            finally { $stream.Dispose() }
        }
        catch [IO.IOException] { }
        catch [UnauthorizedAccessException] { }
        if ($entry) { $ids.UnionWith($entry.Ids) }
    }
    return $ids.Count
}

Export-ModuleMember -Function Get-TodayTaskCompleteCount, Test-CodexSubagentHeader, ConvertFrom-CodexCompletion

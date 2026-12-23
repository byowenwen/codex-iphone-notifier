[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root 'work'
$fixture = Join-Path $work ('counts-' + [guid]::NewGuid().ToString('N'))
$monitor = Join-Path $fixture 'outputs\codex-task-monitor'
$bark = Join-Path $fixture 'outputs\bark-notify'
$old = Join-Path $fixture 'sessions\2001\01\01'
New-Item -ItemType Directory -Path $monitor,$bark,$old -Force | Out-Null

function Read-Counts {
    & (Join-Path $monitor 'Export-CodexTaskMonitorSnapshot.ps1') | Out-Null
    Get-Content (Join-Path $monitor 'status.json') -Raw | ConvertFrom-Json
}

function Assert-Counts([int]$Today, [int]$Sent) {
    $actual = Read-Counts
    if ($actual.todayCompletedCount -ne $Today -or $actual.notifiedCount -ne $Sent) {
        throw "Expected today=$Today sent=$Sent, got today=$($actual.todayCompletedCount) sent=$($actual.notifiedCount)"
    }
}

try {
    Copy-Item (Join-Path $root 'CodexMonitor.Core.ps1') $fixture
    Copy-Item (Join-Path $root 'outputs\codex-task-monitor\*.ps*1') $monitor
    Copy-Item (Join-Path $root 'outputs\bark-notify\Send-CodexBark.ps1') $bark
    . (Join-Path $fixture 'CodexMonitor.Core.ps1')
    $config = Get-CodexMonitorDefaultMonitorConfig
    $config.sessionsRoot = Join-Path $fixture 'sessions'
    Write-CodexMonitorJsonFile -Path (Join-Path $monitor 'CodexTaskMonitor.config.json') -Value $config
    Write-CodexMonitorJsonFile -Path (Join-Path $bark 'CodexBark.config.json') -Value @{barkUrl='http://127.0.0.1:1/test'}
    Write-CodexMonitorJsonFile -Path $config.statePath -Value @{notifiedTurnIds=@(1..200)}
    $log = @(1..201 | ForEach-Object { "[2020-01-01 00:00:00] Sent Bark for turn $_" })
    $log += '[2020-01-01 00:00:01] Sent Bark for pending computer approval'
    $log += '[2020-01-01 00:00:02] Failed Bark for turn failed'
    Set-Content $config.logPath -Value $log -Encoding UTF8

    $file = Join-Path $old 'main.jsonl'
    $midnight = ([DateTimeOffset][DateTime]::Today).ToUnixTimeSeconds()
    $done = '{"type": "event_msg", "payload": {"type":"task_complete","turn_id":"done","completed_at":' + $midnight + '}}'
    $child = $done.Replace('"done"', '"child","root_turn_id":"parent"')
    $yesterday = $done.Replace('"done"', '"old"').Replace("$midnight", "$($midnight - 1)")
    Set-Content $file -Encoding UTF8 -Value @('{"type":"session_meta","payload":{"source":"cli"}}',$yesterday,$child,$done,$done)
    Set-Content (Join-Path $old 'sub.jsonl') -Encoding UTF8 -Value @('{"type":"session_meta","payload":{"source":{"subagent":{}}}}',$done.Replace('done','sub'))
    Assert-Counts 1 202
    Assert-Counts 1 202
    $next = $done.Replace('done','next')
    [IO.File]::AppendAllText($file, $next.Substring(0, $next.Length - 2))
    Assert-Counts 1 202
    [IO.File]::AppendAllText($file, "}}" + [Environment]::NewLine)
    Assert-Counts 2 202

    # Run the real sender with a local stub. Never contact a device.
    function Invoke-RestMethod { [pscustomobject]@{code=200} }
    & $config.barkScriptPath | Out-Null
    Assert-Counts 2 203
    & $config.barkScriptPath -Title 'Codex test' -Body 'Bark path is working.' | Out-Null
    Assert-Counts 2 204
    function Invoke-RestMethod { [pscustomobject]@{code=400;message='simulated failure'} }
    try { & $config.barkScriptPath | Out-Null; throw 'Expected a failure' }
    catch { if ($_.Exception.Message -notlike '*simulated failure*') { throw } }
    Assert-Counts 2 204
    'PASS: daily completions, cross-day sessions, deduplication, subagents, partial writes, 200+ receipts, approvals, tests and failed sends.'
}
finally {
    $fullPath = (Resolve-Path -LiteralPath $fixture).Path
    if ((Split-Path -Parent $fullPath) -eq (Resolve-Path -LiteralPath $work).Path -and (Split-Path -Leaf $fullPath) -match '^counts-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $fullPath -Recurse -Force
    }
}

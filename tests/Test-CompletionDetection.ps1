[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repo 'outputs\codex-task-monitor\Run-CodexTaskMonitor.ps1'
Import-Module (Join-Path $repo 'outputs\codex-task-monitor\CompletionEvents.psm1')
$errors = $null
$tokens = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors -join [Environment]::NewLine) }
foreach ($name in 'Get-RecentSessionFiles', 'Read-MainSessionTail', 'Get-TaskCompleteEvents') {
    $node = $ast.Find({ param($item)
        $item -is [Management.Automation.Language.FunctionDefinitionAst] -and $item.Name -eq $name
    }, $false)
    . ([ScriptBlock]::Create($node.Extent.Text))
}

$fixture = Join-Path $repo ('work\completion-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixture -Force | Out-Null
$encoding = [Text.UTF8Encoding]::new($false)
$file = Join-Path $fixture 'main.jsonl'
$config = [pscustomobject]@{ sessionsRoot = $fixture; recentFilesToScan = 20; tailLinesPerFile = 5 }
$cache = @{}
function Assert-Turns {
    param([string[]]$Expected)
    $events = @(Get-TaskCompleteEvents -Config $config -Cache $cache)
    $actual = @($events | ForEach-Object TurnId)
    if (($actual -join ',') -ne ($Expected -join ',')) {
        throw "Expected $($Expected -join ','); received $($actual -join ',')"
    }
}

try {
    $lines = @(
        '{"type":"session_meta","payload":{"source":"cli"}}'
        '{"type":"response_item","payload":{"type":"task_complete","turn_id":"review","completed_at":1}}'
        '{"type":"event_msg","payload":{"type":"task_complete","turn_id":"child","root_turn_id":"parent","completed_at":2}}'
        '{"type":"event_msg","payload":{"type":"agent_message","message":"task_complete"}}'
        '{"type": "event_msg", "payload": {"type": "task_complete", "turn_id": "done", "completed_at": 3}}'
    )
    [IO.File]::WriteAllText($file, ($lines -join "`n") + "`n", $encoding)
    Assert-Turns @('done')
    $cachedEvents = $cache[$file].Events
    Assert-Turns @('done')
    if (-not [object]::ReferenceEquals($cachedEvents, $cache[$file].Events)) { throw 'Unchanged file was reparsed' }

    [IO.File]::AppendAllText($file, '{"type":"event_msg","payload":{"type":"task_complete","turn_id":"next","completed_at":4}}' + "`n", $encoding)
    Assert-Turns @('done', 'next')

    [IO.File]::AppendAllText($file, '{"type":"event_msg","payload":{"type":"task_complete","turn_id":"partial","completed_at":5', $encoding)
    Assert-Turns @('done', 'next')
    [IO.File]::AppendAllText($file, '}}' + "`n", $encoding)
    Assert-Turns @('done', 'next', 'partial')

    $subagent = Join-Path $fixture 'subagent.jsonl'
    [IO.File]::WriteAllText($subagent, '{"type":"session_meta","payload":{"source":{"subagent":{"parent_thread_id":"parent"}}}}' + "`n" + $lines[-1], $encoding)
    Assert-Turns @('done', 'next', 'partial')

    [IO.File]::WriteAllText($file, '{"type":"session_meta","payload":{"source":"cli"}}' + "`n", $encoding)
    Assert-Turns @()
    Remove-Item -LiteralPath $subagent, $file
    Assert-Turns @()
    if ($cache.Count) { throw 'Removed files remained cached' }
    'PASS: main-turn filtering, formatted JSON, unchanged-file cache, appended records, partial records, subagents, truncation, and cache eviction.'
}
finally {
    # The test owns this unique fixture directory inside the repository work directory.
    $workRoot = [IO.Path]::GetFullPath((Join-Path $repo 'work')) + [IO.Path]::DirectorySeparatorChar
    if (-not [IO.Path]::GetFullPath($fixture).StartsWith($workRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Fixture path is outside the test work directory'
    }
    Remove-Item -LiteralPath $fixture -Recurse -Force
}

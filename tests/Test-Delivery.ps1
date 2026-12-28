[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'CodexMonitor.Core.ps1')
. (Join-Path $root 'outputs\codex-task-monitor\NotificationDelivery.ps1')
. (Join-Path $root 'outputs\codex-task-monitor\DesktopApprovalNotifications.ps1')
Import-Module (Join-Path $root 'outputs\codex-task-monitor\CompletionEvents.psm1')
function Assert-That ($Condition, $Reason) { if (-not $Condition) { throw $Reason } }
function Write-MonitorLog { param($Config,$Message) }
function Write-JsonFile { param($Path,$Value) $script:checkpoint = $Value | ConvertTo-Json -Depth 8 }
function Send-Fake { param($Title,$Body,$Subtitle,[switch]$ExactContent)
    if (-not $ExactContent) { throw 'Incorrect content mode' }
    if ($Body -like '*Alpha*' -and $script:fail) { throw 'Network error' }
    $script:sent += $Body
}
$config = @{barkScriptPath='Send-Fake'}
$p = Get-NotificationPreferences $null
$old = @(
    [pscustomobject]@{TurnId='A';CompletedAt=101;Project='Project';SourceLine='{"payload":{"duration_ms":134937,"last_agent_message":"Alpha"}}'}
    [pscustomobject]@{TurnId='B';CompletedAt=102;Project='Project';SourceLine='{"payload":{"started_at":100,"last_agent_message":"Bravo"}}'}
)
$sources = @{A=$old[0]; B=$old[1]}
$state = New-DeliveryState
$null = Add-CompletionBatch $state $old $p 105 -Startup -Fresh
Assert-That ($state.pending.Count -eq 0 -and $state.lastSeenCompletedAt -eq 102) 'Fresh install replay'
$state = New-DeliveryState
$null = Add-CompletionBatch $state $old $p 105 -Startup
Assert-That ($state.pending.Count -eq 1 -and $state.pending[0].TurnId -eq 'B') 'Latest backlog'
$p.StartupPolicy = 'none'
$state = New-DeliveryState
$null = Add-CompletionBatch $state $old $p 105 -Startup
Assert-That ($state.pending.Count -eq 0) 'Disabled backlog'
$state = New-DeliveryState
$null = Add-CompletionBatch $state $old $p 99
$script:sent = @()
$script:fail = $true
Invoke-CompletionQueue $config $state $p $sources 105
Assert-That ($sent.Count -eq 1 -and $sent[0] -like '*2 秒*Bravo' -and $state.pending.Count -eq 1 -and $state.pending[0].RetryAt -eq 115) 'Independent queue'
Assert-That ($checkpoint -notmatch 'Alpha|Bravo') 'Leaked reply'
$state = $checkpoint | ConvertFrom-Json
Invoke-CompletionQueue $config $state $p $sources 114
Assert-That ($state.pending[0].Attempts -eq 1) 'Retried early'
Invoke-CompletionQueue $config $state $p $sources 115
Assert-That ($state.pending[0].RetryAt -eq 135) 'Backoff'
$script:fail = $false
Invoke-CompletionQueue $config $state $p $sources 136
$null = Add-CompletionBatch $state $old $p 99
Assert-That ($state.pending.Count -eq 0 -and $sent.Count -eq 2 -and $sent[1] -like '*Project*2 分 14 秒*Alpha') 'Failed send lost or duplicated'
$p.QuietEnabled=$true
Assert-That ((Test-QuietTime $p ([datetime]'2026-01-02 01:00')) -and -not (Test-QuietTime $p ([datetime]'2026-01-02 07:00'))) 'Midnight quiet period'
$p.QuietStart='10:00'; $p.QuietEnd='12:00'
Assert-That ((Test-QuietTime $p ([datetime]'2026-01-02 10:00')) -and -not (Test-QuietTime $p ([datetime]'2026-01-02 12:00'))) 'Day quiet period'
$p['Language']='en-US'
$msg = Get-CompletionMessage $old[0] $p
Assert-That ($msg.Body -like '*2m 14s*' -and $msg.Title -eq 'Codex task complete') 'English preview'
$p.ShowTime=$p.ShowSummary=$p.ShowProject=$p.ShowDuration=$false
$msg = Get-CompletionMessage $old[0] $p
Assert-That (-not $msg.Body -and -not $msg.Subtitle) 'Private notification'
$p.QuietEnabled=$false
$p.CompletionEnabled=$false
$state = New-DeliveryState
$null = Add-CompletionBatch $state $old $p 99
Assert-That (-not $state.pending.Count) 'Disabled completion'
$requests=@{}
$script:events=@([pscustomobject]@{Key='x';Kind='requested';At=[DateTimeOffset]::UtcNow.AddSeconds(-1)})
function Read-CodexDesktopApprovalEvents { $script:events }
Send-CodexDesktopApprovalNotifications $config '' @{} $requests ([DateTimeOffset]::UtcNow) $p
Send-CodexDesktopApprovalNotifications $config '' @{} $requests ([DateTimeOffset]::UtcNow) $p
$p.ApprovalEnabled=$false
$events[0].Key='y'
Send-CodexDesktopApprovalNotifications $config '' @{} $requests ([DateTimeOffset]::UtcNow) $p
Assert-That ($sent.Count -eq 3) 'Approval deduplication or toggle'
'PASS: baseline, startup rules, retry/recovery, deduplication, quiet hours, metadata, privacy, approval and completion toggles'

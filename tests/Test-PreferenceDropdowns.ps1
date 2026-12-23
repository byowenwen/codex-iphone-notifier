[CmdletBinding()]
param([string]$Root)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# Load the production XAML and handlers without starting the tray or reading personal settings.
$script:CodexMonitorScriptRoot = $Root
. (Join-Path $Root 'CodexMonitor.Core.ps1')
$source = [IO.File]::ReadAllText((Join-Path $Root 'CodexMonitorGui.ps1'))
$window = [Windows.Markup.XamlReader]::Parse([regex]::Match($source, '(?s)<Window\s.*?</Window>').Value)
. ([scriptblock]::Create([regex]::Match($source, '(?s)\$controls = @\{.*?\r?\n\}').Value))
$ast = [scriptblock]::Create($source).Ast
foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]}, $false)) {
    . ([scriptblock]::Create($fn.Extent.Text))
}
$tick = [scriptblock]::Create([regex]::Match($source, '(?s)\$timer.Add_Tick\(\{(.*?)\r?\n\}\)').Groups[1].Value)
$script:refreshes = 0
$script:CurrentPort = 8754
$script:fixture = [pscustomobject]@{
    config = @{pidPath='test';dashboardEnabled=$false}
    monitorState = @{running=$true;pid=123}
    dashboardState = @{running=$false;processRunning=$false}
    recentLog = @()
}
function Get-CodexMonitorStatusData { $script:refreshes++; return $script:fixture }
function Write-CodexMonitorJsonFile { param($Path,$Value) $script:saved = $Value }
function Show-UiDiagnosticError { param($ErrorRecord) throw $ErrorRecord }
function Get-CodexMonitorProcessState { param($PidPath) [pscustomobject]@{running=($PidPath -eq 'test')} }
function Handle-AutoRefreshFailure { param($ErrorRecord) throw $ErrorRecord }
function Wait-Layout {
    $null = $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}
$script:UiLanguage = 'zh-CN'
$script:LocaleCache = @{}
$script:WindowActions = @{minimize='tray';closeAction='ask';trayMode='combined';language='zh-CN';showOnLaunch=$false}
Sync-WindowChoices
$script:LastStatus = $script:fixture
$selectionHandlers = [regex]::Matches($source, '(?m)^\$controls\.\w+Choice\.Add_SelectionChanged\(.*$')
foreach ($handler in $selectionHandlers) { . ([scriptblock]::Create($handler.Value)) }
$controls.Pages.SelectedItem = $controls.SettingsPage
$window.ShowInTaskbar = $false
$window.ShowActivated = $false
$window.WindowStartupLocation = 'Manual'
$window.Left = -22000
$window.Top = -22000
try {
    $window.Show()
    $times = @()
    foreach ($lang in 'zh-CN','en-US') {
        $controls.LanguageChoice.SelectedValue = $lang
        Apply-UiLanguage
        Wait-Layout
        foreach ($i in 1..5) {
            foreach ($box in $controls.MinimizeChoice,$controls.CloseChoice,$controls.TrayChoice,$controls.LanguageChoice) {
                $previous = $box.SelectedValue
                $sw = [Diagnostics.Stopwatch]::StartNew()
                $box.IsDropDownOpen = $true
                Wait-Layout
                $popup = $box.Template.FindName('PART_Popup',$box)
                if (-not $popup.IsOpen -or $popup.Child.ActualWidth -lt $box.ActualWidth - 1) { throw 'Missing or narrow popup' }
                & $tick
                $box.IsDropDownOpen = $false
                Wait-Layout
                if ($popup.IsOpen -or $box.SelectedValue -ne $previous) { throw 'Close changed selection or left popup open' }
                $times += $sw.ElapsedMilliseconds
            }
        }
        & $tick
        $controls.MinimizeChoice.SelectedValue = 'taskbar'
        $controls.CloseChoice.SelectedValue = 'minimize'
        $controls.TrayChoice.SelectedValue = 'monitor'
        if ($script:saved.minimize -ne 'taskbar' -or $script:saved.closeAction -ne 'minimize' -or
            $script:saved.language -ne $lang -or $script:saved.trayMode -ne 'monitor' -or $script:UiLanguage -ne $lang) {
            throw 'Selection was not saved or language did not switch'
        }
    }
    if ($script:refreshes) { throw "Full status queries on preferences page: $script:refreshes" }
    $controls.Pages.SelectedItem = $controls.OverviewPage
    & $tick
    if ($script:refreshes -ne 1) { throw 'Overview refresh did not resume' }
    "PASS: $($times.Count) open/close cycles, median $(($times | Sort-Object)[$times.Count / 2]) ms, selections saved, overview refresh resumed"
}
finally { $window.Close() }

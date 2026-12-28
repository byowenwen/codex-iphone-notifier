param([string]$Root)
if (-not $Root) {$Root = Split-Path -Parent $PSScriptRoot}
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$script:CodexMonitorScriptRoot = $Root
. (Join-Path $Root 'CodexMonitor.Core.ps1')
$source = [IO.File]::ReadAllText((Join-Path $Root 'CodexMonitorGui.ps1'))
$window = [Windows.Markup.XamlReader]::Parse([regex]::Match($source,'(?s)<Window\s.*?</Window>').Value)
. ([scriptblock]::Create([regex]::Match($source,'(?s)\$controls = @\{.*?\r?\n\}').Value))
$ast = [scriptblock]::Create($source).Ast
foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$false)) { . ([scriptblock]::Create($fn.Extent.Text)) }
$script:UiLanguage = 'zh-CN'
$script:LocaleCache = @{}
$script:WindowActions = @{minimize = 'tray';closeAction = 'ask';trayMode = 'combined';language = 'zh-CN';showOnLaunch = $false}
$script:CurrentPort = 8754
Sync-WindowChoices
Apply-UiLanguage
$window.ShowInTaskbar = $false
$window.ShowActivated = $false
$window.WindowStartupLocation = 'Manual'
$window.Left = -22000
$window.Top = -22000

# Route input through the same visual hit test as an actual pointer press.
function Send-TestClick($target) {
    foreach ($evt in [Windows.Input.Mouse]::PreviewMouseDownEvent,[Windows.Input.Mouse]::MouseDownEvent) {
        $e = [Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice,[Environment]::TickCount,[Windows.Input.MouseButton]::Left)
        $e.RoutedEvent = $evt
        $target.RaiseEvent($e)
        if ($e.Handled) { break }
    }
}

# Exercise the overview refresh without contacting the real dashboard or scheduler.
function Get-CodexMonitorConfig { @{pidPath='fixture'; dashboardEnabled=$true} }
function Get-CodexMonitorProcessState { @{running=$false} }
function Export-CodexMonitorStatusSnapshot { @{} }
function Get-CodexMonitorStartupStatus { $script:queries++; return @{installed=$true} }
function Test-CodexMonitorTcpPort { $script:probes++; return $false }
$script:queries = 0
$script:probes = 0
try {
    $window.Show()
    Update-UiFromStatus
    Update-UiFromStatus -Automatic
    if ($script:queries -ne 1 -or $script:probes -ne 1) { throw 'Automatic refresh repeated idle queries' }
    Update-UiFromStatus
    if ($script:queries -ne 2 -or $script:probes -ne 2) { throw 'Manual refresh did not recheck services' }
    'PASS: automatic and manual overview refresh'
    $logs = @(1..20 | ForEach-Object { "[2026-12-28 19:30:00] Sent Bark for turn id-$_" })
    $logs[18] = '[2026-12-28 19:30:01] Failed Bark for turn id-19 (retry in 10 s)'
    foreach ($lang in 'zh-CN','en-US') {
        $script:UiLanguage = $lang
        Apply-UiLanguage
        Update-ActivityRows $logs
        if ($controls.Log.Items[0].Detail -ne 'id-20' -or $controls.Log.Items[1].Result -ne (Get-LocalizedText 'LogRetry')) {
            throw 'Unexpected order or translation'
        }
        if ($script:RawLog -cne ($logs -join [Environment]::NewLine)) { throw 'Raw log was modified' }
        foreach ($width in 860,1140) {
            $window.Width = $width
            $window.UpdateLayout()
            if ([math]::Abs($controls.ActionsPanel.ActualHeight - $controls.DetailsPanel.ActualHeight) -gt 1) { throw 'Uneven panel heights' }
            if ($window.FindName('OverviewScroll').ScrollableHeight -gt 1) { throw 'Unnecessary page scroll' }
            if ($window.FindName('ActivityScroll').ScrollableHeight -le 0) { throw 'Log overflow inaccessible' }
        }
        $rows = $controls.Log.ItemsSource
        Update-ActivityRows $logs
        if (-not [object]::ReferenceEquals($rows,$controls.Log.ItemsSource)) { throw 'Rebuilt unchanged log rows' }
    }
    $viewer = $window.FindName('ActivityScroll')
    $viewer.ScrollToVerticalOffset(68)
    $window.UpdateLayout()
    Update-ActivityRows ($logs + '[2026-12-28 19:30:03] Monitor started. PID=123')
    $window.UpdateLayout()
    if ($viewer.VerticalOffset -ne 102) { throw 'Lost reading position after a log append' }
    Update-ActivityRows @()
    if ($controls.Log.Items.Count -or $controls.CopyLogButton.IsEnabled) { throw 'Empty log did not reset' }
    'PASS: bilingual log columns, panel alignment, newest first, raw text, scroll position and empty state'
    foreach ($lang in 'zh-CN','en-US') {
        $script:UiLanguage = $lang
        Apply-UiLanguage
        foreach ($pos in 'text','padding','corner','right','bottom') {
            foreach ($tab in $controls.SettingsPage,$controls.OverviewPage) {
                $controls.Pages.SelectedItem = if($tab -eq $controls.SettingsPage) {$controls.OverviewPage} else {$controls.SettingsPage}
                $window.UpdateLayout()
                $point = switch($pos) {
                    'text'{[Windows.Point]::new($tab.ActualWidth/2,$tab.ActualHeight/2)}
                    'padding'{[Windows.Point]::new(3,$tab.ActualHeight/2)}
                    'corner'{[Windows.Point]::new(1,1)}
                    'bottom'{[Windows.Point]::new($tab.ActualWidth-1,$tab.ActualHeight-1)}
                    'right'{[Windows.Point]::new($tab.ActualWidth-1,$tab.ActualHeight/2)}
                }
                $hit = $window.InputHitTest($tab.TranslatePoint($point,$window))
                if ($hit) {Send-TestClick $hit}
                if (-not $tab.IsSelected) {throw "Click missed $lang $($tab.Name) $pos"}
            }
        }
    }

    'PASS: 20 single clicks on both tabs'
    foreach ($script:UiLanguage in 'zh-CN','en-US') {
        foreach ($action in 'Minimize','Exit','Cancel') {
            $dialog = New-WindowClosePrompt
            $dialog.Opacity = 0
            $dialog.WindowStartupLocation = 'Manual'
            $dialog.Left = -22000
            $dialog.Top = -22000
            $script:failure = $null
            $dialog.Add_ContentRendered({
                param($sender,$eventArgs)
                try {
                    if ($action -eq 'Cancel') { $sender.Close(); return }
                    $button = $sender.FindName($action)
                    if ($button.ActualWidth -lt 95 -or -not $button.IsEnabled) {throw 'Invalid button layout'}
                    $sender.FindName('Remember').IsChecked = ($action -eq 'Exit')
                    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                    if ($sender.IsVisible) {throw 'Dialog still visible after one click'}
                }
                catch { $script:failure = $_; $sender.Close() }
            })
            $result = $dialog.ShowDialog()
            if ($script:failure) {throw $script:failure}
            if ($action -eq 'Cancel') {
                if ($result -or $dialog.Tag) {throw 'Cancel committed a choice'}
            } elseif (-not $result -or $dialog.Tag -ne $action -or $dialog.FindName('Remember').IsChecked -ne ($action -eq 'Exit')) {
                throw "Wrong result for $action"
            }
        }
        "PASS: $script:UiLanguage minimize, exit, remember and cancel"
    }
}
finally {$window.Close()}

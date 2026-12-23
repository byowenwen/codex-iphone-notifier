[CmdletBinding()]
param([string]$Root)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# Exercise the actual WPF controls with a disposable config, no tray, monitor or network.
$work = Join-Path (Split-Path -Parent $PSScriptRoot) 'work'
$fixture = Join-Path $work ('setup-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixture -Force
try {
    Copy-Item -LiteralPath (Join-Path $Root 'CodexMonitor.Core.ps1'),(Join-Path $Root 'Setup-CodexMonitor.ps1') -Destination $fixture
    . (Join-Path $fixture 'CodexMonitor.Core.ps1')
    & (Join-Path $fixture 'Setup-CodexMonitor.ps1') -DashboardPort 9234 -WarningAction SilentlyContinue | Out-Null
    $script:CodexMonitorScriptRoot = $Root
    $script:LocaleCache = @{}
    $script:WindowSettingsPath = Join-Path $fixture 'outputs\codex-task-monitor\window-settings.json'
    $script:WindowActions = @{minimize='compact';showOnLaunch=$false;language='zh-CN';trayMode='monitor';closeAction='ask'}
    $source = [IO.File]::ReadAllText((Join-Path $Root 'CodexMonitorGui.ps1'))
    $window = [Windows.Markup.XamlReader]::Parse([regex]::Match($source, '(?s)<Window\s.*?</Window>').Value)
    $ast = [scriptblock]::Create($source).Ast
    foreach ($fn in $ast.FindAll({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst]
    }, $false)) {
        . ([scriptblock]::Create($fn.Extent.Text))
    }

    foreach ($bad in @('', ' ', ('a' * 64), 'https://api.day.app/', 'https://api.day.app/your-device-key/',
        'https://api.day.app/YOUR_KEY/title/body', 'https://api.day.app/key?group=test', 'file:///test')) {
        if (Test-BarkDeviceUrl $bad) { throw 'Invalid device link accepted' }
    }
    if (-not (Test-BarkDeviceUrl 'http://localhost:8080/bark/device-key/')) { throw 'Self-hosted URL rejected' }
    foreach ($targetLanguage in 'en-US','zh-CN') {
        $config = Get-CodexBarkConfig
        $config.barkUrl = ''
        $config.defaultSound = 'silence'
        Write-CodexMonitorJsonFile -Path (Get-CodexMonitorPaths).BarkConfig -Value $config
        foreach ($action in 'cancel','save') {
            $script:UiLanguage = $script:WindowActions.language
            $before = $script:UiLanguage
            $form = New-BarkSetupWindow
            $form.ShowInTaskbar = $false
            $form.Opacity = 0
            $script:failure = $null
            $form.Add_ContentRendered({
                try {
                    $box = $form.FindName('DeviceUrl')
                    $save = $form.FindName('Save')
                    $hint = $form.FindName('Example')
                    if ($hint.Text -notlike '*api.day.app/*' -or $save.ActualWidth -le 0) { throw 'Missing localized controls' }
                    $choice = $form.FindName('SetupLanguage')
                    $steps = $form.FindName('Instructions').Items
                    if (-not $steps[3].Text.Contains($save.Content)) { throw 'Step four has the wrong button label' }
                    $tip = $form.FindName('TestHint')
                    if ($steps.Count -ne 4 -or $steps[0].Text -notlike '*App Store*' -or $steps[2].Text -notlike '*Device Token*' -or
                        -not $tip.IsVisible -or -not $tip.Text.Contains((Get-LocalizedText 'SendTestNotification'))) { throw 'Incomplete setup instructions' }
                    if ($choice.SelectedValue -ne $before) { throw 'Incorrect language on open' }
                    if ($action -eq 'cancel') {
                        $choice.SelectedValue = $targetLanguage
                        $form.Close()
                        return
                    }
                    $box.Text = 'https://api.day.app/'
                    $save.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                    if (-not $form.FindName('Feedback').Text -or $hint.Visibility -ne 'Collapsed') { throw 'Missing validation' }
                    $previousTitle = $form.FindName('Heading').Text
                    $choice.SelectedValue = $targetLanguage
                    $form.UpdateLayout()
                    if ($tip.IsVisible -or $steps[0].Text -ne (Get-LocalizedText 'BarkSetupStep1') -or
                        $tip.Text -ne (Get-LocalizedText 'BarkSetupTestHint')) { throw 'Instructions did not translate or obscured validation' }
                    if ($script:UiLanguage -ne $targetLanguage -or $form.FindName('Heading').Text -eq $previousTitle -or
                        $box.Text -ne 'https://api.day.app/' -or $form.FindName('Feedback').Text -ne (Get-LocalizedText 'BarkUrlInvalid')) {
                        throw 'Switching language did not preserve input or update validation'
                    }
                    $box.Clear()
                    $form.UpdateLayout()
                    if (-not $tip.IsVisible) { throw 'Test hint was not restored' }
                    if ($form.FindName('Feedback').Text -or $hint.Visibility -ne 'Visible') { throw 'Incorrect reset' }
                    $box.Text = '  https://api.day.app/test-fixture/  '
                    $save.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                    if ($form.IsVisible) { throw "Save failed: $($form.FindName('Feedback').Text)" }
                }
                catch {
                    $script:failure = $_
                    $form.Close()
                }
            })
            $saved = $form.ShowDialog()
            if ($script:failure) { throw $script:failure }
            $reloaded = Get-CodexMonitorAppSettings
            $expected = $action -eq 'save'
            if ($expected) { $script:WindowActions.language = 'unset' }
            Initialize-WindowActions
            $expectedLanguage = if ($expected) { $targetLanguage } else { $before }
            if ($script:WindowActions.language -ne $expectedLanguage -or $script:WindowActions.minimize -ne 'compact' -or
                $script:WindowActions.showOnLaunch -or $script:WindowActions.trayMode -ne 'monitor') { throw 'Window preferences changed unexpectedly' }
            if ($saved -ne $expected -or (Test-BarkDeviceUrl $reloaded.barkUrl) -ne $expected) { throw 'Incorrect setup state' }
            if ($expected -and $reloaded.barkUrl -cne 'https://api.day.app/test-fixture/') { throw 'Wrong URL saved' }
            if ($reloaded.dashboardPort -ne 9234 -or (Get-CodexBarkConfig).defaultSound -ne 'silence') { throw 'Other settings changed' }
            "PASS $script:UiLanguage $action and reload"
        }
    }
    # Click the preferences button and drive its actual modal dialog against the fixture.
    . ([scriptblock]::Create([regex]::Match($source, '(?s)\$controls = @\{.*?\r?\n\}').Value))
    . ([scriptblock]::Create([regex]::Match($source, '(?m)^\$controls.SetupGuideButton.Add_Click.*$').Value))
    Sync-WindowChoices
    Apply-UiLanguage
    $controls.Pages.SelectedItem = $controls.SettingsPage
    $controls.BarkUrlTextBox.Text = $reloaded.barkUrl
    $controls.DashboardPortTextBox.Text = '9123'
    $window.WindowStartupLocation = 'Manual'
    $window.Left = -22000
    $window.Top = -22000
    $window.ShowInTaskbar = $false
    $window.ShowActivated = $false
    $window.Show()
    foreach ($mode in 'cancel','save','cancel') {
        $before = $script:UiLanguage
        $previousUrl = $controls.BarkUrlTextBox.Text
        $button = $controls.SetupGuideButton
        if (-not $button.ToolTip -or $button.ToolTip -ne (Get-LocalizedText 'SetupGuideHint')) { throw 'Missing guide tooltip' }
        $script:opened = $false
        $null = $window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{
            $modal = $window.OwnedWindows[0]
            try {
                $script:opened = $true
                $field = $modal.FindName('DeviceUrl')
                if ($field.Text -ne $previousUrl -or $modal.FindName('Instructions').Items.Count -ne 4) { throw 'Incorrect replay' }
                $modal.FindName('SetupLanguage').SelectedValue = if ($before -eq 'zh-CN') { 'en-US' } else { 'zh-CN' }
                $field.Text = 'https://api.day.app/new-fixture/'
                $confirm = $modal.FindName('Save')
                if ($confirm.Content -ne (Get-LocalizedText 'SetupGuideSave') -or
                    -not $modal.FindName('Instructions').Items[3].Text.Contains($confirm.Content)) { throw 'Wrong replay actions' }
                if ($mode -eq 'save') {
                    $confirm.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                }
            }
            catch { $script:failure = $_ }
            finally { if ($modal.IsVisible) { $modal.Close() } }
        })
        $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ($script:failure) { throw $script:failure }
        if (-not $script:opened -or $script:GuideOpen) { throw 'Guide did not open and close' }
        $expectedLanguage = if ($mode -eq 'save') { 'en-US' } else { $before }
        $expectedUrl = if ($mode -eq 'save') { 'https://api.day.app/new-fixture/' } else { $previousUrl }
        $reloaded = Get-CodexMonitorAppSettings
        if ($script:UiLanguage -ne $expectedLanguage -or $controls.LanguageChoice.SelectedValue -ne $expectedLanguage -or
            $controls.BarkUrlTextBox.Text -ne $expectedUrl -or $reloaded.barkUrl -ne $expectedUrl -or
            $controls.DashboardPortTextBox.Text -ne '9123' -or $reloaded.dashboardPort -ne 9234) { throw 'Guide settings mismatch' }
        "PASS: replay $mode, language, URL, tooltip and pending port edit"
    }
    $window.Close()
}
finally {
    if ((Split-Path -Parent (Resolve-Path -LiteralPath $fixture).Path) -eq $work) {
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}

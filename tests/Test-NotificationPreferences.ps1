[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$root = Split-Path -Parent $PSScriptRoot
$script:CodexMonitorScriptRoot=$root
. (Join-Path $root 'CodexMonitor.Core.ps1')
$path = Join-Path $root ('work\prefs-' + [guid]::NewGuid().ToString('N') + '.json')
$script:CodexMonitorPaths.BarkConfig=$path
$source=[IO.File]::ReadAllText((Join-Path $root 'CodexMonitorGui.ps1'))
$window=[Windows.Markup.XamlReader]::Parse([regex]::Match($source,'(?s)<Window\s.*?</Window>').Value)
. ([scriptblock]::Create([regex]::Match($source,'(?s)\$controls = @\{.*?\r?\n\}').Value))
$ast=[scriptblock]::Create($source).Ast
foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$false)){
    . ([scriptblock]::Create($fn.Extent.Text))
}
$script:LocaleCache=@{}
$script:UiLanguage='zh-CN'
$example='https://api.day.app/test-fixture'
Write-CodexMonitorJsonFile $path @{barkUrl=$example;defaultSound='silence'}
function Invoke-Button($button) { $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent)) }
try {
    $window.ShowInTaskbar=$false
    $window.ShowActivated=$false
    $window.WindowStartupLocation='Manual'
    $window.Left=-22000
    $window.Top=-22000
    $controls.Pages.SelectedItem=$controls.SettingsPage
    $eye=$window.FindName('BarkEye')
    $mask=$window.FindName('BarkMask')
    $plain=$controls.BarkUrlTextBox
    # Exercise the live startup wiring, including the page and visibility handlers.
    $start=$source.IndexOf('Initialize-SecretField $controls.BarkUrlTextBox')
    $end=$source.IndexOf('$timer = [System.Windows.Threading.DispatcherTimer]::new()', $start)
    . ([scriptblock]::Create($source.Substring($start,$end-$start)))
    $window.Show()
    $plain.Text=$example
    if ($plain.IsVisible -or -not $mask.IsVisible -or $mask.Password -ne $example) {throw 'Unmasked URL'}
    Invoke-Button $eye
    if (-not $plain.IsVisible -or $mask.IsVisible) {throw 'Reveal failed'}
    Invoke-Button $eye
    $mask.Password='https://api.day.app/mock-input'
    if ($plain.Text -ne $mask.Password -or $plain.IsVisible) {throw 'Masked edit failed'}
    Invoke-Button $eye
    $controls.Pages.SelectedItem=$window.FindName('RulesPage')
    if ($plain.Visibility -ne 'Collapsed') { throw 'URL still visible after changing tabs' }
    Set-RuleLanguage
    Initialize-RuleSettings
    $window.UpdateLayout()
    if ($window.FindName('SoundChoice').SelectedItem -ne 'silence') {throw 'Lost custom sound'}
    $window.FindName('QuietEnabled').IsChecked=$true
    $window.FindName('QuietStart').Text='25:10'
    Invoke-Button $window.FindName('SaveRules')
    if ($window.FindName('RulesFeedback').Text -ne (Get-LocalizedText 'TimeInvalid')) {throw 'Accepted invalid time'}
    $window.FindName('QuietStart').Text='22:15'
    $window.FindName('SummaryLength').SelectedValue='320'
    $window.FindName('SoundChoice').SelectedItem='chime'
    $window.FindName('StartupPolicy').SelectedValue='none'
    $window.FindName('ShowDuration').IsChecked=$false
    $script:UiLanguage='en-US'
    Set-RuleLanguage
    Invoke-Button $window.FindName('SaveRules')
    $saved=Get-CodexBarkConfig
    $prefs=Get-NotificationPreferences $saved
    if ($saved.barkUrl -ne $example -or $prefs.ShowDuration -or $prefs.QuietStart -ne '22:15' -or
        $prefs.StartupPolicy -ne 'none' -or $saved.defaultSound -ne 'chime' -or $prefs.SummaryLength -ne 320 -or
        $window.FindName('RulesFeedback').Text -ne (Get-LocalizedText 'RulesSaved')) {throw 'Save mismatch'}
    'PASS: link masking, reveal, edit, quiet time validation, sound, length, startup rule, language switch and persistence'
} finally {
    $window.Close()
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
}

[CmdletBinding()]
param(
    [Nullable[int]]$Port,
    [int]$RefreshSeconds = 5,
    [switch]$CheckOnly,
    [switch]$StartInTray
)

$ErrorActionPreference = "Stop"

$script:CodexMonitorScriptRoot = if ($PSScriptRoot) { $PSScriptRoot } elseif ($ScriptRoot) { $ScriptRoot } else { (Get-Location).Path }

. (Join-Path $script:CodexMonitorScriptRoot "CodexMonitor.Core.ps1")

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction Stop
Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class CodexMonitorShellInterop {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  public static extern uint RegisterWindowMessage(string lpString);
  [DllImport("user32.dll")]
  private static extern bool PostMessage(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam);
  public static System.Threading.RegisteredWaitHandle Watch(System.Threading.WaitHandle signal, IntPtr hwnd, uint message) {
    return System.Threading.ThreadPool.RegisterWaitForSingleObject(signal,
      delegate(object state, bool timedOut) { PostMessage(hwnd, message, IntPtr.Zero, IntPtr.Zero); },
      null, System.Threading.Timeout.Infinite, false);
  }
}
'@ -ErrorAction Stop

$xaml = @'
<Window
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="Codex Monitor"
    Width="1140"
    Height="840"
    MinWidth="860"
    MinHeight="640"
    WindowStartupLocation="CenterScreen"
    Background="#FFF5F6F8"
    AllowsTransparency="False"
    UseLayoutRounding="True"
    SnapsToDevicePixels="True"
    TextOptions.TextFormattingMode="Display"
    TextOptions.TextRenderingMode="ClearType"
    TextOptions.TextHintingMode="Fixed">
    <Window.Resources>
        <sys:Double xmlns:sys="clr-namespace:System;assembly=mscorlib" x:Key="ActivityRowHeight">34</sys:Double>
        <Style x:Key="ActivityCell" TargetType="TextBlock">
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Foreground" Value="#273C52"/>
            <Setter Property="TextWrapping" Value="NoWrap"/>
            <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
            <Setter Property="Margin" Value="0,0,10,0"/>
        </Style>
        <LinearGradientBrush x:Key="WindowBackgroundBrush" StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#FFF9FBFD" Offset="0" />
            <GradientStop Color="#FFF5F6F8" Offset="0.5" />
            <GradientStop Color="#FFF2F5F9" Offset="1" />
        </LinearGradientBrush>

        <Style x:Key="IdleScrollBar" TargetType="ScrollBar">
            <Setter Property="Opacity" Value="0"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter Property="Opacity" Value="1"/></Trigger>
                <Trigger Property="IsMouseCaptureWithin" Value="True"><Setter Property="Opacity" Value="1"/></Trigger>
            </Style.Triggers>
        </Style>
        <Style TargetType="TabItem">
            <Setter Property="Foreground" Value="#FF465C68"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabItem">
                        <!-- Keep the corners and spacing inside the clickable surface. -->
                        <Grid Background="Transparent">
                            <Border Name="TabSurface" Margin="3,0" CornerRadius="8" Padding="{TemplateBinding Padding}"
                                    IsHitTestVisible="False">
                                <ContentPresenter ContentSource="Header" RecognizesAccessKey="True"/>
                            </Border>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="TabSurface" Property="Background" Value="#FFE4EBEA"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="TabSurface" Property="Background" Value="#FF103D39"/>
                                <Setter Property="Foreground" Value="White"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="GlassCardStyle" TargetType="Border">
            <Setter Property="Background" Value="#F8FFFFFF" />
            <Setter Property="BorderBrush" Value="#D3DDE6EC" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="22" />
            <Setter Property="SnapsToDevicePixels" Value="True" />
        </Style>

        <Style x:Key="ToolbarChipStyle" TargetType="Border">
            <Setter Property="Padding" Value="12,6" />
            <Setter Property="Background" Value="#FCFFFFFF" />
            <Setter Property="BorderBrush" Value="#D5DEE6EC" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="13" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FFCAD6DF" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="ToolbarMenuStyle" TargetType="Menu">
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="BorderThickness" Value="0" />
            <Setter Property="Padding" Value="0" />
            <Setter Property="VerticalAlignment" Value="Center" />
        </Style>

        <Style x:Key="ToolbarMenuItemStyle" TargetType="MenuItem">
            <Setter Property="Foreground" Value="#FF314254" />
            <Setter Property="FontSize" Value="12" />
            <Setter Property="FontWeight" Value="SemiBold" />
            <Setter Property="Padding" Value="10,5" />
            <Setter Property="Margin" Value="0,0,6,0" />
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="BorderBrush" Value="Transparent" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="MenuItem">
                        <Grid SnapsToDevicePixels="True">
                            <Border
                                Name="Chrome"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="9"
                                Padding="{TemplateBinding Padding}"
                                RenderTransformOrigin="0.5,0.5">
                                <Border.RenderTransform>
                                    <TranslateTransform Y="0" />
                                </Border.RenderTransform>
                                <ContentPresenter
                                    ContentSource="Header"
                                    RecognizesAccessKey="True"
                                    HorizontalAlignment="Center"
                                    VerticalAlignment="Center" />
                            </Border>

                            <Popup
                                x:Name="PART_Popup"
                                AllowsTransparency="True"
                                Focusable="False"
                                IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}"
                                Placement="Bottom"
                                PopupAnimation="Fade">
                                <Border
                                    Margin="0,8,0,0"
                                    Padding="6"
                                    Background="#FFFCFDFE"
                                    BorderBrush="#FFD8E1E9"
                                    BorderThickness="1"
                                    CornerRadius="12">
                                    <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Cycle" />
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="Chrome" Property="Background" Value="#FFF7FAFC" />
                                <Setter TargetName="Chrome" Property="BorderBrush" Value="#FFD4DEE7" />
                            </Trigger>
                            <Trigger Property="IsSubmenuOpen" Value="True">
                                <Setter TargetName="Chrome" Property="Background" Value="#FFF7FAFC" />
                                <Setter TargetName="Chrome" Property="BorderBrush" Value="#FFD4DEE7" />
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Chrome" Property="Opacity" Value="0.42" />
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SectionPanelStyle" TargetType="Border" BasedOn="{StaticResource GlassCardStyle}">
            <Setter Property="Padding" Value="20" />
            <Setter Property="CornerRadius" Value="22" />
        </Style>

        <Style x:Key="InfoCardStyle" TargetType="Border" BasedOn="{StaticResource GlassCardStyle}">
            <Setter Property="Padding" Value="14" />
            <Setter Property="Background" Value="#FCFFFFFF" />
            <Setter Property="BorderBrush" Value="#FFD7E1E8" />
            <Setter Property="CornerRadius" Value="16" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FFCAD6DF" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="PanelLabelStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF66778A" />
            <Setter Property="FontSize" Value="11" />
            <Setter Property="FontWeight" Value="SemiBold" />
            <Setter Property="TextOptions.TextFormattingMode" Value="Display" />
        </Style>

        <Style x:Key="PanelSubtextStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF495A6C" />
            <Setter Property="FontSize" Value="12" />
            <Setter Property="TextWrapping" Value="Wrap" />
        </Style>

        <Style x:Key="SectionTitleStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF111827" />
            <Setter Property="FontSize" Value="17" />
            <Setter Property="FontWeight" Value="SemiBold" />
        </Style>

        <Style x:Key="SectionDescriptionStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF607084" />
            <Setter Property="FontSize" Value="11.5" />
            <Setter Property="TextWrapping" Value="Wrap" />
        </Style>

        <Style x:Key="BaseActionButtonStyle" TargetType="Button">
            <Setter Property="FontSize" Value="13" />
            <Setter Property="FontWeight" Value="SemiBold" />
            <Setter Property="Padding" Value="14,10" />
            <Setter Property="Margin" Value="0,0,0,8" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="Cursor" Value="Hand" />
            <Setter Property="SnapsToDevicePixels" Value="True" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border
                            Name="Chrome"
                            Background="{TemplateBinding Background}"
                            BorderBrush="{TemplateBinding BorderBrush}"
                            BorderThickness="{TemplateBinding BorderThickness}"
                            CornerRadius="12"
                            SnapsToDevicePixels="True">
                            <Grid>
                                <Border
                                    Name="InnerStroke"
                                    Margin="1"
                                    BorderBrush="#14FFFFFF"
                                    BorderThickness="1"
                                    CornerRadius="11"
                                    IsHitTestVisible="False" />
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}" />
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="InnerStroke" Property="BorderBrush" Value="#1FFFFFFF" />
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Chrome" Property="Opacity" Value="0.96" />
                                <Setter TargetName="InnerStroke" Property="BorderBrush" Value="#10FFFFFF" />
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Chrome" Property="Opacity" Value="0.42" />
                                <Setter TargetName="InnerStroke" Property="Opacity" Value="0.2" />
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PrimaryActionButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
            <Setter Property="Background" Value="#FF0A84FF" />
            <Setter Property="Foreground" Value="White" />
            <Setter Property="BorderBrush" Value="#1E0A84FF" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FF2490FF" />
                    <Setter Property="BorderBrush" Value="#332490FF" />
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter Property="Background" Value="#FF0077E6" />
                    <Setter Property="BorderBrush" Value="#330077E6" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SecondaryActionButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
            <Setter Property="Background" Value="#FFFBFCFD" />
            <Setter Property="Foreground" Value="#FF1F2937" />
            <Setter Property="BorderBrush" Value="#FFD6E0E8" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FFC9D5DE" />
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter Property="Background" Value="#FFF4F8FB" />
                    <Setter Property="BorderBrush" Value="#FFC1CED8" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SubtleActionButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
            <Setter Property="Background" Value="#FFF8FAFC" />
            <Setter Property="Foreground" Value="#FF445567" />
            <Setter Property="BorderBrush" Value="#FFD6E0E8" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFCFDFE" />
                    <Setter Property="BorderBrush" Value="#FFCCD7E0" />
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter Property="Background" Value="#FFF2F6FA" />
                    <Setter Property="BorderBrush" Value="#FFC7D2DC" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="MetaBadgeBorderStyle" TargetType="Border">
            <Setter Property="Padding" Value="10,5" />
            <Setter Property="Background" Value="#FFFAFCFD" />
            <Setter Property="BorderBrush" Value="#FFD3DDE6" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="999" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FFC9D5DE" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SurfaceLogContainerStyle" TargetType="Border" BasedOn="{StaticResource GlassCardStyle}">
            <Setter Property="Padding" Value="0" />
            <Setter Property="Background" Value="#FFFFFFFF" />
            <Setter Property="BorderBrush" Value="#FFD7E0E8" />
            <Setter Property="CornerRadius" Value="16" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="BorderBrush" Value="#FFCCD8E1" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SurfaceLogTextBoxStyle" TargetType="TextBox">
            <Setter Property="FontFamily" Value="Consolas" />
            <Setter Property="FontSize" Value="13" />
            <Setter Property="Background" Value="Transparent" />
            <Setter Property="Foreground" Value="#FF1F2937" />
            <Setter Property="BorderThickness" Value="0" />
            <Setter Property="Padding" Value="14,0,14,14" />
            <Setter Property="IsReadOnly" Value="True" />
            <Setter Property="AcceptsReturn" Value="True" />
            <Setter Property="VerticalScrollBarVisibility" Value="Auto" />
            <Setter Property="SnapsToDevicePixels" Value="True" />
            <Setter Property="TextOptions.TextFormattingMode" Value="Display" />
            <Setter Property="TextOptions.TextRenderingMode" Value="ClearType" />
            <Setter Property="TextOptions.TextHintingMode" Value="Fixed" />
        </Style>

        <Style x:Key="SurfaceLogCaptionStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FF66778A" />
            <Setter Property="FontSize" Value="11" />
            <Setter Property="FontWeight" Value="SemiBold" />
            <Setter Property="Margin" Value="14,12,14,8" />
        </Style>

        <Style x:Key="PreferenceValueBorderStyle" TargetType="Border">
            <Setter Property="Background" Value="#FFFFFFFF" />
            <Setter Property="BorderBrush" Value="#FFD6E0E8" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="10" />
            <Setter Property="Padding" Value="10,8" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFCFDFE" />
                    <Setter Property="BorderBrush" Value="#FFCDD8E1" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="InlineFeedbackBorderStyle" TargetType="Border">
            <Setter Property="Background" Value="#FFF7FAFC" />
            <Setter Property="BorderBrush" Value="#FFD7E0E8" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="CornerRadius" Value="10" />
            <Setter Property="Padding" Value="10,8" />
        </Style>

        <Style x:Key="MiniActionButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
            <Setter Property="FontSize" Value="11.5" />
            <Setter Property="FontWeight" Value="SemiBold" />
            <Setter Property="Padding" Value="10,6" />
            <Setter Property="Margin" Value="0,0,0,0" />
            <Setter Property="Background" Value="#FFFBFCFD" />
            <Setter Property="Foreground" Value="#FF445567" />
            <Setter Property="BorderBrush" Value="#FFD6E0E8" />
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FFC9D5DE" />
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter Property="Background" Value="#FFF4F8FB" />
                    <Setter Property="BorderBrush" Value="#FFC1CED8" />
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="ChoiceLabel" TargetType="Label">
            <Setter Property="Padding" Value="0"/>
            <Setter Property="Margin" Value="0,9,0,4"/>
            <Setter Property="Foreground" Value="#66778A"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
        </Style>
        <Style x:Key="ChoiceItem" TargetType="ComboBoxItem">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="Row" Background="Transparent" CornerRadius="6" Padding="9,7" Margin="0,1">
                            <DockPanel>
                                <Path x:Name="Check" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="8,0,0,0"
                                      Data="M0,5 L3.5,8.5 10,1" Stroke="#137769" StrokeThickness="1.6" Visibility="Hidden"/>
                                <ContentPresenter VerticalAlignment="Center"/>
                            </DockPanel>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="Row" Property="Background" Value="#F0F5F8"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="Row" Property="Background" Value="#E8F5F1"/>
                                <Setter TargetName="Check" Property="Visibility" Value="Visible"/>
                                <Setter Property="Foreground" Value="#103D39"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="PreferenceChoice" TargetType="ComboBox">
            <Setter Property="MinHeight" Value="34"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Foreground" Value="#1F2937"/>
            <Setter Property="ItemContainerStyle" Value="{StaticResource ChoiceItem}"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <Border x:Name="Field" Background="White" BorderBrush="#D6E0E8" BorderThickness="1" CornerRadius="9">
                                <DockPanel Margin="12,6">
                                    <Path x:Name="Chevron" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="10,0,1,0"
                                          Data="M0,0 L4,4 8,0" Stroke="#607084" StrokeThickness="1.5" StrokeLineJoin="Round"
                                          StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                                    <ContentPresenter VerticalAlignment="Center" Content="{TemplateBinding SelectionBoxItem}"
                                                      ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
                                </DockPanel>
                            </Border>
                            <ToggleButton Focusable="False" ClickMode="Press" Cursor="Hand"
                                          IsChecked="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton"><Border Background="Transparent"/></ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <Popup x:Name="PART_Popup" Placement="Bottom" VerticalOffset="3" AllowsTransparency="True"
                                   IsOpen="{TemplateBinding IsDropDownOpen}" Focusable="False" PopupAnimation="None">
                                <Border Width="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                                        MaxHeight="{TemplateBinding MaxDropDownHeight}" Background="White"
                                        BorderBrush="#C9D8E1" BorderThickness="1" CornerRadius="10" Padding="4">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                                        <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Field" Property="BorderBrush" Value="#9FB9C5"/>
                                <Setter TargetName="Field" Property="Background" Value="#FAFCFD"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocusWithin" Value="True">
                                <Setter TargetName="Field" Property="BorderBrush" Value="#33887E"/>
                            </Trigger>
                            <Trigger Property="IsDropDownOpen" Value="True">
                                <Setter TargetName="Field" Property="BorderBrush" Value="#33887E"/>
                                <Setter TargetName="Chevron" Property="Data" Value="M0,4 L4,0 8,4"/>
                                <Setter TargetName="Chevron" Property="Stroke" Value="#137769"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Field" Property="Opacity" Value="0.5"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="PreferenceTextBoxStyle" TargetType="TextBox">
            <Setter Property="FontSize" Value="12.5" />
            <Setter Property="Padding" Value="10,8" />
            <Setter Property="Background" Value="#FFFFFFFF" />
            <Setter Property="Foreground" Value="#FF1F2937" />
            <Setter Property="BorderBrush" Value="#FFD6E0E8" />
            <Setter Property="BorderThickness" Value="1" />
            <Setter Property="TextWrapping" Value="NoWrap" />
            <Setter Property="CaretBrush" Value="#FF0A84FF" />
            <Setter Property="SelectionBrush" Value="#332490FF" />
            <Setter Property="SelectionOpacity" Value="1" />
            <Setter Property="SnapsToDevicePixels" Value="True" />
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border
                            Name="Chrome"
                            Background="{TemplateBinding Background}"
                            BorderBrush="{TemplateBinding BorderBrush}"
                            BorderThickness="{TemplateBinding BorderThickness}"
                            CornerRadius="10"
                            SnapsToDevicePixels="True">
                            <ScrollViewer
                                x:Name="PART_ContentHost"
                                Margin="{TemplateBinding Padding}" />
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Chrome" Property="Opacity" Value="0.5" />
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#FFFCFDFE" />
                    <Setter Property="BorderBrush" Value="#FFCCD8E1" />
                </Trigger>
                <Trigger Property="IsKeyboardFocused" Value="True">
                    <Setter Property="Background" Value="#FFFFFFFF" />
                    <Setter Property="BorderBrush" Value="#FF7CB5F5" />
                </Trigger>
            </Style.Triggers>
        </Style>
    </Window.Resources>
    <Grid Background="{Binding Background, RelativeSource={RelativeSource AncestorType=Window}}">
    <DockPanel Name="FullView" Margin="16" LastChildFill="True">
        <Border DockPanel.Dock="Top" Margin="0,0,0,12" Padding="14,10" Background="#F8FFFFFF" BorderBrush="#D2DCE5EB" BorderThickness="1" CornerRadius="16">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*" />
                    <ColumnDefinition Width="Auto" />
                    <ColumnDefinition Width="Auto" />
                </Grid.ColumnDefinitions>

                <StackPanel VerticalAlignment="Center">
                    <TextBlock TextTrimming="CharacterEllipsis" Text="Codex Monitor   ·   v0.3.0" Foreground="#FF14202B" FontSize="14" FontWeight="SemiBold" />
                    <TextBlock Name="ToolbarSubtitleTextBlock" TextTrimming="CharacterEllipsis" Text="Monitor, dashboard, and push status" Foreground="#FF66778A" FontSize="11" Margin="0,2,0,0" />
                </StackPanel>

                <Menu Grid.Column="1" Margin="10,0,10,0" Style="{StaticResource ToolbarMenuStyle}">
                    <MenuItem Name="AppMenuItem" Header="App" Style="{StaticResource ToolbarMenuItemStyle}">
                        <MenuItem Name="MenuTrayItem" Header="Hide to tray" />
                        <Separator />
                        <MenuItem Name="MenuExitItem" Header="Exit" />
                    </MenuItem>
                </Menu>

                <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Style="{StaticResource ToolbarChipStyle}" Margin="0,0,10,0">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Grid Width="14" Height="14">
                                <Ellipse Name="HeaderStatusHaloEllipse" Fill="#229CA3AF" />
                                <Ellipse Name="HeaderStatusEllipse" Width="8" Height="8" Fill="#FF9CA3AF" />
                            </Grid>
                            <TextBlock Name="HeaderStatusTextBlock" Margin="8,0,0,0" Foreground="#FF1F2937" FontSize="12" FontWeight="SemiBold" Text="Checking..." />
                        </StackPanel>
                    </Border>
                    <Border Name="RefreshHealthBorder" MinWidth="110" Style="{StaticResource ToolbarChipStyle}" Margin="0,0,10,0">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Grid Width="12" Height="12">
                                <Ellipse Name="RefreshHealthHaloEllipse" Fill="#229CA3AF" />
                                <Ellipse Name="RefreshHealthEllipse" Width="7" Height="7" Fill="#FF9CA3AF" />
                            </Grid>
                            <TextBlock Name="RefreshHealthTextBlock" Margin="8,0,0,0" Foreground="#FF526273" FontSize="11.5" FontWeight="SemiBold" Text="Refresh Healthy" />
                        </StackPanel>
                    </Border>
                    <Border Style="{StaticResource ToolbarChipStyle}">
                        <TextBlock Name="DashboardUrlTextBlock" Foreground="#FF37506A" FontSize="12" FontWeight="SemiBold" />
                    </Border>
                </StackPanel>
            </Grid>
        </Border>

        <Border DockPanel.Dock="Bottom" Margin="0,12,0,0" Padding="14,10" Background="#F8FFFFFF" BorderBrush="#D2DCE5EB" BorderThickness="1" CornerRadius="14">
            <TextBlock Name="StatusBarTextBlock" Foreground="#FF425263" FontSize="13" Text="Ready." />
        </Border>

        <TabControl Name="Pages" Background="Transparent" BorderThickness="0" Padding="0,8,0,0">
          <TabControl.Template>
                <ControlTemplate TargetType="TabControl">
                    <DockPanel>
                        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" IsItemsHost="True" Margin="0,0,0,8" KeyboardNavigation.TabNavigation="Once"/>
                        <ContentPresenter x:Name="PART_SelectedContentHost" ContentSource="SelectedContent"/>
                    </DockPanel>
                </ControlTemplate>
            </TabControl.Template>
          <TabItem Name="OverviewPage" Padding="16,6" Header="Overview">
        <ScrollViewer Name="OverviewScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" VerticalContentAlignment="Stretch">
            <Grid>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                <Border Padding="16,14" Style="{StaticResource GlassCardStyle}" CornerRadius="20">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="1" />
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="1" />
                            <ColumnDefinition Width="*" />
                            <ColumnDefinition Width="1" />
                            <ColumnDefinition Width="*" />
                        </Grid.ColumnDefinitions>

                        <StackPanel Grid.Column="0">
                            <TextBlock Name="MonitorLabelTextBlock" Text="Monitor" Style="{StaticResource PanelLabelStyle}" />
                            <StackPanel Margin="0,10,0,0" Orientation="Horizontal" VerticalAlignment="Center">
                                <Grid Width="15" Height="15">
                                    <Ellipse Name="MonitorIndicatorHaloEllipse" Fill="#229CA3AF" />
                                    <Ellipse Name="MonitorIndicatorEllipse" Width="9" Height="9" Fill="#FF9CA3AF" />
                                </Grid>
                                <TextBlock Name="MonitorStatusTextBlock" Margin="10,0,0,0" Foreground="#FF0F172A" FontSize="22" FontWeight="SemiBold" />
                            </StackPanel>
                            <TextBlock Name="MonitorPidTextBlock" Margin="0,8,0,0" Style="{StaticResource PanelSubtextStyle}" />
                        </StackPanel>

                        <Border Grid.Column="1" Width="1" Margin="14,2" Background="#180F172A" />

                        <StackPanel Grid.Column="6" Margin="18,0,0,0">
                            <TextBlock Name="DashboardLabelTextBlock" Text="Dashboard" Style="{StaticResource PanelLabelStyle}" />
                            <StackPanel Margin="0,10,0,0" Orientation="Horizontal" VerticalAlignment="Center">
                                <Grid Width="15" Height="15">
                                    <Ellipse Name="DashboardIndicatorHaloEllipse" Fill="#229CA3AF" />
                                    <Ellipse Name="DashboardIndicatorEllipse" Width="9" Height="9" Fill="#FF9CA3AF" />
                                </Grid>
                                <TextBlock Name="DashboardStatusTextBlock" Margin="10,0,0,0" Foreground="#FF0F172A" FontSize="22" FontWeight="SemiBold" />
                            </StackPanel>
                            <TextBlock Name="DashboardPidTextBlock" Margin="0,8,0,0" Style="{StaticResource PanelSubtextStyle}" />
                        </StackPanel>

                        <Border Grid.Column="3" Width="1" Margin="14,2" Background="#180F172A" />

                        <StackPanel Grid.Column="2" Margin="18,0,0,0">
                            <TextBlock Name="CompletedTodayLabelTextBlock" Text="Completed Today" Style="{StaticResource PanelLabelStyle}" />
                            <TextBlock Name="CompletedCountTextBlock" Margin="0,10,0,0" Foreground="#FF0F172A" FontSize="24" FontWeight="SemiBold" />
                            <TextBlock Name="LastTurnTextBlock" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" Margin="0,8,0,0" Style="{StaticResource PanelSubtextStyle}" />
                        </StackPanel>

                        <Border Grid.Column="5" Width="1" Margin="14,2" Background="#180F172A" />

                        <StackPanel Grid.Column="4" Margin="18,0,0,0">
                            <TextBlock Name="NotificationsStatLabelTextBlock" Text="Notifications" Style="{StaticResource PanelLabelStyle}" />
                            <TextBlock Name="NotifiedCountTextBlock" Margin="0,10,0,0" Foreground="#FF0F172A" FontSize="24" FontWeight="SemiBold" />
                            <TextBlock Name="GeneratedAtTextBlock" FontSize="11.5" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}" Margin="0,8,0,0" Style="{StaticResource PanelSubtextStyle}" />
                        </StackPanel>
                    </Grid>
                </Border>

                <Grid Grid.Row="1" Name="MainContentGrid" Margin="0,8,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="228" />
                        <ColumnDefinition Width="14" />
                        <ColumnDefinition Width="*" />
                    </Grid.ColumnDefinitions>
                    <Border Name="ActionsPanelBorder" Grid.Column="0" Padding="17" Style="{StaticResource SectionPanelStyle}">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="4*" MinHeight="148" MaxHeight="208"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="3*" MinHeight="111" MaxHeight="156"/>
                                <RowDefinition Height="0.14*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <TextBlock Name="PreferencesTitleTextBlock" Margin="0,0,0,12" Text="Service controls" Style="{StaticResource SectionTitleStyle}" />
                            <TextBlock Grid.Row="1" Name="ServicesLabelTextBlock" Text="Services" Style="{StaticResource PanelLabelStyle}" Margin="0,0,0,4" />
                            <UniformGrid Grid.Row="2" Columns="1">
                                <Button Name="StartButton" Padding="8,4" Margin="0,4" Style="{StaticResource PrimaryActionButtonStyle}" Content="Enable monitor" />
                                <Button Name="StartDashboardButton" Padding="8,4" Margin="0,4" Style="{StaticResource SecondaryActionButtonStyle}" Content="Enable web dashboard" />
                                <Button Name="StopButton" Padding="8,4" Margin="0,4" Style="{StaticResource SecondaryActionButtonStyle}" Content="Stop services" />
                                <Button Name="RestartButton" Padding="8,4" Margin="0,4" Style="{StaticResource SecondaryActionButtonStyle}" Content="Restart Services" />
                            </UniformGrid>
                            <TextBlock Grid.Row="3" Name="UtilitiesLabelTextBlock" Text="Utilities" Style="{StaticResource PanelLabelStyle}" Margin="0,10,0,4" />
                            <UniformGrid Grid.Row="4" Columns="1">
                                <Button Name="OpenButton" Padding="8,4" Margin="0,4" Style="{StaticResource SecondaryActionButtonStyle}" Content="Open Dashboard" />
                                <Button Name="TestButton" Padding="8,4" Margin="0,4" Style="{StaticResource SecondaryActionButtonStyle}" Content="Send Test Notification" />
                                <Button Name="RefreshButton" Padding="8,4" Margin="0,4" Style="{StaticResource SubtleActionButtonStyle}" Content="Refresh Now" />
                            </UniformGrid>
                            <Border Grid.Row="6" Padding="0,10,0,0" Margin="0,10,0,0" BorderThickness="0,1,0,0" BorderBrush="#E4EAF0">
                                <TextBlock Name="ActionNotesTextBlock" Style="{StaticResource PanelSubtextStyle}" TextWrapping="Wrap" />
                            </Border>
                        </Grid>
                    </Border>

                    <Border Name="DetailsPanelBorder" Grid.Column="2" Padding="17" Style="{StaticResource SectionPanelStyle}">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="*" MinHeight="164" />
                                <RowDefinition Height="18" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                                <RowDefinition Height="Auto" />
                            </Grid.RowDefinitions>

                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*" />
                                    <ColumnDefinition Width="Auto" />
                                </Grid.ColumnDefinitions>
                                <StackPanel>
                                    <TextBlock Name="ActivityTitleTextBlock" Text="Activity" Style="{StaticResource SectionTitleStyle}" />
                                    <TextBlock Name="ActivityDescriptionTextBlock" Margin="0,4,0,0" Text="Live session output and delivery state." Style="{StaticResource SectionDescriptionStyle}" />
                                </StackPanel>
                                <Border Grid.Column="1" Name="MetaBadgeBorder" Style="{StaticResource MetaBadgeBorderStyle}" VerticalAlignment="Top">
                                    <TextBlock Name="MetaBadgeTextBlock" Foreground="#FF475569" FontSize="11" FontWeight="SemiBold" Text="Idle" />
                                </Border>
                            </Grid>

                            <Expander Grid.Row="1" Name="ConnectionDetails" Margin="0,8,0,10" Header="Connection details">
                                <TextBlock Name="MetaTextBlock" Margin="18,6,0,2" Foreground="#FF536375" FontSize="12" TextWrapping="Wrap" />
                            </Expander>
                            <Border Grid.Row="2" Style="{StaticResource SurfaceLogContainerStyle}">
                                <DockPanel LastChildFill="True">
                                    <Grid DockPanel.Dock="Top" Margin="14,12,14,8">
                                        <Grid.ColumnDefinitions>
                                            <ColumnDefinition Width="*" />
                                            <ColumnDefinition Width="Auto" />
                                        </Grid.ColumnDefinitions>
                                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                                            <TextBlock Name="RecentLogTitleTextBlock" FontSize="13" Foreground="#1C3145" FontWeight="SemiBold"/>
                                            <TextBlock Name="LogSummaryTextBlock" Margin="9,0,0,0" VerticalAlignment="Center" FontSize="11.5" Foreground="#687D90"/>
                                        </StackPanel>
                                        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
                                            <Button Name="ClearRebuildButton" Style="{StaticResource MiniActionButtonStyle}" Margin="0,0,8,0" Content="Clear + Rebuild" />
                                            <Button Name="CopyLogButton" Style="{StaticResource MiniActionButtonStyle}" Margin="0,0,8,0" Content="Copy Log" />
                                            <Button Name="OpenLogButton" Style="{StaticResource MiniActionButtonStyle}" Content="Open File" />
                                        </StackPanel>
                                    </Grid>
                                    <Border DockPanel.Dock="Top" Margin="10,0,10,0" Background="#F2F6F9" CornerRadius="6">
                                        <Grid Margin="8,7,18,7">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="162"/>
                                                <ColumnDefinition Width="128"/>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="82"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Name="ActivityTimeHeader" Style="{StaticResource PanelLabelStyle}"/>
                                            <TextBlock Grid.Column="1" Name="ActivityEventHeader" Style="{StaticResource PanelLabelStyle}"/>
                                            <TextBlock Grid.Column="2" Name="ActivityDetailHeader" Style="{StaticResource PanelLabelStyle}"/>
                                            <TextBlock Grid.Column="3" Name="ActivityResultHeader" Style="{StaticResource PanelLabelStyle}" HorizontalAlignment="Right"/>
                                        </Grid>
                                    </Border>
                                    <Canvas Name="LogViewport" ClipToBounds="True" Margin="10,0,0,4">
                                        <ScrollViewer Name="ActivityScroll" Width="{Binding ActualWidth, ElementName=LogViewport}"
                                                      Height="{Binding ActualHeight, ElementName=LogViewport}"
                                                      VerticalScrollBarVisibility="Visible" HorizontalScrollBarVisibility="Disabled">
                                            <ItemsControl Name="ActivityRows" HorizontalContentAlignment="Stretch">
                                                <ItemsControl.ItemTemplate>
                                                    <DataTemplate>
                                                        <Border Height="{StaticResource ActivityRowHeight}" BorderThickness="0,0,0,1"
                                                                BorderBrush="#EDF1F5" Padding="8,0,11,0" ToolTip="{Binding Original}">
                                                            <Border.Style>
                                                                <Style TargetType="Border">
                                                                    <Setter Property="Background" Value="White"/>
                                                                    <Style.Triggers>
                                                                        <Trigger Property="IsMouseOver" Value="True">
                                                                            <Setter Property="Background" Value="#F6FAFA"/>
                                                                        </Trigger>
                                                                    </Style.Triggers>
                                                                </Style>
                                                            </Border.Style>
                                                            <Grid>
                                                                <Grid.ColumnDefinitions>
                                                                    <ColumnDefinition Width="162"/>
                                                                    <ColumnDefinition Width="128"/>
                                                                    <ColumnDefinition Width="*"/>
                                                                    <ColumnDefinition Width="82"/>
                                                                </Grid.ColumnDefinitions>
                                                                <TextBlock Text="{Binding Time}" Style="{StaticResource ActivityCell}" Foreground="#52687C" Typography.NumeralAlignment="Tabular"/>
                                                                <TextBlock Grid.Column="1" Text="{Binding Event}" Style="{StaticResource ActivityCell}" FontWeight="SemiBold"/>
                                                                <TextBlock Grid.Column="2" Text="{Binding Detail}" FontFamily="Consolas, Microsoft YaHei UI" Foreground="#51657A" Style="{StaticResource ActivityCell}"/>
                                                                <StackPanel Grid.Column="3" Orientation="Horizontal" HorizontalAlignment="Right">
                                                                    <Ellipse Width="6" Height="6" Fill="{Binding Color}" Margin="0,0,7,0"/>
                                                                    <TextBlock Text="{Binding Result}" Foreground="{Binding Color}" FontWeight="SemiBold" Style="{StaticResource ActivityCell}" Margin="0"/>
                                                                </StackPanel>
                                                            </Grid>
                                                        </Border>
                                                    </DataTemplate>
                                                </ItemsControl.ItemTemplate>
                                            </ItemsControl>
                                        </ScrollViewer>
                                        <TextBlock Name="ActivityEmpty" Width="{Binding ActualWidth, ElementName=LogViewport}" TextAlignment="Center"
                                                   Margin="0,16,0,0" Foreground="#677B8D" Visibility="Collapsed"/>
                                    </Canvas>
                                </DockPanel>
                            </Border>

                            <Border Grid.Row="3" Height="1" Background="#180F172A" VerticalAlignment="Center" />
                            <TextBlock Grid.Row="4" Name="SystemNotesTitleTextBlock" Text="System Notes" Foreground="#FF0F172A" FontSize="17" FontWeight="SemiBold" />
                            <Grid Grid.Row="5" Margin="0,6,0,10">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*" />
                                    <ColumnDefinition Width="Auto" />
                                </Grid.ColumnDefinitions>
                                <TextBlock Name="ErrorSummaryTextBlock" Foreground="#FF536375" FontSize="12" TextWrapping="Wrap" Text="No errors yet." />
                                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
                                    <Button Name="CopyNotesButton" Style="{StaticResource MiniActionButtonStyle}" Margin="0,0,8,0" Content="Copy Notes" />
                                    <Button Name="OpenStateButton" Style="{StaticResource MiniActionButtonStyle}" Content="Open State" />
                                </StackPanel>
                            </Grid>
                            <Border Grid.Row="6" MaxHeight="150" Name="ErrorDetailsBorder" Style="{StaticResource SurfaceLogContainerStyle}" Background="#FFFCFDFE" BorderBrush="#FFD8E1E9">
                                <DockPanel LastChildFill="True">
                                    <TextBlock DockPanel.Dock="Top" Name="LatestErrorPayloadTextBlock" Text="Latest Error Payload" Style="{StaticResource SurfaceLogCaptionStyle}" />
                                    <TextBox
                                        Name="ErrorDetailsTextBox"
                                        Style="{StaticResource SurfaceLogTextBoxStyle}"
                                        FontSize="13"
                                        Foreground="#FF516071"
                                        TextWrapping="Wrap"
                                        HorizontalScrollBarVisibility="Disabled"
                                        Text="Everything looks healthy." />
                                </DockPanel>
                            </Border>
                        </Grid>
                    </Border>
                </Grid>
            </Grid>
        </ScrollViewer>
          </TabItem>
          <TabItem Name="SettingsPage" Padding="16,6" Header="Settings">
            <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*" />
                    <ColumnDefinition Width="14" />
                    <ColumnDefinition Width="*" />
                </Grid.ColumnDefinitions>
                <Border Grid.Column="0" VerticalAlignment="Top" Style="{StaticResource InfoCardStyle}">
                    <StackPanel>
                        <TextBlock Name="BehaviorTitleTextBlock" Text="Behavior" Style="{StaticResource SectionTitleStyle}" />
                        <TextBlock Name="BehaviorDescriptionTextBlock" Margin="0,8,0,0" Style="{StaticResource SectionDescriptionStyle}" Text="Tray mode and startup still live in the menu for now, but their live state is summarized here." />

                        <Label Name="MinimizeLabel" Target="{Binding ElementName=MinimizeChoice}" Style="{StaticResource ChoiceLabel}"/>
                        <ComboBox Name="MinimizeChoice" SelectedValuePath="Tag" Style="{StaticResource PreferenceChoice}">
                            <ComboBoxItem Tag="tray"/>
                            <ComboBoxItem Tag="compact"/>
                            <ComboBoxItem Tag="taskbar"/>
                        </ComboBox>
                        <Label Name="CloseLabel" Target="{Binding ElementName=CloseChoice}" Style="{StaticResource ChoiceLabel}"/>
                        <ComboBox Name="CloseChoice" SelectedValuePath="Tag" Style="{StaticResource PreferenceChoice}">
                            <ComboBoxItem Tag="ask"/>
                            <ComboBoxItem Tag="minimize"/>
                            <ComboBoxItem Tag="exit"/>
                        </ComboBox>
                        <CheckBox Name="HideOnLaunch" Margin="0,12,0,0"/>
                        <CheckBox Name="StartupMenuItem" Margin="0,8,0,0"/>
                        <Label Name="TrayModeLabelTextBlock" Target="{Binding ElementName=TrayChoice}" Style="{StaticResource ChoiceLabel}"/>
                        <ComboBox Name="TrayChoice" SelectedValuePath="Tag" Style="{StaticResource PreferenceChoice}">
                            <ComboBoxItem Tag="combined"/><ComboBoxItem Tag="monitor"/><ComboBoxItem Tag="dashboard"/>
                        </ComboBox>
                        <Label Name="LanguageLabel" Target="{Binding ElementName=LanguageChoice}" Style="{StaticResource ChoiceLabel}"/>
                        <ComboBox Name="LanguageChoice" SelectedValuePath="Tag" Style="{StaticResource PreferenceChoice}">
                            <ComboBoxItem Tag="zh-CN" Content="简体中文"/><ComboBoxItem Tag="en-US" Content="English"/>
                        </ComboBox>
                    </StackPanel>
                </Border>
                <Border Grid.Column="2" VerticalAlignment="Top" Style="{StaticResource InfoCardStyle}">
                    <StackPanel>
                        <DockPanel>
                            <Button Name="SetupGuideButton" DockPanel.Dock="Right" Style="{StaticResource MiniActionButtonStyle}"
                                    Foreground="#16665C" ToolTipService.InitialShowDelay="300" ToolTipService.ShowDuration="10000"/>
                            <TextBlock Name="NotificationsTitleTextBlock" Text="Notifications" VerticalAlignment="Center" Style="{StaticResource SectionTitleStyle}" />
                        </DockPanel>
                        <TextBlock Name="NotificationsDescriptionTextBlock" Margin="0,4,0,0" Style="{StaticResource SectionDescriptionStyle}" Text="These values control where delivery goes and which local dashboard port the app uses." />

                        <TextBlock Name="BarkUrlLabelTextBlock" Text="Bark URL" Style="{StaticResource PanelLabelStyle}" Margin="0,14,0,6" />
                        <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="46"/></Grid.ColumnDefinitions>
                            <Border Background="White" BorderBrush="#D6E0E8" BorderThickness="1" CornerRadius="10">
                                <PasswordBox Name="BarkMask" Background="Transparent" BorderThickness="0" Padding="12,8" MinHeight="40"
                                             FontSize="12.5" Foreground="#33475B" VerticalContentAlignment="Center" AutomationProperties.Name="Bark URL"/>
                            </Border>
                            <Button Name="BarkEye" Grid.Column="1" Margin="6,0,0,0" Padding="5,0" Cursor="Hand"
                                    AutomationProperties.Name="{Binding ToolTip, RelativeSource={RelativeSource Self}}">
                                <Path Stroke="#476273" StrokeThickness="1.4" StrokeLineJoin="Round" Data="M1,8 Q10,-5 19,8 Q10,21 1,8 M13,8 A3,3 0 1 1 7,8 A3,3 0 1 1 13,8"/>
                            </Button>
                            <TextBox Visibility="Collapsed" IsUndoEnabled="False" Name="BarkUrlTextBox" Style="{StaticResource PreferenceTextBoxStyle}" />
                            <TextBlock Name="BarkUrlHint" IsHitTestVisible="False" VerticalAlignment="Center"
                                       Margin="23,0" Foreground="#FF77879A" FontSize="12.5" TextTrimming="CharacterEllipsis">
                                <TextBlock.Style>
                                    <Style TargetType="TextBlock">
                                        <Setter Property="Visibility" Value="Collapsed" />
                                        <Style.Triggers>
                                            <DataTrigger Binding="{Binding Text, ElementName=BarkUrlTextBox}" Value="">
                                                <Setter Property="Visibility" Value="Visible" />
                                            </DataTrigger>
                                        </Style.Triggers>
                                    </Style>
                                </TextBlock.Style>
                            </TextBlock>
                        </Grid>

                        <CheckBox Name="DashboardToggle" Margin="0,16,0,0" IsChecked="True" />
                        <TextBlock Name="DashboardPortLabelTextBlock" Text="Dashboard Port" Style="{StaticResource PanelLabelStyle}" Margin="0,12,0,6" />
                        <TextBox
                            Name="DashboardPortTextBox"
                            Style="{StaticResource PreferenceTextBoxStyle}"
                            TextWrapping="NoWrap" />

                        <Button Name="SaveSettingsButton" Margin="0,12,0,0" Style="{StaticResource SecondaryActionButtonStyle}" Content="Save Notification Settings" />

                        <Border Name="SettingsFeedbackBorder" Margin="0,10,0,0" Style="{StaticResource InlineFeedbackBorderStyle}">
                            <TextBlock Name="SettingsFeedbackTextBlock" Foreground="#FF556577" FontSize="12" Text="Changes save into the local config files immediately." TextWrapping="Wrap" />
                        </Border>
                    </StackPanel>
                </Border>
              </Grid>
            </ScrollViewer>
          </TabItem>
          <TabItem Name="RulesPage" Padding="16,6" Header="Notifications">
            <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel>
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <Border Style="{StaticResource InfoCardStyle}">
                    <StackPanel>
                      <TextBlock Name="AlertsTitle" Style="{StaticResource SectionTitleStyle}"/>
                      <CheckBox Name="CompletionEnabled" Margin="0,18,0,0"/>
                      <CheckBox Name="ApprovalEnabled" Margin="0,12,0,0"/>
                      <Label Name="SoundLabel" Target="{Binding ElementName=SoundChoice}" Style="{StaticResource ChoiceLabel}" Margin="0,16,0,5"/>
                      <ComboBox Name="SoundChoice" Style="{StaticResource PreferenceChoice}" MaxDropDownHeight="210"/>
                      <Label Name="BacklogLabel" Target="{Binding ElementName=StartupPolicy}" Style="{StaticResource ChoiceLabel}"/>
                      <ComboBox Name="StartupPolicy" Style="{StaticResource PreferenceChoice}" SelectedValuePath="Tag">
                        <ComboBoxItem Tag="latest"/><ComboBoxItem Tag="none"/>
                      </ComboBox>
                      <Border BorderBrush="#E2E8EF" BorderThickness="0,1,0,0" Padding="0,15,0,0" Margin="0,18,0,0">
                        <StackPanel>
                          <CheckBox Name="QuietEnabled" FontWeight="SemiBold"/>
                          <Grid Margin="0,2,0,0" IsEnabled="{Binding IsChecked, ElementName=QuietEnabled}">
                            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions>
                            <StackPanel>
                              <Label Name="FromLabel" Target="{Binding ElementName=QuietStart}" Style="{StaticResource ChoiceLabel}"/>
                              <TextBox Name="QuietStart" Style="{StaticResource PreferenceTextBoxStyle}" MaxLength="5" Padding="7,4"/>
                            </StackPanel>
                            <StackPanel Grid.Column="2">
                              <Label Name="ToLabel" Target="{Binding ElementName=QuietEnd}" Style="{StaticResource ChoiceLabel}"/>
                              <TextBox Name="QuietEnd" Style="{StaticResource PreferenceTextBoxStyle}" MaxLength="5" Padding="7,4"/>
                            </StackPanel>
                          </Grid>
                          <TextBlock Name="QuietHint" Style="{StaticResource SectionDescriptionStyle}" TextWrapping="Wrap" Margin="0,10,0,0"/>
                        </StackPanel>
                      </Border>
                    </StackPanel>
                  </Border>
                  <Border Grid.Column="2" Style="{StaticResource InfoCardStyle}">
                    <StackPanel>
                      <TextBlock Name="ContentsTitle" Style="{StaticResource SectionTitleStyle}"/>
                      <UniformGrid Columns="2" Rows="2" Margin="0,18,0,0">
                        <CheckBox Name="ShowProject" Margin="0,0,0,12"/>
                        <CheckBox Name="ShowDuration" Margin="0,0,0,12"/>
                        <CheckBox Name="ShowTime" Margin="0,0,0,12"/>
                        <CheckBox Name="ShowSummary" Margin="0,0,0,12"/>
                      </UniformGrid>
                      <StackPanel IsEnabled="{Binding IsChecked, ElementName=ShowSummary}">
                        <Label Name="LengthLabel" Target="{Binding ElementName=SummaryLength}" Style="{StaticResource ChoiceLabel}" Margin="0,4,0,5"/>
                        <ComboBox Name="SummaryLength" Style="{StaticResource PreferenceChoice}" SelectedValuePath="Tag">
                          <ComboBoxItem Tag="80"/><ComboBoxItem Tag="160"/><ComboBoxItem Tag="320"/><ComboBoxItem Tag="500"/>
                        </ComboBox>
                      </StackPanel>
                      <TextBlock Name="PreviewLabel" Style="{StaticResource PanelLabelStyle}" Margin="0,21,0,8"/>
                      <Border Background="#F3F8F7" BorderBrush="#D4E6E2" BorderThickness="1" CornerRadius="12" Padding="15,13">
                        <StackPanel>
                          <TextBlock Name="PreviewTitle" Foreground="#103D39" FontSize="14" FontWeight="SemiBold"/>
                          <TextBlock Name="PreviewTime" Margin="0,6,0,0" FontSize="12" Foreground="#526678" TextWrapping="Wrap"/>
                          <TextBlock Name="PreviewMeta" Margin="0,7,0,0" Foreground="#21594F" TextWrapping="Wrap"/>
                          <TextBlock Name="PreviewBody" Margin="0,6,0,0" Foreground="#35445A" TextWrapping="Wrap"/>
                        </StackPanel>
                      </Border>
                      <TextBlock Name="PreviewHint" Style="{StaticResource SectionDescriptionStyle}" Margin="0,12,0,0" TextWrapping="Wrap"/>
                    </StackPanel>
                  </Border>
                </Grid>
                <DockPanel Margin="0,14,0,0">
                  <Button DockPanel.Dock="Right" Name="SaveRules" Style="{StaticResource PrimaryActionButtonStyle}" MinWidth="158" Margin="12,0,0,0"/>
                  <TextBlock Name="RulesFeedback" Margin="4,0,0,0" TextWrapping="Wrap" VerticalAlignment="Center" Foreground="#526678"/>
                </DockPanel>
              </StackPanel>
            </ScrollViewer>
          </TabItem>
        </TabControl>
    </DockPanel>
    <Border Name="CompactView" Visibility="Collapsed" Background="White" Padding="14,8">
        <DockPanel LastChildFill="True">
            <Button DockPanel.Dock="Right" Name="ExpandButton" VerticalAlignment="Center" Style="{StaticResource MiniActionButtonStyle}" />
            <StackPanel VerticalAlignment="Center" Margin="0,0,10,0">
                <TextBlock Text="Codex Monitor" FontWeight="SemiBold" FontSize="15"/>
                <TextBlock Text="{Binding Text, ElementName=HeaderStatusTextBlock}" Foreground="#FF37506A" />
            </StackPanel>
        </DockPanel>
    </Border>
    </Grid>
</Window>
'@

$reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
$window = [System.Windows.Markup.XamlReader]::Load($reader)
foreach ($folder in @($script:CodexMonitorScriptRoot, (Split-Path -Parent $script:CodexMonitorScriptRoot))) {
    $iconPath = Join-Path $folder "AppIcon.ico"
    if (Test-Path -LiteralPath $iconPath -PathType Leaf) {
        $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new($iconPath))
        break
    }
}

if ($CheckOnly) {
    "GUI XAML loaded successfully."
    exit 0
}

$activateSignal = [Threading.EventWaitHandle]::new($false, 'AutoReset', 'Local\CodexTaskMonitorShowWindow')
$activateMessage = [CodexMonitorShellInterop]::RegisterWindowMessage("CodexTaskMonitor.ShowWindow")
$firstInstance = $false
$trayMutex = [Threading.Mutex]::new($true, 'Local\CodexTaskMonitorTray', [ref]$firstInstance)
if (-not $firstInstance) {
    if (-not $StartInTray) { $null = $activateSignal.Set() }
    $activateSignal.Dispose()
    $trayMutex.Dispose()
    return
}

function Register-MonitorTaskbarIcon {
    param([string]$ProgramsFolder = [Environment]::GetFolderPath("Programs"))

    Add-Type -Path (Join-Path $script:CodexMonitorScriptRoot "CodexMonitorTaskbar.cs")
    [CodexMonitorTaskbar]::SetCurrentProcessExplicitAppUserModelID([CodexMonitorTaskbar]::AppId)
    $shortcutPath = Join-Path $ProgramsFolder "Codex iPhone Notifier.lnk"
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
    $target = Join-Path ([Environment]::SystemDirectory) "wscript.exe"
    $launcher = Join-Path $script:CodexMonitorScriptRoot "CodexMonitorGuiLauncher.vbs"
    $icon = Join-Path $script:CodexMonitorScriptRoot "AppIcon.ico"
    $arguments = '"{0}"' -f $launcher
    if ($shortcut.TargetPath -ne $target -or $shortcut.Arguments -ne $arguments -or
        ($shortcut.IconLocation -replace ',\s*0$', '') -ne $icon) {
        $shortcut.TargetPath = $target
        $shortcut.Arguments = $arguments
        $shortcut.WorkingDirectory = $script:CodexMonitorScriptRoot
        $shortcut.IconLocation = "$icon,0"
        $shortcut.Save()
    }
    [CodexMonitorTaskbar]::SetShortcutId($shortcutPath)
}

try { Register-MonitorTaskbarIcon }
catch { Write-Warning "Taskbar icon registration failed: $_" }

$paths = Get-CodexMonitorPaths
if (-not (Test-Path -LiteralPath $paths.MonitorConfig) -or -not (Test-Path -LiteralPath $paths.BarkConfig)) {
    $setup = Join-Path $script:CodexMonitorScriptRoot "Setup-CodexMonitor.ps1"
    $options = @{}
    if ($env:CODEX_HOME) { $options.SessionsRoot = Join-Path $env:CODEX_HOME "sessions" }
    & $setup @options | Out-Null
}

$controls = @{
    HideOnLaunch = $window.FindName("HideOnLaunch")
    TrayChoice = $window.FindName("TrayChoice")
    LanguageChoice = $window.FindName("LanguageChoice")
    LanguageLabel = $window.FindName("LanguageLabel")
    DashboardToggle = $window.FindName("DashboardToggle")
    Pages = $window.FindName("Pages")
    OverviewPage = $window.FindName("OverviewPage")
    SettingsPage = $window.FindName("SettingsPage")
    MinimizeLabel = $window.FindName("MinimizeLabel")
    MinimizeChoice = $window.FindName("MinimizeChoice")
    CloseLabel = $window.FindName("CloseLabel")
    CloseChoice = $window.FindName("CloseChoice")
    FullView = $window.FindName("FullView")
    CompactView = $window.FindName("CompactView")
    ExpandButton = $window.FindName("ExpandButton")
    ConnectionDetails = $window.FindName("ConnectionDetails")
    ToolbarSubtitle = $window.FindName("ToolbarSubtitleTextBlock")
    DashboardUrl = $window.FindName("DashboardUrlTextBlock")
    HeaderStatus = $window.FindName("HeaderStatusTextBlock")
    HeaderStatusEllipse = $window.FindName("HeaderStatusEllipse")
    HeaderStatusHalo = $window.FindName("HeaderStatusHaloEllipse")
    RefreshHealthText = $window.FindName("RefreshHealthTextBlock")
    RefreshHealthBorder = $window.FindName("RefreshHealthBorder")
    RefreshHealthEllipse = $window.FindName("RefreshHealthEllipse")
    RefreshHealthHalo = $window.FindName("RefreshHealthHaloEllipse")
    MonitorLabel = $window.FindName("MonitorLabelTextBlock")
    MonitorStatus = $window.FindName("MonitorStatusTextBlock")
    MonitorIndicator = $window.FindName("MonitorIndicatorEllipse")
    MonitorIndicatorHalo = $window.FindName("MonitorIndicatorHaloEllipse")
    MonitorPid = $window.FindName("MonitorPidTextBlock")
    DashboardLabel = $window.FindName("DashboardLabelTextBlock")
    DashboardStatus = $window.FindName("DashboardStatusTextBlock")
    DashboardIndicator = $window.FindName("DashboardIndicatorEllipse")
    DashboardIndicatorHalo = $window.FindName("DashboardIndicatorHaloEllipse")
    DashboardPid = $window.FindName("DashboardPidTextBlock")
    CompletedTodayLabel = $window.FindName("CompletedTodayLabelTextBlock")
    CompletedCount = $window.FindName("CompletedCountTextBlock")
    LastTurn = $window.FindName("LastTurnTextBlock")
    NotificationsStatLabel = $window.FindName("NotificationsStatLabelTextBlock")
    NotifiedCount = $window.FindName("NotifiedCountTextBlock")
    GeneratedAt = $window.FindName("GeneratedAtTextBlock")
    Meta = $window.FindName("MetaTextBlock")
    MetaBadge = $window.FindName("MetaBadgeTextBlock")
    MetaBadgeBorder = $window.FindName("MetaBadgeBorder")
    PreferencesTitle = $window.FindName("PreferencesTitleTextBlock")
    ServicesLabel = $window.FindName("ServicesLabelTextBlock")
    UtilitiesLabel = $window.FindName("UtilitiesLabelTextBlock")
    NotificationsTitle = $window.FindName("NotificationsTitleTextBlock")
    SetupGuideButton = $window.FindName("SetupGuideButton")
    NotificationsDescription = $window.FindName("NotificationsDescriptionTextBlock")
    BarkUrlLabel = $window.FindName("BarkUrlLabelTextBlock")
    BarkUrlHint = $window.FindName("BarkUrlHint")
    DashboardPortLabel = $window.FindName("DashboardPortLabelTextBlock")
    BehaviorTitle = $window.FindName("BehaviorTitleTextBlock")
    BehaviorDescription = $window.FindName("BehaviorDescriptionTextBlock")
    TrayModeLabel = $window.FindName("TrayModeLabelTextBlock")
    ActivityTitle = $window.FindName("ActivityTitleTextBlock")
    ActivityDescription = $window.FindName("ActivityDescriptionTextBlock")
    RecentLogTitle = $window.FindName("RecentLogTitleTextBlock")
    SystemNotesTitle = $window.FindName("SystemNotesTitleTextBlock")
    LatestErrorPayloadTitle = $window.FindName("LatestErrorPayloadTextBlock")
    LogSummary = $window.FindName("LogSummaryTextBlock")
    Log = $window.FindName("ActivityRows")
    ClearRebuildButton = $window.FindName("ClearRebuildButton")
    CopyLogButton = $window.FindName("CopyLogButton")
    OpenLogButton = $window.FindName("OpenLogButton")
    StatusBar = $window.FindName("StatusBarTextBlock")
    ActionNotes = $window.FindName("ActionNotesTextBlock")
    BarkUrlTextBox = $window.FindName("BarkUrlTextBox")
    DashboardPortTextBox = $window.FindName("DashboardPortTextBox")
    SaveSettingsButton = $window.FindName("SaveSettingsButton")
    SettingsFeedbackBorder = $window.FindName("SettingsFeedbackBorder")
    SettingsFeedbackText = $window.FindName("SettingsFeedbackTextBlock")
    ErrorSummary = $window.FindName("ErrorSummaryTextBlock")
    ErrorDetails = $window.FindName("ErrorDetailsTextBox")
    ErrorDetailsBorder = $window.FindName("ErrorDetailsBorder")
    CopyNotesButton = $window.FindName("CopyNotesButton")
    OpenStateButton = $window.FindName("OpenStateButton")
    StartButton = $window.FindName("StartButton")
    StartDashboardButton = $window.FindName("StartDashboardButton")
    StopButton = $window.FindName("StopButton")
    RestartButton = $window.FindName("RestartButton")
    OpenButton = $window.FindName("OpenButton")
    TestButton = $window.FindName("TestButton")
    RefreshButton = $window.FindName("RefreshButton")
    MainContentGrid = $window.FindName("MainContentGrid")
    ActionsPanel = $window.FindName("ActionsPanelBorder")
    DetailsPanel = $window.FindName("DetailsPanelBorder")
    StartupMenuItem = $window.FindName("StartupMenuItem")
    AppMenuItem = $window.FindName("AppMenuItem")
    MenuTrayItem = $window.FindName("MenuTrayItem")
    MenuExitItem = $window.FindName("MenuExitItem")
}

$actionButtons = @(
    $controls.StartButton,
    $controls.StartDashboardButton,
    $controls.StopButton,
    $controls.RestartButton,
    $controls.OpenButton,
    $controls.TestButton,
    $controls.RefreshButton,
    $controls.ClearRebuildButton,
    $controls.SetupGuideButton,
    $controls.SaveSettingsButton
)

$script:UiBusy = $false
$script:LastStatus = $null
$script:LastErrorRecord = $null
$script:AutoRefreshFailureCount = 0
$script:AutoRefreshLastFailureAt = $null
$script:AutoRefreshLastDialogAt = $null
$script:SuppressStartupHandler = $false
$script:SuppressTrayModeHandler = $false
$script:SuppressLanguageHandler = $false
$script:WindowSettingsPath = Join-Path $script:CodexMonitorScriptRoot "outputs\codex-task-monitor\window-settings.json"
$script:WindowActions = @{ minimize = "tray"; closeAction = "ask"; showOnLaunch = $true; language = "zh-CN"; trayMode = "combined" }
$script:ApplyingWindowActions = $false
$script:ClosePending = $false
$script:AllowExit = $false
$script:FullWindowBounds = $null
$script:LastFullWindowState = [System.Windows.WindowState]::Normal
$script:TrayIconMode = "combined"
$script:CurrentPort = Resolve-CodexMonitorDashboardPort -Port $Port
$script:UiLanguage = "zh-CN"
$script:LocaleCache = @{}
$script:TaskbarCreatedMessage = [CodexMonitorShellInterop]::RegisterWindowMessage("TaskbarCreated")
$script:WindowSource = $null
$script:WindowMessageHook = $null
$script:AppTrayIconName = $null
$script:AppTrayIcons = @{}

$script:AutoRefreshWarningThreshold = 2
$script:AutoRefreshDialogThreshold = 4
$script:AutoRefreshDialogCooldownSeconds = [Math]::Max(($RefreshSeconds * 3), 15)

function New-StatusBrush {
    param([string]$Color)
    [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
}

function Resolve-AppTrayIcon {
    if (-not $script:AppTrayIconName) {
        $lightTaskbar = Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' `
            -Name SystemUsesLightTheme -ErrorAction SilentlyContinue
        $script:AppTrayIconName = if ($lightTaskbar -eq 0) { 'AppIcon.Dark.ico' } else { 'AppIcon.ico' }
    }

    $iconName = $script:AppTrayIconName
    if ($script:AppTrayIcons.ContainsKey($iconName)) {
        return $script:AppTrayIcons[$iconName]
    }

    $assetFolders = @($script:CodexMonitorScriptRoot, (Split-Path -Parent $script:CodexMonitorScriptRoot))
    $assetNames = if ($iconName -eq 'AppIcon.Dark.ico') { @($iconName, 'AppIcon.ico') } else { @($iconName) }
    foreach ($assetName in $assetNames) {
        foreach ($folder in $assetFolders) {
            $candidate = Join-Path $folder $assetName
            if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }

            try {
                $icon = [System.Drawing.Icon]::new($candidate)
                $script:AppTrayIcons[$iconName] = $icon
                return $icon
            }
            catch {}
        }
    }

    $script:AppTrayIcons[$iconName] = [System.Drawing.SystemIcons]::Application
    return $script:AppTrayIcons[$iconName]
}

function Get-LocalizedText {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Key,
        [object[]]$Args
    )

    if (-not $script:LocaleCache.ContainsKey($script:UiLanguage)) {
        $localePath = Join-Path $script:CodexMonitorScriptRoot ("locales\{0}.json" -f $script:UiLanguage)
        if (-not (Test-Path -LiteralPath $localePath)) {
            $localePath = Join-Path $script:CodexMonitorScriptRoot "locales\en-US.json"
        }

        $script:LocaleCache[$script:UiLanguage] = Read-CodexMonitorJsonFile -Path $localePath -Description "locale file"
    }

    $languageMap = $script:LocaleCache[$script:UiLanguage]
    $template = $Key
    if ($languageMap -is [System.Collections.IDictionary]) {
        if ($languageMap.Contains($Key)) {
            $template = [string]$languageMap[$Key]
        }
    }
    elseif ($null -ne $languageMap.PSObject.Properties[$Key]) {
        $template = [string]$languageMap.$Key
    }
    if ($Args -and $Args.Count -gt 0) {
        return [string]::Format($template, $Args)
    }
    return $template
}

function Set-UiStatusMessage {
    param([string]$Message)
    $controls.StatusBar.Text = $Message
}

function Update-LanguageMenuState {
    $script:SuppressLanguageHandler = $true
    $controls.LanguageChoice.SelectedValue = $script:UiLanguage
    $script:SuppressLanguageHandler = $false
}

function Initialize-SecretField {
    param($Plain, $Mask, $Eye)
    $Mask.Tag = $Plain
    $Plain.Tag = $Mask
    $Eye.Tag = $Plain
    $Eye.Style = $window.Resources["MiniActionButtonStyle"]
    $Mask.Password = $Plain.Text
    $Mask.Add_PasswordChanged({
        param($sender,$e)
        if ($sender.Tag.Text -cne $sender.Password) { $sender.Tag.Text = $sender.Password }
    })
    $Plain.Add_TextChanged({
        param($sender,$e)
        if ($sender.Tag.Password -cne $sender.Text) { $sender.Tag.Password = $sender.Text }
    })
    $Eye.Add_Click({
        param($sender,$e)
        $plain = $sender.Tag
        $mask = $plain.Tag
        if ($plain.Visibility -eq 'Visible') {
            $plain.Visibility = 'Collapsed'
            $mask.Visibility = 'Visible'
            $sender.ToolTip = Get-LocalizedText 'RevealLink'
        } else {
            $mask.Visibility = 'Collapsed'
            $plain.Visibility = 'Visible'
            $sender.ToolTip = Get-LocalizedText 'MaskLink'
        }
    })
    $form = if ($Eye.Name -eq "BarkEye") { $window } else { [Windows.Window]::GetWindow($Eye) }
    if ($form) {
        $form.Add_Deactivated({
            param($sender,$e)
            foreach ($name in 'BarkEye','DeviceEye') {
                $button = $sender.FindName($name)
                if ($button -and $button.Tag.Visibility -eq 'Visible') {
                    $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
                }
            }
        })
    }
}

function Update-RulePreview {
    $meta = @()
    foreach ($name in 'Project','Duration') {
        if ($window.FindName("Show$name").IsChecked) { $meta += Get-LocalizedText "Sample$name" }
    }
    $window.FindName('PreviewMeta').Text = $meta -join ' · '
    $window.FindName('PreviewMeta').Visibility = if ($meta.Count) { 'Visible' } else { 'Collapsed' }
    $window.FindName('PreviewTime').Visibility = if ($window.FindName('ShowTime').IsChecked) { 'Visible' } else { 'Collapsed' }
    $window.FindName('PreviewBody').Visibility = if ($window.FindName('ShowSummary').IsChecked) { 'Visible' } else { 'Collapsed' }
}

function Set-RuleLanguage {
    $window.FindName('RulesPage').Header = Get-LocalizedText 'RulesPage'
    $window.FindName('BarkEye').ToolTip = if ($controls.BarkUrlTextBox.Visibility -eq 'Visible') { Get-LocalizedText 'MaskLink' } else { Get-LocalizedText 'RevealLink' }
    foreach ($key in 'AlertsTitle','ContentsTitle','PreviewLabel','PreviewTitle','PreviewTime','PreviewBody','PreviewHint','QuietHint') {
        $window.FindName($key).Text = Get-LocalizedText $key
    }
    foreach ($key in 'CompletionEnabled','ApprovalEnabled','QuietEnabled','ShowSummary','ShowTime','ShowDuration','ShowProject',
        'SoundLabel','BacklogLabel','LengthLabel','FromLabel','ToLabel','SaveRules') {
        $window.FindName($key).Content = Get-LocalizedText $key
    }
    $window.FindName('StartupPolicy').Items[0].Content = Get-LocalizedText 'LatestOnly'
    $window.FindName('StartupPolicy').Items[1].Content = Get-LocalizedText 'SkipBacklog'
    foreach ($item in $window.FindName('SummaryLength').Items) {
        $item.Content = Get-LocalizedText 'SummaryChars' $item.Tag
    }
    $window.FindName('RulesFeedback').Text = Get-LocalizedText 'RulesHint'
    Update-RulePreview
}

function Initialize-RuleSettings {
    $config = Get-CodexBarkConfigFromPath -Path (Get-CodexMonitorPaths).BarkConfig -SkipWriteBack
    $prefs = Get-NotificationPreferences $config
    $sounds = $window.FindName('SoundChoice')
    $names = @('silence','alarm','bell','birdsong','calypso','chime','glass','minuet','newsflash','telegraph','tiptoes','typewriters')
    if ($config.defaultSound -cnotin $names) { $names += $config.defaultSound }
    $sounds.ItemsSource = $names
    $sounds.SelectedItem = $config.defaultSound
    foreach ($key in $prefs.Keys) {
        $element = $window.FindName($key)
        if ($element -is [Windows.Controls.CheckBox]) {
            $element.IsChecked = $prefs[$key]
            $element.Add_Click({ Update-RulePreview })
        } elseif ($element -is [Windows.Controls.ComboBox]) {
            $element.SelectedValue = [string]$prefs[$key]
        } else { $element.Text = $prefs[$key] }
    }
    $window.FindName('SaveRules').Add_Click({ Save-RuleSettings })
    Update-RulePreview
}

function Save-RuleSettings {
    $feedback = $window.FindName('RulesFeedback')
    $feedback.Foreground = '#B42318'
    try {
        $path = (Get-CodexMonitorPaths).BarkConfig
        $config = Get-CodexBarkConfigFromPath -Path $path -SkipWriteBack
        $prefs = Get-NotificationPreferences $config
        foreach ($key in @($prefs.Keys)) {
            $element = $window.FindName($key)
            if ($element -is [Windows.Controls.CheckBox]) { $prefs[$key] = [bool]$element.IsChecked }
            elseif ($element -is [Windows.Controls.ComboBox]) { $prefs[$key] = $element.SelectedValue }
            elseif ($element.IsEnabled) { $prefs[$key] = $element.Text.Trim() }
        }
        if ($prefs.QuietEnabled -and ($prefs.QuietStart -notmatch '^([01][0-9]|2[0-3]):[0-5][0-9]$' -or
            $prefs.QuietEnd -notmatch '^([01][0-9]|2[0-3]):[0-5][0-9]$' -or $prefs.QuietStart -eq $prefs.QuietEnd)) {
            $feedback.Text = Get-LocalizedText 'TimeInvalid'
            return
        }
        $prefs.SummaryLength = [int]$prefs.SummaryLength
        $data = ConvertTo-CodexMonitorWritableObject $config
        $data['preferences'] = $prefs
        $data['defaultSound'] = $window.FindName('SoundChoice').SelectedItem
        Write-CodexMonitorJsonFile -Path $path -Value $data
        $feedback.Foreground = '#16665C'
        $feedback.Text = Get-LocalizedText 'RulesSaved'
    } catch {
        $feedback.Text = Get-LocalizedText 'BarkSetupSaveFailed'
    }
}


function Apply-UiLanguage {
    Set-RuleLanguage
    $controls.DashboardToggle.Content = Get-LocalizedText "EnableWebDashboard"
    $controls.OverviewPage.Header = Get-LocalizedText "Overview"
    $controls.SettingsPage.Header = Get-LocalizedText "Preferences"
    $controls.MinimizeLabel.Content = Get-LocalizedText "WhenMinimized"
    $controls.CloseLabel.Content = Get-LocalizedText "WhenClosed"
    $controls.MinimizeChoice.Items[0].Content = Get-LocalizedText "HideToTray"
    $controls.MinimizeChoice.Items[1].Content = Get-LocalizedText "CompactWindow"
    $controls.MinimizeChoice.Items[2].Content = Get-LocalizedText "MinimizeToTaskbar"
    $controls.CloseChoice.Items[0].Content = Get-LocalizedText "AskOnClose"
    $controls.CloseChoice.Items[1].Content = Get-LocalizedText "MinimizeWindow"
    $controls.CloseChoice.Items[2].Content = Get-LocalizedText "ExitServices"
    $controls.ExpandButton.Content = Get-LocalizedText "ExpandWindow"
    $controls.ConnectionDetails.Header = Get-LocalizedText "ConnectionDetails"
    $controls.AppMenuItem.Header = Get-LocalizedText "WindowMenu"
    $controls.HideOnLaunch.Content = Get-LocalizedText "HideOnLaunch"
    $controls.LanguageLabel.Content = Get-LocalizedText "Language"
    $controls.TrayChoice.Items[0].Content = Get-LocalizedText "CombinedStatus"
    $controls.TrayChoice.Items[1].Content = Get-LocalizedText "MonitorOnly"
    $controls.TrayChoice.Items[2].Content = Get-LocalizedText "DashboardOnly"
    $controls.MenuTrayItem.Header = Get-LocalizedText "HideToTray"
    $controls.MenuExitItem.Header = Get-LocalizedText "Exit"
    $controls.StartupMenuItem.Content = Get-LocalizedText "LaunchAtLogon"
    $controls.ToolbarSubtitle.Text = Get-LocalizedText "HeaderSubtitle"
    $controls.StatusBar.Text = Get-LocalizedText "Ready"
    $controls.MonitorLabel.Text = Get-LocalizedText "Monitor"
    $controls.DashboardLabel.Text = Get-LocalizedText "Dashboard"
    $controls.CompletedTodayLabel.Text = Get-LocalizedText "CompletedToday"
    $controls.NotificationsStatLabel.Text = Get-LocalizedText "Notifications"
    $controls.PreferencesTitle.Text = Get-LocalizedText "ServiceControls"
    $controls.ServicesLabel.Text = Get-LocalizedText "Services"
    $controls.UtilitiesLabel.Text = Get-LocalizedText "Utilities"
    $controls.NotificationsTitle.Text = Get-LocalizedText "Notifications"
    $controls.SetupGuideButton.Content = Get-LocalizedText "SetupGuide"
    $controls.SetupGuideButton.ToolTip = Get-LocalizedText "SetupGuideHint"
    $controls.NotificationsDescription.Text = Get-LocalizedText "NotificationsDescription"
    $controls.BarkUrlLabel.Text = Get-LocalizedText "BarkUrl"
    $controls.BarkUrlHint.Text = Get-LocalizedText "BarkUrlHint"
    $controls.DashboardPortLabel.Text = Get-LocalizedText "DashboardPort"
    $controls.BehaviorTitle.Text = Get-LocalizedText "Behavior"
    $controls.BehaviorDescription.Text = Get-LocalizedText "BehaviorDescription"
    $controls.TrayModeLabel.Content = Get-LocalizedText "TrayMode"
    $controls.ActivityTitle.Text = Get-LocalizedText "Activity"
    $controls.ActivityDescription.Text = Get-LocalizedText "ActivityDescription"
    $controls.RecentLogTitle.Text = Get-LocalizedText "RecentLogLines"
    foreach ($name in 'Time','Event','Detail','Result') {
        $window.FindName("Activity${name}Header").Text = Get-LocalizedText "Log$name"
    }
    $controls.SystemNotesTitle.Text = Get-LocalizedText "SystemNotes"
    $controls.LatestErrorPayloadTitle.Text = Get-LocalizedText "LatestErrorPayload"
    $controls.SettingsFeedbackText.Text = Get-LocalizedText "SettingsSavedImmediately"
    if (-not $script:LastErrorRecord) {
        $controls.ErrorSummary.Text = Get-LocalizedText "NoErrorsYet"
        $controls.ErrorDetails.Text = Get-LocalizedText "EverythingHealthy"
    }

    $controls.StartButton.Content = Get-LocalizedText "StartMonitorOnly"
    $controls.StartDashboardButton.Content = Get-LocalizedText "StartWebDashboard"
    $controls.StopButton.Content = Get-LocalizedText "StopServices"
    $controls.RestartButton.Content = Get-LocalizedText "RestartServices"
    $controls.OpenButton.Content = Get-LocalizedText "OpenDashboard"
    $controls.TestButton.Content = Get-LocalizedText "SendTestNotification"
    $controls.RefreshButton.Content = Get-LocalizedText "RefreshNow"
    $controls.SaveSettingsButton.Content = Get-LocalizedText "SaveNotificationSettings"
    $controls.CopyLogButton.Content = Get-LocalizedText "CopyLog"
    $controls.OpenLogButton.Content = Get-LocalizedText "OpenFile"
    $controls.ClearRebuildButton.Content = Get-LocalizedText "ClearAndRebuild"
    $controls.CopyNotesButton.Content = Get-LocalizedText "CopyNotes"
    $controls.OpenStateButton.Content = Get-LocalizedText "OpenState"

    if ($script:TrayShowMenuItem) {
        $script:TrayShowMenuItem.Text = Get-LocalizedText "TrayShow"
        $script:TrayRefreshMenuItem.Text = Get-LocalizedText "TrayRefresh"
        $script:TrayStartMenuItem.Text = Get-LocalizedText "StartMonitorOnly"
        $script:TrayStartWebItem.Text = Get-LocalizedText "StartWebDashboard"
        $script:TrayStopMenuItem.Text = Get-LocalizedText "StopServices"
        $script:TrayRestartMenuItem.Text = Get-LocalizedText "TrayRestart"
        $script:TrayModeMenuItem.Text = Get-LocalizedText "TrayIconModeTitle"
        $script:TrayModeCombinedMenuItemTray.Text = Get-LocalizedText "CombinedStatus"
        $script:TrayModeMonitorMenuItemTray.Text = Get-LocalizedText "MonitorOnly"
        $script:TrayModeDashboardMenuItemTray.Text = Get-LocalizedText "DashboardOnly"
        $script:TrayExitMenuItem.Text = Get-LocalizedText "TrayExit"
    }

    Update-LanguageMenuState
    Update-StartupMenuState
    Update-UiButtonState
}

function Set-UiLanguage {
    param(
        [ValidateSet("en-US", "zh-CN")]
        [string]$Language
    )

    $script:UiLanguage = $Language
    Apply-UiLanguage
}

function Set-ClipboardText {
    param(
        [string]$Text,
        [string]$SuccessMessage
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        throw "There is nothing to copy yet."
    }

    [System.Windows.Clipboard]::SetText($Text)
    Set-UiStatusMessage -Message $SuccessMessage
}

function Open-PathIfExists {
    param(
        [string]$Path,
        [string]$MissingMessage
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        throw $MissingMessage
    }

    Start-Process $Path | Out-Null
}

function Set-SettingsFeedback {
    param(
        [string]$Message,
        [ValidateSet("neutral", "success", "warning", "error", "progress")]
        [string]$Tone = "neutral"
    )

    $controls.SettingsFeedbackText.Text = $Message

    switch ($Tone) {
        "success" {
            $controls.SettingsFeedbackText.Foreground = New-StatusBrush "#FF216E3A"
            $controls.SettingsFeedbackBorder.Background = New-StatusBrush "#FFF4FBF6"
            $controls.SettingsFeedbackBorder.BorderBrush = New-StatusBrush "#FFD6ECDC"
        }
        "warning" {
            $controls.SettingsFeedbackText.Foreground = New-StatusBrush "#FF8A5607"
            $controls.SettingsFeedbackBorder.Background = New-StatusBrush "#FFFFFAF2"
            $controls.SettingsFeedbackBorder.BorderBrush = New-StatusBrush "#FFF3DFC0"
        }
        "error" {
            $controls.SettingsFeedbackText.Foreground = New-StatusBrush "#FF9A3412"
            $controls.SettingsFeedbackBorder.Background = New-StatusBrush "#FFFFFBF5"
            $controls.SettingsFeedbackBorder.BorderBrush = New-StatusBrush "#FFF6D9B8"
        }
        "progress" {
            $controls.SettingsFeedbackText.Foreground = New-StatusBrush "#FF37506A"
            $controls.SettingsFeedbackBorder.Background = New-StatusBrush "#FFF7FAFC"
            $controls.SettingsFeedbackBorder.BorderBrush = New-StatusBrush "#FFD7E0E8"
        }
        default {
            $controls.SettingsFeedbackText.Foreground = New-StatusBrush "#FF556577"
            $controls.SettingsFeedbackBorder.Background = New-StatusBrush "#FFF7FAFC"
            $controls.SettingsFeedbackBorder.BorderBrush = New-StatusBrush "#FFD7E0E8"
        }
    }
}

function Sync-UiSettingsFields {
    try {
        $settings = Get-CodexMonitorAppSettings
        $script:CurrentPort = [int]$settings.dashboardPort
        $controls.BarkUrlTextBox.Text = [string]$settings.barkUrl
        $controls.DashboardPortTextBox.Text = [string]$settings.dashboardPort
        if (-not $controls.SettingsFeedbackText.Text) { Set-SettingsFeedback -Message (Get-LocalizedText "SettingsSavedImmediately") -Tone "neutral" }
    }
    catch {
        if ($controls.BarkUrlTextBox.Text -eq $null) { $controls.BarkUrlTextBox.Text = "" }
        if ($controls.DashboardPortTextBox.Text -eq $null) { $controls.DashboardPortTextBox.Text = [string]$script:CurrentPort }
        if ($controls.SettingsFeedbackText.Text -eq $null) { Set-SettingsFeedback -Message (Get-LocalizedText "SettingsNotLoadedYet") -Tone "warning" }
    }
}

function Set-MetaBadgeVisual {
    param(
        [string]$Text,
        [string]$Foreground = "#FF475569",
        [string]$Background = "#F4F7FAFC",
        [string]$BorderBrush = "#FFDCE4EC"
    )

    $controls.MetaBadge.Text = $Text
    $controls.MetaBadge.Foreground = New-StatusBrush $Foreground
    $controls.MetaBadgeBorder.Background = New-StatusBrush $Background
    $controls.MetaBadgeBorder.BorderBrush = New-StatusBrush $BorderBrush
}

function Set-RefreshHealthVisual {
    param(
        [string]$Text,
        [string]$Foreground = "#FF526273",
        [string]$Background = "#FFFAFCFD",
        [string]$BorderBrush = "#FFD3DDE6",
        [string]$SolidColor = "#FF9CA3AF",
        [string]$HaloColor = "#229CA3AF"
    )

    $controls.RefreshHealthText.Text = $Text
    $controls.RefreshHealthText.Foreground = New-StatusBrush $Foreground
    $controls.RefreshHealthBorder.Background = New-StatusBrush $Background
    $controls.RefreshHealthBorder.BorderBrush = New-StatusBrush $BorderBrush
    Set-StatusIndicatorVisual -SolidIndicator $controls.RefreshHealthEllipse -HaloIndicator $controls.RefreshHealthHalo -SolidColor $SolidColor -HaloColor $HaloColor
}

function Set-UiErrorState {
    param([string]$Summary, [string]$Details)
    $controls.ErrorSummary.Text = if ($Summary) { $Summary } else { "No errors yet." }
    $controls.ErrorDetails.Text = if ($Details) { $Details } else { "Everything looks healthy." }

    $hasIssue = $Summary -and ($Summary -ne (Get-LocalizedText "NoErrorsYet"))
    $controls.ErrorDetailsBorder.Visibility = if ($hasIssue) { "Visible" } else { "Collapsed" }
    if ($hasIssue) {
        $controls.ErrorSummary.Foreground = New-StatusBrush "#FF9A3412"
        $controls.ErrorDetails.Foreground = New-StatusBrush "#FF8A3A13"
        $controls.ErrorDetailsBorder.Background = New-StatusBrush "#FFFFFBF5"
        $controls.ErrorDetailsBorder.BorderBrush = New-StatusBrush "#FFF6D9B8"
    }
    else {
        $controls.ErrorSummary.Foreground = New-StatusBrush "#FF64748B"
        $controls.ErrorDetails.Foreground = New-StatusBrush "#FF516071"
        $controls.ErrorDetailsBorder.Background = New-StatusBrush "#FFF9FBFD"
        $controls.ErrorDetailsBorder.BorderBrush = New-StatusBrush "#FFE4E9EF"
    }
}

function Show-UiDiagnosticError {
    param(
        [System.Management.Automation.ErrorRecord]$ErrorRecord,
        [string]$ActionLabel,
        [switch]$SuppressDialog
    )

    $diagnostic = Get-CodexMonitorDiagnosticSummary -ErrorRecord $ErrorRecord -ActionLabel $ActionLabel -Port $script:CurrentPort
    $details = Format-UiExceptionDetails -ErrorRecord $ErrorRecord -ActionLabel $ActionLabel
    $fullDetails = "{0}{1}{1}Recovery: {2}" -f $details, [Environment]::NewLine, $diagnostic.RecoveryHint

    Set-UiErrorState -Summary $diagnostic.UserMessage -Details $fullDetails
    Set-UiStatusMessage -Message $diagnostic.Title
    Set-SettingsFeedback -Message $diagnostic.UserMessage -Tone "error"

    if (-not $SuppressDialog) {
        [System.Windows.MessageBox]::Show(
            ("{0}`n`n{1}" -f $diagnostic.UserMessage, $diagnostic.RecoveryHint),
            $diagnostic.Title,
            "OK",
            "Error"
        ) | Out-Null
    }
}

function Get-AutoRefreshFailureMessage {
    param([int]$FailureCount)

    if ($FailureCount -le 1) {
        return (Get-LocalizedText "AutoRefreshTemporaryConflict")
    }

    Get-LocalizedText "AutoRefreshRepeatedFailure" $FailureCount
}

function Handle-AutoRefreshFailure {
    param(
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $script:LastErrorRecord = $ErrorRecord
    $script:AutoRefreshFailureCount++
    $script:AutoRefreshLastFailureAt = Get-Date

    $failureMessage = Get-AutoRefreshFailureMessage -FailureCount $script:AutoRefreshFailureCount
    Set-UiStatusMessage -Message $failureMessage
    if ($script:AutoRefreshFailureCount -ge $script:AutoRefreshWarningThreshold) {
        Set-RefreshHealthVisual -Text (Get-LocalizedText "RefreshIssues" $script:AutoRefreshFailureCount) -Foreground "#FF8A5607" -Background "#FFFFFAF2" -BorderBrush "#FFF3DFC0" -SolidColor "#FFFF9500" -HaloColor "#22FF9500"
    }
    else {
        Set-RefreshHealthVisual -Text (Get-LocalizedText "RetryingRefresh") -Foreground "#FF8A5607" -Background "#FFFFFAF2" -BorderBrush "#FFF3DFC0" -SolidColor "#FFFF9500" -HaloColor "#22FF9500"
    }

    if ($script:AutoRefreshFailureCount -lt $script:AutoRefreshWarningThreshold) {
        Set-SettingsFeedback -Message $failureMessage -Tone "warning"
        return
    }

    $shouldShowDialog = $false
    if ($script:AutoRefreshFailureCount -ge $script:AutoRefreshDialogThreshold) {
        if (
            -not $script:AutoRefreshLastDialogAt -or
            (((Get-Date) - $script:AutoRefreshLastDialogAt).TotalSeconds -ge $script:AutoRefreshDialogCooldownSeconds)
        ) {
            $shouldShowDialog = $true
            $script:AutoRefreshLastDialogAt = Get-Date
        }
    }

    Show-UiDiagnosticError -ErrorRecord $ErrorRecord -ActionLabel "Auto refresh" -SuppressDialog:(-not $shouldShowDialog)
}

function Reset-AutoRefreshFailureState {
    $hadFailures = $script:AutoRefreshFailureCount -gt 0

    $script:AutoRefreshFailureCount = 0
    $script:AutoRefreshLastFailureAt = $null
    Set-RefreshHealthVisual -Text (Get-LocalizedText "RefreshHealthy") -Foreground "#FF216E3A" -Background "#FFF4FBF6" -BorderBrush "#FFD6ECDC" -SolidColor "#FF34C759" -HaloColor "#2234C759"

    if ($hadFailures) {
        Set-SettingsFeedback -Message (Get-LocalizedText "AutoRefreshRecovered") -Tone "success"
    }
}

function Clear-UiErrorState {
    Set-UiErrorState -Summary (Get-LocalizedText "NoErrorsYet") -Details (Get-LocalizedText "EverythingHealthy")
    $script:LastErrorRecord = $null
}

function Format-UiExceptionDetails {
    param(
        [System.Management.Automation.ErrorRecord]$ErrorRecord,
        [string]$ActionLabel
    )

    $parts = @()
    if ($ActionLabel) { $parts += "Action: $ActionLabel" }
    $parts += "Time: $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))"
    $parts += "Message: $($ErrorRecord.Exception.Message)"
    if ($ErrorRecord.CategoryInfo) { $parts += "Category: $($ErrorRecord.CategoryInfo)" }
    if ($ErrorRecord.FullyQualifiedErrorId) { $parts += "ErrorId: $($ErrorRecord.FullyQualifiedErrorId)" }
    if ($ErrorRecord.InvocationInfo -and $ErrorRecord.InvocationInfo.PositionMessage) {
        $parts += "Location: $($ErrorRecord.InvocationInfo.PositionMessage.Trim())"
    }
    if ($ErrorRecord.ScriptStackTrace) {
        $parts += "Stack:`n$($ErrorRecord.ScriptStackTrace.Trim())"
    }
    $parts -join [Environment]::NewLine
}

function Get-TrayModeLabel {
    switch ($script:TrayIconMode) {
        "monitor" { Get-LocalizedText "MonitorOnly" }
        "dashboard" { Get-LocalizedText "DashboardOnly" }
        default { Get-LocalizedText "CombinedStatus" }
    }
}

function Set-TrayMode {
    param(
        [ValidateSet("combined", "monitor", "dashboard")]
        [string]$Mode
    )

    $script:TrayIconMode = $Mode
    $script:SuppressTrayModeHandler = $true
    $controls.TrayChoice.SelectedValue = $Mode
    $script:SuppressTrayModeHandler = $false

    if ($script:TrayModeCombinedMenuItemTray) {
        $script:TrayModeCombinedMenuItemTray.Checked = ($Mode -eq "combined")
        $script:TrayModeMonitorMenuItemTray.Checked = ($Mode -eq "monitor")
        $script:TrayModeDashboardMenuItemTray.Checked = ($Mode -eq "dashboard")
    }

}

function Get-TrayIconForStatus {
    return Resolve-AppTrayIcon
}

function Update-TrayPresentation {
    if (-not $script:TrayIcon) { return }

    $tooltip = "Codex Monitor"
    if ($script:LastStatus) {
        switch ($script:TrayIconMode) {
            "monitor" { $tooltip = "Codex Monitor - Monitor {0}" -f $(if ($script:LastStatus.monitorState.running) { "On" } else { "Off" }) }
            "dashboard" { $tooltip = "Codex Monitor - Dashboard {0}" -f $(if ($script:LastStatus.dashboardState.running) { "On" } else { "Off" }) }
            default {
                $tooltip = "Codex Monitor - Monitor {0}, Dashboard {1}" -f `
                    $(if ($script:LastStatus.monitorState.running) { "On" } else { "Off" }), `
                    $(if ($script:LastStatus.dashboardState.running) { "On" } else { "Off" })
            }
        }
    }

    if ($tooltip.Length -gt 63) { $tooltip = $tooltip.Substring(0, 63) }
    $script:TrayIcon.Icon = Get-TrayIconForStatus
    $script:TrayIcon.Text = $tooltip
    $script:TrayIcon.Visible = [bool]$script:LastStatus.monitorState.running
}

function Set-UiBusyState {
    param([bool]$Busy)

    $script:UiBusy = $Busy
    foreach ($button in $actionButtons) {
        $button.IsEnabled = -not $Busy
    }
    $controls.StartupMenuItem.IsEnabled = -not $Busy
    if ($script:TrayStartupMenuItem) {
        $script:TrayStartupMenuItem.Enabled = -not $Busy
    }
}

function Set-StatusIndicatorVisual {
    param(
        [object]$SolidIndicator,
        [object]$HaloIndicator,
        [string]$SolidColor,
        [string]$HaloColor
    )

    if ($SolidIndicator) {
        $SolidIndicator.Fill = New-StatusBrush $SolidColor
    }

    if ($HaloIndicator) {
        $HaloIndicator.Fill = New-StatusBrush $HaloColor
    }
}

Set-RefreshHealthVisual -Text "Refresh Checking"

function Update-UiButtonState {
    if ($script:UiBusy -or -not $script:LastStatus) { return }

    $monitorRunning = [bool]$script:LastStatus.monitorState.running
    $dashboardRunning = [bool]$script:LastStatus.dashboardState.running

    $webEnabled = $script:LastStatus.config.dashboardEnabled -ne $false
    $controls.DashboardToggle.IsChecked = $webEnabled
    $controls.DashboardPortTextBox.IsEnabled = $webEnabled
    $webProcess = $dashboardRunning -or $script:LastStatus.dashboardState.processRunning
    $controls.StartButton.Content = if ($monitorRunning) { Get-LocalizedText "StopMonitorToggle" } else { Get-LocalizedText "StartMonitorOnly" }
    $controls.StartDashboardButton.Content = if ($webProcess) { Get-LocalizedText "StopDashboardToggle" } else { Get-LocalizedText "StartWebDashboard" }
    $controls.StartButton.IsEnabled = $true
    $controls.StartDashboardButton.IsEnabled = $webEnabled -or $webProcess
    $controls.StopButton.IsEnabled = ($monitorRunning -or $webProcess)
    $controls.RestartButton.IsEnabled = ($monitorRunning -or $dashboardRunning)
    if ($script:TrayStartMenuItem) {
        $script:TrayStartMenuItem.Text = $controls.StartButton.Content
        $script:TrayStartWebItem.Text = $controls.StartDashboardButton.Content
        $script:TrayStartMenuItem.Enabled = $controls.StartButton.IsEnabled
        $script:TrayStartWebItem.Enabled = $controls.StartDashboardButton.IsEnabled
        $script:TrayStopMenuItem.Enabled = $controls.StopButton.IsEnabled
        $script:TrayRestartMenuItem.Enabled = $controls.RestartButton.IsEnabled
    }
    $controls.OpenButton.IsEnabled = $webEnabled
    $controls.TestButton.IsEnabled = $true
    $controls.RefreshButton.IsEnabled = $true
    $controls.ClearRebuildButton.IsEnabled = $true

    if ($monitorRunning -and $dashboardRunning) {
        $controls.ActionNotes.Text = Get-LocalizedText "ActionNotesRunning"
        $controls.HeaderStatus.Text = Get-LocalizedText "AllServicesAvailable"
        Set-StatusIndicatorVisual -SolidIndicator $controls.HeaderStatusEllipse -HaloIndicator $controls.HeaderStatusHalo -SolidColor "#FF34C759" -HaloColor "#2234C759"
        Set-MetaBadgeVisual -Text (Get-LocalizedText "Live") -Foreground "#FF216E3A" -Background "#FFF4FBF6" -BorderBrush "#FFD6ECDC"
    }
    elseif (-not $monitorRunning -and -not $dashboardRunning) {
        $controls.ActionNotes.Text = Get-LocalizedText "ActionNotesStopped"
        $controls.HeaderStatus.Text = Get-LocalizedText "AllServicesStopped"
        Set-StatusIndicatorVisual -SolidIndicator $controls.HeaderStatusEllipse -HaloIndicator $controls.HeaderStatusHalo -SolidColor "#FFFF3B30" -HaloColor "#22FF3B30"
        Set-MetaBadgeVisual -Text (Get-LocalizedText "Idle") -Foreground "#FF5B6776" -Background "#FFF6F8FB" -BorderBrush "#FFDCE4EC"
    }
    elseif ($monitorRunning) {
        $controls.ActionNotes.Text = Get-LocalizedText "ActionNotesMonitorOnly"
        $controls.HeaderStatus.Text = Get-LocalizedText "MonitorHealthy"
        Set-StatusIndicatorVisual -SolidIndicator $controls.HeaderStatusEllipse -HaloIndicator $controls.HeaderStatusHalo -SolidColor "#FF34C759" -HaloColor "#2234C759"
        Set-MetaBadgeVisual -Text (Get-LocalizedText "MonitorOnly") -Foreground "#FF216E3A" -Background "#FFF4FBF6" -BorderBrush "#FFD6ECDC"
    }
    else {
        $controls.ActionNotes.Text = Get-LocalizedText "ActionNotesDashboardOnly"
        $controls.HeaderStatus.Text = Get-LocalizedText "PartialServiceState"
        Set-StatusIndicatorVisual -SolidIndicator $controls.HeaderStatusEllipse -HaloIndicator $controls.HeaderStatusHalo -SolidColor "#FFFF9500" -HaloColor "#22FF9500"
        Set-MetaBadgeVisual -Text (Get-LocalizedText "UiOnly") -Foreground "#FF8A5607" -Background "#FFFFFAF2" -BorderBrush "#FFF3DFC0"
    }

    if (-not $webEnabled) {
        $controls.DashboardStatus.Text = Get-LocalizedText "Disabled"
        $controls.DashboardStatus.Foreground = New-StatusBrush "#FF536375"
        $controls.DashboardPid.Text = ""
        $controls.DashboardUrl.Text = Get-LocalizedText "PanelDisabled"
        $controls.ActionNotes.Text = Get-LocalizedText "PanelDisabledHint"
        Set-StatusIndicatorVisual -SolidIndicator $controls.DashboardIndicator -HaloIndicator $controls.DashboardIndicatorHalo -SolidColor "#FF94A3B8" -HaloColor "#2294A3B8"
    }

}

function Update-StartupMenuState {
    if (-not $script:LastStatus) { return }

    $script:SuppressStartupHandler = $true
    $controls.StartupMenuItem.IsChecked = [bool]$script:LastStatus.startup.installed
    $script:SuppressStartupHandler = $false

    if ($script:TrayStartupMenuItem) {
        $script:TrayStartupMenuItem.Checked = [bool]$script:LastStatus.startup.installed
        $script:TrayStartupMenuItem.Text = if ($script:LastStatus.startup.installed) { Get-LocalizedText "TrayLaunchOn" } else { Get-LocalizedText "TrayLaunchOff" }
    }
}

function ConvertTo-ActivityRow {
    param([string]$Line)
    $stamp = '—'
    $text = $Line
    if ($Line -match '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\]\s*(.*)$') {
        $stamp = $Matches[1]
        $text = $Matches[2]
    }
    $detail = '—'
    $kind = 'LogGeneral'
    $label = 'LogInfo'
    $color = '#65758B'
    switch -Regex ($text) {
        '^Sent Bark for turn (.+)$' {
            $kind = 'LogCompletion'
            $detail = $Matches[1]
            $label = 'LogSent'
            $color = '#08765A'
            break
        }
        '^Sent Bark for pending computer approval' {
            $kind = 'LogApproval'
            $detail = 'Bark'
            $label = 'LogSent'
            $color = '#08765A'
            break
        }
        '^Failed Bark for turn (\S+)' {
            $kind = 'LogCompletion'
            $detail = $Matches[1].TrimEnd(':')
            $label = 'LogFailed'
            $color = '#BA4135'
            if ($text -match 'retry in (\d+) s') {
                $label = 'LogRetry'
                $color = '#A35A0C'
            }
            break
        }
        '^Bark delivery for pending computer approval failed' {
            $kind = 'LogApproval'
            $detail = 'Bark'
            $label = 'LogFailed'
            $color = '#BA4135'
            break
        }
        '^Monitor started\. PID=(\d+)' {
            $kind = 'LogMonitor'
            $detail = "PID $($Matches[1])"
            $label = 'LogStarted'
            $color = '#39689D'
            break
        }
        '^Monitor stopped' {
            $kind = 'LogMonitor'
            $label = 'LogStopped'
            break
        }
        default { $detail = $text }
    }
    [pscustomobject]@{
        Time = $stamp
        Event = Get-LocalizedText $kind
        Detail = $detail
        Result = Get-LocalizedText $label
        Color = $color
        Original = $Line
    }
}

function Update-ActivityRows {
    param([string[]]$Lines)
    $raw = $Lines -join [Environment]::NewLine
    if ($null -ne $controls.Log.ItemsSource -and $script:LogLocale -eq $script:UiLanguage -and $script:RawLog -ceq $raw) { return }

    $viewer = $window.FindName('ActivityScroll')
    $offset = $viewer.VerticalOffset
    $rows = @(for ($i = $Lines.Count - 1; $i -ge 0; $i--) {
        ConvertTo-ActivityRow $Lines[$i]
    })
    if ($offset -gt 0 -and $controls.Log.Items.Count) {
        # Retain the visible row when a refresh inserts a new item at the top.
        $previous = $controls.Log.Items[0].Original
        for ($i = 0; $i -lt $rows.Count; $i++) {
            if ($rows[$i].Original -ceq $previous) {
                $offset += $i * $window.Resources['ActivityRowHeight']
                break
            }
        }
    }
    $controls.Log.ItemsSource = $rows
    $controls.CopyLogButton.IsEnabled = $rows.Count -gt 0
    $script:RawLog = $raw
    $script:LogLocale = $script:UiLanguage
    $controls.LogSummary.Text = if ($rows.Count) { Get-LocalizedText 'LogCount' $rows.Count } else { '' }
    $empty = $window.FindName('ActivityEmpty')
    $empty.Text = Get-LocalizedText 'NoLogLinesYet'
    $empty.Visibility = if ($rows.Count) { 'Collapsed' } else { 'Visible' }
    $viewer.ScrollToVerticalOffset($offset)
}


function Update-UiFromStatus {
    param([switch]$UseLastStatus, [switch]$Automatic)

    if (-not $UseLastStatus -or -not $script:LastStatus) {
        $script:CurrentPort = Resolve-CodexMonitorDashboardPort -Port $script:CurrentPort
        # A manual refresh or a change to startup settings always reads Task Scheduler again.
        $cachedStartup = if ($Automatic) { $script:LastStatus.startup }
        $script:LastStatus = Get-CodexMonitorStatusData -Port $script:CurrentPort -TailLines 24 -CachedStartup $cachedStartup
    }
    $status = $script:LastStatus
    $snapshot = $status.snapshot

    $controls.DashboardUrl.Text = if ($status.dashboardState.running) { $status.dashboardUrl } else { Get-LocalizedText "WebOnDemand" }

    $controls.MonitorStatus.Text = if ($status.monitorState.running) { Get-LocalizedText "Running" } else { Get-LocalizedText "Stopped" }
    $controls.MonitorStatus.Foreground = New-StatusBrush $(if ($status.monitorState.running) { "#FF0F172A" } else { "#FF7F1D1D" })
    Set-StatusIndicatorVisual `
        -SolidIndicator $controls.MonitorIndicator `
        -HaloIndicator $controls.MonitorIndicatorHalo `
        -SolidColor $(if ($status.monitorState.running) { "#FF34C759" } else { "#FFFF3B30" }) `
        -HaloColor $(if ($status.monitorState.running) { "#2234C759" } else { "#22FF3B30" })
    $controls.MonitorPid.Text = if ($status.monitorState.pid) { "PID $($status.monitorState.pid)" } else { Get-LocalizedText "NoPidFile" }

    $controls.DashboardStatus.Text = if ($status.dashboardState.running) { Get-LocalizedText "Running" } else { Get-LocalizedText "WebStandby" }
    $controls.DashboardStatus.Foreground = New-StatusBrush $(if ($status.dashboardState.running) { "#FF0F172A" } else { "#FF536375" })
    Set-StatusIndicatorVisual `
        -SolidIndicator $controls.DashboardIndicator `
        -HaloIndicator $controls.DashboardIndicatorHalo `
        -SolidColor $(if ($status.dashboardState.running) { "#FF34C759" } else { "#FF94A3B8" }) `
        -HaloColor $(if ($status.dashboardState.running) { "#2234C759" } else { "#2294A3B8" })
    $controls.DashboardPid.Text = if ($status.dashboardState.pid) { "PID $($status.dashboardState.pid)" } else { Get-LocalizedText "WebOnDemand" }

    $controls.CompletedCount.Text = if ($snapshot) { [string]$snapshot.todayCompletedCount } else { "-" }
    $controls.NotifiedCount.Text = if ($snapshot) { [string]$snapshot.notifiedCount } else { "-" }
    $turn = [string]$snapshot.lastNotifiedTurnId
    $controls.LastTurn.ToolTip = $turn
    $shortId = if ($turn.Length -gt 16) { $turn.Substring(0,8) + '…' + $turn.Substring($turn.Length-4) } elseif ($turn) { $turn } else { '—' }
    $controls.LastTurn.Text = Get-LocalizedText "LastTurn" $shortId
    $controls.GeneratedAt.Text = if ($snapshot -and $snapshot.generatedAt) { Get-LocalizedText "Snapshot" $snapshot.generatedAt } else { Get-LocalizedText "Snapshot" "-" }
    $controls.Meta.Text = Get-LocalizedText "ConnectionValues" @($status.config.sessionsRoot, $status.config.logPath, $script:CurrentPort, $status.startup.taskName)
    Update-ActivityRows -Lines $status.recentLog

    Update-StartupMenuState
    Update-UiButtonState
    Update-TrayPresentation
}

function Show-TrayBalloon {
    param(
        [string]$Title,
        [string]$Text,
        [System.Windows.Forms.ToolTipIcon]$Icon = [System.Windows.Forms.ToolTipIcon]::Info
    )

    if ($script:TrayIcon) {
        $script:TrayIcon.BalloonTipTitle = $Title
        $script:TrayIcon.BalloonTipText = $Text
        $script:TrayIcon.BalloonTipIcon = $Icon
        $script:TrayIcon.ShowBalloonTip(2500)
    }
}

function New-TrayContextMenu {
    $script:TrayMenu = [System.Windows.Forms.ContextMenuStrip]::new()
    $script:TrayShowMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "TrayShow"))
    $script:TrayRefreshMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "TrayRefresh"))
    $null = $script:TrayMenu.Items.Add("-")
    $script:TrayStartMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "StartMonitorOnly"))
    $script:TrayStartWebItem = $script:TrayMenu.Items.Add((Get-LocalizedText "StartWebDashboard"))
    $script:TrayStopMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "StopServices"))
    $script:TrayRestartMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "TrayRestart"))
    $null = $script:TrayMenu.Items.Add("-")
    $script:TrayStartupMenuItem = [System.Windows.Forms.ToolStripMenuItem]::new((Get-LocalizedText "TrayLaunchOff"))
    $script:TrayStartupMenuItem.CheckOnClick = $false
    $null = $script:TrayMenu.Items.Add($script:TrayStartupMenuItem)
    $script:TrayModeMenuItem = [System.Windows.Forms.ToolStripMenuItem]::new((Get-LocalizedText "TrayIconModeTitle"))
    $script:TrayModeCombinedMenuItemTray = [System.Windows.Forms.ToolStripMenuItem]::new((Get-LocalizedText "CombinedStatus"))
    $script:TrayModeMonitorMenuItemTray = [System.Windows.Forms.ToolStripMenuItem]::new((Get-LocalizedText "MonitorOnly"))
    $script:TrayModeDashboardMenuItemTray = [System.Windows.Forms.ToolStripMenuItem]::new((Get-LocalizedText "DashboardOnly"))
    $script:TrayModeCombinedMenuItemTray.CheckOnClick = $true
    $script:TrayModeMonitorMenuItemTray.CheckOnClick = $true
    $script:TrayModeDashboardMenuItemTray.CheckOnClick = $true
    $null = $script:TrayModeMenuItem.DropDownItems.Add($script:TrayModeCombinedMenuItemTray)
    $null = $script:TrayModeMenuItem.DropDownItems.Add($script:TrayModeMonitorMenuItemTray)
    $null = $script:TrayModeMenuItem.DropDownItems.Add($script:TrayModeDashboardMenuItemTray)
    $null = $script:TrayMenu.Items.Add($script:TrayModeMenuItem)
    $null = $script:TrayMenu.Items.Add("-")
    $script:TrayExitMenuItem = $script:TrayMenu.Items.Add((Get-LocalizedText "TrayExit"))
}

function Register-TrayEventHandlers {
    $script:TrayShowMenuItem.Add_Click({ Show-MainWindow })
    $script:TrayRefreshMenuItem.Add_Click({
        try {
            Update-UiFromStatus
            Set-UiStatusMessage -Message (Get-LocalizedText "StatusRefreshedFromTray")
        }
        catch {
            Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel (Get-LocalizedText "TrayRefreshAction")
        }
    })
    $script:TrayStartMenuItem.Add_Click({ Switch-UiMonitor })
    $script:TrayStartWebItem.Add_Click({ Switch-UiDashboard })
    $script:TrayStopMenuItem.Add_Click({ Stop-UiServices })
    $script:TrayRestartMenuItem.Add_Click({ Restart-UiServices })
    $script:TrayStartupMenuItem.Add_Click({
        if ($script:LastStatus -and $script:LastStatus.startup.installed) {
            Invoke-UiAction -Label (Get-LocalizedText "DisablingStartup") -Action {
                Uninstall-CodexMonitorStartup
            }
        }
        else {
            Invoke-UiAction -Label (Get-LocalizedText "EnablingStartup") -Action {
                Install-CodexMonitorStartup -Tray -DashboardPort $script:CurrentPort
            }
        }
    })
    $script:TrayModeCombinedMenuItemTray.Add_Click({
        $controls.TrayChoice.SelectedValue = "combined"
        Set-TrayMode -Mode $script:WindowActions.trayMode
    })
    $script:TrayModeMonitorMenuItemTray.Add_Click({
        $controls.TrayChoice.SelectedValue = "monitor"
        Set-TrayMode -Mode $script:WindowActions.trayMode
    })
    $script:TrayModeDashboardMenuItemTray.Add_Click({
        $controls.TrayChoice.SelectedValue = "dashboard"
        Set-TrayMode -Mode $script:WindowActions.trayMode
    })
    $script:TrayExitMenuItem.Add_Click({
        Exit-MonitorWindow
    })
}

function Remove-TrayIconResources {
    if ($script:TrayIcon) {
        try { $script:TrayIcon.Visible = $false } catch {}
        try { $script:TrayIcon.Dispose() } catch {}
        $script:TrayIcon = $null
    }
    if ($script:TrayMenu) {
        try { $script:TrayMenu.Dispose() } catch {}
        $script:TrayMenu = $null
    }
}

function Initialize-TrayIcon {
    Remove-TrayIconResources
    New-TrayContextMenu

    $script:TrayIcon = [System.Windows.Forms.NotifyIcon]::new()
    $script:TrayIcon.Icon = Resolve-AppTrayIcon
    $script:TrayIcon.Text = "Codex Monitor"
    $script:TrayIcon.ContextMenuStrip = $script:TrayMenu
    Register-TrayEventHandlers
    $script:TrayIcon.Add_DoubleClick({ Show-MainWindow })
    Update-TrayPresentation
}

function Ensure-TrayIconReady {
    try {
        if (-not $script:TrayIcon -or -not $script:TrayMenu) {
            Initialize-TrayIcon
            return $true
        }

        Update-TrayPresentation
        if (-not $script:TrayIcon.Icon) {
            $script:TrayIcon.Icon = Resolve-AppTrayIcon
        }
        if (-not $script:TrayIcon.ContextMenuStrip) {
            $script:TrayIcon.ContextMenuStrip = $script:TrayMenu
        }
        return $true
    }
    catch {
        try {
            Initialize-TrayIcon
            Set-UiStatusMessage -Message (Get-LocalizedText "TrayRecovered")
            return $true
        }
        catch {
            return $false
        }
    }
}

function On-WindowMessage {
    param(
        [IntPtr]$Hwnd,
        [int]$Msg,
        [IntPtr]$WParam,
        [IntPtr]$LParam,
        [ref]$Handled
    )

    if ($Msg -eq $activateMessage) {
        Show-MainWindow
        $Handled.Value = $true
        return [IntPtr]::Zero
    }
    if ($Msg -eq [int]$script:TaskbarCreatedMessage) {
        try {
            Initialize-TrayIcon
            Update-StartupMenuState
            Update-TrayPresentation
            Set-UiStatusMessage -Message (Get-LocalizedText "TrayRecovered")
        }
        catch {
            Set-SettingsFeedback -Message (Get-LocalizedText "TrayUnavailableKeepWindow") -Tone "warning"
        }
    }
    elseif ($Msg -eq 0x001A -and $script:TrayIcon) { # WM_SETTINGCHANGE
        $script:AppTrayIconName = $null
        $script:TrayIcon.Icon = Resolve-AppTrayIcon
    }

    return [IntPtr]::Zero
}

$script:WindowMessageHook = [System.Windows.Interop.HwndSourceHook]{
    param(
        [IntPtr]$Hwnd,
        [int]$Msg,
        [IntPtr]$WParam,
        [IntPtr]$LParam,
        [ref]$Handled
    )

    On-WindowMessage -Hwnd $Hwnd -Msg $Msg -WParam $WParam -LParam $LParam -Handled ([ref]$Handled.Value)
}

function Show-CompactWindow {
    if ($script:FullWindowBounds) { return }
    $script:FullWindowBounds = $window.RestoreBounds
    $window.WindowState = "Normal"
    $controls.FullView.Visibility = "Collapsed"
    $controls.CompactView.Visibility = "Visible"
    $window.ResizeMode = "CanMinimize"
    $window.MinWidth = 260
    $window.MinHeight = 90
    $window.Width = 290
    $window.Height = 98
}

function Show-MainWindow {
    $restoreState = $script:LastFullWindowState
    $window.Show()
    $window.WindowState = "Normal"
    if ($script:FullWindowBounds) {
        $bounds = $script:FullWindowBounds
        $script:FullWindowBounds = $null
        $controls.CompactView.Visibility = "Collapsed"
        $controls.FullView.Visibility = "Visible"
        $window.ResizeMode = "CanResize"
        $window.MinWidth = 860
        $window.MinHeight = 640
        $window.Width = $bounds.Width
        $window.Height = $bounds.Height
        $window.Left = $bounds.Left
        $window.Top = $bounds.Top
    }
    $window.WindowState = $restoreState
    $window.Activate() | Out-Null
    $window.Topmost = $true
    $window.Topmost = $false
}

function Hide-ToTray {
    param([string]$Reason = "Codex Monitor is still running in the tray.")

    if (-not (Ensure-TrayIconReady) -or -not $script:TrayIcon.Visible) {
        Set-UiStatusMessage -Message (Get-LocalizedText "TrayUnavailableKeepWindow")
        Set-SettingsFeedback -Message (Get-LocalizedText "TrayUnavailableKeepWindow") -Tone "warning"
        return
    }

    $window.Hide()
    Set-UiStatusMessage -Message $Reason
    Show-TrayBalloon -Title "Codex Monitor" -Text $Reason
}

function Switch-UiMonitor {
    $stop = [bool]$script:LastStatus.monitorState.running
    if ($stop -and -not $window.IsVisible) { Show-MainWindow }
    Invoke-UiAction -Label $controls.StartButton.Content -Action {
        $paths = Get-CodexMonitorPaths
        $command = if ($stop) { $paths.MonitorStop } else { $paths.MonitorStart }
        & $command -ConfigPath $paths.MonitorConfig | Out-Null
    }
}

function Switch-UiDashboard {
    $stop = $script:LastStatus.dashboardState.running -or $script:LastStatus.dashboardState.processRunning
    Invoke-UiAction -Label $controls.StartDashboardButton.Content -Action {
        $paths = Get-CodexMonitorPaths
        $command = if ($stop) { $paths.DashboardStop } else { $paths.DashboardStart }
        & $command -Port $script:CurrentPort | Out-Null
    }
}

function Stop-UiServices {
    if (-not $window.IsVisible) { Show-MainWindow }
    Invoke-UiAction -Label (Get-LocalizedText "StopServices") -Action { Stop-CodexMonitorServices }
}

function Restart-UiServices {
    Invoke-UiAction -Label (Get-LocalizedText "RestartServices") -Action {
        $paths = Get-CodexMonitorPaths
        $state = Get-CodexMonitorStatusData -Port $script:CurrentPort
        Stop-CodexMonitorServices
        if ($state.monitorState.running) { & $paths.MonitorStart -ConfigPath $paths.MonitorConfig | Out-Null }
        if ($state.dashboardState.processRunning -and $state.config.dashboardEnabled) {
            & $paths.DashboardStart -Port $script:CurrentPort | Out-Null
        }
    }
}

function Exit-MonitorWindow {
    $script:AllowExit = $true
    $window.Close()
}

function Test-BarkDeviceUrl {
    param([string]$Url)

    $uri = $null
    $value = $Url.Trim()
    if ($value -notmatch '^https?://[^\s\\]+$' -or
        -not [Uri]::TryCreate($value, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Query -or $uri.Fragment) { return $false }

    # The sender posts to the device endpoint. Self-hosted servers can use a path prefix.
    $path = [Uri]::UnescapeDataString($uri.AbsolutePath.Trim('/'))
    if (-not $path -or $path -match '(^|/)(your-device-key|your_key|你的设备密钥)$') { return $false }
    return $uri.Host -ne 'api.day.app' -or $path -match '^[a-zA-Z0-9_-]+$'
}

function Set-BarkSetupLanguage {
    param($Form)
    $script:UiLanguage = $Form.FindName("SetupLanguage").SelectedItem.Tag
    $saveLabel = if ($Form.Owner) { Get-LocalizedText "SetupGuideSave" } else { Get-LocalizedText "BarkSetupStart" }
    $Form.FindName("Heading").Text = Get-LocalizedText "BarkSetupTitle"
    $Form.FindName("Instructions").ItemsSource = @(
        foreach ($step in 1..4) {
            [pscustomobject]@{ Number = $step; Text = Get-LocalizedText "BarkSetupStep$step" $saveLabel }
        }
    )
    $Form.FindName("TestHint").Text = Get-LocalizedText "BarkSetupTestHint"
    $Form.FindName("DeviceEye").ToolTip = if ($Form.FindName("DeviceUrl").Visibility -eq 'Visible') { Get-LocalizedText 'MaskLink' } else { Get-LocalizedText 'RevealLink' }
    $Form.FindName("DeviceLabel").Text = Get-LocalizedText "BarkUrl"
    $Form.FindName("Example").Text = Get-LocalizedText "BarkUrlHint"
    $Form.FindName("Quit").Content = if ($Form.Owner) { Get-LocalizedText "SetupGuideCancel" } else { Get-LocalizedText "TrayExit" }
    $Form.FindName("Save").Content = $saveLabel
    $feedback = $Form.FindName("Feedback")
    if ($feedback.Tag) { $feedback.Text = Get-LocalizedText $feedback.Tag }
}

function New-BarkSetupWindow {
    param([Windows.Window]$Owner)

    $markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        WindowStartupLocation="CenterScreen" ResizeMode="NoResize" Width="486"
        SizeToContent="Height" Background="White" UseLayoutRounding="True"
        FocusManager.FocusedElement="{Binding ElementName=DeviceMask}">
    <StackPanel Margin="26,24">
        <DockPanel Margin="0,0,0,20">
            <ComboBox Name="SetupLanguage" DockPanel.Dock="Right" SelectedValuePath="Tag" Width="164"
                      AutomationProperties.Name="语言 / Language">
                <ComboBoxItem Tag="zh-CN" Content="简体中文"/>
                <ComboBoxItem Tag="en-US" Content="English"/>
            </ComboBox>
            <Label Target="{Binding ElementName=SetupLanguage}" Content="语言 / Language" VerticalAlignment="Center"
                   FontSize="13" Foreground="#475569" Padding="0"/>
        </DockPanel>
        <TextBlock Name="Heading" FontSize="21" FontWeight="SemiBold" Foreground="#103D39"/>
        <ItemsControl Name="Instructions" Margin="0,14,0,10">
            <ItemsControl.ItemTemplate>
                <DataTemplate>
                    <DockPanel Margin="0,0,0,9">
                        <Border DockPanel.Dock="Left" VerticalAlignment="Top" Width="21" Height="21"
                                CornerRadius="11" Background="#E7F5F1" Margin="0,0,10,0">
                            <TextBlock Text="{Binding Number}" Foreground="#16665C" FontSize="12"
                                       FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <TextBlock Text="{Binding Text}" TextWrapping="Wrap" LineHeight="21"
                                   FontSize="13" Foreground="#33475B"/>
                    </DockPanel>
                </DataTemplate>
            </ItemsControl.ItemTemplate>
        </ItemsControl>
        <TextBlock Name="DeviceLabel" FontWeight="SemiBold" Foreground="#1F2937" Margin="0,0,0,7"/>
        <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="46"/></Grid.ColumnDefinitions>
            <Border Background="White" BorderBrush="#D6E0E8" BorderThickness="1" CornerRadius="10">
                <PasswordBox Name="DeviceMask" Background="Transparent" BorderThickness="0" Padding="12,8" MinHeight="40"
                             FontSize="12.5" Foreground="#33475B" VerticalContentAlignment="Center" AutomationProperties.Name="Bark URL"/>
            </Border>
            <Button Name="DeviceEye" Grid.Column="1" Margin="6,0,0,0" Padding="5,0" Cursor="Hand"
                    AutomationProperties.Name="{Binding ToolTip, RelativeSource={RelativeSource Self}}">
                <Path Stroke="#476273" StrokeThickness="1.4" StrokeLineJoin="Round" Data="M1,8 Q10,-5 19,8 Q10,21 1,8 M13,8 A3,3 0 1 1 7,8 A3,3 0 1 1 13,8"/>
            </Button>
            <TextBox Visibility="Collapsed" IsUndoEnabled="False" Name="DeviceUrl" Padding="7,8" VerticalContentAlignment="Center"
                     AutomationProperties.LabeledBy="{Binding ElementName=DeviceLabel}"/>
            <TextBlock Name="Example" Margin="19,0" VerticalAlignment="Center"
                       Foreground="#697B90" IsHitTestVisible="False" FontSize="12.5"/>
        </Grid>
        <Grid Margin="0,8,0,16">
            <TextBlock Name="Feedback" Foreground="#B42318" MinHeight="18" TextWrapping="Wrap"/>
            <TextBlock Name="TestHint" FontSize="12" Foreground="#586D80" TextWrapping="Wrap">
                <TextBlock.Style>
                    <Style TargetType="TextBlock">
                        <Setter Property="Visibility" Value="Collapsed"/>
                        <Style.Triggers>
                            <DataTrigger Binding="{Binding Text, ElementName=Feedback}" Value="">
                                <Setter Property="Visibility" Value="Visible"/>
                            </DataTrigger>
                        </Style.Triggers>
                    </Style>
                </TextBlock.Style>
            </TextBlock>
        </Grid>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
            <Button Name="Quit" IsCancel="True" Margin="0,0,10,0" MinWidth="80"/>
            <Button Name="Save" IsDefault="True" Margin="0" MinWidth="134"/>
        </StackPanel>
    </StackPanel>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Parse($markup)
    $dialog.Icon = $window.Icon
    $dialog.Title = $window.Title
    if ($Owner) {
        $dialog.Owner = $Owner
        $dialog.WindowStartupLocation = "CenterOwner"
        $dialog.ShowInTaskbar = $false
    }
    $language = $dialog.FindName("SetupLanguage")
    $language.Style = $window.Resources["PreferenceChoice"]
    $language.SelectedValue = $script:UiLanguage
    Set-BarkSetupLanguage -Form $dialog
    $language.Add_SelectionChanged({
        param($sender, $eventArgs)
        Set-BarkSetupLanguage -Form ([Windows.Window]::GetWindow($sender))
    })
    $dialog.FindName("Quit").Style = $window.Resources["SecondaryActionButtonStyle"]
    Initialize-SecretField $dialog.FindName("DeviceUrl") $dialog.FindName("DeviceMask") $dialog.FindName("DeviceEye")
    $dialog.FindName("DeviceUrl").Style = $window.Resources["PreferenceTextBoxStyle"]
    $dialog.FindName("DeviceUrl").Add_TextChanged({
        param($sender, $eventArgs)
        $form = [Windows.Window]::GetWindow($sender)
        $form.FindName("Example").Visibility = if ($sender.Text) { "Collapsed" } else { "Visible" }
        $form.FindName("Feedback").Tag = $null
        $form.FindName("Feedback").Text = ""
    })
    $save = $dialog.FindName("Save")
    $save.Style = $window.Resources["PrimaryActionButtonStyle"]
    $save.Add_Click({
        param($sender, $eventArgs)
        $form = [Windows.Window]::GetWindow($sender)
        $field = $form.FindName("DeviceUrl")
        if (-not (Test-BarkDeviceUrl $field.Text)) {
            $form.FindName("Feedback").Tag = "BarkUrlInvalid"
            $form.FindName("Feedback").Text = Get-LocalizedText "BarkUrlInvalid"
            if ($field.Visibility -eq 'Visible') { $null = $field.Focus() } else { $null = $field.Tag.Focus() }
            return
        }
        try {
            # Save language before the device link, which marks setup as complete.
            $choices = $script:WindowActions.Clone()
            $choices.language = $form.FindName("SetupLanguage").SelectedValue
            Write-CodexMonitorJsonFile -Path $script:WindowSettingsPath -Value $choices
            $null = Save-CodexMonitorAppSettings -BarkUrl $field.Text -DashboardPort (Resolve-CodexMonitorDashboardPort)
            $script:WindowActions = $choices
        }
        catch {
            $form.FindName("Feedback").Tag = "BarkSetupSaveFailed"
            $form.FindName("Feedback").Text = Get-LocalizedText "BarkSetupSaveFailed"
            return
        }
        $form.DialogResult = $true
    })
    return $dialog
}

function Show-SetupGuide {
    if ($script:GuideOpen) { return }
    $originalLanguage = $script:UiLanguage
    $script:GuideOpen = $true
    try {
        $guide = New-BarkSetupWindow -Owner $window
        $guide.FindName("DeviceUrl").Text = $controls.BarkUrlTextBox.Text
        if ($guide.ShowDialog() -ne $true) { return }
    }
    finally {
        $script:UiLanguage = $originalLanguage
        $script:GuideOpen = $false
    }

    # Only the device URL and language belong to the guide. Keep any unsaved port edit.
    $controls.BarkUrlTextBox.Text = $guide.FindName("DeviceUrl").Text.Trim()
    if ($script:WindowActions.language -ne $originalLanguage) {
        Set-UiLanguage -Language $script:WindowActions.language
        if ($script:LastStatus) { Update-UiFromStatus -UseLastStatus }
    }
    Set-SettingsFeedback -Message (Get-LocalizedText "NotificationSettingsSaved") -Tone "success"
}

function New-WindowClosePrompt {
    $markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    WindowStartupLocation="CenterOwner" ShowInTaskbar="False" ResizeMode="NoResize"
    Width="464" SizeToContent="Height" Background="White" UseLayoutRounding="True"
    FocusManager.FocusedElement="{Binding ElementName=Minimize}">
    <StackPanel>
        <DockPanel Margin="24,24,24,22">
            <Border DockPanel.Dock="Left" Width="40" Height="40" CornerRadius="20" Background="#E7F5F1"
                    VerticalAlignment="Top" Margin="0,0,16,0">
                <Canvas Width="22" Height="22">
                    <Rectangle Canvas.Left="1" Canvas.Top="2" Width="20" Height="17" RadiusX="3" RadiusY="3"
                               Stroke="#16665C" StrokeThickness="1.6"/>
                    <Path Data="M2,7 H20 M8,15 H14" Stroke="#16665C" StrokeThickness="1.6" StrokeEndLineCap="Round" StrokeStartLineCap="Round"/>
                </Canvas>
            </Border>
            <StackPanel>
                <TextBlock Name="Heading" TextWrapping="Wrap" FontSize="18" FontWeight="SemiBold" Foreground="#14202B"/>
                <TextBlock Name="Explanation" Margin="0,8,0,0" TextWrapping="Wrap" FontSize="13"
                           LineHeight="21" Foreground="#475569"/>
                <CheckBox Name="Remember" Margin="0,17,0,0" FontSize="12.5" Foreground="#34485C" VerticalContentAlignment="Center"/>
            </StackPanel>
        </DockPanel>
        <Border Background="#F6F8FA" BorderThickness="0,1,0,0" BorderBrush="#E2E8EF" Padding="22,15">
            <StackPanel HorizontalAlignment="Right" Orientation="Horizontal">
                <Button Name="Minimize" MinWidth="108" Padding="18,8" IsDefault="True" Margin="0,0,10,0"/>
                <Button Name="Exit" MinWidth="126" Padding="18,8" Margin="0"/>
            </StackPanel>
        </Border>
    </StackPanel>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Parse($markup)
    $dialog.Owner = $window
    $dialog.Icon = $window.Icon
    $dialog.Title = $window.Title
    $dialog.FindName("Heading").Text = Get-LocalizedText "ClosePrompt"
    $dialog.FindName("Explanation").Text = Get-LocalizedText "ClosePromptHint"
    $dialog.FindName("Remember").Content = Get-LocalizedText "RememberClose"
    $minimize = $dialog.FindName("Minimize")
    $exitButton = $dialog.FindName("Exit")
    $minimize.Style = $window.Resources["PrimaryActionButtonStyle"]
    $exitButton.Style = $window.Resources["SecondaryActionButtonStyle"]
    $minimize.Content = Get-LocalizedText "MinimizeWindow"
    $exitButton.Content = Get-LocalizedText "ExitServices"
    $minimize.Tag = "minimize"
    $exitButton.Tag = "exit"
    $onChoice = {
        param($sender, $eventArgs)
        $form = [Windows.Window]::GetWindow($sender)
        $form.Tag = $sender.Tag
        $form.DialogResult = $true
    }
    $minimize.Add_Click($onChoice)
    $exitButton.Add_Click($onChoice)
    $dialog.Add_PreviewKeyDown({
        param($sender, $e)
        if ($e.Key -eq "Escape") { $e.Handled = $true; $sender.DialogResult = $false }
    })
    return $dialog
}

function Show-WindowClosePrompt {
    $dialog = New-WindowClosePrompt
    if ($dialog.ShowDialog() -eq $true) {
        return [pscustomobject]@{ Action = $dialog.Tag; Remember = [bool]$dialog.FindName("Remember").IsChecked }
    }
}

function Invoke-WindowCloseChoice {
    $choice = $script:WindowActions.closeAction
    if ($choice -eq "ask") {
        $answer = Show-WindowClosePrompt
        if (-not $answer) { return }
        $choice = $answer.Action
        if ($answer.Remember) {
            # The same preference handler saves the choice and restores it on write failure.
            $controls.CloseChoice.SelectedValue = $choice
            if ($script:WindowActions.closeAction -ne $choice) { return }
        }
    }
    if ($choice -eq "exit") { Exit-MonitorWindow }
    elseif ($choice -eq "minimize") { $window.WindowState = "Minimized" }
}

function Sync-WindowChoices {
    $script:ApplyingWindowActions = $true
    try {
        $controls.HideOnLaunch.IsChecked = -not $script:WindowActions.showOnLaunch
        $controls.LanguageChoice.SelectedValue = $script:WindowActions.language
        $controls.TrayChoice.SelectedValue = $script:WindowActions.trayMode
        $controls.MinimizeChoice.SelectedValue = $script:WindowActions.minimize
        $controls.CloseChoice.SelectedValue = $script:WindowActions.closeAction
    }
    finally { $script:ApplyingWindowActions = $false }
}

function Initialize-WindowActions {
    if (Test-Path -LiteralPath $script:WindowSettingsPath) {
        $saved = Read-CodexMonitorJsonFile -Path $script:WindowSettingsPath -Description "window settings"
        if ($saved.minimize -in @("tray", "compact", "taskbar")) { $script:WindowActions.minimize = $saved.minimize }
        if ($saved.showOnLaunch -is [bool]) { $script:WindowActions.showOnLaunch = $saved.showOnLaunch }
        if ($saved.language -in @("zh-CN","en-US")) { $script:WindowActions.language = $saved.language }
        if ($saved.trayMode -in @("combined","monitor","dashboard")) { $script:WindowActions.trayMode = $saved.trayMode }
        if ($saved.closeAction -in @("ask", "minimize", "exit")) { $script:WindowActions.closeAction = $saved.closeAction }
    }
}

function Save-WindowChoices {
    if ($script:ApplyingWindowActions) { return }
    $actions = @{
        minimize = $controls.MinimizeChoice.SelectedItem.Tag
        closeAction = $controls.CloseChoice.SelectedItem.Tag
        showOnLaunch = -not $controls.HideOnLaunch.IsChecked
        language = $controls.LanguageChoice.SelectedItem.Tag
        trayMode = $controls.TrayChoice.SelectedItem.Tag
    }
    try {
        Write-CodexMonitorJsonFile -Path $script:WindowSettingsPath -Value $actions
        $script:WindowActions = $actions
        if ($actions.language -ne $script:UiLanguage) {
            Set-UiLanguage -Language $actions.language
            Update-UiFromStatus -UseLastStatus
            if (-not $script:AutoRefreshFailureCount) { Reset-AutoRefreshFailureState }
        }
        if ($actions.trayMode -ne $script:TrayIconMode) {
            Set-TrayMode -Mode $actions.trayMode
            Update-TrayPresentation
        }
        Set-UiStatusMessage -Message (Get-LocalizedText "WindowChoicesSaved")
    }
    catch {
        Sync-WindowChoices
        Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel (Get-LocalizedText "Behavior")
    }
}

function Invoke-UiAction {
    param(
        [string]$Label,
        [scriptblock]$Action
    )

    try {
        Set-UiBusyState -Busy $true
        Set-UiStatusMessage -Message "$Label..."
        Set-SettingsFeedback -Message "$Label..." -Tone "progress"
        & $Action | Out-Null
        Update-UiFromStatus
        $message = Get-LocalizedText "ActionCompleted" $Label
        Set-UiStatusMessage -Message $message
        Set-SettingsFeedback -Message $message -Tone "success"
        Clear-UiErrorState
    }
    catch {
        $script:LastErrorRecord = $_
        Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel $Label
    }
    finally {
        Set-UiBusyState -Busy $false
        Update-UiButtonState
    }
}

$controls.DashboardToggle.Add_Click({
    try {
        Set-CodexMonitorDashboardEnabled -Enabled $controls.DashboardToggle.IsChecked
        Update-UiFromStatus
        Set-UiStatusMessage -Message (Get-LocalizedText "DashboardChoiceSaved")
    }
    catch {
        $controls.DashboardToggle.IsChecked = (Get-CodexMonitorConfig).dashboardEnabled
        Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel (Get-LocalizedText "EnableWebDashboard")
    }
})
$controls.ExpandButton.Add_Click({ Show-MainWindow })
$controls.MinimizeChoice.Add_SelectionChanged({ Save-WindowChoices })
$controls.HideOnLaunch.Add_Click({ Save-WindowChoices })
$controls.LanguageChoice.Add_SelectionChanged({ if (-not $script:SuppressLanguageHandler) { Save-WindowChoices } })
$controls.TrayChoice.Add_SelectionChanged({ if (-not $script:SuppressTrayModeHandler) { Save-WindowChoices } })
$controls.CloseChoice.Add_SelectionChanged({ Save-WindowChoices })
$controls.StartButton.Add_Click({ Switch-UiMonitor })
$controls.StartDashboardButton.Add_Click({ Switch-UiDashboard })
$controls.StopButton.Add_Click({ Stop-UiServices })
$controls.RestartButton.Add_Click({ Restart-UiServices })
$controls.OpenButton.Add_Click({
    Invoke-UiAction -Label (Get-LocalizedText "OpeningDashboard") -Action {
        Open-CodexMonitorDashboard -Port $script:CurrentPort
    }
})
$controls.TestButton.Add_Click({
    Invoke-UiAction -Label (Get-LocalizedText "SendingTestNotification") -Action {
        $config = Get-CodexMonitorConfig
        & $config.barkScriptPath -Title "Codex test" -Body "Bark path is working." | Out-Null
    }
})
$controls.RefreshButton.Add_Click({
    # Invoke-UiAction performs a full refresh after the action.
    Invoke-UiAction -Label (Get-LocalizedText "RefreshingStatus") -Action {}
})
$controls.CopyLogButton.Add_Click({
    Set-ClipboardText -Text $script:RawLog -SuccessMessage (Get-LocalizedText "RecentLogCopied")
})
    $controls.OpenLogButton.Add_Click({
        Invoke-UiAction -Label (Get-LocalizedText "OpeningLogFile") -Action {
            if (-not $script:LastStatus) {
                $null = Get-CodexMonitorStatusData -Port $script:CurrentPort -TailLines 24
            }
            Open-PathIfExists -Path $script:LastStatus.config.logPath -MissingMessage (Get-LocalizedText "MonitorLogMissing")
        }
    })
    $controls.ClearRebuildButton.Add_Click({
        Invoke-UiAction -Label (Get-LocalizedText "ClearingAndRebuilding") -Action {
            $result = Invoke-CodexMonitorCleanupAndRebuild -Port $script:CurrentPort
            if ($result -and $result.archivedCount -ge 0) {
                Set-SettingsFeedback -Message (Get-LocalizedText "CleanupRebuildCompleted" $result.archivedCount) -Tone "success"
            }
            else {
                Set-SettingsFeedback -Message (Get-LocalizedText "CleanupRebuildFallback") -Tone "success"
            }
        }
    })
$controls.CopyNotesButton.Add_Click({
    $notesText = "{0}{1}{1}{2}" -f $controls.ErrorSummary.Text, [Environment]::NewLine, $controls.ErrorDetails.Text
    Set-ClipboardText -Text $notesText -SuccessMessage (Get-LocalizedText "SystemNotesCopied")
})
$controls.OpenStateButton.Add_Click({
    Invoke-UiAction -Label (Get-LocalizedText "OpeningStateFile") -Action {
        if (-not $script:LastStatus) {
            $null = Get-CodexMonitorStatusData -Port $script:CurrentPort -TailLines 24
        }
        Open-PathIfExists -Path $script:LastStatus.config.statePath -MissingMessage (Get-LocalizedText "StateFileMissing")
    }
})
$controls.SetupGuideButton.Add_Click({ Show-SetupGuide })
$controls.SaveSettingsButton.Add_Click({
    if (-not (Test-BarkDeviceUrl $controls.BarkUrlTextBox.Text)) {
        Set-SettingsFeedback -Message (Get-LocalizedText "BarkUrlInvalid") -Tone "warning"
        return
    }
    Invoke-UiAction -Label (Get-LocalizedText "SavingNotificationSettings") -Action {
        $barkUrl = $controls.BarkUrlTextBox.Text
        $portText = $controls.DashboardPortTextBox.Text
        $parsedPort = 0
        $previousPort = $script:CurrentPort

        if (-not [int]::TryParse($portText, [ref]$parsedPort)) {
            throw (Get-LocalizedText "DashboardPortInteger")
        }

        $savedSettings = Save-CodexMonitorAppSettings -BarkUrl $barkUrl -DashboardPort $parsedPort
        $script:CurrentPort = [int]$savedSettings.dashboardPort
        $controls.BarkUrlTextBox.Text = [string]$savedSettings.barkUrl
        $controls.DashboardPortTextBox.Text = [string]$savedSettings.dashboardPort

        if ($script:LastStatus -and $script:LastStatus.dashboardState.running -and $previousPort -ne $script:CurrentPort) {
            Set-UiStatusMessage -Message (Get-LocalizedText "SettingsSavedRestartRequired")
            Set-SettingsFeedback -Message (Get-LocalizedText "SettingsSavedRestartApply") -Tone "warning"
        }
        else {
            Set-SettingsFeedback -Message (Get-LocalizedText "NotificationSettingsSaved") -Tone "success"
        }
    }
})

$controls.MenuTrayItem.Add_Click({
    Hide-ToTray -Reason (Get-LocalizedText "StillRunningInTray")
})
$controls.MenuExitItem.Add_Click({
    Exit-MonitorWindow
})

$controls.StartupMenuItem.Add_Click({
    if ($script:SuppressStartupHandler) { return }

    if ($controls.StartupMenuItem.IsChecked) {
        Invoke-UiAction -Label (Get-LocalizedText "EnablingStartup") -Action {
            Install-CodexMonitorStartup -Tray -DashboardPort $script:CurrentPort
        }
    }
    else {
        Invoke-UiAction -Label (Get-LocalizedText "DisablingStartup") -Action {
            Uninstall-CodexMonitorStartup
        }
    }
})

Initialize-SecretField $controls.BarkUrlTextBox $window.FindName("BarkMask") $window.FindName("BarkEye")
$window.Add_IsVisibleChanged({
    if (-not $window.IsVisible -and $controls.BarkUrlTextBox.Visibility -eq 'Visible') {
        $window.FindName("BarkEye").RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    }
})
$controls.Pages.Add_SelectionChanged({
    param($sender,$e)
    if ($e.OriginalSource -eq $sender -and -not $controls.SettingsPage.IsSelected -and $controls.BarkUrlTextBox.Visibility -eq 'Visible') {
        $window.FindName("BarkEye").RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    }
})
$timer = [System.Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromSeconds($RefreshSeconds)
$timer.Add_Tick({
    if ($script:UiBusy -or $script:ClosePending -or $script:GuideOpen) { return }
    if ($controls.MinimizeChoice.IsDropDownOpen -or $controls.CloseChoice.IsDropDownOpen -or
        $controls.TrayChoice.IsDropDownOpen -or $controls.LanguageChoice.IsDropDownOpen -or
        $window.FindName('SoundChoice').IsDropDownOpen -or $window.FindName('StartupPolicy').IsDropDownOpen -or
        $window.FindName('SummaryLength').IsDropDownOpen) { return }

    try {
        if (-not $window.IsVisible -or $window.WindowState -eq [System.Windows.WindowState]::Minimized) {
            $monitor = Get-CodexMonitorProcessState -PidPath $script:LastStatus.config.pidPath
            if (-not $monitor.running -and $script:LastStatus.monitorState.running) {
                if (-not $window.IsVisible) { Show-MainWindow }
                Update-UiFromStatus
            }
            return
        }

        # Avoid snapshot exports, port probes and Task Scheduler queries while editing preferences.
        # Keep the service indicators live and resume full polling on the overview.
        if (($controls.SettingsPage.IsSelected -or $window.FindName("RulesPage").IsSelected) -and $script:LastStatus -and -not $script:AutoRefreshFailureCount) {
            $monitor = Get-CodexMonitorProcessState -PidPath $script:LastStatus.config.pidPath
            $dashboard = Get-CodexMonitorProcessState -PidPath (Get-CodexMonitorPaths).DashboardPid
            if ($monitor.running -eq $script:LastStatus.monitorState.running -and
                $dashboard.running -eq $script:LastStatus.dashboardState.processRunning) { return }
        }
        Update-UiFromStatus -Automatic
        Reset-AutoRefreshFailureState
        Set-UiStatusMessage -Message (Get-LocalizedText "AutoRefreshedAt" (Get-Date).ToString("HH:mm:ss"))
        Clear-UiErrorState
    }
    catch {
        Handle-AutoRefreshFailure -ErrorRecord $_
    }
})

$scrollFade = [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
$null = $scrollFade.KeyFrames.Add([Windows.Media.Animation.DiscreteDoubleKeyFrame]::new(1, [TimeSpan]::Zero))
$null = $scrollFade.KeyFrames.Add([Windows.Media.Animation.DiscreteDoubleKeyFrame]::new(1, [TimeSpan]::FromMilliseconds(700)))
$null = $scrollFade.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new(0, [TimeSpan]::FromMilliseconds(950)))
$scrollFade.FillBehavior = "Stop"
$scrollFade.Freeze()
$window.AddHandler([Windows.Controls.ScrollViewer]::ScrollChangedEvent, [Windows.Controls.ScrollChangedEventHandler]{
    param($sender, $eventArgs)
    $viewer = $eventArgs.OriginalSource
    if ($viewer -isnot [Windows.Controls.ScrollViewer]) { return }
    foreach ($axis in "Vertical", "Horizontal") {
        $bar = $viewer.Template.FindName("PART_${axis}ScrollBar", $viewer)
        if (-not $bar) { continue }
        $bar.Style = $window.Resources["IdleScrollBar"]
        if ($eventArgs.("${axis}Change") -ne 0 -and -not $bar.IsMouseOver) {
            $bar.BeginAnimation([Windows.UIElement]::OpacityProperty, $scrollFade)
        }
    }
}, $true)
$window.Add_StateChanged({
    if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
        switch ($script:WindowActions.minimize) {
            "tray" { Hide-ToTray -Reason (Get-LocalizedText "StillRunningInTray") }
            "compact" { Show-CompactWindow }
        }
    }
    elseif (-not $script:FullWindowBounds) {
        $script:LastFullWindowState = $window.WindowState
    }
})
$window.Add_Closing({
    param($sender, $eventArgs)
    if (-not $script:AllowExit -and $script:WindowActions.closeAction -ne "exit") {
        $eventArgs.Cancel = $true
        if (-not $script:ClosePending) {
            $script:ClosePending = $true
            # Leave the Closing event before showing a modal dialog or minimizing WPF.
            $null = $window.Dispatcher.BeginInvoke([Action]{
                try { Invoke-WindowCloseChoice }
                finally { $script:ClosePending = $false }
            })
        }
        return
    }
    try {
        $paths = Get-CodexMonitorPaths
        & $paths.MonitorStop -ConfigPath $paths.MonitorConfig | Out-Null
        if (Test-Path -LiteralPath $paths.DashboardPid) {
            & $paths.DashboardStop -Port $script:CurrentPort | Out-Null
        }
    }
    catch {
        $script:AllowExit = $false
        $eventArgs.Cancel = $true
        Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel (Get-LocalizedText "StopServices")
    }
})

$window.Add_SourceInitialized({
    $handle = ([System.Windows.Interop.WindowInteropHelper]::new($window)).Handle
    $script:WindowSource = [System.Windows.Interop.HwndSource]::FromHwnd($handle)
    if ($script:WindowSource -and $script:TaskbarCreatedMessage -gt 0 -and $script:WindowMessageHook) {
        $script:WindowSource.AddHook($script:WindowMessageHook)
        $script:activationWait = [CodexMonitorShellInterop]::Watch($activateSignal, $script:WindowSource.Handle, $activateMessage)
    }

    Sync-WindowChoices
    Apply-UiLanguage
    Ensure-TrayIconReady | Out-Null
    Set-TrayMode -Mode $script:WindowActions.trayMode
    Sync-UiSettingsFields
    try {
        Initialize-RuleSettings
        $paths = Get-CodexMonitorPaths
        & $paths.MonitorStart -ConfigPath $paths.MonitorConfig | Out-Null
        Update-UiFromStatus
        Clear-UiErrorState
        Reset-AutoRefreshFailureState
        Set-UiStatusMessage -Message (Get-LocalizedText "Ready")
    }
    catch {
        Show-UiDiagnosticError -ErrorRecord $_ -ActionLabel (Get-LocalizedText "InitialLoad")
    }

    $timer.Start()
    Show-TrayBalloon -Title "Codex Monitor" -Text (Get-LocalizedText "DesktopGuiReady")
})

$window.Add_Closed({
    $timer.Stop()
    if ($script:activationWait) { $null = $script:activationWait.Unregister($null) }
    if ($script:WindowSource) {
        try {
            if ($script:WindowMessageHook) {
                $script:WindowSource.RemoveHook($script:WindowMessageHook)
            }
        } catch {}
        $script:WindowSource = $null
    }
    Remove-TrayIconResources
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([System.Windows.Threading.DispatcherPriority]::Normal)
})

try {
    try { Initialize-WindowActions }
    catch { Set-UiStatusMessage -Message $_.Exception.Message }
    $script:UiLanguage = $script:WindowActions.language

    # Check the actual endpoint, not a first-run flag. Cancel before starting any services.
    try {
        $bark = Read-CodexMonitorJsonFile -Path $paths.BarkConfig -Description "Bark config file"
    }
    catch {
        $null = [Windows.MessageBox]::Show((Get-LocalizedText "BarkSetupReadFailed"), $window.Title)
        return
    }
    $needsSetup = -not (Test-BarkDeviceUrl $bark.barkUrl)
    if ($needsSetup -and (New-BarkSetupWindow).ShowDialog() -ne $true) { return }

    Initialize-TrayIcon
    $null = ([System.Windows.Interop.WindowInteropHelper]::new($window)).EnsureHandle()
    if ($needsSetup -or (-not $StartInTray -and $script:WindowActions.showOnLaunch) -or -not $script:TrayIcon.Visible) {
        $window.Show()
        $null = $window.Activate()
    }
    [System.Windows.Threading.Dispatcher]::Run()
}
finally {
    $activateSignal.Dispose()
    $trayMutex.ReleaseMutex()
    $trayMutex.Dispose()
}

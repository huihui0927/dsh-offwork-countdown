# 下班倒计时 · 桌面小女仆（独立于 DSH 的 WPF 小挂件）
# 透明无边框窗口 + 置顶 + 可拖动 + 托盘 + 右键菜单
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$PetPath = Join-Path $ScriptDir 'pet.png'
$ConfigPath = Join-Path $ScriptDir 'settings.json'

$DEF = @{ start = '09:30'; hours = 8; size = 0.6; x = -1; y = -1 }

function Clamp-Size([double]$v) {
  if ($v -lt 0.08) { return 0.08 }
  if ($v -gt 1.5) { return 1.5 }
  return [math]::Round($v / 0.02) * 0.02
}

function Parse-Clock([string]$v) {
  if ($v -match '^(\d{1,2}):(\d{2})$') {
    $h = [int]$Matches[1]; $m = [int]$Matches[2]
    if ($h -le 23 -and $m -le 59) { return [double]($h * 60 + $m) }
  }
  return $null
}

function Format-Clock([double]$minutes) {
  $m = [int]((($minutes % 1440) + 1440) % 1440)
  return ('{0:D2}:{1:D2}' -f [int][math]::Floor($m / 60), ($m % 60))
}

function Format-Remain([double]$ms) {
  $sec = [int][math]::Ceiling($ms / 1000)
  $h = [int][math]::Floor($sec / 3600)
  $m = [int][math]::Floor(($sec % 3600) / 60)
  $s = $sec % 60
  return ('{0:D2}:{1:D2}:{2:D2}' -f $h, $m, $s)
}

function Start-On([datetime]$day, [double]$clock) {
  return (New-Object datetime($day.Year, $day.Month, $day.Day, 0, 0, 0)).AddMinutes($clock)
}

# 与插件一致的时间窗口：优先命中“昨天”的班次，跨夜班也能算
function Get-View($cfg, [datetime]$now) {
  $clock = Parse-Clock $cfg.start
  if ($null -eq $clock) {
    return @{ phase = 'idle'; head = '未设置'; big = '--:--:--'; cap = '右键设置上班时间'; accent = 'idle' }
  }
  $todayStart = Start-On $now.Date $clock
  $yStart = $todayStart.AddDays(-1)
  $hours = [double]$cfg.hours
  $labels = if ($cfg.hours -eq 8) { '8 小时' } else { '8.5 小时' }

  $windows = @(
    @{ s = $yStart; e = $yStart.AddHours($hours) },
    @{ s = $todayStart; e = $todayStart.AddHours($hours) }
  )
  foreach ($w in $windows) {
    if ($now -ge $w.s -and $now -lt $w.e) {
      return @{ phase = 'working'; head = '距离下班'; big = (Format-Remain ($w.e - $now).TotalMilliseconds); cap = ((Format-Clock ($w.e.Hour * 60 + $w.e.Minute)) + ' 下班 · 干满 ' + $labels); accent = 'work' }
    }
  }
  if ($now -lt $todayStart) {
    return @{ phase = 'before'; head = '距离上班'; big = (Format-Remain ($todayStart - $now).TotalMilliseconds); cap = ((Format-Clock $clock) + ' 上班'); accent = 'before' }
  }
  $tEnd = $todayStart.AddHours($hours)
  return @{ phase = 'done'; head = '已到点'; big = (Format-Remain ($now - $tEnd).TotalMilliseconds); cap = ('加班 ' + $labels + ' 已满'); accent = 'done' }
}

function Read-Config {
  $cfg = @{}
  foreach ($k in $DEF.Keys) { $cfg[$k] = $DEF[$k] }
  if (Test-Path $ConfigPath) {
    try {
      $raw = Get-Content -Raw -Encoding UTF8 $ConfigPath | ConvertFrom-Json
      foreach ($k in $DEF.Keys) {
        if ($null -ne $raw.$k) { $cfg[$k] = $raw.$k }
      }
    } catch { }
  }
  $clock = Parse-Clock ([string]$cfg.start)
  if ($null -eq $clock) { $cfg.start = '' } else { $cfg.start = Format-Clock $clock }
  $cfg.hours = if ([double]$cfg.hours -eq 8.5) { 8.5 } else { 8 }
  $cfg.size = Clamp-Size ([double]$cfg.size)
  return $cfg
}

function Save-Config($cfg) {
  $out = [ordered]@{
    start = [string]$cfg.start
    hours = [double]$cfg.hours
    size  = [double]$cfg.size
    x     = [double]$cfg.x
    y     = [double]$cfg.y
  }
  ($out | ConvertTo-Json) | Set-Content -Path $ConfigPath -Encoding UTF8
}

$script:Cfg = Read-Config
$script:Size = [double]$script:Cfg.size

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="下班小女仆" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ShowInTaskbar="False" Topmost="True" ResizeMode="NoResize" SizeToContent="WidthAndHeight"
        FontFamily="Microsoft YaHei UI, Microsoft YaHei, Segoe UI" UseLayoutRounding="True">
    <Grid x:Name="Root" Width="250" Height="340" Background="Transparent">
      <Grid.LayoutTransform><ScaleTransform x:Name="RootScale" ScaleX="1" ScaleY="1"/></Grid.LayoutTransform>
      <Image x:Name="Pet" Width="250" Height="300" VerticalAlignment="Bottom" Stretch="Fill"
             RenderOptions.BitmapScalingMode="HighQuality" SnapsToDevicePixels="True"/>
      <Border x:Name="Board" Width="156" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,66"
              CornerRadius="13" BorderThickness="1.5" RenderTransformOrigin="0.5,0.5">
        <Border.RenderTransform><RotateTransform Angle="-2.2"/></Border.RenderTransform>
        <Border.Effect><DropShadowEffect BlurRadius="26" ShadowDepth="10" Direction="270" Opacity="0.42" Color="#1A2A4A"/></Border.Effect>
        <Border.BorderBrush><SolidColorBrush Color="#C4A870"/></Border.BorderBrush>
        <Border.Background>
          <LinearGradientBrush StartPoint="0.1,0" EndPoint="0.9,1">
            <GradientStop Color="#FFFDF6" Offset="0"/>
            <GradientStop Color="#FBF4E4" Offset="0.46"/>
            <GradientStop Color="#F2E8D2" Offset="1"/>
          </LinearGradientBrush>
        </Border.Background>
        <StackPanel Margin="8,9,8,8">
          <TextBlock x:Name="Head" Text="距离下班" FontSize="9.5" Foreground="#8D7351" HorizontalAlignment="Center"/>
          <TextBlock x:Name="Big" Text="--:--:--" FontSize="26" FontWeight="Bold" Foreground="#1F3A63"
                     HorizontalAlignment="Center" Typography.NumeralAlignment="Tabular"/>
          <TextBlock x:Name="Cap" Text="设置上班时间" FontSize="9.5" Foreground="#8B8F99"
                     HorizontalAlignment="Center" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
      </Border>
    </Grid>
</Window>
'@

$xml = [xml]$xaml
$reader = New-Object System.Xml.XmlNodeReader $xml
$win = [Windows.Markup.XamlReader]::Load($reader)
$petImg = $win.FindName('Pet')
$headTb = $win.FindName('Head')
$bigTb = $win.FindName('Big')
$capTb = $win.FindName('Cap')
$boardEl = $win.FindName('Board')
$rootEl = $win.FindName('Root')
$rootScale = $win.FindName('RootScale')

if (Test-Path $PetPath) {
  $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
  $bmp.BeginInit()
  $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
  $bmp.UriSource = New-Object Uri($PetPath)
  $bmp.EndInit()
  $petImg.Source = $bmp
}

function Apply-Size {
  $scale = [math]::Max(0.08, [math]::Min(1.5, [double]$script:Size))
  $script:Size = $scale
  $rootScale.ScaleX = $scale
  $rootScale.ScaleY = $scale
  $win.UpdateLayout()
}

function Get-Size {
  $w = $win.ActualWidth; $h = $win.ActualHeight
  if (-not ($w -gt 0)) { $w = 250 * $script:Size }
  if (-not ($h -gt 0)) { $h = 340 * $script:Size }
  return @{ W = $w; H = $h }
}

function Clamp-ToScreen {
  $wa = [System.Windows.SystemParameters]::WorkArea
  $d = Get-Size
  if ($win.Left -lt $wa.Left - 40) { $win.Left = $wa.Left }
  if ($win.Top -lt $wa.Top - 20) { $win.Top = $wa.Top }
  if ($win.Left + $d.W -gt $wa.Right + 40) { $win.Left = $wa.Right - $d.W }
  if ($win.Top + $d.H -gt $wa.Bottom + 40) { $win.Top = $wa.Bottom - $d.H }
  if ($win.Left -ne $win.Left) { $win.Left = $wa.Right - $d.W - 24 }
  if ($win.Top -ne $win.Top) { $win.Top = $wa.Bottom - $d.H - 24 }
}

function Set-Position-Default {
  $wa = [System.Windows.SystemParameters]::WorkArea
  $d = Get-Size
  $win.Left = $wa.Right - $d.W - 24
  $win.Top = $wa.Bottom - $d.H - 24
}

function Update-Ui {
  $v = Get-View $script:Cfg (Get-Date)
  $headTb.Text = $v.head
  $bigTb.Text = $v.big
  $capTb.Text = $v.cap
  switch ($v.accent) {
    'work' { $bigTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1F3A63') }
    'done' { $bigTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1C7A52') }
    'before' { $bigTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A6A1F') }
    default { $bigTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#98A2B3') }
  }
  $win.ToolTip = ($v.head + ' ' + $v.big + ' · ' + $v.cap)
  $script:LastView = $v
}

function Save-Position {
  $script:Cfg.x = $win.Left
  $script:Cfg.y = $win.Top
  Save-Config $script:Cfg
}

function Set-Size([double]$pct) {
  $script:Size = Clamp-Size ($pct / 100)
  Apply-Size
  Clamp-ToScreen
  $script:Cfg.size = $script:Size
  $script:Cfg.x = $win.Left
  $script:Cfg.y = $win.Top
  Save-Config $script:Cfg
}

function Set-Start([string]$text) {
  $clock = Parse-Clock $text
  if ($null -eq $clock) { return $false }
  $script:Cfg.start = Format-Clock $clock
  Save-Config $script:Cfg
  Update-Ui
  return $true
}

function Set-Hours([double]$h) {
  $script:Cfg.hours = if ($h -eq 8.5) { 8.5 } else { 8 }
  Save-Config $script:Cfg
  Update-Ui
}

# ---------- 错误兜底 ----------
function Report-Error([object]$err) {
  $msg = ''
  try { $msg = $err.Exception.Message } catch { $msg = [string]$err }
  try { $tray.ShowBalloonTip(4000, '下班小女仆', ('出错了：' + $msg), [System.Windows.Forms.ToolTipIcon]::Warning) } catch { }
  try { ('[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $msg + "`r`n" + ($err | Out-String)) | Add-Content -Path (Join-Path $PSScriptRoot 'error.log') -Encoding UTF8 } catch { }
}
function Guard([scriptblock]$body) {
  try { & $body } catch { Report-Error $_ }
}

# ---------- 输入时间的小对话框 ----------
function Show-Time-Dialog {
  try {
  $dlgXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="上班时间" Width="260" SizeToContent="Height" WindowStartupLocation="CenterScreen"
        ResizeMode="NoResize" FontFamily="Microsoft YaHei UI" Background="#FFFFFF" Topmost="True">
  <StackPanel Margin="16">
    <TextBlock Text="今天几点上班？（24 小时制，如 09:30）" Foreground="#5A6478" FontSize="12"/>
    <TextBox x:Name="Box" Margin="0,10,0,0" FontSize="20" Padding="6,4" HorizontalContentAlignment="Center"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="Ok" Content="确定" Width="72" Height="30" Margin="0,0,8,0" IsDefault="True"/>
      <Button x:Name="Cancel" Content="取消" Width="72" Height="30" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
  $d = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$dlgXaml)))
  $box = $d.FindName('Box')
  $box.Text = if ($script:Cfg.start) { $script:Cfg.start } else { '09:30' }
  $box.SelectAll()
  $box.Focus() | Out-Null
  $ok = $d.FindName('Ok')
  $cancel = $d.FindName('Cancel')
  $script:DlgValue = $null
  $ok.Add_Click({ Guard { $script:DlgValue = $box.Text; $d.Close() } })
  $cancel.Add_Click({ Guard { $d.Close() } })
  $d.ShowDialog() | Out-Null
  return $script:DlgValue
  } catch { Report-Error $_; return $null }
}

# ---------- 右键菜单 ----------
function Show-Menu([object]$sender, [object]$e) {
  $menu = New-Object System.Windows.Controls.ContextMenu
  $now = Get-Date
  $nowText = ('现在上班（{0:D2}:{1:D2}）' -f $now.Hour, $now.Minute)
  $miNow = New-Object System.Windows.Controls.MenuItem
  $miNow.Header = $nowText
  $miNow.Add_Click({ Guard { Set-Start (('{0:D2}:{1:D2}' -f (Get-Date).Hour, (Get-Date).Minute)) | Out-Null } })
  $menu.Items.Add($miNow) | Out-Null

  $miSet = New-Object System.Windows.Controls.MenuItem
  $miSet.Header = '设置上班时间…'
  $miSet.Add_Click({
      Guard {
        $v = Show-Time-Dialog
        if ($null -ne $v) { Set-Start ([string]$v) | Out-Null }
      }
    })
  $menu.Items.Add($miSet) | Out-Null

  $miHours = New-Object System.Windows.Controls.MenuItem
  $miHours.Header = '计薪时长'
  foreach ($h in 8, 8.5) {
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = ('{0} 小时' -f $h)
    $mi.IsCheckable = $true
    $mi.IsChecked = ([double]$script:Cfg.hours -eq [double]$h)
    $val = [double]$h
    $mi.Add_Click({ Guard { Set-Hours $val } }.GetNewClosure())
    $miHours.Items.Add($mi) | Out-Null
  }
  $menu.Items.Add($miHours) | Out-Null

  $miSize = New-Object System.Windows.Controls.MenuItem
  $miSize.Header = ('显示大小（当前 {0}% · {1}px）' -f [int][math]::Round($script:Size * 100), [int][math]::Round(250 * $script:Size))
  foreach ($pct in 8, 20, 30, 40, 50, 60, 75, 100, 125, 150) {
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = ('{0}%' -f $pct)
    $mi.IsCheckable = $true
    $mi.IsChecked = ([int][math]::Round($script:Size * 100) -eq $pct)
    $val = [double]$pct
    $mi.Add_Click({ Guard { Set-Size $val } }.GetNewClosure())
    $miSize.Items.Add($mi) | Out-Null
  }
  $menu.Items.Add($miSize) | Out-Null

  $menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null

  $miHide = New-Object System.Windows.Controls.MenuItem
  $miHide.Header = '收进托盘'
  $miHide.Add_Click({ Guard { $win.Hide() } })
  $menu.Items.Add($miHide) | Out-Null

  $miExit = New-Object System.Windows.Controls.MenuItem
  $miExit.Header = '退出'
  $miExit.Add_Click({ Guard { $win.Close() } })
  $menu.Items.Add($miExit) | Out-Null

  $menu.PlacementTarget = $win
  $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Mouse
  $menu.IsOpen = $true
}

# ---------- 托盘 ----------
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = [System.Drawing.SystemIcons]::Application
$tray.Text = '下班小女仆'
$tray.Visible = $true
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miShow = $trayMenu.Items.Add('显示 / 隐藏')
$miShow.Add_Click({ Guard { if ($win.IsVisible) { $win.Hide() } else { $win.Show(); $win.Activate() } } })
$miTraySet = $trayMenu.Items.Add('设置上班时间…')
$miTraySet.Add_Click({ Guard { $win.Show(); $win.Activate(); $v = Show-Time-Dialog; if ($null -ne $v) { Set-Start ([string]$v) | Out-Null } } })
$miTrayExit = $trayMenu.Items.Add('退出')
$miTrayExit.Add_Click({ Guard { $win.Close() } })
$tray.ContextMenuStrip = $trayMenu
$tray.Add_DoubleClick({ Guard { $win.Show(); $win.Activate() } })

# ---------- 交互 ----------
$win.Add_MouseLeftButtonDown({
    try {
      $win.DragMove()
      Save-Position
    } catch { }
  })
$win.Add_MouseRightButtonUp({ Show-Menu $win $null })
$win.Add_Closed({
    $tray.Visible = $false
    $tray.Dispose()
    [System.Windows.Application]::Current.Shutdown()
  })

# ---------- 置顶强化（Electron 宿主会抢 z 序） ----------
$topSig = @'
using System;
using System.Runtime.InteropServices;
public class OwpTop {
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
}
'@
if (-not ('OwpTop' -as [type])) { Add-Type -TypeDefinition $topSig }
$win.Add_Loaded({
    try {
      $handle = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
      [OwpTop]::SetWindowPos($handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013) | Out-Null
    } catch { }
  })

# 滚轮缩放
$win.Add_MouseWheel({
    $p = if ($args[1].Delta -gt 0) { $script:Size * 100 + 5 } else { $script:Size * 100 - 5 }
    Set-Size $p
    Update-Ui
  })

Apply-Size
if ($script:Cfg.x -ge 0 -and $script:Cfg.y -ge 0) {
  $win.Left = [double]$script:Cfg.x
  $win.Top = [double]$script:Cfg.y
  Clamp-ToScreen
} else {
  Set-Position-Default
}

Update-Ui
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(1)
$timer.Add_Tick({ Update-Ui })
$timer.Start()

$app = New-Object System.Windows.Application
$win.ShowDialog() | Out-Null

# 下班倒计时 · 桌面小女仆（独立于 DSH 的 WPF 小挂件）
# 透明无边框窗口 + 置顶 + 可拖动 + 托盘 + 右键菜单
param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:Version = '0.5.1'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$script:Root = $ScriptDir
$PetPath = Join-Path $ScriptDir 'pet.png'
$script:PetPath = $PetPath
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

$script:SingleMutex = New-Object System.Threading.Mutex($false, 'Local\DshOffWorkPet_Mutex')
$script:IsFirst = $true
try { $script:IsFirst = $script:SingleMutex.WaitOne(0) } catch { $script:IsFirst = $true }
if (-not $script:IsFirst -and -not $SelfTest) {
  try {
    $ev = [System.Threading.EventWaitHandle]::OpenExisting('Local\DshOffWorkPet_Show')
    $ev.Set() | Out-Null
    $ev.Dispose()
  } catch { }
  exit 0
}
$script:ShowEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, 'Local\DshOffWorkPet_Show')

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

function Hide-Widget {
  Log 'hide requested'
  if ($script:Mini) { return }
  $script:Mini = $true
  try {
    $rootEl.Visibility = [System.Windows.Visibility]::Collapsed
    $grip.Visibility = [System.Windows.Visibility]::Collapsed
    $miniDot.Visibility = [System.Windows.Visibility]::Visible
    $win.UpdateLayout()
    Clamp-ToScreen
  } catch { }
  Try-Balloon
  Write-Status
}

function Show-Widget {
  Log 'show requested'
  if ($script:Mini) {
    $script:Mini = $false
    try {
      $miniDot.Visibility = [System.Windows.Visibility]::Collapsed
      $rootEl.Visibility = [System.Windows.Visibility]::Visible
      $grip.Visibility = [System.Windows.Visibility]::Visible
      $win.UpdateLayout()
      Clamp-ToScreen
    } catch { }
    Write-Status
  }
  if (-not $win.IsVisible) { $win.Show() }
  try {
    $hs = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
    [OwpTop]::SetWindowPos($hs, [IntPtr](-1), 0, 0, 0, 0, 0x0013) | Out-Null
  } catch { }
  Log 'show done'
}

function Toggle-Widget {
  Log ('toggle, mini=' + $script:Mini)
  if ($script:Mini) { Show-Widget } else { Hide-Widget }
}

$script:Mini = $false

function Log([string]$msg) {
  try {
    Add-Content -Path (Join-Path $script:Root 'error.log') -Value ("[" + (Get-Date).ToString('HH:mm:ss') + "] " + $msg) -Encoding UTF8
  } catch { }
}

function Write-Status {
  try {
    $o = [ordered]@{
      version = $script:Version
      pid = $PID
      time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
      size = [double]$script:Size
      mini = [bool]$script:Mini
      hotkeyOk = [bool]$script:HotReg
      hotkeyCombo = [string]$script:HotCombo
      hotkeyErr = [int]$script:HotErr
      win = @{ left = [math]::Round($win.Left, 1); top = [math]::Round($win.Top, 1); w = [math]::Round($win.ActualWidth, 1); h = [math]::Round($win.ActualHeight, 1) }
    }
    ($o | ConvertTo-Json -Depth 4) | Set-Content -Path (Join-Path $script:Root 'status.json') -Encoding UTF8
  } catch { }
}

$script:BalloonShown = $false
function Try-Balloon {
  if ($script:BalloonShown) { return }
  $script:BalloonShown = $true
  try {
    $tray.BalloonTipTitle = '下班小女仆已收进托盘'
    $tray.BalloonTipText = '在任务栏右下角的「^」里能找到我，双击唤回；也可以按 Ctrl+Alt+H 直接切换。'
    $tray.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
    $tray.ShowBalloonTip(5000)
  } catch { }
}

function Save-Size {
  $script:Cfg.size = $script:Size
  $script:Cfg.x = $win.Left
  $script:Cfg.y = $win.Top
  Save-Config $script:Cfg
}

function Resize-By([double]$deltaDip) {
  $want = (250.0 * [double]$script:Size + $deltaDip) / 250.0
  $script:Size = Clamp-Size $want
  $rootScale.ScaleX = $script:Size
  $rootScale.ScaleY = $script:Size
  $win.UpdateLayout()
  Clamp-ToScreen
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
  if ($win.Left -lt $wa.Left) { $win.Left = $wa.Left }
  if ($win.Top -lt $wa.Top) { $win.Top = $wa.Top }
  if ($win.Left + $d.W -gt $wa.Right) { $win.Left = $wa.Right - $d.W }
  if ($win.Top + $d.H -gt $wa.Bottom) { $win.Top = $wa.Bottom - $d.H }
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
  Log ('ERR ' + $err.Exception.Message + ' @ ' + $err.InvocationInfo.ScriptLineNumber)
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
  $miHide.Add_Click({ Guard { Hide-Widget } })
  $menu.Items.Add($miHide) | Out-Null

  $miTip = New-Object System.Windows.Controls.MenuItem
  $miTip.Header = '提示：拖动右下角小三角可缩放'
  $miTip.IsEnabled = $false
  $menu.Items.Add($miTip) | Out-Null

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
try {
  $trayBmp = New-Object System.Drawing.Bitmap 32, 32
  $trayG = [System.Drawing.Graphics]::FromImage($trayBmp)
  $trayG.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $trayG.Clear([System.Drawing.Color]::Transparent)
  $traySrc = [System.Drawing.Image]::FromFile($PetPath)
  $trayG.DrawImage($traySrc, (New-Object System.Drawing.Rectangle 1, 1, 30, 30), (New-Object System.Drawing.Rectangle 110, 40, 190, 190), [System.Drawing.GraphicsUnit]::Pixel)
  $trayG.Dispose()
  $traySrc.Dispose()
  $trayHIcon = $trayBmp.GetHicon()
  $tray.Icon = [System.Drawing.Icon]::FromHandle($trayHIcon)
} catch {
  $tray.Icon = [System.Drawing.SystemIcons]::Application
}
$tray.Text = '下班小女仆'
$tray.Visible = $true
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miShow = $trayMenu.Items.Add('显示 / 隐藏')
$miShow.Add_Click({ Guard { Toggle-Widget } })
$miTraySet = $trayMenu.Items.Add('设置上班时间…')
$miTraySet.Add_Click({ Guard { $win.Show(); $win.Activate(); $v = Show-Time-Dialog; if ($null -ne $v) { Set-Start ([string]$v) | Out-Null } } })
$miTrayExit = $trayMenu.Items.Add('退出')
$miTrayExit.Add_Click({ Guard { $win.Close() } })
$tray.ContextMenuStrip = $trayMenu
$tray.Add_DoubleClick({ Guard { Show-Widget } })

# ---------- 交互 ----------
$win.Add_MouseLeftButtonDown({
    if ($script:RzOn) { return }          # 正在拖手柄缩放，不要拖动窗口
    if ($script:Mini) { return }          # 迷你圆点模式：点=还原
    try {
      $win.DragMove()
      Save-Position
    } catch { }
  })
$win.Add_MouseRightButtonUp({ Show-Menu $win $null })

# ---------- 右下角拖拽缩放 ----------
$outerGrid = New-Object System.Windows.Controls.Grid
$win.Content = $null
$outerGrid.Children.Add($rootEl) | Out-Null
$grip = New-Object System.Windows.Controls.Border
$grip.Width = 40
$grip.Height = 40
$grip.CornerRadius = [System.Windows.CornerRadius]::new(8, 0, 8, 0)
$grip.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Right
$grip.VerticalAlignment = [System.Windows.VerticalAlignment]::Bottom
$grip.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFFFF')
$grip.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#994A6FA5')
$grip.BorderThickness = [System.Windows.Thickness]::new(1.5)
$grip.Cursor = [System.Windows.Input.Cursors]::SizeNWSE
$grip.ToolTip = '拖动这个角可以缩放（滚轮也行）'
$grip.Opacity = 0.55
$gripMark = New-Object System.Windows.Shapes.Path
$gripMark.Data = [System.Windows.Media.Geometry]::Parse('M 12,40 L 40,12 M 24,40 L 40,24 M 34,40 L 40,34')
$gripMark.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#3E5F8F')
$gripMark.StrokeThickness = 2.5
$gripMark.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
$gripMark.VerticalAlignment = [System.Windows.VerticalAlignment]::Top
$gripMark.StrokeStartLineCap = [System.Windows.Media.PenLineCap]::Round
$gripMark.StrokeEndLineCap = [System.Windows.Media.PenLineCap]::Round
$grip.Child = $gripMark
$outerGrid.Children.Add($grip) | Out-Null

$miniDot = New-Object System.Windows.Controls.Border
$miniDot.Width = 60
$miniDot.Height = 60
$miniDot.CornerRadius = [System.Windows.CornerRadius]::new(30)
$miniDot.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2FFFFFF')
$miniDot.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#B33E5F8F')
$miniDot.BorderThickness = [System.Windows.Thickness]::new(2.5)
$miniDot.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
$miniDot.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
$miniDot.Cursor = [System.Windows.Input.Cursors]::Hand
$miniDot.Visibility = [System.Windows.Visibility]::Collapsed
$miniDot.ToolTip = '单击展开小女仆'
$miniFace = New-Object System.Windows.Controls.Border
$miniFace.CornerRadius = [System.Windows.CornerRadius]::new(26)
$miniFace.Margin = [System.Windows.Thickness]::new(3)
$faceBrush = New-Object System.Windows.Media.ImageBrush
try {
  $faceBrush.ImageSource = New-Object System.Windows.Media.Imaging.BitmapImage ([Uri]$script:PetPath)
  $faceBrush.Viewbox = [System.Windows.Rect]::new(0.255, 0.105, 0.50, 0.43)
  $faceBrush.ViewboxUnits = [System.Windows.Media.BrushMappingMode]::RelativeToBoundingBox
  $faceBrush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
  $miniFace.Background = $faceBrush
} catch { $miniFace.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8FB3E8') }
$miniDot.Child = $miniFace
$miniDot.Add_MouseLeftButtonUp({
    Guard {
      $win.Dispatcher.BeginInvoke([System.Action]{ Guard { Show-Widget } }) | Out-Null
    }
  })
$outerGrid.Children.Add($miniDot) | Out-Null
$win.Content = $outerGrid

$script:RzOn = $false
$script:RzTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:RzTimer.Interval = [TimeSpan]::FromMilliseconds(25)
$script:RzTimer.Add_Tick({
    Guard {
      if (-not $script:RzOn) { $script:RzTimer.Stop(); return }
      $pressing = ([System.Windows.Forms.Control]::MouseButtons -band [System.Windows.Forms.MouseButtons]::Left) -ne 0
      if (-not $pressing) {
        # 松开：收尾并落盘
        $script:RzOn = $false
        $script:RzTimer.Stop()
        Clamp-ToScreen
        Save-Size
        Write-Status
        return
      }
      $cp = [System.Windows.Forms.Cursor]::Position
      $dip = 1.0
      try { $dip = [System.Windows.PresentationSource]::FromVisual($win).CompositionTarget.TransformToDevice.M11 } catch { }
      if (-not ($dip -gt 0)) { $dip = 1.0 }
      $dx = ($cp.X - $script:RzStartPt.X) / $dip
      $dy = ($cp.Y - $script:RzStartPt.Y) / $dip
      $delta = [Math]::Max($dx, $dy)
      $want = (250.0 * [double]$script:RzStartSize + $delta) / 250.0
      $script:Size = Clamp-Size $want
      $rootScale.ScaleX = $script:Size
      $rootScale.ScaleY = $script:Size
      $win.UpdateLayout()
      Clamp-ToScreen
    }
  })

$grip.Add_MouseLeftButtonDown({
    param($s, $e)
    Guard {
      $script:RzOn = $true
      $script:RzStartSize = [double]$script:Size
      $script:RzStartPt = [System.Windows.Forms.Cursor]::Position
      $script:RzTimer.Start()
      if ($e) { $e.Handled = $true }
      Write-Status
    }
  })
$grip.Add_MouseLeftButtonUp({
    Guard {
      if ($script:RzOn) {
        $script:RzOn = $false
        $script:RzTimer.Stop()
        Clamp-ToScreen
        Save-Size
        Write-Status
      }
    }
  })
$win.Add_MouseEnter({ Guard { if (-not $script:RzOn) { $grip.Opacity = 1 } } })
$win.Add_MouseLeave({ Guard { if (-not $script:RzOn) { $grip.Opacity = 0.55 } } })
[System.AppDomain]::CurrentDomain.add_UnhandledException({
    param($s2, $e2)
    Log ('CRASH ' + $e2.ExceptionObject.ToString())
  })
$win.Add_Closing({ Log 'window closing' })
$win.Add_Closed({
    Log 'window closed'
    try { if ($script:HotReg) { [OwpHot]::UnregisterHotKey($script:WinHandle, $script:HotId) | Out-Null } } catch { }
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
$hotSig = @'
using System;
using System.Runtime.InteropServices;
public class OwpHot {
  [DllImport("kernel32.dll")] public static extern uint GetLastError();
  [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
  [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
}
'@
if (-not ('OwpHot' -as [type])) { Add-Type -TypeDefinition $hotSig }
$script:HotId = 0x4F57
$script:HotReg = $false
$script:HotCombo = ''
$script:HotErr = 0
$script:HotCombos = @(
  @{ name = 'Ctrl+Alt+H'; mods = 0x0003; vk = 0x48 },
  @{ name = 'Ctrl+Shift+H'; mods = 0x0006; vk = 0x48 },
  @{ name = 'Ctrl+Alt+Shift+H'; mods = 0x0007; vk = 0x48 }
)

$win.Add_Loaded({
    try {
      $handle = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
      [OwpTop]::SetWindowPos($handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013) | Out-Null
      $script:WinHandle = $handle
      foreach ($c in $script:HotCombos) {
        $script:HotId = $script:HotId + 1
        $ok = [OwpHot]::RegisterHotKey($handle, $script:HotId, [uint32]$c.mods, [uint32]$c.vk)
        if ($ok) { $script:HotReg = $true; $script:HotCombo = $c.name; break }
        $script:HotErr = [OwpHot]::GetLastError()
      }
      if (-not $script:HotReg) {
        try { Add-Content -Path (Join-Path $script:Root 'error.log') -Value ("[$((Get-Date).ToString('HH:mm:ss'))] 热键全部注册失败 err=$($script:HotErr)（可能被其它软件占用）") -Encoding UTF8 } catch { }
      }
      $srcHook = [System.Windows.Interop.HwndSource]::FromHwnd($handle)
      if ($srcHook) {
        $script:HookDelegate = [System.Windows.Interop.HwndSourceHook]{
          param($h, $msg, $w, $l, [ref]$handled)
          if ($msg -eq 0x0312) {
            $handled.Value = $true
            $win.Dispatcher.BeginInvoke([System.Action]{ Guard { Toggle-Widget } }) | Out-Null
          }
          return [IntPtr]::Zero
        }
        $srcHook.AddHook($script:HookDelegate)
        $script:HookSource = $srcHook
      }
      Write-Status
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
$timer.Add_Tick({
    Guard {
      Update-Ui
      $now = Get-Date
      if ($null -eq $script:LastStatus -or ($now - $script:LastStatus).TotalSeconds -ge 2) {
        $script:LastStatus = $now
        Write-Status
      }
    }
  })
$timer.Start()

$evTimer = New-Object System.Windows.Threading.DispatcherTimer
$evTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$evTimer.Add_Tick({
    if ($script:ShowEvent.WaitOne(0)) { Guard { Show-Widget } }
  })
$evTimer.Start()

if ($SelfTest) {
  $win.Add_Loaded({
      $script:StTimer = New-Object System.Windows.Threading.DispatcherTimer
      $script:StTimer.Interval = [TimeSpan]::FromMilliseconds(800)
      $script:StTimer.Add_Tick({
          $script:StTimer.Stop()
          $report = [ordered]@{ mode = 'selftest' }
          try {
            $report.sizeBefore = [double]$script:Size
            Resize-By 150
            $report.sizeAfterDrag = [double]$script:Size
            $report.windowW = [math]::Round($win.ActualWidth, 1)
            $report.windowH = [math]::Round($win.ActualHeight, 1)
            $report.overlayChildren = $outerGrid.Children.Count
            $report.gripExists = ($null -ne $grip)
            $grip.Opacity = 1
            $report.hotkeyRegistered = [bool]$script:HotReg
            $report.hotkeyErr = [int]$script:HotErr
            $report.singleInstance = [bool]$script:IsFirst
            $report.trayVisible = [bool]$tray.Visible
            $report.trayHasCustomIcon = ($null -ne $tray.Icon)
            Hide-Widget
            $report.miniAfterHide = [bool]$script:Mini
            $report.miniDotVisible = ($miniDot.Visibility.ToString() -eq 'Visible')
            $report.petHidden = ($rootEl.Visibility.ToString() -eq 'Collapsed')
            $report.miniWinW = [math]::Round($win.ActualWidth, 1)
            $report.miniWinH = [math]::Round($win.ActualHeight, 1)
            $report.windowStillVisible = [bool]$win.IsVisible
            try {
              $rtb2 = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
              $rtb2.Render($outerGrid)
              $enc2 = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
              $enc2.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb2))
              $fs2 = [System.IO.File]::Create((Join-Path $ScriptDir 'selftest-mini.png'))
              $enc2.Save($fs2)
              $fs2.Close()
              $report.renderMini = 'ok'
            } catch { $report.renderMini = $_.Exception.Message }
            Show-Widget
            $report.miniAfterShow = [bool]$script:Mini
            $report.petBack = ($rootEl.Visibility.ToString() -eq 'Visible')
            $report.gripBack = ($grip.Visibility.ToString() -eq 'Visible')
            $report.shownIsVisible = [bool]$win.IsVisible
            $report.hotkeyCombo = [string]$script:HotCombo
            $report.left = [math]::Round($win.Left, 1)
            $report.top = [math]::Round($win.Top, 1)
            try {
              $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
              $rtb.Render($outerGrid)
              $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
              $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
              $fs = [System.IO.File]::Create((Join-Path $ScriptDir 'selftest.png'))
              $enc.Save($fs)
              $fs.Close()
              $report.render = 'ok'
            } catch { $report.render = $_.Exception.Message }
          } catch {
            $report.boom = $_.Exception.Message
          }
          ($report | ConvertTo-Json -Compress) | Set-Content -Path (Join-Path $ScriptDir 'selftest.json') -Encoding UTF8
          $win.Close()
        })
      $script:StTimer.Start()
    })
}

$app = New-Object System.Windows.Application
$win.ShowDialog() | Out-Null

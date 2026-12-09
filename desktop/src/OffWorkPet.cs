using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using WinForms = System.Windows.Forms;
using WpfPath = System.Windows.Shapes.Path;
using WpfRectangle = System.Windows.Shapes.Rectangle;
using WpfColor = System.Windows.Media.Color;
using WpfBrush = System.Windows.Media.Brush;
using WpfBrushes = System.Windows.Media.Brushes;
using WpfPoint = System.Windows.Point;
using WpfSize = System.Windows.Size;
using WpfRect = System.Windows.Rect;
using WpfOrientation = System.Windows.Controls.Orientation;
using WpfHorizontalAlignment = System.Windows.HorizontalAlignment;
using WpfVerticalAlignment = System.Windows.VerticalAlignment;
using WpfTextAlignment = System.Windows.TextAlignment;
using WpfVisibility = System.Windows.Visibility;

namespace OffWorkPet
{
    public class Cfg
    {
        public string start = "09:30";
        public double hours = 8;
        public double size = 0.6;
        public double x = double.NaN;
        public double y = double.NaN;
    }

    static class Native
    {
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
        [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
        public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
        public const uint SWP_NOSIZE = 0x0001, SWP_NOMOVE = 0x0002, SWP_NOACTIVATE = 0x0010;
        public const int WM_HOTKEY = 0x0312;
        public const uint MOD_ALT = 1, MOD_CONTROL = 2, MOD_SHIFT = 4, MOD_NOREPEAT = 0x4000;
    }

    public class PetApp
    {
        public const string Version = "1.0.0";
        const double W = 250, H = 340, MIN = 0.08, MAX = 1.5, MINI_SIZE = 60;

        readonly string dir;
        readonly bool selftest;
        readonly Cfg cfg = new Cfg();

        Window win;
        Grid outer, root;
        ScaleTransform scale;
        Border grip, miniDot, board;
        FrameworkElement pet;
        TextBlock headText, bigText, capText;
        WinForms.NotifyIcon tray;
        ContextMenu menu;
        WinForms.ContextMenuStrip trayMenu;
        DispatcherTimer clockTimer, uiTimer, sizeTimer, showTimer, statusTimer;

        double size = 0.6;
        bool mini;
        bool hotkeyOk;
        string hotkeyCombo = "";
        bool rzOn; System.Drawing.Point rzStart; double rzStartSize;
        IntPtr hwnd;
        HwndSource source;
        EventWaitHandle showEvent;
        Mutex mutex;

        public PetApp(string appDir, bool selftestMode)
        {
            dir = appDir;
            selftest = selftestMode;
        }

        string CfgPath { get { return System.IO.Path.Combine(dir, "settings.json"); } }
        string PetPath { get { return System.IO.Path.Combine(dir, "pet.png"); } }
        string StatusPath { get { return System.IO.Path.Combine(dir, "status.json"); } }

        // ---------------- config ----------------
        void LoadCfg()
        {
            try
            {
                if (!File.Exists(CfgPath)) return;
                var ser = new JavaScriptSerializer();
                var d = ser.Deserialize<Dictionary<string, object>>(File.ReadAllText(CfgPath));
                if (d == null) return;
                if (d.ContainsKey("start")) cfg.start = Convert.ToString(d["start"]);
                if (d.ContainsKey("hours")) cfg.hours = Convert.ToDouble(d["hours"]);
                if (d.ContainsKey("size")) cfg.size = Convert.ToDouble(d["size"]);
                if (d.ContainsKey("x")) cfg.x = Convert.ToDouble(d["x"]);
                if (d.ContainsKey("y")) cfg.y = Convert.ToDouble(d["y"]);
            }
            catch { }
            if (cfg.hours != 8 && cfg.hours != 8.5) cfg.hours = 8;
            cfg.size = ClampSize(cfg.size);
        }

        void SaveCfg()
        {
            try
            {
                var ser = new JavaScriptSerializer();
                var d = new Dictionary<string, object>();
                d["start"] = cfg.start; d["hours"] = cfg.hours; d["size"] = size;
                d["x"] = win.Left; d["y"] = win.Top;
                File.WriteAllText(CfgPath, ser.Serialize(d));
            }
            catch { }
        }

        static double ClampSize(double v)
        {
            if (double.IsNaN(v) || v <= 0) v = 0.6;
            v = Math.Max(MIN, Math.Min(MAX, v));
            return Math.Round(v, 2);
        }

        // ---------------- window ----------------
        void BuildWindow()
        {
            win = new Window();
            win.WindowStyle = WindowStyle.None;
            win.AllowsTransparency = true;
            win.Background = WpfBrushes.Transparent;
            win.Topmost = true;
            win.ShowInTaskbar = false;
            win.ResizeMode = ResizeMode.NoResize;
            win.SizeToContent = SizeToContent.WidthAndHeight;
            win.WindowStartupLocation = WindowStartupLocation.Manual;
            win.Left = -10000; win.Top = -10000;
            win.Title = "下班小女仆";

            outer = new Grid();
            outer.Background = WpfBrushes.Transparent;

            root = new Grid();
            root.Width = W; root.Height = H;
            scale = new ScaleTransform(size, size);
            root.LayoutTransform = scale;
            root.Background = WpfBrushes.Transparent;
            outer.Children.Add(root);

            pet = BuildPet();
            root.Children.Add(pet);

            board = BuildBoard();
            root.Children.Add(board);

            grip = BuildGrip();
            outer.Children.Add(grip);

            miniDot = BuildMini();
            miniDot.Visibility = WpfVisibility.Collapsed;
            outer.Children.Add(miniDot);

            win.Content = outer;
            win.MouseLeftButtonDown += OnWindowDrag;
            win.MouseRightButtonUp += OnRightClick;
            win.MouseWheel += OnWheel;
            win.MouseEnter += delegate { if (!mini) grip.Opacity = 1.0; };
            win.MouseLeave += delegate { if (!mini) grip.Opacity = 0.55; };
            win.Loaded += OnLoaded;
            win.Closed += OnClosed;
            win.Closing += OnClosing;
        }

        FrameworkElement BuildPet()
        {
            try
            {
                var img = new System.Windows.Controls.Image();
                img.Source = LoadBitmap(PetPath);
                img.Height = 300;
                img.Stretch = Stretch.Uniform;
                img.VerticalAlignment = WpfVerticalAlignment.Bottom;
                img.Margin = new Thickness(0);
                img.HorizontalAlignment = WpfHorizontalAlignment.Center;
                RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
                return img;
            }
            catch
            {
                var tb = new TextBlock();
                tb.Text = "pet.png 缺失";
                tb.Foreground = WpfBrushes.IndianRed;
                return tb;
            }
        }

        static BitmapImage LoadBitmap(string path)
        {
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.UriSource = new Uri(path, UriKind.Absolute);
            bmp.EndInit();
            bmp.Freeze();
            return bmp;
        }

        Border BuildBoard()
        {
            headText = new TextBlock();
            headText.FontSize = 9.5;
            headText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x8A, 0x7A, 0x5E));
            headText.HorizontalAlignment = WpfHorizontalAlignment.Center;
            headText.TextAlignment = WpfTextAlignment.Center;
            headText.Text = "距离下班";

            bigText = new TextBlock();
            bigText.FontFamily = new FontFamily("Consolas");
            bigText.FontSize = 26;
            bigText.FontWeight = FontWeights.Bold;
            bigText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x1F, 0x3A, 0x63));
            bigText.HorizontalAlignment = WpfHorizontalAlignment.Center;
            bigText.TextAlignment = WpfTextAlignment.Center;
            bigText.Text = "--:--:--";

            capText = new TextBlock();
            capText.FontSize = 9.5;
            capText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x7A, 0x6B, 0x52));
            capText.HorizontalAlignment = WpfHorizontalAlignment.Center;
            capText.TextAlignment = WpfTextAlignment.Center;
            capText.Text = "设置上班时间";

            var sp = new StackPanel();
            sp.Children.Add(headText);
            sp.Children.Add(bigText);
            sp.Children.Add(capText);

            var bd = new Border();
            bd.Width = 156;
            bd.Padding = new Thickness(6, 5, 6, 6);
            bd.CornerRadius = new CornerRadius(11);
            bd.BorderThickness = new Thickness(1.5);
            bd.BorderBrush = new SolidColorBrush(WpfColor.FromArgb(0xD9, 0xC4, 0xA8, 0x70));
            var lg = new LinearGradientBrush();
            lg.StartPoint = new WpfPoint(0.2, 0); lg.EndPoint = new WpfPoint(0.8, 1);
            lg.GradientStops.Add(new GradientStop(WpfColor.FromRgb(0xFF, 0xFD, 0xF6), 0));
            lg.GradientStops.Add(new GradientStop(WpfColor.FromRgb(0xFB, 0xF4, 0xE4), 0.6));
            lg.GradientStops.Add(new GradientStop(WpfColor.FromRgb(0xF2, 0xE8, 0xD2), 1));
            bd.Background = lg;
            var sh = new DropShadowEffect();
            sh.BlurRadius = 10; sh.ShadowDepth = 4; sh.Direction = 270;
            sh.Color = WpfColor.FromArgb(0x60, 0x32, 0x3C, 0x52); sh.Opacity = 0.45;
            bd.Effect = sh;
            bd.RenderTransform = new RotateTransform(-2.2);
            bd.RenderTransformOrigin = new WpfPoint(0.5, 0.5);
            bd.Child = sp;
            bd.HorizontalAlignment = WpfHorizontalAlignment.Center;
            bd.VerticalAlignment = WpfVerticalAlignment.Bottom;
            bd.Margin = new Thickness(0, 0, 0, 16);
            return bd;
        }

        Border BuildGrip()
        {
            var p = new WpfPath();
            p.Stroke = new SolidColorBrush(WpfColor.FromRgb(0x3E, 0x5F, 0x8F));
            p.StrokeThickness = 2.4;
            p.StrokeStartLineCap = PenLineCap.Round;
            p.StrokeEndLineCap = PenLineCap.Round;
            p.Data = Geometry.Parse("M 11,30 L 30,11 M 21,30 L 30,21");
            p.HorizontalAlignment = WpfHorizontalAlignment.Right;
            p.VerticalAlignment = WpfVerticalAlignment.Bottom;

            var bd = new Border();
            bd.Width = 30; bd.Height = 30;
            bd.CornerRadius = new CornerRadius(8, 0, 8, 0);
            bd.Background = new SolidColorBrush(WpfColor.FromArgb(0xFF, 0xFF, 0xFF, 0xFF));
            bd.BorderBrush = new SolidColorBrush(WpfColor.FromArgb(0x55, 0x3E, 0x5F, 0x8F));
            bd.BorderThickness = new Thickness(1);
            bd.Opacity = 0.55;
            bd.HorizontalAlignment = WpfHorizontalAlignment.Right;
            bd.VerticalAlignment = WpfVerticalAlignment.Bottom;
            bd.Cursor = Cursors.SizeNWSE;
            bd.ToolTip = "拖动缩放（也可以用滚轮）";
            bd.Child = p;
            bd.MouseLeftButtonDown += OnGripDown;
            return bd;
        }

        Border BuildMini()
        {
            var bd = new Border();
            bd.Width = MINI_SIZE; bd.Height = MINI_SIZE;
            bd.CornerRadius = new CornerRadius(MINI_SIZE / 2);
            bd.Background = new SolidColorBrush(WpfColor.FromArgb(0xF2, 0xFF, 0xFF, 0xFF));
            bd.BorderBrush = new SolidColorBrush(WpfColor.FromArgb(0xB3, 0x3E, 0x5F, 0x8F));
            bd.BorderThickness = new Thickness(2.5);
            bd.HorizontalAlignment = WpfHorizontalAlignment.Right;
            bd.VerticalAlignment = WpfVerticalAlignment.Bottom;
            bd.Cursor = Cursors.Hand;
            bd.ToolTip = "单击展开小女仆（Ctrl+Alt+H）";

            var ell = new Ellipse();
            try
            {
                var ib = new ImageBrush(LoadBitmap(PetPath));
                ib.ViewboxUnits = BrushMappingMode.RelativeToBoundingBox;
                ib.Viewbox = new WpfRect(0.255, 0.105, 0.50, 0.43);
                ib.Stretch = Stretch.UniformToFill;
                ell.Fill = ib;
            }
            catch { ell.Fill = new SolidColorBrush(WpfColor.FromRgb(0x3E, 0x5F, 0x8F)); }
            bd.Child = ell;
            bd.MouseLeftButtonDown += delegate (object s, MouseButtonEventArgs e) { e.Handled = true; Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { ShowPet(); })); };
            return bd;
        }

        // ---------------- behaviour ----------------
        void OnLoaded(object sender, RoutedEventArgs e)
        {
            Log("loaded");
            hwnd = new WindowInteropHelper(win).Handle;
            Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, 0, 0, 0, 0, Native.SWP_NOSIZE | Native.SWP_NOMOVE | Native.SWP_NOACTIVATE);
            ApplySize(size, true);
            RestorePosition();
            UpdateUi();
            RegisterHotkeys();
            StartTimers();
            if (selftest) StartSelfTest();
        }

        void OnClosing(object sender, System.ComponentModel.CancelEventArgs e)
        {
            try { if (source != null) source.RemoveHook(Hook); } catch { }
            try { if (tray != null) tray.Visible = false; } catch { }
            try { if (hwnd != IntPtr.Zero) Native.UnregisterHotKey(hwnd, 0x4F57); } catch { }
        }

        void OnClosed(object sender, EventArgs e)
        {
            try { System.Windows.Application.Current.Shutdown(); } catch { }
        }

        void StartTimers()
        {
            clockTimer = new DispatcherTimer();
            clockTimer.Interval = TimeSpan.FromMilliseconds(1000);
            clockTimer.Tick += delegate { UpdateUi(); };
            clockTimer.Start();

            statusTimer = new DispatcherTimer();
            statusTimer.Interval = TimeSpan.FromMilliseconds(2000);
            statusTimer.Tick += delegate { WriteStatus(); };
            statusTimer.Start();

            showTimer = new DispatcherTimer();
            showTimer.Interval = TimeSpan.FromMilliseconds(700);
            showTimer.Tick += delegate
            {
                try { if (showEvent != null && showEvent.WaitOne(0)) ShowPet(); } catch { }
            };
            showTimer.Start();
        }

        void OnWindowDrag(object sender, MouseButtonEventArgs e)
        {
            if (mini || rzOn) return;
            if (grip != null && grip.IsMouseOver) return;
            if (miniDot != null && miniDot.IsMouseOver) return;
            try
            {
                win.DragMove();
                ClampToScreen();
                SaveCfg();
            }
            catch { }
        }

        void OnRightClick(object sender, MouseButtonEventArgs e)
        {
            e.Handled = true;
            try { if (!win.IsActive) win.Activate(); } catch { }
            ShowPetMenu();
        }

        void OnWheel(object sender, MouseWheelEventArgs e)
        {
            if (mini) return;
            ResizeBy(e.Delta > 0 ? 18 : -18);
        }

        void OnGripDown(object sender, MouseButtonEventArgs e)
        {
            if (mini) return;
            e.Handled = true;
            rzOn = true;
            rzStart = WinForms.Cursor.Position;
            rzStartSize = size;
            if (sizeTimer == null)
            {
                sizeTimer = new DispatcherTimer();
                sizeTimer.Interval = TimeSpan.FromMilliseconds(25);
                sizeTimer.Tick += OnSizeTick;
            }
            sizeTimer.Start();
        }

        void OnSizeTick(object sender, EventArgs e)
        {
            if (!rzOn) { sizeTimer.Stop(); return; }
            if ((WinForms.Control.MouseButtons & WinForms.MouseButtons.Left) == 0)
            {
                rzOn = false;
                sizeTimer.Stop();
                ClampToScreen();
                SaveCfg();
                return;
            }
            var now = WinForms.Cursor.Position;
            double dx = (now.X - rzStart.X) / DpiScale();
            double dy = (now.Y - rzStart.Y) / DpiScale();
            double delta = Math.Max(dx, dy);
            double want = (W * rzStartSize + delta) / W;
            ApplySize(ClampSize(want), false);
        }

        double DpiScale()
        {
            try
            {
                var src = PresentationSource.FromVisual(win);
                if (src != null && src.CompositionTarget != null) return src.CompositionTarget.TransformToDevice.M11;
            }
            catch { }
            return 1.0;
        }

        void ApplySize(double v, bool moveWindow)
        {
            size = ClampSize(v);
            if (scale != null) { scale.ScaleX = size; scale.ScaleY = size; }
            if (outer != null) { outer.Width = double.NaN; outer.Height = double.NaN; }
            if (win != null) { win.Width = double.NaN; win.Height = double.NaN; }
            try { win.UpdateLayout(); } catch { }
            cfg.size = size;
            if (moveWindow) ClampToScreen();
        }

        void ResizeBy(double deltaDip)
        {
            ApplySize(ClampSize((W * size + deltaDip) / W), false);
            ClampToScreen();
            SaveCfg();
        }

        void RestorePosition()
        {
            if (!double.IsNaN(cfg.x) && !double.IsNaN(cfg.y))
            {
                win.Left = cfg.x; win.Top = cfg.y;
            }
            else
            {
                var wa = SystemParameters.WorkArea;
                win.Left = wa.Right - W * size - 24;
                win.Top = wa.Bottom - H * size - 12;
            }
            ClampToScreen();
        }

        void ClampToScreen()
        {
            try
            {
                var wa = SystemParameters.WorkArea;
                double w = ActualW(), h = ActualH();
                if (win.Left + w > wa.Right) win.Left = wa.Right - w;
                if (win.Top + h > wa.Bottom) win.Top = wa.Bottom - h;
                if (win.Left < wa.Left) win.Left = wa.Left;
                if (win.Top < wa.Top) win.Top = wa.Top;
                if (win.Left < wa.Left - w) win.Left = wa.Left;
            }
            catch { }
        }

        double ActualW() { return mini ? MINI_SIZE : Math.Round(W * size); }
        double ActualH() { return mini ? MINI_SIZE : Math.Round(H * size); }

        void ToggleMini()
        {
            if (mini) ShowPet(); else HidePet();
        }

        void HidePet()
        {
            mini = true;
            root.Visibility = WpfVisibility.Collapsed;
            grip.Visibility = WpfVisibility.Collapsed;
            miniDot.Visibility = WpfVisibility.Visible;
            win.UpdateLayout();
            ClampToScreen();
            SaveCfg();
            WriteStatus();
            try { tray.ShowBalloonTip(1800, "下班小女仆", "已缩成小圆点：点它或按 Ctrl+Alt+H 就回来。", WinForms.ToolTipIcon.None); } catch { }
        }

        void ShowPet()
        {
            mini = false;
            miniDot.Visibility = WpfVisibility.Collapsed;
            root.Visibility = WpfVisibility.Visible;
            grip.Visibility = WpfVisibility.Visible;
            win.UpdateLayout();
            Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, 0, 0, 0, 0, Native.SWP_NOSIZE | Native.SWP_NOMOVE | Native.SWP_NOACTIVATE);
            ClampToScreen();
            WriteStatus();
        }

        // ---------------- countdown ----------------
        static bool TryParseClock(string s, out TimeSpan t)
        {
            t = TimeSpan.Zero;
            if (string.IsNullOrWhiteSpace(s)) return false;
            TimeSpan p;
            if (!TimeSpan.TryParse(s.Trim(), CultureInfo.InvariantCulture, out p)) return false;
            if (p.TotalHours >= 24 || p < TimeSpan.Zero) return false;
            t = p;
            return true;
        }

        void UpdateUi()
        {
            var now = DateTime.Now;
            TimeSpan clock;
            bool has = TryParseClock(cfg.start, out clock);
            if (!has)
            {
                headText.Text = "未设置";
                bigText.Text = "--:--:--";
                capText.Text = "右键设置上班时间";
                bigText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x6F, 0x7D, 0x96));
                win.ToolTip = "下班小女仆 · 右键设置上班时间";
                return;
            }
            var st = DateTime.Today.Add(clock);
            var yEnd = st.AddDays(-1).AddHours(cfg.hours);
            var ws = now < yEnd ? st.AddDays(-1) : st;
            var we = ws.AddHours(cfg.hours);
            string h = cfg.hours.ToString("0.#", CultureInfo.InvariantCulture);

            if (now < ws)
            {
                var d = ws - now;
                headText.Text = "距离上班";
                bigText.Text = Fmt(d);
                capText.Text = we.ToString("HH:mm") + " 上班";
                bigText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x1F, 0x3A, 0x63));
            }
            else if (now < we)
            {
                var d = we - now;
                headText.Text = "距离下班";
                bigText.Text = Fmt(d);
                capText.Text = we.ToString("HH:mm") + " 下班 · 干满 " + h + " 小时";
                bigText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x1F, 0x3A, 0x63));
            }
            else
            {
                var d = now - we;
                headText.Text = "已下班";
                bigText.Text = "+" + Fmt(d);
                capText.Text = we.ToString("HH:mm") + " 下班 · 干满 " + h + " 小时";
                bigText.Foreground = new SolidColorBrush(WpfColor.FromRgb(0x1E, 0x8E, 0x5A));
            }
            win.ToolTip = headText.Text + " " + bigText.Text + " · " + capText.Text;
        }

        static string Fmt(TimeSpan d)
        {
            if (d.TotalSeconds < 0) d = TimeSpan.Zero;
            return string.Format(CultureInfo.InvariantCulture, "{0:00}:{1:00}:{2:00}", (int)d.TotalHours, d.Minutes, d.Seconds);
        }

        void SetStart(string v)
        {
            TimeSpan t;
            if (!TryParseClock(v, out t)) return;
            cfg.start = string.Format(CultureInfo.InvariantCulture, "{0:00}:{1:00}", (int)t.TotalHours, t.Minutes);
            SaveCfg();
            UpdateUi();
            WriteStatus();
        }

        void SetHours(double h)
        {
            cfg.hours = (h == 8.5) ? 8.5 : 8;
            SaveCfg();
            UpdateUi();
        }

        void SetSizePct(double pct)
        {
            ApplySize(ClampSize(pct / 100.0), false);
            ClampToScreen();
            SaveCfg();
        }

        // ---------------- menus ----------------
        void ShowPetMenu()
        {
            if (menu == null)
            {
                menu = new ContextMenu();
                menu.PlacementTarget = win;
                menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Mouse;
                BuildMenuItems();
                menu.Opened += delegate { RefreshMenu(); };
            }
            RefreshMenu();
            menu.PlacementTarget = win;
            menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Mouse;
            menu.IsOpen = true;
        }

        MenuItem miNow, miHours8, miHours85, miSizeRoot;
        readonly List<MenuItem> sizeItems = new List<MenuItem>();

        void BuildMenuItems()
        {
            miNow = new MenuItem();
            miNow.Click += delegate { SetStart(DateTime.Now.ToString("HH:mm")); };

            var miSet = new MenuItem();
            miSet.Header = "设置上班时间…";
            miSet.Click += delegate
            {
                var v = AskTime();
                if (v != null) SetStart(v);
            };

            var miHours = new MenuItem();
            miHours.Header = "计薪时长";
            miHours8 = new MenuItem(); miHours8.IsCheckable = true;
            miHours8.Click += delegate { SetHours(8); };
            miHours85 = new MenuItem(); miHours85.IsCheckable = true;
            miHours85.Click += delegate { SetHours(8.5); };
            miHours.Items.Add(miHours8);
            miHours.Items.Add(miHours85);

            miSizeRoot = new MenuItem();
            miSizeRoot.Header = "显示大小";
            sizeItems.Clear();
            foreach (var pct in new double[] { 8, 20, 30, 40, 50, 60, 75, 100, 125, 150 })
            {
                var mi = new MenuItem();
                mi.Header = pct.ToString("0") + "%";
                mi.IsCheckable = true;
                double val = pct;
                mi.Click += delegate { SetSizePct(val); };
                miSizeRoot.Items.Add(mi);
                sizeItems.Add(mi);
            }

            var miHide = new MenuItem();
            miHide.Header = "收进小圆点";
            miHide.Click += delegate { HidePet(); };

            var miTip = new MenuItem();
            miTip.Header = "提示：拖右下角小三角可缩放";
            miTip.IsEnabled = false;

            var miExit = new MenuItem();
            miExit.Header = "退出";
            miExit.Click += delegate { win.Close(); };

            menu.Items.Add(miNow);
            menu.Items.Add(miSet);
            menu.Items.Add(miHours);
            menu.Items.Add(miSizeRoot);
            menu.Items.Add(new Separator());
            menu.Items.Add(miHide);
            menu.Items.Add(miTip);
            menu.Items.Add(miExit);
        }

        void RefreshMenu()
        {
            var now = DateTime.Now;
            miNow.Header = string.Format("现在上班（{0:HH:mm}）", now);
            string stText = "（未设置）";
            TimeSpan t;
            if (TryParseClock(cfg.start, out t)) stText = "当前 " + cfg.start;
            miHours8.Header = "8 小时" + (cfg.hours == 8 ? "  ✓" : "");
            miHours85.Header = "8.5 小时" + (cfg.hours == 8.5 ? "  ✓" : "");
            miHours8.IsChecked = cfg.hours == 8;
            miHours85.IsChecked = cfg.hours == 8.5;
            miSizeRoot.Header = "显示大小（当前 " + Math.Round(size * 100) + "%）";
            foreach (var mi in sizeItems)
            {
                int pct = int.Parse(mi.Header.ToString().TrimEnd('%'));
                mi.IsChecked = Math.Abs(Math.Round(size * 100) - pct) < 0.5;
            }
            var _ = stText;
        }

        // ---------------- dialog ----------------
        string AskTime()
        {
            var dlg = new Window();
            dlg.WindowStyle = WindowStyle.ToolWindow;
            dlg.ResizeMode = ResizeMode.NoResize;
            dlg.SizeToContent = SizeToContent.WidthAndHeight;
            dlg.WindowStartupLocation = WindowStartupLocation.CenterScreen;
            dlg.Title = "上班时间";
            dlg.Topmost = true;
            dlg.ShowInTaskbar = false;

            var rootG = new StackPanel();
            rootG.Margin = new Thickness(16);

            var tip = new TextBlock();
            tip.Text = "今天几点上班？（24 小时制，如 09:30）";
            tip.Margin = new Thickness(0, 0, 0, 8);

            var box = new TextBox();
            box.Width = 200;
            box.Text = cfg.start;
            box.FontSize = 14;
            box.SelectAll();

            var row = new StackPanel();
            row.Orientation = WpfOrientation.Horizontal;
            row.HorizontalAlignment = WpfHorizontalAlignment.Right;
            row.Margin = new Thickness(0, 12, 0, 0);

            string result = null;
            var ok = new Button();
            ok.Content = "确定"; ok.Width = 76; ok.Height = 28; ok.IsDefault = true;
            ok.Margin = new Thickness(0, 0, 8, 0);
            ok.Click += delegate
            {
                TimeSpan t;
                if (TryParseClock(box.Text, out t))
                {
                    result = string.Format(CultureInfo.InvariantCulture, "{0:00}:{1:00}", (int)t.TotalHours, t.Minutes);
                    dlg.Close();
                }
                else
                {
                    tip.Text = "格式不对，请输入 08:30 这样的时间";
                    tip.Foreground = WpfBrushes.IndianRed;
                }
            };
            var cancel = new Button();
            cancel.Content = "取消"; cancel.Width = 76; cancel.Height = 28; cancel.IsCancel = true;
            cancel.Click += delegate { dlg.Close(); };

            row.Children.Add(ok);
            row.Children.Add(cancel);
            rootG.Children.Add(tip);
            rootG.Children.Add(box);
            rootG.Children.Add(row);
            dlg.Content = rootG;
            box.Focus();
            box.KeyDown += delegate (object s, KeyEventArgs e) { if (e.Key == Key.Enter) { ok.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); } };
            dlg.ShowDialog();
            return result;
        }

        // ---------------- tray ----------------
        void BuildTray()
        {
            tray = new WinForms.NotifyIcon();
            try
            {
                var bmp = new System.Drawing.Bitmap(32, 32);
                var g = System.Drawing.Graphics.FromImage(bmp);
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                g.Clear(System.Drawing.Color.Transparent);
                using (var src = System.Drawing.Image.FromFile(PetPath))
                {
                    g.DrawImage(src, new System.Drawing.Rectangle(1, 1, 30, 30), new System.Drawing.Rectangle(110, 40, 190, 190), System.Drawing.GraphicsUnit.Pixel);
                }
                g.Dispose();
                tray.Icon = System.Drawing.Icon.FromHandle(bmp.GetHicon());
            }
            catch { tray.Icon = System.Drawing.SystemIcons.Application; }
            tray.Text = "下班小女仆";
            tray.Visible = true;
            tray.DoubleClick += delegate { Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { ToggleMini(); })); };

            trayMenu = new WinForms.ContextMenuStrip();
            var it1 = trayMenu.Items.Add("显示 / 隐藏");
            it1.Click += delegate { Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { ToggleMini(); })); };
            var it2 = trayMenu.Items.Add("现在上班");
            it2.Click += delegate { Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { SetStart(DateTime.Now.ToString("HH:mm")); })); };
            var it3 = trayMenu.Items.Add("设置上班时间…");
            it3.Click += delegate { Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { var v = AskTime(); if (v != null) SetStart(v); })); };
            var it4 = trayMenu.Items.Add("退出");
            it4.Click += delegate { Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { win.Close(); })); };
            tray.ContextMenuStrip = trayMenu;
        }

        // ---------------- hotkey ----------------
        void RegisterHotkeys()
        {
            try
            {
                source = HwndSource.FromHwnd(hwnd);
                if (source != null) source.AddHook(Hook);
            }
            catch { }

            uint[][] combos = new uint[][]
            {
                new uint[] { Native.MOD_CONTROL | Native.MOD_ALT, 0x48, 0 },
                new uint[] { Native.MOD_CONTROL | Native.MOD_SHIFT, 0x48, 1 },
                new uint[] { Native.MOD_CONTROL | Native.MOD_ALT | Native.MOD_SHIFT, 0x48, 2 }
            };
            string[] names = new string[] { "Ctrl+Alt+H", "Ctrl+Shift+H", "Ctrl+Alt+Shift+H" };
            for (int i = 0; i < combos.Length; i++)
            {
                if (Native.RegisterHotKey(hwnd, 0x4F57, combos[i][0], combos[i][1]))
                {
                    hotkeyOk = true;
                    hotkeyCombo = names[i];
                    break;
                }
            }
        }

        IntPtr Hook(IntPtr h, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == Native.WM_HOTKEY)
            {
                handled = true;
                Dispatcher.CurrentDispatcher.BeginInvoke(new Action(delegate { ToggleMini(); }));
            }
            return IntPtr.Zero;
        }

        // ---------------- status ----------------
        void WriteStatus()
        {
            try
            {
                var ser = new JavaScriptSerializer();
                var d = new Dictionary<string, object>();
                d["version"] = Version;
                d["pid"] = System.Diagnostics.Process.GetCurrentProcess().Id;
                d["time"] = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
                d["size"] = size;
                d["mini"] = mini;
                d["start"] = cfg.start;
                d["hours"] = cfg.hours;
                d["hotkeyOk"] = hotkeyOk;
                d["hotkeyCombo"] = hotkeyCombo;
                var w = new Dictionary<string, object>();
                w["left"] = Math.Round(win.Left, 1);
                w["top"] = Math.Round(win.Top, 1);
                w["width"] = ActualW();
                w["height"] = ActualH();
                d["win"] = w;
                File.WriteAllText(StatusPath, ser.Serialize(d));
            }
            catch { }
        }

        // ---------------- selftest ----------------
        void StartSelfTest()
        {
            Log("selftest start");
            var t = new DispatcherTimer();
            t.Interval = TimeSpan.FromMilliseconds(700);
            t.Tick += delegate
            {
                t.Stop();
                var rep = new Dictionary<string, object>();
                try
                {
                    rep["version"] = Version;
                    rep["sizeBefore"] = size;
                    ResizeBy(45);
                    rep["sizeAfterResize"] = size;
                    SetStart("09:30");
                    rep["startSaved"] = cfg.start;
                    SetHours(8.5);
                    rep["hoursSaved"] = cfg.hours;
                    Repaint();
                    SavePng(outer, System.IO.Path.Combine(dir, "selftest.png"));
                    HidePet();
                    rep["miniAfterHide"] = mini;
                    rep["miniVisible"] = miniDot.Visibility == WpfVisibility.Visible;
                    rep["windowW"] = Math.Round(win.ActualWidth);
                    SavePng(outer, System.IO.Path.Combine(dir, "selftest-mini.png"));
                    ShowPet();
                    rep["miniAfterShow"] = mini;
                    rep["petVisible"] = root.Visibility == WpfVisibility.Visible;
                    rep["hotkeyOk"] = hotkeyOk;
                    rep["hotkeyCombo"] = hotkeyCombo;
                    rep["menuItems"] = menu != null ? menu.Items.Count : 0;
                    rep["render"] = "ok";
                }
                catch (Exception ex)
                {
                    rep["render"] = "fail: " + ex.Message;
                }
                try
                {
                    File.WriteAllText(System.IO.Path.Combine(dir, "selftest.json"), new JavaScriptSerializer().Serialize(rep));
                }
                catch { }
                if (selftest) { Environment.Exit(0); } else { win.Close(); }
            };
            t.Start();
        }

        void Repaint()
        {
            try { win.UpdateLayout(); outer.Dispatcher.Invoke(new Action(delegate { }), DispatcherPriority.Render); } catch { }
        }

        void SavePng(FrameworkElement fe, string path)
        {
            try
            {
                int w = Math.Max(1, (int)Math.Ceiling(win.ActualWidth));
                int h = Math.Max(1, (int)Math.Ceiling(win.ActualHeight));
                var rtb = new RenderTargetBitmap(w, h, 96, 96, PixelFormats.Pbgra32);
                rtb.Render(outer);
                var enc = new PngBitmapEncoder();
                enc.Frames.Add(BitmapFrame.Create(rtb));
                using (var fs = File.Create(path)) enc.Save(fs);
            }
            catch { }
        }

        // ---------------- entry ----------------
        void Log(string m)
        {
            try { File.AppendAllText(System.IO.Path.Combine(dir, "run.log"), DateTime.Now.ToString("HH:mm:ss.fff") + " " + m + Environment.NewLine); }
            catch { }
        }

        public void Run()
        {
            Log("run start");
            LoadCfg();
            size = ClampSize(cfg.size);
            BuildWindow();
            Log("window built");
            BuildTray();
            Log("tray built");
            if (selftest) ShowPetMenu(); // 物化菜单，验证“二次右键”不再依赖临时对象
            var app = new System.Windows.Application();
            app.ShutdownMode = ShutdownMode.OnMainWindowClose;
            app.Run(win);
        }

        [STAThread]
        public static int Main(string[] args)
        {
            AppDomain.CurrentDomain.UnhandledException += delegate(object s, UnhandledExceptionEventArgs e)
            {
                try { File.AppendAllText(System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "crash.log"), DateTime.Now + " " + e.ExceptionObject + Environment.NewLine); }
                catch { }
            };
            string dir = AppDomain.CurrentDomain.BaseDirectory;
            bool selftest = Array.IndexOf(args, "-SelfTest") >= 0;

            bool first = true;
            Mutex mtx = new Mutex(false, "Local\\DshOffWorkPet_Mutex");
            try { first = mtx.WaitOne(0); } catch { first = true; }
            if (!first && !selftest)
            {
                try
                {
                    var ev = EventWaitHandle.OpenExisting("Local\\DshOffWorkPet_Show");
                    ev.Set();
                }
                catch { }
                return 0;
            }

            var app2 = new PetApp(dir, selftest);
            try { app2.showEvent = EventWaitHandle.OpenExisting("Local\\DshOffWorkPet_Show"); }
            catch { }
            if (app2.showEvent == null)
            {
                try { app2.showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\DshOffWorkPet_Show"); }
                catch { }
            }
            try { app2.Run(); }
            catch (Exception ex)
            {
                try { File.AppendAllText(System.IO.Path.Combine(dir, "crash.log"), ex.ToString() + Environment.NewLine); }
                catch { }
            }
            GC.KeepAlive(mtx);
            return 0;
        }
    }
}

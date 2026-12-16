using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// `Nimbus.exe --render-screens DIR` renders every HUD page to PNG with sample data (light and dark).
/// CI uses it to check the WPF layout on a real Windows runner without starting the engine.
/// </summary>
internal static class Screens
{
    public static int Render(string dir)
    {
        Directory.CreateDirectory(dir);
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var strategies = StrategyCatalog.Parse(Payload.ReadText("payload/strategies.tsv"));
        Theme.ForceReduceMotion = true;
        var started = DateTime.Now.AddHours(-2).AddMinutes(-14);
        var samples = new double[] { 52, 48, 47, 55, 61, 50, 46, 44, 49, 58, 63, 57, 51, 47, 45, 48, 53, 49, 46, 44, 47, 52, 56, 50, 46, 43, 45, 49, 51, 48, 46, 44, 46, 50, 47, 45, 44, 46, 48, 47 };
        void On(HudModel m)
        {
            m.Running = true;
            m.StrategyAutomatic = true;
            m.LoginEnabled = true;
            m.IpsetMode = IpsetModes.Loaded;
            m.GameFilterMode = GameFilterModes.Games;
            m.GamePresetRows = new[] { new GamePresetRow("bf6", "Battlefield 6", false) };
            m.Discord = ServiceHealth.Ok;
            m.YouTube = ServiceHealth.Ok;
            m.DiscordMs = 38;
            m.YouTubeMs = 47;
            m.LatencySamples = samples;
            m.LastProbe = DateTime.Now.AddSeconds(-4);
            m.EngineStarted = started;
            m.NetworkInterface = "Wi-Fi";
            m.NetworkAddress = "203.0.113.24";
            m.VpnNote = "WireGuard · не трогаем";
            m.LeaveAlone = "203.0.113.7, 203.0.113.0/24";
        }
        foreach (var light in new[] { false, true })
        {
            Theme.Apply(app.Resources, light);
            var theme = light ? "light" : "dark";
            Shoot(dir, $"{theme}-01-main", strategies, On);
            Shoot(dir, $"{theme}-02-main-problem", strategies, m =>
            {
                On(m);
                m.YouTube = ServiceHealth.Bad;
                m.YouTubeMs = null;
                m.FailingSince = DateTime.Today.AddHours(10).AddMinutes(41);
                m.LastProbe = DateTime.Now.AddSeconds(-2);
            });
            Shoot(dir, $"{theme}-03-main-off", strategies, m => { m.NetworkInterface = "Wi-Fi"; m.NetworkAddress = "203.0.113.24"; });
            Shoot(dir, $"{theme}-03b-main-connecting", strategies, m =>
            {
                m.Busy = true;
                m.SwitchIntent = true;
                m.Discord = ServiceHealth.Checking;
                m.YouTube = ServiceHealth.Checking;
            });
            Shoot(dir, $"{theme}-04-main-testing", strategies, m =>
            {
                On(m);
                m.Testing = true;
                m.Discord = ServiceHealth.Checking;
                m.YouTube = ServiceHealth.Checking;
                m.TestProgress = "Стратегия 4/21: general (ALT3)";
            });
            Shoot(dir, $"{theme}-05-more", strategies, m =>
            {
                On(m);
                m.Page = HudPage.More;
                m.TestRows = strategies.Take(5).Select((s, i) => new TestRow(s.Name, i == 4 ? "ошибка" : $"{20 + i}/27", i == 3)).ToList();
                m.TestBest = $"Лучшая: {strategies[3].Name} (23/27)";
                m.ApplyBestEnabled = true;
            });
            Shoot(dir, $"{theme}-06-logs", strategies, m =>
            {
                On(m);
                m.Page = HudPage.Logs;
                m.LogLines = LogParser.Parse(
                    "2026-11-26 17:40:01 started\n2026-11-26 17:40:02 — запуск: general (SIMPLE FAKE), пресет none —\n2026-11-26 17:40:02 windivert initialized. capture is started.\n2026-11-26 17:41:10 warning: retransmission to 203.0.113.80\n2026-11-26 17:42:33 error: connect timeout googlevideo.com",
                    "engine");
            });
            Shoot(dir, $"{theme}-07-lists", strategies, m =>
            {
                On(m);
                m.Page = HudPage.Lists;
                m.ListInput = "";
                m.UserEntries = new[] { new UserEntryRow(UserLists.BypassDomains, "chatgpt.com"), new UserEntryRow(UserLists.ExcludeDomains, "gosuslugi.ru") };
                m.Lists = ListCatalog.Names.Select((n, i) => new ListRow(ListCatalog.Describe(n, n == "ipset-all.txt" ? 500_000 : 100, string.Join("\n", Enumerable.Range(0, 40 + i * 37).Select(k => $"host{k}.com"))), i > 0)).ToList();
            });
            Shoot(dir, $"{theme}-08-editor", strategies, m =>
            {
                On(m);
                m.Page = HudPage.Editor;
                m.EditorName = "list-general.txt";
                m.EditorTitle = "Основные";
                m.EditorOriginal = "# Discord\ndiscord.com\ndiscord.gg\n# YouTube\nyoutube.com\ngooglevideo.com\n";
                m.EditorText = m.EditorOriginal + "example.org\n";
                m.CaretText = "Строка 7, столбец 12";
            });
            Shoot(dir, $"{theme}-09-diagnostics", strategies, m =>
            {
                On(m);
                m.Page = HudPage.Diagnostics;
                m.DiagnosticsElapsed = 1.4;
                m.Diagnostics = new[]
                {
                    new DiagnosticViewRow("OK", "winws", "работает копия Nimbus", false),
                    new DiagnosticViewRow("OK", "DNS", "discord.com → 203.0.113.80", true),
                    new DiagnosticViewRow("OK", "VPN", "WireGuard: трафик туннеля Nimbus не трогает", true),
                    new DiagnosticViewRow("FAIL", "TCP timestamps", "выключены", true),
                };
                m.DiagnosticText = "Nimbus " + Updater.CurrentVersion + "\n";
            });
            Shoot(dir, $"{theme}-10-cmdk", strategies, m =>
            {
                On(m);
                m.OpenPalette();
                m.PaletteQuery = "ло";
            });
            Shoot(dir, $"{theme}-11-error", strategies, m =>
            {
                m.Notice = "winws не запустился.\n\nerror opening filter: access denied";
                m.NoticeError = true;
            });
            Shoot(dir, $"{theme}-12-settings", strategies, m => { On(m); m.Page = HudPage.Settings; });
            Shoot(dir, $"{theme}-14-gamefilter", strategies, m => { On(m); m.GamePresetRows = new[] { new GamePresetRow("bf6", "Battlefield 6", true) }; m.GameFilterMode = GameFilterModes.Wide; m.Page = HudPage.GameFilter; });
            Shoot(dir, $"{theme}-14b-gamefilter-off", strategies, m => { On(m); m.GameFilterMode = GameFilterModes.Off; m.Page = HudPage.GameFilter; });
            Pop(dir, $"{theme}-20-popover-on", strategies, On);
            Pop(dir, $"{theme}-21-popover-off", strategies, m => { m.GameFilterMode = GameFilterModes.Off; });
            Pop(dir, $"{theme}-22-popover-checking", strategies, m => { On(m); m.Discord = ServiceHealth.Checking; m.YouTube = ServiceHealth.Checking; m.Busy = true; m.SwitchIntent = true; });
            Pop(dir, $"{theme}-23-popover-fail", strategies, m => { On(m); m.YouTube = ServiceHealth.Bad; m.YouTubeMs = null; });
            Shoot(dir, $"{theme}-13-settings-any", strategies, m => { On(m); m.IpsetMode = IpsetModes.Any; m.AutoPauseVpn = true; m.Page = HudPage.Settings; });
        }
        foreach (var light in new[] { false, true }) TraySheet(dir, light);
        return 0;
    }

    /// <summary>
    /// tray-dark.png / tray-light.png: every tray icon of one taskbar theme (still states and the «Челнок» frames)
    /// at 16, 20, 24 and 32 px on the taskbar colour, plus the 32 px row at ×2 to see the dots.
    /// </summary>
    private static void TraySheet(string dir, bool light)
    {
        var names = TrayIcons.All(light).ToList();
        int[] sizes = { 16, 20, 24, 32 };
        const int cell = 72, zoom = 2;
        var width = names.Count * cell;
        var height = sizes.Length * 40 + 32 * zoom + 16;
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            dc.DrawRectangle(new SolidColorBrush(light ? Color.FromRgb(0xEE, 0xEE, 0xEE) : Color.FromRgb(0x1C, 0x1C, 0x1C)), null, new Rect(0, 0, width, height));
            for (var i = 0; i < names.Count; i++)
            {
                var decoder = new IconBitmapDecoder(new MemoryStream(Payload.Read(names[i])), BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                for (var k = 0; k < sizes.Length; k++)
                {
                    var frame = decoder.Frames.First(f => f.PixelWidth == sizes[k]);
                    dc.DrawImage(frame, new Rect(i * cell + (cell - sizes[k]) / 2, k * 40 + (40 - sizes[k]) / 2, sizes[k], sizes[k]));
                }
                var big = decoder.Frames.First(f => f.PixelWidth == 32);
                var group = new DrawingGroup();
                RenderOptions.SetBitmapScalingMode(group, BitmapScalingMode.NearestNeighbor);
                group.Children.Add(new ImageDrawing(big, new Rect(0, 0, 32, 32)));
                dc.PushTransform(new TranslateTransform(i * cell + (cell - 32 * zoom) / 2.0, sizes.Length * 40 + 8));
                dc.PushTransform(new ScaleTransform(zoom, zoom));
                dc.DrawDrawing(group);
                dc.Pop();
                dc.Pop();
            }
        }
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var file = File.Create(Path.Combine(dir, $"tray-{(light ? "light" : "dark")}.png"));
        encoder.Save(file);
    }

    private static HudModel Sample(System.Collections.Generic.IReadOnlyList<Strategy> strategies, Action<HudModel> setup)
    {
        var model = new HudModel { Strategies = strategies, StrategyName = "general (SIMPLE FAKE)", SelectedStrategyId = StrategyCatalog.DefaultId, VersionTitle = "Версия " + Updater.CurrentVersion, AppVersion = Updater.CurrentVersion };
        setup(model);
        return model;
    }

    private static void Pop(string dir, string name, System.Collections.Generic.IReadOnlyList<Strategy> strategies, Action<HudModel> setup) =>
        Capture(dir, name, new PopoverWindow(Sample(strategies, setup)) { Left = -20000, Top = -20000, ShowActivated = false });

    private static void Shoot(string dir, string name, System.Collections.Generic.IReadOnlyList<Strategy> strategies, Action<HudModel> setup) =>
        Capture(dir, name, new HudWindow(Sample(strategies, setup)) { Left = -20000, Top = -20000, ShowActivated = false });

    private static void Capture(string dir, string name, Window window)
    {
        window.Show();
        window.UpdateLayout();
        // let the template storyboards (switch knobs) reach their final frame before the capture
        var settle = new System.Windows.Threading.DispatcherFrame();
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(600) };
        timer.Tick += (_, _) => { timer.Stop(); settle.Continue = false; };
        timer.Start();
        System.Windows.Threading.Dispatcher.PushFrame(settle);
        SnapSwitches(window);
        window.UpdateLayout();
        var root = (FrameworkElement)window.Content;
        const double scale = 2;
        // the root grid has an 18 px margin (room for the hairline panel's shadow); include it on every side
        var width = root.ActualWidth + root.Margin.Left + root.Margin.Right;
        var height = root.ActualHeight + root.Margin.Top + root.Margin.Bottom;
        var bitmap = new RenderTargetBitmap(
            (int)Math.Ceiling(width * scale), (int)Math.Ceiling(height * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        var backdrop = new DrawingVisual();
        using (var dc = backdrop.RenderOpen())
        {
            var light = (bool)Application.Current.Resources["IsLightTheme"];
            dc.DrawRectangle(new SolidColorBrush(light ? Color.FromRgb(0xC9, 0xD6, 0xE8) : Color.FromRgb(0x1B, 0x23, 0x33)), null, new Rect(0, 0, width, height));
        }
        bitmap.Render(backdrop);
        bitmap.Render(root);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using (var file = File.Create(Path.Combine(dir, name + ".png"))) encoder.Save(file);
        window.Close();
    }

    // offscreen windows don't always tick animations; put every switch knob where its state says
    private static void SnapSwitches(DependencyObject node)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(node); i++)
        {
            var child = VisualTreeHelper.GetChild(node, i);
            if (child is System.Windows.Controls.Button b && b.Template?.FindName("Knob", b) is FrameworkElement knob && knob.RenderTransform is TranslateTransform shift)
            {
                shift.BeginAnimation(TranslateTransform.XProperty, null);
                shift.X = b.Tag is true ? 14 : 0;
            }
            SnapSwitches(child);
        }
    }
}

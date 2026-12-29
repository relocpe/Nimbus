using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using Nimbus.Core;

namespace Nimbus;

/// <summary>WPF counterpart of AppDelegate in macos/App/ZapretMacApp.swift.</summary>
internal sealed class AppController
{
    private readonly HudModel model = new();
    private readonly DispatcherTimer refreshTimer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly DispatcherTimer updateTimer = new() { Interval = TimeSpan.FromHours(1) };
    private readonly DispatcherTimer noticeTimer = new() { Interval = TimeSpan.FromSeconds(3.2) };
    private HudWindow hud = null!;
    private TrayIcon tray = null!;
    private PopoverWindow popover = null!;
    private IReadOnlyList<Strategy> strategies = Array.Empty<Strategy>();
    private bool busy, testing, checkingForUpdate, updating;
    private ReleaseInfo? availableRelease;
    private CancellationTokenSource? testCancel;
    private DateTime lastProbe = DateTime.MinValue;
    private DateTime lastVpnProbe = DateTime.MinValue;
    private bool vpnProbing;
    private bool pausedByVpn, startingSmartTest;
    private readonly List<TestRow> liveRows = new();
    private readonly TelegramService telegram = new();
    private readonly DnsService dns = new();
    private readonly FaultDebounce discordDebounce = new(), youtubeDebounce = new();
    private readonly RestartBackoff restartBackoff = new();
    private DateTime lastTelegramProbe = DateTime.MinValue;
    private bool vpnActive, networkChanged;
    private CancellationTokenSource? siteCancel;
    private string lastPlainError = "";

    public void Start(bool showOnLaunch)
    {
        // a crash or a power cut can leave the adapter pointed at our resolver: give it back first
        try { DnsService.Restore(); } catch (Exception ex) { Log.Write("dns restore: " + ex.Message); }
        InitializeUserData();
        RestoreInterruptedStrategyTestIfNeeded();
        strategies = StrategyCatalog.Parse(Payload.ReadText("payload/strategies.tsv"));
        model.Strategies = strategies;
        Updater.CleanupOldBinary();
        if (File.Exists(Paths.UpdatePending))
        {
            var confirm = new DispatcherTimer { Interval = TimeSpan.FromSeconds(5) };
            confirm.Tick += (_, _) => { confirm.Stop(); Updater.ConfirmUpdate(); };
            confirm.Start();
        }

        hud = new HudWindow(model);
        popover = new PopoverWindow(model);
        tray = new TrayIcon();
        tray.Clicked += TogglePopover;
        tray.Menu = BuildTrayMenu();
        Wire();
        Theme.Watch(() => Application.Current.Dispatcher.BeginInvoke(() =>
        {
            Theme.Apply(Application.Current.Resources, Theme.AppsUseLightTheme);
            hud.RefreshThemeBrushes();
            popover.RefreshThemeBrushes();
            tray.RebuildForTheme();
        }));

        Refresh();
        RefreshLogin();
        refreshTimer.Tick += (_, _) => Refresh();
        refreshTimer.Start();
        updateTimer.Tick += (_, _) => CheckForUpdate();
        updateTimer.Start();
        noticeTimer.Tick += (_, _) => { noticeTimer.Stop(); model.Notice = ""; model.NoticeActionTitle = ""; model.NoticeAction = null; };
        CheckForUpdate();
        ShowPendingUpdateError();

        if (Autostart.IsEnabled)
        {
            // keep the logon task pointing at this exe if it was moved
            Task.Run(() => { try { Autostart.Enable(); } catch (Exception ex) { Log.Write("autostart refresh: " + ex.Message); } });
        }

        // Resume after reboot/update, like the Mac LaunchDaemon that keeps running without the app
        if (State.Read(Paths.EngineEnabled) == "1" && !Engine.IsRunning)
        {
            RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs));
        }
        LoadTelegram();
        if (model.TelegramOn) StartTelegram(quiet: true);
        model.EncryptedDnsOn = State.Read(Paths.EncryptedDnsEnabled) == "1";
        if (State.Read(Paths.LanProxyEnabled) == "1") StartLanProxy();
        Microsoft.Win32.SystemEvents.PowerModeChanged += (_, e) => Application.Current.Dispatcher.BeginInvoke(() => OnPower(e.Mode));
        System.Net.NetworkInformation.NetworkChange.NetworkAddressChanged += (_, _) => Application.Current.Dispatcher.BeginInvoke(() => { networkChanged = true; lastVpnProbe = DateTime.MinValue; dns.ResetYoutubeCache(); });
        if (showOnLaunch) hud.ShowHud();
        ShowWizardIfFirstRun();
    }

    private void RestoreInterruptedStrategyTestIfNeeded()
    {
        var saved = StrategyTestRestore.ConsumeMarker(Paths.StrategyTestRestore);
        if (saved == null) return;
        Log.Write($"restoring strategy after interrupted test: {saved.Strategy} ({saved.Ipset})");
        if (StrategyCatalog.IsValidId(saved.Strategy)) State.Write(Paths.SelectedStrategy, saved.Strategy);
        State.Write(Paths.IpsetMode, IpsetModes.Normalize(saved.Ipset));
        State.Write(Paths.GameFilterMode, GameFilterModes.Normalize(saved.GameFilter));
        State.Write(Paths.YoutubeWsMode, YoutubeWsModes.Normalize(saved.YoutubeWs));
        State.Write(Paths.EngineEnabled, saved.Running ? "1" : "0");
        if (!saved.Running && Engine.IsRunning)
        {
            Engine.Stop();
        }
        else if (saved.Running && Engine.IsRunning)
        {
            try { Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs); }
            catch (Exception ex) { Log.Write("restore strategy restart: " + ex.Message); }
        }
    }

    private void UninstallNimbus()
    {
        var owner = hud.IsVisible ? hud : null;
        var message = "Обход остановится, правило брандмауэра, автозапуск и настройки будут удалены, а приложение закроется.";
        var choice = owner != null
            ? MessageBox.Show(owner, message, "Удалить Nimbus?", MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel)
            : MessageBox.Show(message, "Удалить Nimbus?", MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel);
        if (choice != MessageBoxResult.OK) return;

        testCancel?.Cancel();
        refreshTimer.Stop();
        updateTimer.Stop();
        noticeTimer.Stop();

        try { telegram.Stop(); } catch { }
        try { lanProxy.Stop(); } catch { }
        try { LanProxyService.RemoveFirewallRule(); } catch { }
        try { dns.Stop(); } catch { }
        try { DnsService.Restore(); } catch { }
        try { Engine.Stop(); } catch { }
        StopWinDivertService();
        try { Autostart.Disable(); } catch { }

        TryDeleteDirectory(Paths.DataRoot);
        TryDeleteDirectory(Paths.Base);
        Application.Current.Shutdown();
    }

    private static void StopWinDivertService()
    {
        try
        {
            var psi = new ProcessStartInfo("sc.exe")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            psi.ArgumentList.Add("stop");
            psi.ArgumentList.Add("WinDivert");
            using var p = Process.Start(psi);
            p?.WaitForExit(5000);
        }
        catch { }
    }

    private static void TryDeleteDirectory(string path)
    {
        if (!Directory.Exists(path)) return;
        try
        {
            Directory.Delete(path, recursive: true);
        }
        catch
        {
            foreach (var file in Directory.EnumerateFiles(path, "*", SearchOption.AllDirectories))
            {
                try { File.Delete(file); } catch { }
            }
            foreach (var dir in Directory.EnumerateDirectories(path, "*", SearchOption.AllDirectories).OrderByDescending(d => d.Length))
            {
                try { Directory.Delete(dir, false); } catch { }
            }
            try { Directory.Delete(path, false); } catch { }
        }
    }

    public void ShowFromSecondInstance()
    {
        RefreshLogin();
        hud.ShowHud();
    }

    private void Wire()
    {
        model.ToggleService = ToggleService;
        model.SelectStrategy = SelectStrategy;
        model.SelectIpset = SelectIpset;
        model.SelectGameFilter = SelectGameFilter;
        model.ToggleGamePreset = ToggleGamePreset;
        model.ImportListFile = ImportListFile;
        model.ImportEditorFile = ImportEditorFile;
        model.ToggleLogin = ToggleLogin;
        model.TestStrategies = TestStrategies;
        model.ApplyBest = () =>
        {
            if (model.TestRows.FirstOrDefault(r => r.IsBest) is { } row) ApplyNamedStrategy(row.Name);
        };
        model.ApplyTestRow = ApplyNamedStrategy;
        model.OpenLists = () => { LoadLists(); model.Page = HudPage.Lists; };
        model.OpenList = OpenList;
        model.SaveList = SaveList;
        model.CopyLogs = () =>
        {
            var visible = model.VisibleLogRows;
            var text = visible.Count == 0 ? model.Logs : string.Join("\n", visible.Select(r => $"{r.Time} {r.Level} {r.Source} {r.Text}"));
            try { Clipboard.SetText(text); }
            catch (Exception ex) { ShowError(ex.Message); }
        };
        model.RestartService = () => { if (Engine.IsRunning) { RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs)); } };
        model.OpenGitHub = () => OpenShell(Updater.RepoUrl);
        model.InstallUpdate = InstallUpdate;
        model.ConfirmLeaveEditor = () => hud.ConfirmLeaveEditor();
        model.Quit = () => { if (!hud.ConfirmLeaveEditor()) return; Application.Current.Shutdown(); };
        model.Uninstall = UninstallNimbus;
        model.DismissNotice = () => { noticeTimer.Stop(); model.Notice = ""; model.NoticeActionTitle = ""; model.NoticeAction = null; };
        model.FindAndApply = FindAndApply;
        model.UpdateLists = UpdateLists;
        model.RecheckServices = () => { if (Engine.IsRunning) ProbeServices(force: true); };
        model.OpenDiagnostics = OpenDiagnostics;
        model.FixTcpTimestamps = FixTcpTimestamps;
        model.OpenLogs = () => { LoadLogs(); model.Page = HudPage.Diagnostics; };
        model.CopyDiagnostics = CopyDiagnostics;
        model.CopyReport = CopyDiagnostics;
        model.ToggleAutoPause = ToggleAutoPause;
        model.LeaveAlone = State.Read(Paths.LeaveAlone);
        model.LeaveAloneChanged = SaveLeaveAlone;
        model.AddBypass = () => AddListEntry(exclude: false);
        model.AddExclude = () => AddListEntry(exclude: true);
        model.RemoveUserEntry = RemoveListEntry;
        model.ToggleGameBypass = ToggleGameBypass;
        model.ReportProblem = () => OpenShell(Updater.RepoUrl + "/issues/new");
        model.OpenWindow = OpenWindow;
        model.CheckDns = CheckDns;
        model.OpenDnsSettings = () => OpenShell("ms-settings:network");
        model.ToggleReportFaults = ToggleReportFaults;
        model.OpenWizard = () => ShowWizard();
        model.ReportFaults = State.Read(Paths.ReportFaults) == "1";
        model.OpenMethods = () => OpenWindow(HudPage.More);
        model.ShowTestError = row => ShowNotice(row.Name + ": " + (row.Detail.Length > 0 ? row.Detail : "способ не запустился"), error: true);
        model.ToggleTelegram = ToggleTelegram;
        model.ConnectTelegram = () => { if (!model.TelegramOn) ToggleTelegram(); OpenShell(model.TelegramLink); };
        model.CopyTelegramLink = () =>
        {
            try { Clipboard.SetText(model.TelegramLink); }
            catch (Exception ex) { ShowError(ex.Message); }
        };
        model.CommitTelegramPort = CommitTelegramPort;
        model.ToggleEncryptedDns = ToggleEncryptedDns;
        model.ToggleLanProxy = ToggleLanProxy;
        model.AllowLanProxyFirewall = AllowLanProxyFirewall;
        model.CopyLanProxy = () =>
        {
            model.LanProxyHost = LanProxyService.LanAddress();
            if (!model.LanProxyHasHost) return;
            try { Clipboard.SetText(model.LanProxyAddress); }
            catch (Exception ex) { ShowError(ex.Message); }
        };
        model.CheckSite = CheckSite;
        model.AddSiteToList = AddSiteToList;
    }

    private string SelectedStrategy
    {
        get
        {
            var id = State.Read(Paths.SelectedStrategy);
            return StrategyCatalog.IsValidId(id) ? id : StrategyCatalog.DefaultId;
        }
    }

    private string SelectedIpset => IpsetModes.Normalize(State.Read(Paths.IpsetMode));


    private string SelectedGameFilter => GameFilterModes.Normalize(State.Read(Paths.GameFilterMode));

    private string SelectedYoutubeWs => YoutubeWsModes.Normalize(State.Read(Paths.YoutubeWsMode));

    private static void InitializeUserData()
    {
        Directory.CreateDirectory(Paths.UserLists);
        Payload.Extract("payload/default-lists/", Paths.UserLists, overwrite: false);
        RefreshDefaultLists();
        if (!File.Exists(Paths.SelectedStrategy)) State.Write(Paths.SelectedStrategy, StrategyCatalog.DefaultId);
        if (!File.Exists(Paths.IpsetMode)) State.Write(Paths.IpsetMode, IpsetModes.None);
        if (!File.Exists(Paths.GameFilterMode)) State.Write(Paths.GameFilterMode, GameFilterModes.Off);
        if (!File.Exists(Paths.YoutubeWsMode)) State.Write(Paths.YoutubeWsMode, YoutubeWsModes.DefaultId);
        if (!File.Exists(Paths.VpnAutoPause)) State.Write(Paths.VpnAutoPause, "0");
    }

    private void ToggleHud()
    {
        if (hud.IsVisible) hud.HideHud();
        else if (!hud.RecentlyHidden) { RefreshLogin(); ProbeServices(force: true); hud.ShowHud(); }
    }

    private void Refresh()
    {
        var running = Engine.IsRunning;
        var selected = State.Read(Paths.SelectedStrategy);
        model.Running = running;
        dns.EngineActive = running;
        model.Busy = busy || testing; // the Mac app holds its privileged "busy" lock for the whole test
        if (!model.Busy) model.SwitchIntent = null;
        model.AppVersion = Updater.CurrentVersion;
        if (running != engineWasRunning || (running && model.EngineStarted == null))
        {
            engineWasRunning = running;
            model.EngineStarted = running ? (EngineStartTime() ?? DateTime.Now) : null;
            if (!running) model.LatencySamples = Array.Empty<double>();
        }
        model.Testing = testing;
        model.Updating = updating;
        model.SelectedStrategyId = selected;
        model.StrategyName = strategies.FirstOrDefault(s => s.Id == selected)?.Name ?? selected;
        model.IpsetMode = SelectedIpset;
        model.GameFilterMode = SelectedGameFilter;
        model.GamePresetRows = GamePresetRows();
        var visible = hud.IsVisible || popover.IsVisible;
        if (testing || visible) ProbeServices(force: false, running);
        else if (running && (DateTime.UtcNow - lastProbe).TotalSeconds >= 90) ProbeServices(force: true, running, background: true);
        model.StrategyRows = strategies.Select(s => new StrategyRow(s.Id, s.Name, s.Id == selected)).ToList();
        KeepEngineUp(running);
        ProbeTelegram();
        // nothing on screen: a slower tick is enough for the tray icon and saves battery
        refreshTimer.Interval = TimeSpan.FromSeconds(visible || testing || busy ? 1 : 3);
        model.ApplyBestEnabled = !testing && !busy && model.TestRows.Any(r => r.IsBest);
        if (testing)
        {
            model.TestTitle = model.CancellingTest ? "Остановка теста…" : model.TestProgress.Length == 0 ? "Остановить тест" : "Остановить";
            model.TestEnabled = !model.CancellingTest;
        }
        else
        {
            model.TestTitle = model.TestRows.Count == 0 ? "Проверка способов" : "Проверить снова";
            model.TestEnabled = !busy;
        }
        if (model.Page == HudPage.Logs) LoadLogs();
        if (model.Page == HudPage.Lists) LoadLists();
        model.AutoPauseVpn = State.Read(Paths.VpnAutoPause) == "1";
        RefreshVpn();
        if (updating)
        {
            model.VersionTitle = "Установка обновления…";
            model.CanInstallUpdate = false;
        }
        else if (availableRelease != null)
        {
            model.VersionTitle = $"Доступна {Versioning.Display(availableRelease.Tag)} · Установить";
            model.CanInstallUpdate = !busy && !testing;
        }
        else
        {
            model.VersionTitle = $"Версия {Updater.CurrentVersion}";
            model.CanInstallUpdate = false;
        }
        if (!running)
        {
            model.Discord = ServiceHealth.Off;
            model.YouTube = ServiceHealth.Off;
            model.DiscordMs = null;
            model.YouTubeMs = null;
        }
        UpdateTray();
    }

    private bool engineWasRunning;
    private bool dnsRunning;
    private WizardWindow? wizard;
    private readonly bool hadData = File.Exists(Paths.SelectedStrategy);

    /// <summary>First launch only. Earlier installs already have a selected strategy and skip it.</summary>
    private void ShowWizardIfFirstRun()
    {
        if (State.Read(Paths.WizardDone) == "1") return;
        if (hadData)
        {
            State.Write(Paths.WizardDone, "1");
            return;
        }
        ShowWizard();
    }

    private void ShowWizard()
    {
        if (wizard != null) { wizard.Activate(); return; }
        wizard = new WizardWindow(model, () =>
        {
            if (busy || testing) return;
            model.TestIsSmart = true;
            startingSmartTest = true;
            TestStrategies(showWindow: false);
        }, () =>
        {
            if (wizard?.Finished == true) State.Write(Paths.WizardDone, "1");
            wizard = null;
        });
        wizard.Show();
    }
    private bool wasProblem;

    private async void CheckDns()
    {
        if (dnsRunning) return;
        dnsRunning = true;
        model.Dns = DnsVerdict.Checking;
        DnsVerdict verdict;
        try { verdict = await DnsProbe.RunAsync(); }
        catch (Exception ex) { Log.Write("dns check: " + ex.Message); verdict = DnsVerdict.Unknown; }
        dnsRunning = false;
        model.Dns = verdict;
    }

    private void ToggleReportFaults()
    {
        var next = State.Read(Paths.ReportFaults) != "1";
        State.Write(Paths.ReportFaults, next ? "1" : "0");
        model.ReportFaults = next;
    }

    /// <summary>A new fault brings the offer back if the user closed it last time.</summary>
    private void TrackFault()
    {
        var problem = model.Phase == MarkState.Problem;
        if (problem && !wasProblem) model.FaultOfferDismissed = false;
        wasProblem = problem;
    }


    private void UpdateTray()
    {
        TrackFault();
        tray.Update(model.Phase, model.HeroTitle.ToLowerInvariant());
    }


    private static DateTime? EngineStartTime()
    {
        try
        {
            return Process.GetProcessesByName("winws2").Select(p => { using (p) return p.StartTime; }).OrderBy(t => t).FirstOrDefault() is { } t && t != default ? t : null;
        }
        catch
        {
            return null;
        }
    }

    /// <summary>nimbus.log (source "nimbus") and engine.log (source "engine") for the Логи page.</summary>
    private void LoadLogs()
    {
        model.Logs = LoadDiagnostics(90);
        var rows = new List<LogLine>();
        foreach (var (file, source) in new[] { (Paths.AppLog, "nimbus"), (Paths.EngineLog, "engine") })
            rows.AddRange(LogParser.Parse(Log.Tail(file, 400), source, rows.Count));
        if (!rows.SequenceEqual(model.LogLines)) model.LogLines = rows;
    }

    private void RefreshLogin()
    {
        Task.Run(() => Autostart.IsEnabled).ContinueWith(t => model.LoginEnabled = t.Result, TaskScheduler.FromCurrentSynchronizationContext());
    }

    private void ProbeServices(bool force, bool? running = null, bool background = false)
    {
        if (!(running ?? Engine.IsRunning))
        {
            model.Discord = ServiceHealth.Off;
            model.YouTube = ServiceHealth.Off;
            return;
        }
        if (!force && (DateTime.UtcNow - lastProbe).TotalSeconds < 12) return;
        lastProbe = DateTime.UtcNow;
        if (model.Discord is ServiceHealth.Off or ServiceHealth.Unknown) model.Discord = ServiceHealth.Checking;
        if (model.YouTube is ServiceHealth.Off or ServiceHealth.Unknown) model.YouTube = ServiceHealth.Checking;
        UpdateTray();
        _ = ProbeOne("https://discord.com/", (ok, ms) =>
        {
            // in the background one miss is not a fault yet: the icon changes after two in a row
            if (!discordDebounce.Report(ok, !background) && !ok) return;
            model.Discord = ok ? ServiceHealth.Ok : ServiceHealth.Bad;
            model.DiscordMs = ok ? ms : null;
            model.LastProbe = DateTime.Now;
            UpdateTray();
        });
        // the page alone opens without the bypass too often; video comes from a googlevideo node
        _ = ProbeYouTube((ok, ms) =>
        {
            if (!youtubeDebounce.Report(ok, !background) && !ok) return;
            model.YouTube = ok ? ServiceHealth.Ok : ServiceHealth.Bad;
            model.YouTubeMs = ok ? ms : null;
            model.LastProbe = DateTime.Now;
            // the history chart follows the slower, video side of the bypass
            model.LatencySamples = model.LatencySamples.Append(ok ? ms : double.NaN).TakeLast(40).ToArray();
            UpdateTray();
        });
    }

    private static async Task ProbeYouTube(Action<bool, int> done)
    {
        var watch = Stopwatch.StartNew();
        var ok = await Net.ProbeAsync("https://www.youtube.com/");
        var ms = (int)Math.Round(watch.Elapsed.TotalMilliseconds);
        if (ok)
        {
            try
            {
                using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
                var node = GoogleVideo.CacheHost(await client.GetStringAsync(GoogleVideo.MappingUrl));
                if (node != null) ok = await Net.ProbeAsync("https://" + node + "/generate_204");
            }
            catch
            {
                // no mapping answer: the page result stands
            }
        }
        done(ok, ms);
    }

    private static async Task ProbeOne(string url, Action<bool, int> done)
    {
        var watch = Stopwatch.StartNew();
        var ok = await Net.ProbeAsync(url);
        done(ok, (int)Math.Round(watch.Elapsed.TotalMilliseconds));
    }

    private void ToggleService()
    {
        pausedByVpn = false;
        if (Engine.IsRunning)
        {
            RunEngineOperation(() =>
            {
                Engine.Stop();
                State.Write(Paths.EngineEnabled, "0");
            });
        }
        else
        {
            RunEngineOperation(() =>
            {
                Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs);
                State.Write(Paths.EngineEnabled, "1");
            });
        }
    }

    private void SelectStrategy(string id) => SelectStrategy(id, automatic: false);

    private void SelectStrategy(string id, bool automatic)
    {
        if (testing) return;
        try
        {
            State.Write(Paths.SelectedStrategy, id);
            Refresh();
            model.StrategyAutomatic = automatic;
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void SelectIpset(string mode)
    {
        if (testing) return;
        try
        {
            State.Write(Paths.IpsetMode, mode);
            Refresh();
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void SelectGameFilter(string mode)
    {
        if (testing) return;
        try
        {
            mode = GameFilterModes.Normalize(mode);
            var switchedPreset = false;
            if (GameFilterModes.IsOn(mode) && SelectedIpset == IpsetModes.None)
            {
                State.Write(Paths.IpsetMode, IpsetModes.Loaded);
                switchedPreset = true;
            }
            State.Write(Paths.GameFilterMode, mode);
            if (GameFilterModes.IsOn(mode)) State.Write(Paths.LastGameFilterMode, mode);
            Refresh();
            ApplyIfRunning();
            if (switchedPreset)
            {
                ShowNotice("Адреса обхода переключены на «Стандартные»: без списка IP игровой фильтр не сработает.");
            }
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    /// <summary>«Обход для игр»: on = the last mode picked (Игры by default), off = Выкл.</summary>
    private void ToggleGameBypass()
    {
        if (GameFilterModes.IsOn(SelectedGameFilter)) SelectGameFilter(GameFilterModes.Off);
        else SelectGameFilter(State.Read(Paths.LastGameFilterMode) == GameFilterModes.Wide ? GameFilterModes.Wide : GameFilterModes.Games);
    }

    private void OpenWindow(HudPage page)
    {
        popover.HidePopover();
        switch (page)
        {
            case HudPage.Lists: model.OpenLists(); break;
            case HudPage.Diagnostics: model.OpenDiagnostics(); break;
            case HudPage.Settings: model.OpenSettings(); break;
            default: model.Page = page; break;
        }
        RefreshLogin();
        if (!hud.IsVisible) hud.ShowHud();
        else hud.Activate();
    }

    private void TogglePopover()
    {
        if (popover.IsVisible) popover.HidePopover();
        else if (!popover.RecentlyHidden) { RefreshLogin(); ProbeServices(force: true); popover.ShowPopover(); }
    }

    private System.Windows.Forms.ContextMenuStrip BuildTrayMenu()
    {
        var menu = new System.Windows.Forms.ContextMenuStrip { ShowImageMargin = false, ShowCheckMargin = true, Font = new System.Drawing.Font("Segoe UI", 10.5f) };
        var toggle = new System.Windows.Forms.ToolStripMenuItem { Font = new System.Drawing.Font("Segoe UI", 10.5f, System.Drawing.FontStyle.Bold) };
        toggle.Click += (_, _) => model.PerformToggle();
        var games = new System.Windows.Forms.ToolStripMenuItem("Обход для игр");
        games.Click += (_, _) => ToggleGameBypass();
        var telegramItem = new System.Windows.Forms.ToolStripMenuItem("Telegram");
        telegramItem.Click += (_, _) => ToggleTelegram();
        var open = new System.Windows.Forms.ToolStripMenuItem("Открыть Nimbus");
        open.Click += (_, _) => OpenWindow(HudPage.Main);
        var settings = new System.Windows.Forms.ToolStripMenuItem("Настройки");
        settings.Click += (_, _) => OpenWindow(HudPage.Settings);
        var report = new System.Windows.Forms.ToolStripMenuItem("Сообщить о проблеме…");
        report.Click += (_, _) => model.ReportProblem();
        var quit = new System.Windows.Forms.ToolStripMenuItem("Выйти");
        quit.Click += (_, _) => model.Quit();
        menu.Items.AddRange(new System.Windows.Forms.ToolStripItem[]
        {
            toggle, new System.Windows.Forms.ToolStripSeparator(), games, telegramItem, new System.Windows.Forms.ToolStripSeparator(),
            open, settings, report, new System.Windows.Forms.ToolStripSeparator(), quit,
        });
        menu.Opening += (_, _) =>
        {
            toggle.Text = model.ToggleText;
            toggle.Enabled = model.NotBusy;
            games.Checked = model.GameBypassOn;
            games.Enabled = model.NotBusy && !testing;
            telegramItem.Checked = model.TelegramOn;
            popover.HidePopover();
        };
        return menu;
    }

    private IReadOnlyList<GamePresetRow> GamePresetRows()
    {
        var selected = GamePresets.ParseSelection(State.Read(Paths.GamePresets));
        var gameFilter = GameFilterModes.IsOn(SelectedGameFilter);
        return Engine.GameCatalog().Select(p => new GamePresetRow(p.Id, p.Name, gameFilter && selected.Contains(p.Id))).ToList();
    }

    /// <summary>A preset needs Game Filter on all ports and the ipset loaded; turning it off only drops its subnets.</summary>
    private void ToggleGamePreset(string id)
    {
        if (testing) return;
        try
        {
            var row = GamePresetRows().FirstOrDefault(r => r.Id == id);
            if (row == null) return;
            var selected = GamePresets.ParseSelection(State.Read(Paths.GamePresets));
            if (row.On)
            {
                State.Write(Paths.GamePresets, GamePresets.FormatSelection(GamePresets.Toggle(selected, id, false)));
            }
            else
            {
                State.Write(Paths.GamePresets, GamePresets.FormatSelection(GamePresets.Toggle(selected, id, true)));
                var wasWide = SelectedGameFilter == GameFilterModes.Wide;
                State.Write(Paths.GameFilterMode, GameFilterModes.Wide);
                State.Write(Paths.LastGameFilterMode, GameFilterModes.Wide);
                if (SelectedIpset == IpsetModes.None) State.Write(Paths.IpsetMode, IpsetModes.Loaded);
                if (!wasWide) ShowNotice("Обход для игр переключён на «Широкий»: так пресет ловит все порты игры.");
            }
            Refresh();
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void ApplyIfRunning()
    {
        if (Engine.IsRunning)
        {
            RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs));
        }
    }

    private void ToggleLogin()
    {
        var enable = !model.LoginEnabled;
        Task.Run(() =>
        {
            if (enable) Autostart.Enable();
            else Autostart.Disable();
        }).ContinueWith(t =>
        {
            if (t.Exception != null) ShowError("Не удалось изменить автозапуск: " + t.Exception.GetBaseException().Message);
            RefreshLogin();
        }, TaskScheduler.FromCurrentSynchronizationContext());
    }

    private void RunEngineOperation(Action operation, Action<string?>? completion = null)
    {
        if (busy || testing) return;
        busy = true;
        Refresh();
        Task.Run(operation).ContinueWith(t =>
        {
            busy = false;
            string? failure = null;
            if (t.Exception != null)
            {
                failure = t.Exception.GetBaseException().Message;
                Log.Write("operation failed: " + failure);
                ShowError(failure);
            }
            lastProbe = DateTime.MinValue;
            Refresh();
            completion?.Invoke(failure);
        }, TaskScheduler.FromCurrentSynchronizationContext());
    }

    private void ApplyNamedStrategy(string name)
    {
        var strategy = strategies.FirstOrDefault(s => s.Name == name);
        if (strategy == null)
        {
            ShowError($"Не нашёл способ {name}");
            return;
        }
        SelectStrategy(strategy.Id, automatic: true);
        ShowNotice($"Способ: {name}");
    }

    private void FindAndApply()
    {
        if (busy) return;
        if (testing)
        {
            if (model.TestIsSmart) TestStrategies();
            return;
        }
        model.TestIsSmart = true;
        startingSmartTest = true;
        TestStrategies();
    }

    private void TestStrategies() => _ = TestStrategiesAsync(true);

    private void TestStrategies(bool showWindow) => _ = TestStrategiesAsync(showWindow);

    private async Task TestStrategiesAsync(bool showWindow)
    {
        if (busy) return;
        if (testing)
        {
            model.CancellingTest = true;
            testCancel?.Cancel();
            Refresh();
            return;
        }
        if (!startingSmartTest) model.TestIsSmart = false;
        startingSmartTest = false;
        testing = true;
        model.CancellingTest = false;
        liveRows.Clear();
        model.TestRows = Array.Empty<TestRow>();
        model.TestBest = "";
        model.TestProgress = "Подготовка";
        if (showWindow)
        {
            model.Page = HudPage.More;
            Refresh();
            if (!hud.IsVisible) hud.ShowHud();
        }
        else Refresh();

        testCancel = new CancellationTokenSource();
        var tester = new StrategyTester();
        var dispatcher = Application.Current.Dispatcher;
        tester.Progress += text => dispatcher.BeginInvoke(() => { model.TestProgress = text; Refresh(); });
        tester.Result += result => dispatcher.BeginInvoke(() =>
        {
            liveRows.Add(new TestRow(result.Name, result.ScoreText, false, result.Detail));
            model.TestRows = liveRows.ToList();
        });
        string summary;
        string? autoId = null, autoName = null;
        var smart = model.TestIsSmart;
        try
        {
            var ordered = model.TestIsSmart
                ? StrategyOrder.ForSmart(strategies, SelectedStrategy, StrategyOrder.ParseWinners(model.TestBest))
                : strategies;
            var report = await tester.RunAsync(ordered, SelectedStrategy, SelectedIpset, SelectedGameFilter, SelectedYoutubeWs, Engine.IsRunning, testCancel.Token, model.TestIsSmart, model.ExtraHost);
            summary = report.Summary;
            autoId = report.AutoApplyId;
            autoName = report.AutoApplyName;
        }
        catch (Exception ex)
        {
            summary = "";
            ShowError(ex.Message);
        }
        await dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background); // flush queued rows
        testing = false;
        model.CancellingTest = false;
        model.TestProgress = "";
        model.TestBest = summary;
        model.TestRows = liveRows.Select(r => r with { IsBest = BestTracker.IsBestInSummary(summary, r.Name) }).ToList();
        var stopped = testCancel?.IsCancellationRequested == true;
        if (autoId != null)
        {
            SelectStrategy(autoId, automatic: true);
            if (autoName != null) ShowNotice("Подобран способ: " + autoName, methods: true);
        }
        else if (smart && !stopped && summary.Length > 0)
        {
            // nothing applied: say so, otherwise «Подобрать» looks like it did nothing
            ShowNotice(liveRows.Any(r => !r.IsError && !r.Score.StartsWith("0/", StringComparison.Ordinal))
                ? "Лучше текущего способа не нашлось, оставили его"
                : "Ни один способ не помог. Попробуйте другие адреса обхода", methods: true);
        }
        if (showWindow)
        {
            model.Page = HudPage.More;
            if (!hud.IsVisible) hud.ShowHud();
        }
        lastProbe = DateTime.MinValue;
        Refresh();
    }

    private IReadOnlyList<ListRow> ListRows()
    {
        var rows = new List<ListRow>();
        foreach (var name in ListCatalog.Names)
        {
            var path = Path.Combine(Paths.UserLists, name);
            if (!File.Exists(path)) continue;
            var size = new FileInfo(path).Length;
            var text = size > 5_000_000 ? "" : File.ReadAllText(path);
            rows.Add(new ListRow(ListCatalog.Describe(name, size, text), rows.Count > 0));
        }
        return rows;
    }

    private void OpenList(string name)
    {
        var path = Path.Combine(Paths.UserLists, name);
        if (!ListCatalog.Names.Contains(name) || !File.Exists(path)) return;
        if (new FileInfo(path).Length > ListCatalog.ExternalThreshold)
        {
            OpenShell("notepad.exe", path);
            return;
        }
        model.EditorName = name;
        model.EditorTitle = ListCatalog.Title(name);
        model.EditorText = File.ReadAllText(path);
        model.EditorOriginal = model.EditorText;
        model.CaretText = "Строка 1, столбец 1";
        model.Page = HudPage.Editor;
    }

    private void SaveList()
    {
        var name = model.EditorName;
        if (name.Length == 0 || !ListCatalog.Names.Contains(name)) return;
        try
        {
            File.WriteAllText(Path.Combine(Paths.UserLists, name), ListCatalog.NormalizeForSave(model.EditorText));
            ShowNotice("Сохранено");
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private static string LoadDiagnostics(int limit)
    {
        var chunks = new List<string>();
        foreach (var file in new[] { Paths.AppLog, Paths.EngineLog })
        {
            var tail = Log.Tail(file, limit);
            if (tail.Length > 0) chunks.Add($"— {Path.GetFileName(file)} —\n{tail}");
        }
        return string.Join("\n\n", chunks);
    }

    private async void CheckForUpdate()
    {
        if (checkingForUpdate || updating) return;
        checkingForUpdate = true;
        try
        {
            availableRelease = await Updater.CheckAsync();
        }
        catch (Exception ex)
        {
            Log.Write("update check: " + ex.Message); // keep the previous result, like the Mac app
        }
        checkingForUpdate = false;
        Refresh();
    }

    private async void InstallUpdate()
    {
        if (availableRelease is not { } release || updating) return;
        if (!hud.ConfirmLeaveEditor()) return;
        updating = true;
        Refresh();
        try
        {
            var wasRunning = Engine.IsRunning;
            if (wasRunning)
            {
                // the new exe extracts its own winws; it restarts the engine on launch (engine-enabled=1)
                State.Write(Paths.EngineEnabled, "1");
            }
            await Task.Run(async () =>
            {
                if (wasRunning) Engine.Stop();
                try
                {
                    await Updater.InstallAsync(release);
                }
                catch
                {
                    if (wasRunning) Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs);
                    throw;
                }
            });
            Application.Current.Shutdown();
        }
        catch (Exception ex)
        {
            updating = false;
            Log.Write("update: " + ex.Message);
            Refresh();
            ShowError(ex.Message);
        }
    }

    private void ShowPendingUpdateError()
    {
        var message = State.Read(Paths.UpdateError);
        if (message.Length == 0) return;
        try { File.Delete(Paths.UpdateError); } catch { }
        ShowError(message);
    }

    private void ShowNotice(string message, bool error = false, bool methods = false, bool diagnostics = false, string actionTitle = "", Action? action = null)
    {
        model.Notice = message;
        model.NoticeError = error;
        model.NoticeMethods = methods;
        model.NoticeDiagnostics = diagnostics;
        model.NoticeCopy = diagnostics;
        model.NoticeActionTitle = actionTitle;
        model.NoticeAction = action;
        noticeTimer.Stop();
        noticeTimer.Interval = TimeSpan.FromSeconds(string.IsNullOrEmpty(actionTitle) ? 3.2 : 8.0);
        if (!error && !methods) noticeTimer.Start();
    }

    /// <summary>What happened and what to do, in plain Russian; the raw text goes to the log and the copied report.</summary>
    private void ShowError(string message)
    {
        var explained = EngineErrors.Explain(message);
        if (explained.Silent) return;
        lastPlainError = message;
        var compact = string.Join("\n", explained.Text.Replace("\r\n", "\n").Split('\n').Take(4));
        ShowNotice(compact, error: true, diagnostics: explained.OfferDiagnostics);
        if (!hud.IsVisible) hud.ShowHud();
    }

    // ---------------- review 1.9.3 ----------------

    private void LoadLists()
    {
        var rows = ListRows();
        model.Lists = rows;
        model.OwnLists = rows.Where(r => r.Info.Id.Contains("-user", StringComparison.Ordinal)).Select((r, i) => r with { ShowSeparator = i > 0 }).ToList();
        model.BuiltInLists = rows.Where(r => !r.Info.Id.Contains("-user", StringComparison.Ordinal)).Select((r, i) => r with { ShowSeparator = i > 0 }).ToList();
        model.UserEntries = LoadUserEntries();
    }

    /// <summary>Built-in lists follow the app version unless the user edited them (their copy is left alone).</summary>
    private static void RefreshDefaultLists()
    {
        try
        {
            var recorded = State.Read(Paths.DefaultListHashes).Split('\n', StringSplitOptions.RemoveEmptyEntries)
                .Select(l => l.Split(' ', 2)).Where(p => p.Length == 2).ToDictionary(p => p[1], p => p[0]);
            var next = new Dictionary<string, string>();
            foreach (var name in DefaultListRefresh.Managed)
            {
                var resource = "payload/default-lists/" + name;
                if (!Payload.Names("payload/default-lists/").Contains(resource)) continue;
                var bundled = Payload.Read(resource);
                var bundledHash = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(bundled));
                var path = Path.Combine(Paths.UserLists, name);
                var current = File.Exists(path) ? File.ReadAllBytes(path) : null;
                var currentHash = current == null ? null : Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(current));
                var decision = DefaultListRefresh.Decide(currentHash, recorded.GetValueOrDefault(name), bundledHash,
                    current == null ? 0 : ListCatalog.CountLines(System.Text.Encoding.UTF8.GetString(current)),
                    ListCatalog.CountLines(System.Text.Encoding.UTF8.GetString(bundled)));
                if (decision == DefaultListRefresh.Decision.Replace) File.WriteAllBytes(path, bundled);
                next[name] = decision == DefaultListRefresh.Decision.Keep && currentHash != bundledHash ? recorded.GetValueOrDefault(name) ?? bundledHash : bundledHash;
            }
            State.Write(Paths.DefaultListHashes, string.Join("\n", next.Select(p => p.Value + " " + p.Key)));
        }
        catch (Exception ex)
        {
            Log.Write("default lists: " + ex.Message);
        }
    }

    /// <summary>The engine died on its own while it should run: bring it back, with growing pauses and a limit.</summary>
    private void KeepEngineUp(bool running)
    {
        if (running) { if ((DateTime.Now - (model.EngineStarted ?? DateTime.Now)).TotalMinutes > 10) restartBackoff.Reset(); return; }
        if (busy || testing || updating || pausedByVpn || State.Read(Paths.EngineEnabled) != "1") return;
        if (restartBackoff.Next(DateTime.UtcNow) is not { } wait || wait > TimeSpan.Zero) return;
        restartBackoff.Attempted(DateTime.UtcNow);
        Log.Write("engine stopped on its own, starting it again");
        RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs));
    }

    // Telegram

    private void LoadTelegram()
    {
        var secret = State.Read(Paths.TelegramSecret);
        if (!TelegramProxy.IsValidSecret(secret))
        {
            secret = TelegramProxy.NewSecret();
            try { State.Write(Paths.TelegramSecret, secret); } catch (Exception ex) { Log.Write("telegram secret: " + ex.Message); }
        }
        var port = int.TryParse(State.Read(Paths.TelegramPort), out var p) && TelegramProxy.IsValidPort(p) ? p : TelegramProxy.DefaultPort;
        model.TelegramSecret = secret;
        model.TelegramPort = port;
        model.TelegramPortText = port.ToString(System.Globalization.CultureInfo.InvariantCulture);
        model.TelegramOn = State.Read(Paths.TelegramEnabled) == "1";
    }

    private bool StartTelegram(bool quiet = false)
    {
        try
        {
            telegram.Start(model.TelegramPort, model.TelegramSecret);
            model.TelegramRunning = true;
            lastTelegramProbe = DateTime.MinValue;
            return true;
        }
        catch (Exception ex)
        {
            Log.Write("telegram: " + ex.Message);
            model.TelegramRunning = false;
            // even at launch: the toggle is on, so the user should learn why Telegram does not connect
            _ = quiet;
            ShowNotice($"Порт {model.TelegramPort} занят. Выберите другой на странице Telegram.", error: true);
            return false;
        }
    }

    private void ToggleTelegram()
    {
        var next = !model.TelegramOn;
        if (next && !StartTelegram()) return;
        if (!next)
        {
            telegram.Stop();
            model.TelegramRunning = false;
            model.Telegram = ServiceHealth.Off;
        }
        model.TelegramOn = next;
        try { State.Write(Paths.TelegramEnabled, next ? "1" : "0"); } catch (Exception ex) { ShowError(ex.Message); }
    }

    private void CommitTelegramPort()
    {
        if (!int.TryParse(model.TelegramPortText.Trim(), out var port) || !TelegramProxy.IsValidPort(port))
        {
            model.TelegramPortText = model.TelegramPort.ToString(System.Globalization.CultureInfo.InvariantCulture);
            ShowNotice("Порт должен быть от 1024 до 65535", error: true);
            return;
        }
        if (port == model.TelegramPort) return;
        var old = model.TelegramPort;
        model.TelegramPort = port;
        if (model.TelegramOn)
        {
            telegram.Stop();
            if (!StartTelegram())
            {
                model.TelegramPort = old;
                model.TelegramPortText = old.ToString(System.Globalization.CultureInfo.InvariantCulture);
                StartTelegram(quiet: true);
                return;
            }
        }
        State.Write(Paths.TelegramPort, port.ToString(System.Globalization.CultureInfo.InvariantCulture));
        ShowNotice("Порт изменён. Подключите Telegram заново");
    }

    private void ProbeTelegram()
    {
        if (!model.TelegramOn) { model.Telegram = ServiceHealth.Off; return; }
        var visible = hud.IsVisible || popover.IsVisible;
        if ((DateTime.UtcNow - lastTelegramProbe).TotalSeconds < (visible ? 20 : 120)) return;
        lastTelegramProbe = DateTime.UtcNow;
        if (model.Telegram is ServiceHealth.Off or ServiceHealth.Unknown) model.Telegram = ServiceHealth.Checking;
        TelegramService.ProbeAsync().ContinueWith(t =>
        {
            var ms = t.IsCompletedSuccessfully ? t.Result : null;
            model.Telegram = ms != null ? ServiceHealth.Ok : ServiceHealth.Bad;
            model.TelegramMs = ms;
        },
            TaskScheduler.FromCurrentSynchronizationContext());
    }

    // Прокси для телефона

    private readonly LanProxyService lanProxy = new();

    // Keeps the PC from idle sleep while the phone proxy is on; the display can still turn off.
    // SetThreadExecutionState applies to the calling thread, so call it on the UI thread only.
    [DllImport("kernel32.dll")]
    private static extern uint SetThreadExecutionState(uint flags);
    private const uint EsContinuous = 0x80000000;
    private const uint EsSystemRequired = 0x00000001;

    private static void KeepAwake(bool on) =>
        SetThreadExecutionState(on ? EsContinuous | EsSystemRequired : EsContinuous);

    private void StartLanProxy()
    {
        try { lanProxy.Start(LanProxy.DefaultPort); }
        catch (Exception ex)
        {
            Log.Write("lan proxy: " + ex.Message);
            model.LanProxyOn = false;
            KeepAwake(false);
            State.Write(Paths.LanProxyEnabled, "0");
            ShowNotice($"Прокси для телефона не запустился: порт {LanProxy.DefaultPort} занят", error: true);
            return;
        }
        model.LanProxyOn = true;
        model.LanProxyFirewallBlocked = lanProxy.FirewallBlocked;
        KeepAwake(true);
        model.LanProxyHost = LanProxyService.LanAddress();
    }

    private void AllowLanProxyFirewall()
    {
        if (!model.LanProxyOn) return;
        lanProxy.EnsureFirewallRule(LanProxy.DefaultPort);
        model.LanProxyFirewallBlocked = lanProxy.FirewallBlocked;
    }

    private void ToggleLanProxy()
    {
        if (model.LanProxyOn)
        {
            lanProxy.Stop();
            model.LanProxyOn = false;
            model.LanProxyFirewallBlocked = false;
            model.LanProxyHost = "";
            KeepAwake(false);
            State.Write(Paths.LanProxyEnabled, "0");
            return;
        }
        try { State.Write(Paths.LanProxyEnabled, "1"); } catch (Exception ex) { ShowError(ex.Message); return; }
        StartLanProxy();
    }

    // Зашифрованный DNS

    private void ToggleEncryptedDns()
    {
        var next = !model.EncryptedDnsOn;
        try { State.Write(Paths.EncryptedDnsEnabled, next ? "1" : "0"); } catch (Exception ex) { ShowError(ex.Message); return; }
        model.EncryptedDnsOn = next;
        FollowDns();
        if (next && vpnActive) ShowNotice("Пока работает VPN, DNS не трогаем");
        else if (next && dns.Applied) { ShowNotice("Зашифрованный DNS включён"); model.Dns = DnsVerdict.None; }
    }

    /// <summary>One place decides what the adapter DNS should be: on toggle, VPN, network change, sleep and wake.</summary>
    private void FollowDns()
    {
        var enabled = model.EncryptedDnsOn;
        if (enabled && !vpnActive && !dns.Running)
        {
            try { dns.Start(); }
            catch (Exception ex)
            {
                ShowNotice(ex.Message, error: true);
                model.EncryptedDnsOn = false;
                State.Write(Paths.EncryptedDnsEnabled, "0");
                enabled = false;
            }
        }
        var nic = model.NetworkInterface;
        var changed = networkChanged && dns.Applied && dns.AppliedInterface.Length > 0 && dns.AppliedInterface != nic;
        networkChanged = false;
        var step = EncryptedDns.Plan(enabled, vpnActive, dns.Running, dns.Applied, changed);
        try
        {
            switch (step)
            {
                case EncryptedDns.Step.Apply: dns.Apply(nic); break;
                case EncryptedDns.Step.Reapply: DnsService.Restore(); dns.Apply(nic); break;
                case EncryptedDns.Step.Restore: DnsService.Restore(); dns.StopWatchdog(); break;
            }
        }
        catch (Exception ex)
        {
            Log.Write("dns: " + ex.Message);
        }
        if (!enabled || vpnActive) dns.Stop();
    }

    private void OnPower(Microsoft.Win32.PowerModes mode)
    {
        if (mode == Microsoft.Win32.PowerModes.Suspend)
        {
            // asleep the network goes away; wake up with the adapter's own DNS and set ours again once it is back
            try { DnsService.Restore(); } catch { }
            dns.Stop();
        }
        else if (mode == Microsoft.Win32.PowerModes.Resume)
        {
            dns.ResetYoutubeCache();
            networkChanged = true;
            lastVpnProbe = DateTime.MinValue;
            lastProbe = DateTime.MinValue;
        }
    }

    // «Не открывается сайт»

    private async void CheckSite()
    {
        if (SiteCheck.Target(model.SiteInput) is not { } host || model.SiteChecking) return;
        siteCancel?.Cancel();
        siteCancel = new CancellationTokenSource();
        var token = siteCancel.Token;
        var results = new Dictionary<SiteStep, SiteResult>();
        foreach (var step in Enum.GetValues<SiteStep>()) results[step] = SiteResult.Pending;
        void Show()
        {
            model.SiteRows = results.Select(p => new SiteStepRow(SiteCheck.Title(p.Key), SiteCheck.Word(p.Value))).ToList();
            model.SiteVerdict = SiteCheck.Verdict(results);
            model.SiteCanAdd = SiteCheck.OfferAdd(results) && !SiteCheck.IsIp(host);
        }
        model.SiteTarget = host;
        model.SiteRechecked = false;
        model.SiteChecking = true;
        Show();
        var dispatcher = Application.Current.Dispatcher;
        try
        {
            await Task.Run(() => SiteProbe.RunAsync(host, (step, result) => dispatcher.BeginInvoke(() => { results[step] = result; Show(); }), token), token);
            await dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background);
        }
        catch (OperationCanceledException) { }
        catch (Exception ex) { Log.Write("site check: " + ex.Message); }
        foreach (var step in results.Where(p => p.Value == SiteResult.Pending).Select(p => p.Key).ToList()) results[step] = SiteResult.Skipped;
        Show();
        model.SiteChecking = false;
    }

    private void AddSiteToList()
    {
        var host = model.SiteTarget;
        if (host.Length == 0) return;
        try
        {
            var path = Path.Combine(Paths.UserLists, UserLists.BypassDomains);
            Directory.CreateDirectory(Paths.UserLists);
            var current = File.Exists(path) ? File.ReadAllText(path) : "";
            File.WriteAllText(path, UserLists.Add(current, host));
            model.SiteCanAdd = false;
            if (Engine.IsRunning)
            {
                RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs), failure =>
                {
                    if (failure != null) return;
                    ShowNotice("Добавлено в обход: " + host);
                    model.SiteInput = host;
                    model.SiteRechecked = true;
                    CheckSite();
                });
            }
            else ShowNotice("Добавлено в обход: " + host + ". Включите Nimbus");
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void OpenShell(string target, string? argument = null)
    {
        try
        {
            var psi = new ProcessStartInfo(target) { UseShellExecute = true };
            if (argument != null) psi.ArgumentList.Add(argument);
            Process.Start(psi)?.Dispose();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void RefreshVpn()
    {
        if (vpnProbing || (DateTime.UtcNow - lastVpnProbe).TotalSeconds < 4) return;
        lastVpnProbe = DateTime.UtcNow;
        vpnProbing = true;
        // walking adapters and processes takes tens of ms: keep it off the UI thread so animations don't stall
        Task.Run(() =>
        {
            var snapshot = Tunnels.Capture();
            // new VPN servers and edits to the user's list reach winws through the file it watches
            if (Engine.IsRunning) Tunnels.WriteLeaveAloneFile(snapshot.Endpoints);
            return (Match: SystemDiagnostics.DetectVpn(), Nic: LocalNetwork.Primary(), Snapshot: snapshot);
        }).ContinueWith(t =>
        {
            vpnProbing = false;
            if (t.IsCompletedSuccessfully) ApplyVpn(t.Result.Match, t.Result.Nic.Name, t.Result.Nic.Address, t.Result.Snapshot);
        }, TaskScheduler.FromCurrentSynchronizationContext());
    }

    private string pendingPlan = "";
    private DateTime lastPlanRestart = DateTime.MinValue;

    /// <summary>
    /// The WinDivert interface filter is fixed when winws starts, so the engine restarts when the physical
    /// interface or the presence of a VPN adapter changes. A change has to hold for two probes to count.
    /// </summary>
    private void FollowNetwork(NetworkSnapshot snapshot)
    {
        var running = Engine.RunningPlan;
        var wanted = snapshot.Plan.Signature;
        if (!Engine.IsRunning || running.Length == 0 || running == wanted) { pendingPlan = ""; return; }
        if (busy || testing || updating || pausedByVpn) return;
        if (pendingPlan != wanted) { pendingPlan = wanted; return; }
        if ((DateTime.UtcNow - lastPlanRestart).TotalSeconds < 15) return;
        pendingPlan = "";
        lastPlanRestart = DateTime.UtcNow;
        Log.Write($"network changed ({running} → {wanted}), restarting the engine");
        RunEngineOperation(() => Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs, network: snapshot));
    }

    private void SaveLeaveAlone(string text)
    {
        var parsed = LeaveAlone.Parse(text);
        var normalized = string.Join(", ", parsed.Entries);
        try
        {
            State.Write(Paths.LeaveAlone, normalized);
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
            return;
        }
        if (parsed.Invalid.Count > 0) ShowNotice("Не распознал: " + string.Join(", ", parsed.Invalid.Take(3)), error: true);
        if (normalized != text) model.LeaveAlone = normalized;
        if (Engine.IsRunning) Task.Run(() => Tunnels.WriteLeaveAloneFile(Tunnels.Capture().Endpoints));
    }

    private void ApplyVpn(VpnMatch match, string nicName, string nicAddress, NetworkSnapshot snapshot)
    {
        var fullTunnel = match.IsVpn && VpnSignatures.IsFullTunnelClient(match.Reason);
        // VPN traffic is left alone now, so a VPN is a note, not a warning; only a client that takes over every connection is
        model.VpnWarning = fullTunnel ? (match.Reason ?? "VPN") + " · обход не сработает" : "";
        model.VpnNote = match.IsVpn && !fullTunnel ? (match.Reason ?? "VPN") + " · не трогаем" : "";
        model.NetworkInterface = nicName;
        model.NetworkAddress = nicAddress;
        if (model.LanProxyOn) model.LanProxyHost = LanProxyService.LanAddress();
        FollowNetwork(snapshot);
        vpnActive = match.IsVpn;
        FollowDns();
        var auto = model.AutoPauseVpn;
        if (auto && match.IsVpn && Engine.IsRunning && !testing && !busy && !updating)
        {
            pausedByVpn = true;
            RunEngineOperation(() =>
            {
                Engine.Stop();
                State.Write(Paths.EngineEnabled, "0");
            }, failure =>
            {
                if (failure == null) ShowNotice("Nimbus на паузе: активен VPN");
            });
            return;
        }
        if (auto && !match.IsVpn && pausedByVpn && !Engine.IsRunning && !testing && !busy && !updating)
        {
            pausedByVpn = false;
            RunEngineOperation(() =>
            {
                Engine.Start(SelectedStrategy, SelectedIpset, gameFilterMode: SelectedGameFilter, youtubeWsMode: SelectedYoutubeWs);
                State.Write(Paths.EngineEnabled, "1");
            }, failure =>
            {
                if (failure == null) ShowNotice("VPN выключен, Nimbus снова включён");
            });
            return;
        }
        if (!match.IsVpn && Engine.IsRunning) pausedByVpn = false;
    }

    private void ToggleAutoPause()
    {
        var next = State.Read(Paths.VpnAutoPause) != "1";
        State.Write(Paths.VpnAutoPause, next ? "1" : "0");
        if (!next) pausedByVpn = false;
        Refresh();
    }

    private async void UpdateLists()
    {
        if (busy || testing || model.UpdatingLists) return;
        model.UpdatingLists = true;
        try
        {
            var files = await Task.Run(DownloadUpstreamLists);
            var stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
            var backup = Path.Combine(Paths.UserLists, "backup-" + stamp);
            ListUpdater.Apply(Paths.UserLists, files, backup);
            ShowNotice($"Списки обновлены ({files.Count})");
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
        model.UpdatingLists = false;
        if (model.Page == HudPage.Lists) { model.Lists = ListRows(); model.UserEntries = LoadUserEntries(); }
    }

    private static IReadOnlyDictionary<string, string> DownloadUpstreamLists()
    {
        using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Nimbus");
        var files = new Dictionary<string, string>();
        foreach (var name in ListUpdater.UpstreamFiles)
        {
            var bytes = client.GetByteArrayAsync(ListUpdater.FileUrl(name)).GetAwaiter().GetResult();
            var text = ListUpdater.Decode(bytes);
            var check = ListUpdater.Validate(name, text);
            if (!check.Ok) throw new InvalidOperationException(check.Reason);
            files[name] = text;
        }
        return files;
    }

    private async void FixTcpTimestamps()
    {
        await Task.Run(Engine.EnableTcpTimestamps);
        OpenDiagnostics();
    }

    private async void OpenDiagnostics()
    {
        model.Page = HudPage.Diagnostics;
        LoadLogs();
        if (model.DiagnosticsRunning) return;
        model.Dns = DnsVerdict.Checking;
        model.Diagnostics = Array.Empty<DiagnosticViewRow>();
        model.DiagnosticsElapsed = 0;
        model.YoutubeDnsPicked = dns.YoutubeDnsPicked;
        model.DiagnosticsRunning = true;
        var watch = Stopwatch.StartNew();
        IReadOnlyList<DiagnosticRow> rows;
        try
        {
            rows = await Task.Run(SystemDiagnostics.Collect);
        }
        catch (Exception ex)
        {
            rows = new[] { new DiagnosticRow("Диагностика", DiagnosticLevel.Fail, ex.Message) };
        }
        model.DiagnosticsElapsed = watch.Elapsed.TotalSeconds;
        model.DiagnosticsRunning = false;
        // the DNS row comes from the substitution check, which already ran when the page opened
        if (model.Dns == DnsVerdict.Checking)
        {
            try { model.Dns = await DnsProbe.RunAsync(); } catch { model.Dns = DnsVerdict.Unknown; }
        }
        var all = rows.ToList();
        if (model.DnsChecked && model.Dns != DnsVerdict.Checking)
        {
            var level = DnsSubstitution.Level(model.Dns) == "WARN" ? DiagnosticLevel.Warn : DiagnosticLevel.Pass;
            all.Add(new DiagnosticRow("DNS", level, DnsSubstitution.Text(model.Dns)));
        }
        model.Diagnostics = all.Select((r, i) => new DiagnosticViewRow(r.LevelText, r.Name, r.Detail, i > 0)).ToList();
        model.YoutubeDnsPicked = dns.YoutubeDnsPicked;
        model.DiagnosticText = SystemDiagnostics.Format(all);
    }

    private void CopyDiagnostics()
    {
        try
        {
            if (model.DiagnosticText.Length == 0) return;
            Clipboard.SetText(model.DiagnosticText);
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private static string ReadUserList(string name)
    {
        var path = Path.Combine(Paths.UserLists, name);
        return File.Exists(path) ? File.ReadAllText(path) : "";
    }

    /// <summary>Writes the lists an import changed (all but <paramref name="keep"/>, which the editor holds) and refreshes the page.</summary>
    private bool WriteImported(ListImport.Outcome outcome, string? keep = null)
    {
        var wrote = false;
        Directory.CreateDirectory(Paths.UserLists);
        foreach (var (name, text) in outcome.Files)
        {
            if (string.Equals(name, keep, StringComparison.OrdinalIgnoreCase)) continue;
            File.WriteAllText(Path.Combine(Paths.UserLists, name), text);
            wrote = true;
        }
        model.UserEntries = LoadUserEntries();
        model.Lists = ListRows();
        ShowNotice(outcome.Message);
        return wrote;
    }

    private static string? PickListFile()
    {
        var dialog = new Microsoft.Win32.OpenFileDialog
        {
            Title = "Выбрать файл",
            Filter = "Списки (*.txt;*.lst)|*.txt;*.lst|Все файлы (*.*)|*.*",
        };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    }

    private static string? ReadListFile(string path, Action<string> fail)
    {
        try
        {
            if (new FileInfo(path).Length > ListImport.MaxFileBytes)
            {
                fail("Файл слишком большой");
                return null;
            }
            return File.ReadAllText(path);
        }
        catch (Exception ex)
        {
            fail(ex.Message);
            return null;
        }
    }

    private void ImportListFile(bool exclude)
    {
        if (PickListFile() is not { } path || ReadListFile(path, m => ShowError(m)) is not { } text) return;
        try
        {
            var outcome = ListImport.Import(text, exclude, ReadUserList);
            if (WriteImported(outcome)) ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    /// <summary>The open list keeps its unsaved text: entries for it are appended there, the other kind goes to its own file.</summary>
    private void ImportEditorFile()
    {
        var name = model.EditorName;
        if (!name.EndsWith("-user.txt", StringComparison.Ordinal) || !ListCatalog.Names.Contains(name)) return;
        if (PickListFile() is not { } path || ReadListFile(path, m => ShowError(m)) is not { } text) return;
        try
        {
            var exclude = name is UserLists.ExcludeDomains or UserLists.ExcludeIpset;
            var outcome = ListImport.Import(text, exclude, n => n == name ? model.EditorText : ReadUserList(n));
            if (outcome.Files.TryGetValue(name, out var merged)) model.EditorText = merged;
            if (WriteImported(outcome, keep: name)) ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void AddListEntry(bool exclude)
    {
        var tokens = ListImport.Tokens(model.ListInput).ToList();
        if (tokens.Count > 1)
        {
            try
            {
                var outcome = ListImport.Import(model.ListInput, exclude, ReadUserList);
                model.ListInput = "";
                if (WriteImported(outcome)) ApplyIfRunning();
            }
            catch (Exception ex)
            {
                ShowError(ex.Message);
            }
            return;
        }
        var parsed = HostEntry.Parse(tokens.FirstOrDefault());
        if (parsed == null)
        {
            ShowError("Не получилось распознать домен или IP");
            return;
        }
        try
        {
            var name = UserLists.FileFor(parsed.Kind, exclude);
            var path = Path.Combine(Paths.UserLists, name);
            Directory.CreateDirectory(Paths.UserLists);
            var current = File.Exists(path) ? File.ReadAllText(path) : "";
            File.WriteAllText(path, UserLists.Add(current, parsed.Value));
            model.ListInput = "";
            model.UserEntries = LoadUserEntries();
            model.Lists = ListRows();
            ShowNotice((exclude ? "Исключено: " : "Добавлено в обход: ") + parsed.Value);
            ApplyIfRunning();
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void RemoveListEntry(UserEntryRow entry)
    {
        try
        {
            var path = Path.Combine(Paths.UserLists, entry.File);
            var current = File.Exists(path) ? File.ReadAllText(path) : "";
            File.WriteAllText(path, UserLists.Remove(current, entry.Value));
            model.UserEntries = LoadUserEntries();
            model.Lists = ListRows();
            ApplyIfRunning();
            ShowNotice("Удалено: " + entry.Value, actionTitle: "Вернуть", action: () => RestoreListEntry(entry));
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private void RestoreListEntry(UserEntryRow entry)
    {
        try
        {
            var path = Path.Combine(Paths.UserLists, entry.File);
            var current = File.Exists(path) ? File.ReadAllText(path) : "";
            File.WriteAllText(path, UserLists.Add(current, entry.Value));
            model.UserEntries = LoadUserEntries();
            model.Lists = ListRows();
            ApplyIfRunning();
            ShowNotice("Возвращено: " + entry.Value);
        }
        catch (Exception ex)
        {
            ShowError(ex.Message);
        }
    }

    private static IReadOnlyList<UserEntryRow> LoadUserEntries()
    {
        var rows = new List<UserEntryRow>();
        foreach (var name in new[] { UserLists.BypassDomains, UserLists.BypassIpset, UserLists.ExcludeDomains, UserLists.ExcludeIpset })
        {
            var path = Path.Combine(Paths.UserLists, name);
            if (!File.Exists(path)) continue;
            foreach (var value in UserLists.ReadEntries(File.ReadAllText(path)))
            {
                rows.Add(new UserEntryRow(name, value));
            }
        }
        return rows;
    }

        public void Shutdown()
    {
        testCancel?.Cancel();
        telegram.Stop();
        lanProxy.Stop();
        KeepAwake(false);
        try { DnsService.Restore(); } catch (Exception ex) { Log.Write("dns restore: " + ex.Message); }
        dns.Stop();
        tray.Dispose();
    }
}

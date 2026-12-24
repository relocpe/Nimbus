using System;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// The tray popover (B «Инверсия», 360 wide): status in one word on a block that inverts with the state, the two
/// services, «Обход для игр», and «Открыть Nimbus» for the window. Anchored to the taskbar corner, closes when it
/// loses focus.
/// </summary>
internal partial class PopoverWindow : Window
{
    private const double ShadowMargin = 18, EdgeGap = 12;
    private readonly HudModel model;
    private DateTime hiddenAt = DateTime.MinValue;

    public PopoverWindow(HudModel model)
    {
        this.model = model;
        InitializeComponent();
        DataContext = model;
        Deactivated += (_, _) => HidePopover();
        SizeChanged += (_, _) => { if (IsVisible) Reposition(); };
        PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { HidePopover(); e.Handled = true; } };
        model.PropertyChanged += (_, _) => UpdateHero();
        UpdateHero();
    }

    /// <summary>Fault: «Выключить» and «Подобрать» under the status. Otherwise the toggle next to it.</summary>
    private void UpdateHero()
    {
        var problem = model.IsProblem;
        // a fault offers both, on their own row under the status word
        HeroActions.Visibility = problem ? Visibility.Collapsed : Visibility.Visible;
        FaultActions.Visibility = problem ? Visibility.Visible : Visibility.Collapsed;
        var len = model.StatusWord.Length;
        var wordSize = len >= 9 ? 19.0 : len >= 7 ? 22.0 : 26.0;
        System.Windows.Documents.TextElement.SetFontSize(HeroWord, wordSize);
        HeroWord.Opacity = model.NotBusy ? 1.0 : 0.65;
        HeroMark.Reload();
    }

    public bool RecentlyHidden => (DateTime.UtcNow - hiddenAt).TotalMilliseconds < 350;

    public void ShowPopover()
    {
        if (!IsVisible)
        {
            Opacity = 0;
            Show();
        }
        UpdateLayout();
        Reposition();
        Activate();
        model.Tick();
        if (Motion.Reduce) Opacity = 1;
        else BeginAnimation(OpacityProperty, Motion.To(1, SpringKind.Snappy));
    }

    public void HidePopover()
    {
        if (!IsVisible) return;
        hiddenAt = DateTime.UtcNow;
        BeginAnimation(OpacityProperty, null);
        Hide();
    }

    public void RefreshThemeBrushes() => InvalidateVisual();

    /// <summary>Next to the notification area, on the monitor with the taskbar.</summary>
    private void Reposition()
    {
        var bar = TaskbarInfo.Query();
        var screen = TaskbarInfo.ScreenOf(bar);
        var source = PresentationSource.FromVisual(this);
        var sx = source?.CompositionTarget?.TransformToDevice.M11 ?? 1.0;
        var sy = source?.CompositionTarget?.TransformToDevice.M22 ?? 1.0;
        var (edge, work) = PanelPlacement.Resolve(
            new PixelRect(screen.Bounds.Left, screen.Bounds.Top, screen.Bounds.Right, screen.Bounds.Bottom),
            new PixelRect(screen.WorkingArea.Left, screen.WorkingArea.Top, screen.WorkingArea.Right, screen.WorkingArea.Bottom),
            bar?.Edge, bar?.AutoHide ?? false, bar?.Thickness ?? 0, (int)Math.Round(48 * sy));
        var width = ActualWidth > 0 ? ActualWidth : Width;
        var height = ActualHeight;
        var inset = EdgeGap - ShadowMargin;
        var left = work.Right / sx - width - inset;
        var top = work.Bottom / sy - height - inset;
        if (edge == ScreenEdge.Top) top = work.Top / sy + inset;
        if (edge == ScreenEdge.Left) left = work.Left / sx + inset;
        Left = Math.Max(work.Left / sx - ShadowMargin, left);
        Top = Math.Max(work.Top / sy - ShadowMargin, top);
    }

    private void Toggle_Click(object sender, RoutedEventArgs e) => model.PerformToggle();
    private void GameBypass_Click(object sender, RoutedEventArgs e) => model.ToggleGameBypass();
    private void Telegram_Click(object sender, RoutedEventArgs e) => model.ToggleTelegram();
    private void NoticeMethods_Click(object sender, RoutedEventArgs e) { model.DismissNotice(); model.OpenMethods(); }
    private void NoticeDiagnostics_Click(object sender, RoutedEventArgs e) { model.DismissNotice(); model.OpenWindow(HudPage.Diagnostics); }
    private void DismissNotice_Click(object sender, RoutedEventArgs e) => model.DismissNotice();
    private void Open_Click(object sender, RoutedEventArgs e) => model.OpenWindow(HudPage.Main);
    private void Settings_Click(object sender, RoutedEventArgs e) => model.OpenWindow(HudPage.Settings);
    private void Pick_Click(object sender, RoutedEventArgs e) => model.FindAndApply();
    private void Report_Click(object sender, RoutedEventArgs e) => model.ReportProblem();
    private void Quit_Click(object sender, RoutedEventArgs e) => model.Quit();

    private void Strategy_Click(object sender, RoutedEventArgs e)
    {
        var menu = new System.Windows.Controls.ContextMenu();
        foreach (var strategy in model.Strategies)
        {
            var item = new System.Windows.Controls.MenuItem { Header = strategy.Name, IsChecked = strategy.Id == model.SelectedStrategyId };
            var id = strategy.Id;
            item.Click += (_, _) => model.SelectStrategy(id);
            menu.Items.Add(item);
        }
        menu.PlacementTarget = (UIElement)sender;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
        menu.IsOpen = true;
    }

    /// <summary>The «…» menu: Settings, report, restart, quit.</summary>
    private void More_Click(object sender, RoutedEventArgs e)
    {
        var menu = new System.Windows.Controls.ContextMenu();
        void Add(string title, Action run)
        {
            var item = new System.Windows.Controls.MenuItem { Header = title };
            item.Click += (_, _) => run();
            menu.Items.Add(item);
        }
        Add("Настройки", () => model.OpenWindow(HudPage.Settings));
        Add("Сообщить о проблеме", () => model.ReportProblem());
        if (model.Running) Add("Перезапустить", () => model.RestartService());
        menu.Items.Add(new System.Windows.Controls.Separator());
        Add("Выйти", () => model.Quit());
        menu.PlacementTarget = (UIElement)sender;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Top;
        menu.IsOpen = true;
    }
}

using System;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Editorial tray popover (300 px wide): open grid without nested cards, full-width primary capsule, 1 px hairlines,
/// Discord / YouTube columns, flat control rows («Способ», «Telegram», «Игры»), and compact footer.
/// </summary>
internal partial class PopoverWindow : Window
{
    private const double ShadowMargin = 18, EdgeGap = 12;
    private readonly HudModel model;
    private DateTime hiddenAt = DateTime.MinValue;
    private bool hiding;
    private ScreenEdge lastEdge = ScreenEdge.Bottom;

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

    private void UpdateHero()
    {
        var problem = model.IsProblem;
        var picking = model.Testing && model.TestIsSmart;
        HeroActions.Visibility = problem ? Visibility.Collapsed : Visibility.Visible;
        FaultActions.Visibility = problem ? Visibility.Visible : Visibility.Collapsed;
        HeroToggle.Visibility = picking ? Visibility.Collapsed : Visibility.Visible;
        HeroPick.Visibility = picking ? Visibility.Visible : Visibility.Collapsed;
        var len = model.PopoverStatusWord.Length;
        HeroWord.FontSize = len >= 14 ? 17.0 : len >= 10 ? 19.0 : 22.0;
        HeroWord.Opacity = model.NotBusy ? 1.0 : 0.65;
        HeroMark.Reload();
    }

    public bool RecentlyHidden => (DateTime.UtcNow - hiddenAt).TotalMilliseconds < 350;

    public void ShowPopover()
    {
        hiding = false;
        Root.BeginAnimation(OpacityProperty, null);
        BeginAnimation(OpacityProperty, null);
        Opacity = 1;
        var wasVisible = IsVisible;
        if (!wasVisible)
        {
            Root.Opacity = 0;
            Show();
        }
        UpdateLayout();
        Reposition();
        Activate();
        model.Tick();
        if (Motion.Reduce)
        {
            Root.RenderTransform = Transform.Identity;
            Root.BeginAnimation(OpacityProperty, Motion.Fade(Root.Opacity, 1, 130));
        }
        else
        {
            var dy = lastEdge == ScreenEdge.Top ? -6.0 : 6.0;
            Root.RenderTransformOrigin = new Point(0.5, lastEdge == ScreenEdge.Top ? 0 : 1);
            Motion.BlurShiftIn(Root, 0, dy, 0, SpringKind.Snappy, 0, 0.96);
        }
    }

    public void HidePopover()
    {
        if (!IsVisible || hiding) return;
        hiding = true;
        hiddenAt = DateTime.UtcNow;
        var fade = Motion.Fade(Root.Opacity, 0, 150);
        fade.Completed += (_, _) =>
        {
            if (!hiding) return;
            hiding = false;
            Hide();
            Root.BeginAnimation(OpacityProperty, null);
            Root.Opacity = 1;
            Root.RenderTransform = Transform.Identity;
        };
        if (!Motion.Reduce)
        {
            Root.RenderTransformOrigin = new Point(0.5, lastEdge == ScreenEdge.Top ? 0 : 1);
            var scale = new ScaleTransform(1, 1);
            Root.RenderTransform = scale;
            var shrink = new System.Windows.Media.Animation.DoubleAnimation(1, 0.98, TimeSpan.FromMilliseconds(150))
            {
                EasingFunction = new System.Windows.Media.Animation.CubicEase { EasingMode = System.Windows.Media.Animation.EasingMode.EaseOut },
            };
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, shrink);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, shrink);
        }
        Root.BeginAnimation(OpacityProperty, fade);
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
        lastEdge = edge;
        if (edge == ScreenEdge.Top) top = work.Top / sy + inset;
        if (edge == ScreenEdge.Left) left = work.Left / sx + inset;
        Left = Math.Max(work.Left / sx - ShadowMargin, left);
        Top = Math.Max(work.Top / sy - ShadowMargin, top);
    }

    private void Toggle_Click(object sender, RoutedEventArgs e) => model.PerformToggle();
    private void Recheck_Click(object sender, RoutedEventArgs e) => model.RecheckServices();
    private void GameBypass_Click(object sender, RoutedEventArgs e) => model.ToggleGameBypass();
    private void Telegram_Click(object sender, RoutedEventArgs e) => model.ToggleTelegram();
    private void NoticeMethods_Click(object sender, RoutedEventArgs e) { model.DismissNotice(); model.OpenMethods(); }
    private void NoticeDiagnostics_Click(object sender, RoutedEventArgs e) { model.DismissNotice(); model.OpenWindow(HudPage.Diagnostics); }
    private void NoticeAction_Click(object sender, RoutedEventArgs e) { var action = model.NoticeAction; model.DismissNotice(); action?.Invoke(); }
    private void DismissNotice_Click(object sender, RoutedEventArgs e) => model.DismissNotice();
    private void Open_Click(object sender, RoutedEventArgs e) => model.OpenWindow(HudPage.Main);
    private void Pick_Click(object sender, RoutedEventArgs e) => model.FindAndApply();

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
        menu.Items.Add(new System.Windows.Controls.Separator());
        var auto = new System.Windows.Controls.MenuItem { Header = model.AutoTitle + "…", IsEnabled = model.FindEnabled };
        auto.Click += (_, _) => model.FindAndApply();
        menu.Items.Add(auto);
        menu.PlacementTarget = (UIElement)sender;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
        menu.IsOpen = true;
    }

    /// <summary>The «…» menu: Подобрать, Обновить списки, Диагностика, Выйти.</summary>
    private void More_Click(object sender, RoutedEventArgs e)
    {
        var menu = new System.Windows.Controls.ContextMenu();
        void Add(string title, Action run, bool enabled = true)
        {
            var item = new System.Windows.Controls.MenuItem { Header = title, IsEnabled = enabled };
            item.Click += (_, _) => run();
            menu.Items.Add(item);
        }
        Add(model.AutoTitle, () => model.FindAndApply(), model.FindEnabled);
        Add(model.UpdateListsTitle, () => model.UpdateLists(), model.CanUpdateLists);
        Add("Диагностика", () => model.OpenWindow(HudPage.Diagnostics));
        menu.Items.Add(new System.Windows.Controls.Separator());
        Add("Выйти", () => model.Quit());
        menu.PlacementTarget = (UIElement)sender;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Top;
        menu.IsOpen = true;
    }
}

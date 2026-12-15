using System.Windows;
using System.Windows.Controls;

namespace Nimbus;

internal partial class ShellWindow : Window
{
    private readonly HudModel model;
    private ShellPage page = ShellPage.Overview;

    public ShellWindow(HudModel model)
    {
        this.model = model;
        DataContext = model;
        InitializeComponent();
        model.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(HudModel.Running) or nameof(HudModel.CompactTitle) or nameof(HudModel.ToggleDetail))
                SyncBanner();
        };
        SyncBanner();
    }

    public void ShowPage(ShellPage next)
    {
        page = next;
        foreach (var btn in new[] { NavOverview, NavLists, NavGames, NavStrategies, NavDiagnostics, NavSettings })
            btn.Tag = null;
        var on = next switch
        {
            ShellPage.Overview => NavOverview,
            ShellPage.Lists => NavLists,
            ShellPage.GameFilter => NavGames,
            ShellPage.Strategies => NavStrategies,
            ShellPage.Diagnostics => NavDiagnostics,
            _ => NavSettings,
        };
        on.Tag = "on";
        HeaderTitle.Text = next switch
        {
            ShellPage.Overview => "Обзор",
            ShellPage.Lists => "Списки",
            ShellPage.GameFilter => "Игровой фильтр",
            ShellPage.Strategies => "Способы",
            ShellPage.Diagnostics => "Диагностика",
            _ => "Настройки",
        };
        HeaderGlyph.Text = next switch
        {
            ShellPage.Lists => "\uE8FD",
            ShellPage.GameFilter => "\uE7FC",
            ShellPage.Strategies => "\uE7C4",
            ShellPage.Diagnostics => "\uE9D9",
            ShellPage.Settings => "\uE713",
            _ => "\uE80F",
        };
        SyncBanner();
        Show();
        Activate();
    }

    private void SyncBanner()
    {
        BannerTitle.Text = model.CompactTitle;
        BannerDetail.Text = model.ToggleDetail;
        BannerToggle.Content = model.Running ? "Выключить" : "Включить";
        SidebarStatus.Text = model.Running ? "Работает" : "Выключен";
    }

    private void Nav_Click(object sender, RoutedEventArgs e)
    {
        var next = sender == NavLists ? ShellPage.Lists
            : sender == NavGames ? ShellPage.GameFilter
            : sender == NavStrategies ? ShellPage.Strategies
            : sender == NavDiagnostics ? ShellPage.Diagnostics
            : sender == NavSettings ? ShellPage.Settings
            : ShellPage.Overview;
        model.OpenWindow(next);
    }

    private void Toggle_Click(object sender, RoutedEventArgs e) => model.PerformToggle();
    private void Pick_Click(object sender, RoutedEventArgs e) => model.FindAndApply();
}

using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using Nimbus.Core;

namespace Nimbus;

/// <summary>«Как подключить»: phone steps with the real address, and a QR that adds the proxy to Telegram.</summary>
internal static class ProxyHelpWindow
{
    private static Window? open;

    public static void Show(Window owner, HudModel model)
    {
        if (open != null) { open.Activate(); return; }
        var host = model.LanProxyHasHost ? model.LanProxyHost : "адрес компьютера";
        var port = model.LanProxyPort.ToString();
        var panel = new StackPanel { Margin = new Thickness(24) };
        void Title(string text) => panel.Children.Add(new TextBlock { Text = text, FontSize = 15, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 14, 0, 6) });
        void Steps(params string[] lines)
        {
            for (var i = 0; i < lines.Length; i++)
                panel.Children.Add(new TextBox { Text = $"{i + 1}. {lines[i]}", FontSize = 13, IsReadOnly = true, BorderThickness = new Thickness(0), Background = Brushes.Transparent, Foreground = (Brush)owner.FindResource("T1Brush"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 2) });
        }

        Title("iPhone");
        Steps("Настройки > Wi-Fi > (i) у вашей сети", "Настройка прокси > Вручную", $"Сервер: {host}, порт: {port}", "Сохранить");
        Title("Android");
        Steps("Настройки > Wi-Fi > ваша сеть > Изменить (или Дополнительно)", "Прокси > Вручную", $"Узел: {host}, порт: {port}", "Сохранить");
        Title("Telegram");
        Steps("Наведите камеру телефона на код и откройте Telegram",
            "Или вручную: Настройки > Данные и память > Прокси > Добавить прокси > SOCKS5",
            $"Сервер: {host}, порт: {port}");
        if (model.LanProxyHasHost && QrCode.Encode(LanProxy.TelegramLink(model.LanProxyHost, model.LanProxyPort)) is { } qr)
            panel.Children.Add(new Border { Background = Brushes.White, Padding = new Thickness(10), Margin = new Thickness(0, 10, 0, 0), HorizontalAlignment = HorizontalAlignment.Left, Child = Draw(qr, 4) });
        panel.Children.Add(new TextBlock
        {
            Text = "Компьютер должен быть включён и в той же сети Wi-Fi. Чтобы отключить, верните «Прокси: Выкл» в настройках Wi-Fi и выключите прокси в Telegram.",
            FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 14, 0, 0), Opacity = 0.7,
        });

        var window = new Window
        {
            Title = "Как подключить телефон",
            Owner = owner,
            Width = 480,
            SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Content = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = panel, MaxHeight = 720 },
        };
        window.SetResourceReference(Control.BackgroundProperty, "PopBrush");
        window.SetResourceReference(Control.ForegroundProperty, "T1Brush");
        window.Closed += (_, _) => open = null;
        open = window;
        window.Show();
    }

    private static FrameworkElement Draw(bool[,] modules, int scale)
    {
        var size = modules.GetLength(0);
        var geometry = new GeometryGroup();
        for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
                if (modules[y, x]) geometry.Children.Add(new RectangleGeometry(new Rect(x * scale, y * scale, scale, scale)));
        geometry.Freeze();
        return new Path { Data = geometry, Fill = Brushes.Black, Width = size * scale, Height = size * scale, SnapsToDevicePixels = true };
    }
}

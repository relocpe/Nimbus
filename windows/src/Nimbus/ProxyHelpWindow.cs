using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Steps for connecting a phone, with the real address, and a QR that adds the proxy to Telegram.</summary>
internal static class PhoneHelpContent
{
    public static void Fill(Panel panel, FrameworkElement owner, HudModel model)
    {
        panel.Children.Clear();
        if (!model.LanProxyOn || !model.LanProxyHasHost) return;
        var host = model.LanProxyHost;
        var port = model.LanProxyPort.ToString();
        void Title(string text) => panel.Children.Add(new TextBlock { Text = text, FontSize = 15, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 14, 0, 6) });
        void Steps(params string[] lines)
        {
            for (var i = 0; i < lines.Length; i++)
                panel.Children.Add(new TextBox { Text = $"{i + 1}. {lines[i]}", FontSize = 13, IsReadOnly = true, BorderThickness = new Thickness(0), Background = Brushes.Transparent, Foreground = (Brush)owner.FindResource("T1Brush"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 2) });
        }

        Title("iPhone");
        Steps("Настройки › Wi-Fi › (i) у сети", "Прокси › Вручную", $"Сервер: {host}, порт: {port}", "Сохранить");
        Title("Android");
        Steps("Настройки › Wi-Fi › ваша сеть › Изменить", "Прокси › Вручную", $"Узел: {host}, порт: {port}", "Сохранить");
        Title("Telegram");
        Steps("Отсканируйте QR-код камерой", $"Вручную: Данные и память › Прокси › SOCKS5 › {host}:{port}");
        if (QrCode.Encode(LanProxy.TelegramLink(host, model.LanProxyPort)) is { } qr)
            panel.Children.Add(new Border { Background = Brushes.White, Padding = new Thickness(10), Margin = new Thickness(0, 10, 0, 0), HorizontalAlignment = HorizontalAlignment.Left, Child = Draw(qr, 4) });
        panel.Children.Add(new TextBlock
        {
            Text = "Нужен один Wi-Fi и включённый компьютер. Для отключения выключите прокси в Wi-Fi и Telegram.",
            FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 14, 0, 0), Opacity = 0.7,
        });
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

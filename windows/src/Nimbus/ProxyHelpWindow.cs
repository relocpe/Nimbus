using System.Windows;
using System.Windows.Automation;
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
        void Steps(Panel target, params string[] lines)
        {
            for (var i = 0; i < lines.Length; i++)
                target.Children.Add(new TextBox
                {
                    Text = $"{i + 1}. {lines[i]}",
                    FontSize = 13,
                    IsReadOnly = true,
                    BorderThickness = new Thickness(0),
                    Background = Brushes.Transparent,
                    Foreground = (Brush)owner.FindResource("T1Brush"),
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 2, 0, 2),
                });
        }

        if (model.PhonePlatformAndroid)
            Steps(panel, "Настройки › Wi-Fi › ваша сеть › Изменить", "Прокси › Вручную", $"Узел: {host}, порт: {port}", "Сохранить");
        else
            Steps(panel, "Настройки › Wi-Fi › (i) у сети", "Прокси › Вручную", $"Сервер: {host}, порт: {port}", "Сохранить");

        panel.Children.Add(new TextBlock
        {
            Text = "Telegram",
            FontSize = 13,
            FontWeight = FontWeights.Medium,
            Foreground = (Brush)owner.FindResource("T1Brush"),
            Margin = new Thickness(0, 14, 0, 8),
        });

        var tgRow = new DockPanel { LastChildFill = true };
        if (QrCode.Encode(LanProxy.TelegramLink(host, model.LanProxyPort)) is { } qr)
        {
            var qrBorder = new Border
            {
                Background = Brushes.White,
                CornerRadius = new CornerRadius(10),
                Padding = new Thickness(10),
                Margin = new Thickness(14, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Top,
                Child = Draw(qr, 128),
            };
            AutomationProperties.SetName(qrBorder, "QR-код для Telegram-прокси");
            DockPanel.SetDock(qrBorder, Dock.Right);
            tgRow.Children.Add(qrBorder);
        }
        var tgSteps = new StackPanel();
        Steps(tgSteps, "Отсканируйте QR-код камерой", $"Вручную: Данные и память › Прокси › SOCKS5 › {host}:{port}");
        tgRow.Children.Add(tgSteps);
        panel.Children.Add(tgRow);

        panel.Children.Add(new TextBlock
        {
            Text = "Нужен один Wi-Fi и включённый компьютер. Для отключения выключите прокси в Wi-Fi и Telegram.",
            FontSize = 11.5,
            Foreground = (Brush)owner.FindResource("T2Brush"),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 12, 0, 0),
        });
    }

    private static FrameworkElement Draw(bool[,] modules, double targetSize)
    {
        var size = modules.GetLength(0);
        var geometry = new GeometryGroup();
        for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
                if (modules[y, x]) geometry.Children.Add(new RectangleGeometry(new Rect(x, y, 1, 1)));
        geometry.Freeze();
        var path = new Path
        {
            Data = geometry,
            Fill = Brushes.Black,
            Width = targetSize,
            Height = targetSize,
            Stretch = Stretch.Uniform,
            SnapsToDevicePixels = true,
        };
        RenderOptions.SetEdgeMode(path, EdgeMode.Aliased);
        return path;
    }
}

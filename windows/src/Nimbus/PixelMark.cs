using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Nimbus.Core;

namespace Nimbus;

/// <summary>The still pixel N of the current state, the same art as the tray icon. Follows the app theme.</summary>
internal sealed class PixelMark : Image
{
    public static readonly DependencyProperty StateProperty = DependencyProperty.Register(
        nameof(State), typeof(MarkState), typeof(PixelMark), new PropertyMetadata(MarkState.Off, (d, _) => ((PixelMark)d).Reload()));

    private static readonly Dictionary<string, BitmapSource> cache = new();

    public PixelMark()
    {
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.NearestNeighbor);
        Stretch = Stretch.Uniform;
        Loaded += (_, _) => Reload();
    }

    public MarkState State { get => (MarkState)GetValue(StateProperty); set => SetValue(StateProperty, value); }

    public void Reload()
    {
        var light = Application.Current?.Resources["IsLightTheme"] is true;
        var name = TrayIcons.ResourceName(light, State);
        if (!cache.TryGetValue(name, out var image))
        {
            try
            {
                using var stream = new MemoryStream(Payload.Read(name));
                var decoder = BitmapDecoder.Create(stream, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                BitmapFrame? best = null;
                foreach (var frame in decoder.Frames)
                    if (best == null || frame.PixelWidth > best.PixelWidth) best = frame;
                image = best!;
                image.Freeze();
            }
            catch (Exception)
            {
                return;
            }
            cache[name] = image;
        }
        Source = image;
    }
}


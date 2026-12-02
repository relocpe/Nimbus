using System;
using System.Windows;
using System.Windows.Media;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Panel colors of r12 «Сигнал» and the system theme flags.</summary>
internal static class Theme
{
    public static bool AppsUseLightTheme => ReadDword("AppsUseLightTheme", 1) != 0;
    public static bool SystemUsesLightTheme => ReadDword("SystemUsesLightTheme", 0) != 0;

    /// <summary>Windows "Animation effects" off ≈ macOS Reduce Motion.</summary>
    /// <summary>Set by `--render-screens` so every animation lands on its final frame.</summary>
    public static bool ForceReduceMotion { get; set; }

    public static bool ReduceMotion => ForceReduceMotion || !SystemParameters.ClientAreaAnimation;

    private static int ReadDword(string name, int fallback)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            return key?.GetValue(name) is int value ? value : fallback;
        }
        catch
        {
            return fallback;
        }
    }

    private static Color Hex(uint rgb, double alpha = 1) =>
        Color.FromArgb((byte)Math.Round(alpha * 255), (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);

    /// <summary>Raised after the resources were refilled, for controls that build their look in code.</summary>
    public static event Action? Changed;

    /// <summary>Whether the resources were last filled for the light variant.</summary>
    public static bool IsLight { get; private set; }

    /// <summary>Panel corner radius (Windows 11 flyout) in DIPs.</summary>
    public const double PanelRadius = 8;

    /// <summary>The light/dark choice of «Оформление» (<see cref="Appearance"/>) against the system app theme.</summary>
    public static bool LightFor(string? appearance) => Appearance.IsLight(appearance, AppsUseLightTheme);

    /// <summary>
    /// r12 A «Сигнал», Windows 11 variant (r12/src/tokens.js, A.win): monochrome greys and one brand red, amber for a
    /// failure. Fills the shared brush keys; swapping values in place re-skins every DynamicResource.
    /// </summary>
    public static void Apply(ResourceDictionary resources, bool light)
    {
        IsLight = light;
        uint ink = light ? 0x000000u : 0xFFFFFFu;
        Set(resources, "PanelBrush", light ? Hex(0xF7F7F7, 0.94) : Hex(0x141414, 0.94));
        // WPF has no behind-window blur for a layered window: the solid tone sits under the tinted panel
        Set(resources, "PanelBaseBrush", light ? Hex(0xF7F7F7) : Hex(0x141414));
        Set(resources, "SolidBrush", light ? Hex(0xF7F7F7) : Hex(0x141414));
        Set(resources, "RaisedBrush", Hex(ink, light ? 0.05 : 0.06));
        // card borders, the footer rule and the dotted list separator (≥ 3:1 as non-text)
        Set(resources, "LineBrush", Hex(ink, light ? 0.44 : 0.42));
        Set(resources, "Line2Brush", Hex(ink, light ? 0.12 : 0.14));
        Set(resources, "HoverBrush", Hex(ink, light ? 0.05 : 0.06));
        Set(resources, "SelBrush", Hex(ink, light ? 0.09 : 0.11));
        Set(resources, "KbdBrush", Hex(ink, light ? 0.06 : 0.08));
        Set(resources, "T1Brush", light ? Hex(0x0D0D0D) : Hex(0xF4F4F4));
        Set(resources, "T2Brush", Hex(ink, light ? 0.68 : 0.70));
        Set(resources, "T3Brush", Hex(ink, light ? 0.60 : 0.58));
        Set(resources, "AccentBrush", light ? Hex(0xD3101E) : Hex(0xFF3B2F));
        Set(resources, "OnAccentBrush", light ? Colors.White : Hex(0x111111));
        Set(resources, "AccentSoftBrush", light ? Hex(0xD3101E, 0.10) : Hex(0xFF3B2F, 0.14));
        Set(resources, "AccentTextBrush", light ? Hex(0xD3101E) : Hex(0xFF3B2F));
        // a failure is amber ▲, not red: red is the brand («обход работает»)
        Set(resources, "WarnBrush", light ? Hex(0x8A5300) : Hex(0xFFB340));
        Set(resources, "ErrBrush", light ? Hex(0xC42B1C) : Hex(0xFF6A5E));
        Set(resources, "ErrSoftBrush", light ? Hex(0xC42B1C, 0.08) : Hex(0xFF6A5E, 0.10));
        Set(resources, "ScrimBrush", light ? Hex(0xF7F7F7, 0.60) : Hex(0x141414, 0.60));
        Set(resources, "KnobBrush", Colors.White);
        // dotted N: unlit grid dots and the outline of the «off» rings
        Set(resources, "DotOffBrush", Hex(ink, light ? 0.12 : 0.14));
        Set(resources, "RingBrush", Hex(ink, light ? 0.58 : 0.62));
        resources["ShadowOpacity"] = light ? 0.18 : 0.45;
        // Fluent toggle: off = outlined track with a grey knob; on = red track and a white knob
        Set(resources, "SwitchOffTrackBrush", Colors.Transparent);
        Set(resources, "SwitchOffRingBrush", Hex(ink, light ? 0.56 : 0.62));
        Set(resources, "SwitchOffKnobBrush", Hex(ink, light ? 0.56 : 0.62));
        Set(resources, "SwitchOnKnobBrush", Colors.White);
        resources["PanelCornerRadius"] = new CornerRadius(PanelRadius);
        resources["RowCornerRadius"] = new CornerRadius(4);
        resources["IsLightTheme"] = light;
        Changed?.Invoke();
    }

    private static void Set(ResourceDictionary resources, string key, Color color)
    {
        var brush = new SolidColorBrush(color);
        brush.Freeze();
        resources[key] = brush;
    }

    public static void Watch(Action changed)
    {
        SystemEvents.UserPreferenceChanged += (_, e) =>
        {
            if (e.Category is UserPreferenceCategory.General or UserPreferenceCategory.Color or UserPreferenceCategory.VisualStyle) changed();
        };
    }
}

/// <summary>The solid N as WPF geometry (36-unit master grid, scaled to any size, tinted by the theme brush).</summary>
internal static class MarkShape
{
    private static readonly System.Collections.Generic.Dictionary<MarkState, Geometry> Shapes = new();

    public static Geometry For(MarkState state)
    {
        if (Shapes.TryGetValue(state, out var cached)) return cached;
        var geometry = new StreamGeometry();
        using (var ctx = geometry.Open())
        {
            foreach (var polygon in NMark.Polygons(state))
            {
                ctx.BeginFigure(new Point(polygon[0].X, polygon[0].Y), true, true);
                for (var i = 1; i < polygon.Length; i++)
                    ctx.LineTo(new Point(polygon[i].X, polygon[i].Y), false, false);
            }
        }
        geometry.Freeze();
        Shapes[state] = geometry;
        return geometry;
    }

    private static Geometry? stems, diagonal;

    private static Geometry Polygons(System.Collections.Generic.IEnumerable<(double X, double Y)[]> polygons)
    {
        var geometry = new StreamGeometry();
        using (var ctx = geometry.Open())
        {
            foreach (var polygon in polygons)
            {
                ctx.BeginFigure(new Point(polygon[0].X, polygon[0].Y), true, true);
                for (var i = 1; i < polygon.Length; i++)
                    ctx.LineTo(new Point(polygon[i].X, polygon[i].Y), false, false);
            }
        }
        geometry.Freeze();
        return geometry;
    }

    /// <summary>
    /// Connecting in the header is the still «подключается» frame of n-v3-connecting: stems opaque, the diagonal at
    /// half alpha (drawn first, so where it runs into the stems they stay opaque). Other states are the V3 shapes.
    /// </summary>
    public static void Draw(DrawingContext dc, double size, Brush brush, MarkState state)
    {
        if (size <= 0) return;
        var s = size / NMark.Size;
        dc.PushTransform(new ScaleTransform(s, s));
        if (state == MarkState.Checking)
        {
            var on = NMark.Polygons(MarkState.On);
            diagonal ??= Polygons(new[] { on[2] });
            stems ??= Polygons(new[] { on[0], on[1] });
            dc.PushOpacity(0.5);
            dc.DrawGeometry(brush, null, diagonal);
            dc.Pop();
            dc.DrawGeometry(brush, null, stems);
        }
        else
            dc.DrawGeometry(brush, null, For(state));
        dc.Pop();
    }
}

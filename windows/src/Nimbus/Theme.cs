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

    /// <summary>
    /// B «Инверсия» (team/ui/b-inversiya/tokens.json): no accent colour, state is carried by shape and motion. Fills
    /// the shared brush keys; swapping values in place re-skins every DynamicResource. Everything that sits on ink
    /// uses onInk explicitly, never the system white.
    /// </summary>
    public static void Apply(ResourceDictionary resources, bool light)
    {
        IsLight = light;
        Color L(uint l, uint d) => light ? Hex(l) : Hex(d);
        var page = L(0xFFFFFF, 0x0B0B0C);
        var card = L(0xF5F5F6, 0x18181A);
        var card2 = L(0xEAEAEC, 0x2A2A2D);
        var sep = L(0xE5E5E7, 0x2A2A2D);
        var line = L(0x76767B, 0x7C7C82);
        var t1 = L(0x0A0A0A, 0xF5F5F7);
        var t2 = L(0x656569, 0x98989F);
        var ink = L(0x0A0A0A, 0xF5F5F7);
        var onInk = L(0xFFFFFF, 0x0A0A0A);
        Set(resources, "PageBrush", page);
        Set(resources, "PanelBrush", page);
        Set(resources, "PanelBaseBrush", page);
        Set(resources, "SolidBrush", page);
        Set(resources, "PopBrush", L(0xFFFFFF, 0x1C1C1E));
        Set(resources, "SideBrush", L(0xF2F2F3, 0x1C1C1E));
        Set(resources, "CardBrush", card);
        Set(resources, "Card2Brush", card2);
        Set(resources, "RaisedBrush", card);
        Set(resources, "PopCardBrush", L(0xF5F5F6, 0x2A2A2D));
        Set(resources, "PopButtonBrush", L(0xE8E8EA, 0x3A3A3C));
        Set(resources, "BtnBrush", L(0xE8E8EA, 0x2C2C2E));
        Set(resources, "BorderBrush", sep);
        Set(resources, "SepBrush", sep);
        Set(resources, "CardStrokeBrush", light ? Hex(0x0A0A0A, 0.05) : Hex(0xFFFFFF, 0.06));
        Set(resources, "FocusRingBrush", ink);
        Set(resources, "DividerBrush", sep);
        Set(resources, "ControlBrush", line);
        Set(resources, "LineBrush", line);
        Set(resources, "Line2Brush", sep);
        Set(resources, "HoverBrush", card2);
        Set(resources, "SelBrush", card2);
        Set(resources, "KbdBrush", card);
        Set(resources, "T1Brush", t1);
        Set(resources, "T2Brush", t2);
        Set(resources, "T3Brush", t2);
        Set(resources, "TileBrush", L(0x1D1D1F, 0x3A3A3C));
        Set(resources, "TileGlyphBrush", L(0xFFFFFF, 0xF5F5F7));
        Set(resources, "InkBrush", ink);
        Set(resources, "OnInkBrush", onInk);
        Set(resources, "OnInk2Brush", L(0xB4B4B9, 0x55555A));
        Set(resources, "TermBrush", L(0x0A0A0A, 0x000000));
        Set(resources, "TermTextBrush", Hex(0xE8E8EA));
        Set(resources, "TermText2Brush", L(0x9A9AA0, 0x8E8E93));
        // the old accent keys now mean ink: one primary per screen, an ink capsule
        Set(resources, "AccentBrush", ink);
        Set(resources, "AccentFillBrush", ink);
        Set(resources, "OnAccentBrush", onInk);
        Set(resources, "AccentSoftBrush", card2);
        Set(resources, "AccentTextBrush", t1);
        Set(resources, "WarnBrush", t1);
        Set(resources, "ErrBrush", t1);
        Set(resources, "ErrSoftBrush", card2);
        Set(resources, "ScrimBrush", light ? Hex(0xFFFFFF, 0.60) : Hex(0x0B0B0C, 0.60));
        Set(resources, "KnobBrush", onInk);
        Set(resources, "DotOffBrush", light ? Hex(0x0A0A0A, 0.30) : Hex(0xF5F5F7, 0.30));
        Set(resources, "RingBrush", line);
        resources["ShadowOpacity"] = light ? 0.16 : 0.45;
        // switch v2: on = ink track and an inverse knob; off = outline and a grey knob, dark fills the track
        Set(resources, "SwitchOnTrackBrush", ink);
        Set(resources, "SwitchOnKnobBrush", onInk);
        Set(resources, "SwitchOffTrackBrush", light ? Colors.Transparent : Hex(0x2A2A2D));
        Set(resources, "SwitchOffRingBrush", L(0x86868B, 0x8E8E93));
        Set(resources, "SwitchOffKnobBrush", L(0x86868B, 0x8E8E93));
        resources["PanelCornerRadius"] = new CornerRadius(PanelRadius);
        resources["RowCornerRadius"] = new CornerRadius(18);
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

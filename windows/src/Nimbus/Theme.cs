using System;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Effects;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Panel colors: near-black hairline panel, three text levels, one indigo accent (mirror of NB in NimbusDesign.swift).</summary>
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

    /// <summary>Id of the theme the resources were last filled for, see <see cref="PanelThemes"/>.</summary>
    public static string Current { get; private set; } = PanelThemes.Default;

    /// <summary>Raised after the resources were refilled, for controls that build their look in code.</summary>
    public static event Action? Changed;

    public static bool IsRaycast => Current == PanelThemes.Raycast;

    public static double PanelRadius => PanelThemes.PanelRadius(Current);

    /// <summary>Fills the shared brush keys for the theme and the light/dark variant. Swapping values in place re-skins every DynamicResource.</summary>
    public static void Apply(ResourceDictionary resources, bool? forceLight = null, string? themeId = null)
    {
        var light = forceLight ?? AppsUseLightTheme;
        Current = PanelThemes.Normalize(themeId ?? Current);
        if (Current == PanelThemes.Raycast) ApplyRaycast(resources, light);
        else ApplyMinimalGlow(resources, light);
        resources["PanelCornerRadius"] = new CornerRadius(PanelRadius);
        resources["IsRaycast"] = Current == PanelThemes.Raycast;
        Changed?.Invoke();
        resources["RowCornerRadius"] = new CornerRadius(PanelThemes.RowRadius(Current));
        resources["IsLightTheme"] = light;
    }

    /// <summary>Minimal Glow (3-minimal-glow/main.html): flat graphite, one teal accent, hairlines.</summary>
    private static void ApplyMinimalGlow(ResourceDictionary resources, bool light)
    {
        uint ink = light ? 0x000000u : 0xFFFFFFu;
        Set(resources, "PanelBrush", light ? Hex(0xFBFBFB, 0.96) : Hex(0x0E0E0F, 0.94));
        // WPF has no behind-window blur for a layered window: the solid tone sits under the tinted panel
        Set(resources, "PanelBaseBrush", light ? Hex(0xFBFBFB) : Hex(0x0E0E0F));
        Set(resources, "SolidBrush", light ? Hex(0xFBFBFB) : Hex(0x0E0E0F));
        Set(resources, "RaisedBrush", light ? Hex(0xF1F1F2) : Hex(0x171718));
        Set(resources, "LineBrush", Hex(ink, light ? 0.10 : 0.09));
        Set(resources, "Line2Brush", Hex(ink, light ? 0.14 : 0.14));
        Set(resources, "HoverBrush", Hex(ink, light ? 0.035 : 0.045));
        Set(resources, "SelBrush", light ? Hex(0xE4E4E6) : Hex(0x242426));
        Set(resources, "KbdBrush", light ? Hex(0xEDEDEF) : Hex(0x1F1F21));
        Set(resources, "T1Brush", light ? Hex(0x101012) : Hex(0xEDEDEE));
        Set(resources, "T2Brush", light ? Hex(0x55555B) : Hex(0xA3A3A8));
        Set(resources, "T3Brush", light ? Hex(0x62626A) : Hex(0x8C8C92));
        Set(resources, "AccentBrush", light ? Hex(0x0A7C8C) : Hex(0x37C8D8));
        Set(resources, "AccentSoftBrush", light ? Hex(0x0A7C8C, 0.12) : Hex(0x37C8D8, 0.14));
        // accent text sits on accent-soft fills too («Подобрать» in a problem): darker teal keeps it at AA
        Set(resources, "AccentTextBrush", light ? Hex(0x066A78) : Hex(0x9BE6F0));
        // r10 contrast: light amber and red were 3.1 and 3.4 on the panel, now ≥ 5.4
        Set(resources, "WarnBrush", light ? Hex(0x8A5300) : Hex(0xE2A33E));
        Set(resources, "ErrBrush", light ? Hex(0xC42B1C) : Hex(0xFF453A));
        Set(resources, "ErrSoftBrush", light ? Hex(0xC42B1C, 0.08) : Hex(0xFF453A, 0.10));
        Set(resources, "ScrimBrush", light ? Hex(0xFBFBFB, 0.55) : Hex(0x040506, 0.55));
        Set(resources, "KnobBrush", Colors.White);
        resources["ShadowOpacity"] = light ? 0.20 : 0.50;
        // switch (r10): off = solid grey track (≥ 3:1 on the panel) with a white knob; on = accent track and a dark knob
        Set(resources, "SwitchOffTrackBrush", light ? Hex(0x8E8E93) : Hex(0x65656B));
        Set(resources, "SwitchOffRingBrush", light ? Hex(0x8E8E93) : Hex(0x65656B));
        Set(resources, "SwitchOffKnobBrush", Colors.White);
        Set(resources, "SwitchOnKnobBrush", light ? Colors.White : Hex(0x04161A));
        // glow: static drop shadows on small elements only (status dot, switch, meter bars, active row edge)
        resources["GlowAccent"] = Glow(light ? Hex(0x0A7C8C) : Hex(0x37C8D8), light ? 5 : 9, light ? 0.32 : 0.70, light ? 1 : 0);
        resources["GlowWarn"] = Glow(light ? Hex(0x8A5300) : Hex(0xE2A33E), light ? 5 : 9, light ? 0.32 : 0.70, light ? 1 : 0);
    }

    /// <summary>Raycast, Windows variant (1-raycast-full/panel.html, .win): Fluent greys, system blue accent, 8 px corners.</summary>
    private static void ApplyRaycast(ResourceDictionary resources, bool light)
    {
        Set(resources, "PanelBrush", light ? Hex(0xF9F9F9, 0.90) : Hex(0x2C2C2C, 0.92));
        Set(resources, "PanelBaseBrush", light ? Hex(0xF3F3F3) : Hex(0x2C2C2C));
        Set(resources, "SolidBrush", light ? Hex(0xF9F9F9) : Hex(0x2C2C2C));
        Set(resources, "RaisedBrush", light ? Hex(0xFFFFFF) : Hex(0x323232));
        Set(resources, "LineBrush", light ? Hex(0xE8E8E8) : Hex(0x393939));
        Set(resources, "Line2Brush", light ? Hex(0xDCDCDC) : Hex(0x3D3D3D));
        Set(resources, "HoverBrush", light ? Hex(0xF0F0F0) : Hex(0x353535));
        Set(resources, "SelBrush", light ? Hex(0xE9E9E9) : Hex(0x3B3B3B));
        Set(resources, "KbdBrush", light ? Hex(0xF0F0F0) : Hex(0x3E3E3E));
        Set(resources, "T1Brush", light ? Hex(0x1A1A1A) : Hex(0xFFFFFF));
        Set(resources, "T2Brush", light ? Hex(0x5D5D5D) : Hex(0xC5C5C5));
        Set(resources, "T3Brush", light ? Hex(0x616161) : Hex(0xABABAB));
        Set(resources, "AccentBrush", light ? Hex(0x005FB8) : Hex(0x60CDFF));
        Set(resources, "AccentSoftBrush", light ? Hex(0xE3EEFA) : Hex(0x1D3546));
        Set(resources, "AccentTextBrush", light ? Hex(0x003E92) : Hex(0x99E0FF));
        Set(resources, "WarnBrush", light ? Hex(0x9D5D00) : Hex(0xFCE100));
        Set(resources, "ErrBrush", light ? Hex(0xC42B1C) : Hex(0xFF99A4));
        Set(resources, "ErrSoftBrush", light ? Hex(0xC42B1C, 0.08) : Hex(0xFF99A4, 0.12));
        Set(resources, "ScrimBrush", light ? Hex(0xF9F9F9, 0.60) : Hex(0x1C1C1C, 0.60));
        Set(resources, "KnobBrush", Colors.White);
        resources["ShadowOpacity"] = light ? 0.14 : 0.45;
        // WinUI toggle: off = outlined ring with a grey knob; on = accent track and a knob in the on-accent colour
        Set(resources, "SwitchOffTrackBrush", Colors.Transparent);
        Set(resources, "SwitchOffRingBrush", light ? Hex(0x7A7A7A) : Hex(0xA0A0A0));
        Set(resources, "SwitchOffKnobBrush", light ? Hex(0x7A7A7A) : Hex(0xA0A0A0));
        Set(resources, "SwitchOnKnobBrush", light ? Colors.White : Colors.Black);
        // no glow in Raycast
        resources["GlowAccent"] = null;
        resources["GlowWarn"] = null;
    }

    private static DropShadowEffect Glow(Color color, double blur, double opacity, double depth)
    {
        var effect = new DropShadowEffect { Color = color, BlurRadius = blur, ShadowDepth = depth, Direction = 270, Opacity = opacity, RenderingBias = RenderingBias.Performance };
        effect.Freeze();
        return effect;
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

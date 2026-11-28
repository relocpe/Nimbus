using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace Nimbus;

/// <summary>
/// Transparent panel window without WS_EX_LAYERED. A layered window (AllowsTransparency) makes WPF copy
/// every frame from the GPU back into system memory, which is what made the panel animations stutter.
/// Extending the DWM frame over the whole client area gives the same per-pixel alpha on the GPU path.
/// </summary>
internal static class Backdrop
{
    /// <summary>NIMBUS_WINDOW=layered|composed overrides the choice (CI compares both).</summary>
    public static bool UseComposition
    {
        get
        {
            var forced = Environment.GetEnvironmentVariable("NIMBUS_WINDOW");
            if (forced == "layered") return false;
            if (forced == "composed") return CompositionEnabled;
            // software rendering can't hand DWM an alpha channel; keep the layered window there
            return CompositionEnabled && RenderCapability.Tier >> 16 > 0;
        }
    }

    private static bool CompositionEnabled
    {
        get
        {
            try { return DwmIsCompositionEnabled(out var on) == 0 && on; }
            catch { return false; }
        }
    }

    /// <summary>Call from SourceInitialized.</summary>
    public static void Apply(Window window)
    {
        var hwnd = new WindowInteropHelper(window).Handle;
        if (HwndSource.FromHwnd(hwnd) is { CompositionTarget: { } target }) target.BackgroundColor = Colors.Transparent;
        var margins = new Margins { Left = -1, Right = -1, Top = -1, Bottom = -1 };
        DwmExtendFrameIntoClientArea(hwnd, ref margins);
        // our own open/close animation only: no DWM fade, no Windows 11 rounding or border on the window
        Set(hwnd, DwmTransitionsForceDisabled, 1);
        Set(hwnd, DwmWindowCornerPreference, 1);
        Set(hwnd, DwmBorderColor, unchecked((int)0xFFFFFFFE));
    }

    /// <summary>
    /// Restricts the HWND to <paramref name="area"/> (DIPs in the window's coordinate space), rounded to
    /// <paramref name="cornerRadius"/> DIPs. Clicks outside the region reach the window underneath. After a
    /// successful SetWindowRgn the system owns the HRGN and it must not be deleted.
    /// A layered window is left alone: UpdateLayeredWindow already hit-tests by per-pixel alpha, so the
    /// transparent tail does not eat clicks, and a region would fight that path and can clip the shadow.
    /// <paramref name="last"/> remembers the applied rectangle (pixels, radius, HWND): SetWindowRgn with redraw
    /// makes DWM repaint the window, so an unchanged region is skipped.
    /// </summary>
    public static void SetShape(Window window, Rect area, double cornerRadius, ref ShapeKey last)
    {
        var hwnd = new WindowInteropHelper(window).Handle;
        if (hwnd == IntPtr.Zero) return;
        if (window.AllowsTransparency) return;
        if (area.Width <= 0 || area.Height <= 0) return;

        var m = PresentationSource.FromVisual(window)?.CompositionTarget?.TransformToDevice;
        var scaleX = m?.M11 ?? 1.0;
        var scaleY = m?.M22 ?? 1.0;
        var left = (int)Math.Round(area.X * scaleX);
        var top = (int)Math.Round(area.Y * scaleY);
        var right = (int)Math.Round((area.X + area.Width) * scaleX);
        var bottom = (int)Math.Round((area.Y + area.Height) * scaleY);
        if (right <= left || bottom <= top) return;

        var diameter = Math.Max(0, (int)Math.Round(cornerRadius * 2 * Math.Min(scaleX, scaleY)));
        var key = new ShapeKey(hwnd, left, top, right, bottom, diameter);
        if (key == last) return;
        var region = CreateRoundRectRgn(left, top, right, bottom, diameter, diameter);
        if (region == IntPtr.Zero) return;
        if (SetWindowRgn(hwnd, region, true) == 0) DeleteObject(region);
        else last = key;
    }

    /// <summary>The last region applied, in device pixels; an identical one is not applied again.</summary>
    public readonly record struct ShapeKey(IntPtr Hwnd, int Left, int Top, int Right, int Bottom, int Diameter);

    private static void Set(IntPtr hwnd, int attribute, int value)
    {
        try { DwmSetWindowAttribute(hwnd, attribute, ref value, sizeof(int)); }
        catch { /* attribute not known to this Windows version */ }
    }

    private const int DwmTransitionsForceDisabled = 3;
    private const int DwmWindowCornerPreference = 33;
    private const int DwmBorderColor = 34;

    [StructLayout(LayoutKind.Sequential)]
    private struct Margins { public int Left, Right, Top, Bottom; }

    [DllImport("dwmapi.dll")]
    private static extern int DwmIsCompositionEnabled(out bool enabled);

    [DllImport("dwmapi.dll")]
    private static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref Margins margins);

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    [DllImport("gdi32.dll")]
    private static extern IntPtr CreateRoundRectRgn(int x1, int y1, int x2, int y2, int widthEllipse, int heightEllipse);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr obj);

    [DllImport("user32.dll")]
    private static extern int SetWindowRgn(IntPtr hwnd, IntPtr region, bool redraw);
}

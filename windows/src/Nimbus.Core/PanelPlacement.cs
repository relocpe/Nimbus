namespace Nimbus.Core;

public enum ScreenEdge
{
    Left,
    Top,
    Right,
    Bottom,
}

/// <summary>A rectangle in device pixels.</summary>
public readonly record struct PixelRect(int Left, int Top, int Right, int Bottom)
{
    public int Width => Right - Left;
    public int Height => Bottom - Top;
}

/// <summary>Where the panel sits on a screen: the taskbar side and the area left for it.</summary>
public static class PanelPlacement
{
    /// <summary>Below this thickness an auto-hidden taskbar is only its collapsed sliver.</summary>
    public const int SliverPixels = 16;

    /// <summary>
    /// <paramref name="taskbarEdge"/> and <paramref name="taskbarThickness"/> come from the shell (null when unknown),
    /// then the side is inferred from the work area. With an auto-hide taskbar the work area is the whole screen,
    /// so the taskbar's thickness (or <paramref name="fallbackThickness"/> if it is collapsed) is taken off that side.
    /// </summary>
    public static (ScreenEdge Edge, PixelRect Work) Resolve(
        PixelRect bounds, PixelRect work, ScreenEdge? taskbarEdge, bool autoHide, int taskbarThickness, int fallbackThickness)
    {
        var edge = taskbarEdge ?? Infer(bounds, work);
        if (!autoHide) return (edge, work);
        var thickness = taskbarThickness >= SliverPixels ? taskbarThickness : fallbackThickness;
        var area = edge switch
        {
            ScreenEdge.Top => work with { Top = Math.Max(work.Top, bounds.Top + thickness) },
            ScreenEdge.Left => work with { Left = Math.Max(work.Left, bounds.Left + thickness) },
            ScreenEdge.Right => work with { Right = Math.Min(work.Right, bounds.Right - thickness) },
            _ => work with { Bottom = Math.Min(work.Bottom, bounds.Bottom - thickness) },
        };
        return (edge, area);
    }

    public static ScreenEdge Infer(PixelRect bounds, PixelRect work)
    {
        if (work.Top > bounds.Top) return ScreenEdge.Top;
        if (work.Left > bounds.Left) return ScreenEdge.Left;
        if (work.Right < bounds.Right) return ScreenEdge.Right;
        return ScreenEdge.Bottom;
    }
}

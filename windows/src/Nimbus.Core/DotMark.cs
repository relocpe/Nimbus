namespace Nimbus.Core;

/// <summary>What one cell of the dotted N shows.</summary>
public enum DotKind
{
    /// <summary>Small unlit grid dot.</summary>
    Grid,
    /// <summary>Full dot in the text colour.</summary>
    Ink,
    /// <summary>Hollow ring (the «off» mark).</summary>
    Ring,
    /// <summary>Full dot in the brand red (the «Челнок» segment).</summary>
    Accent,
}

/// <summary>
/// The big dotted N of the r12 «Сигнал» panel (r12/src/panel.html, <c>dotN</c>): N V3 sampled on a 12×14 cell grid,
/// one cell per pixel of the 1× bar mark. Stems are 2 dots wide, the diagonal band 2 dots per row. Off = rings with
/// two gaps in the diagonal; fail = the diagonal broken in the middle; connecting = a red segment on the diagonal
/// that travels out and back while the panel is open (<see cref="SegmentStart"/>), still at <see cref="SegmentStill"/>.
/// </summary>
public static class DotMark
{
    public const int Columns = 12, Rows = 14;

    private static readonly (double X, double Y)[] LeftStem = { (6, 4), (10, 4), (10, 32), (6, 32) };
    private static readonly (double X, double Y)[] RightStem = { (26, 4), (30, 4), (30, 32), (26, 32) };
    private static readonly (double X, double Y)[] Band = { (6, 4), (10, 4), (29, 32), (25, 32) };
    /// <summary>Start of the red segment along the diagonal (0…1) in the still frame, and its length.</summary>
    public const double SegmentStill = .44, SegmentLength = .23;

    /// <summary>One loop of the travelling segment in the panel.</summary>
    public static readonly TimeSpan SegmentLoop = TimeSpan.FromMilliseconds(1200);

    private static readonly Dictionary<MarkState, DotKind[,]> Cache = new();

    /// <summary>Where the segment starts at <paramref name="phase"/> (0…1 of a loop): out and back, eased.</summary>
    public static double SegmentStart(double phase) => (1 - SegmentLength) * (1 - Math.Cos(2 * Math.PI * phase)) / 2;

    /// <summary>Cells [column, row] for a state; the array is shared, do not change it.</summary>
    public static DotKind[,] Cells(MarkState state)
    {
        lock (Cache)
        {
            if (Cache.TryGetValue(state, out var cached)) return cached;
            var cells = Build(state, SegmentStill);
            Cache[state] = cells;
            return cells;
        }
    }

    /// <summary>The connecting mark with the segment starting at <paramref name="segment"/> (a new array each call).</summary>
    public static DotKind[,] Checking(double segment) => Build(MarkState.Checking, segment);

    /// <summary>
    /// The panel mark plays the red segment once when the panel opens, then stays still (no running animation in the
    /// panel). Off doesn't play; connecting ends on the still frame; on and problem let the segment run off the end.
    /// </summary>
    public static readonly TimeSpan SweepDuration = TimeSpan.FromMilliseconds(900);

    public static bool PlaysSweep(MarkState state) => state != MarkState.Off;

    /// <summary>Segment start <paramref name="t"/> into the opening sweep, or null once it has finished.</summary>
    public static double? SweepStart(TimeSpan t, MarkState state)
    {
        if (!PlaysSweep(state) || t < TimeSpan.Zero || t >= SweepDuration) return null;
        var p = t.TotalMilliseconds / SweepDuration.TotalMilliseconds;
        var eased = state == MarkState.Checking ? 1 - (1 - p) * (1 - p) : (1 - Math.Cos(Math.PI * p)) / 2;
        var end = state == MarkState.Checking ? SegmentStill : 1.0;
        return -SegmentLength + (end + SegmentLength) * eased;
    }

    /// <summary>The state's cells with the sweep segment starting at <paramref name="start"/> lit red on the diagonal.</summary>
    public static DotKind[,] Sweep(MarkState state, double start)
    {
        if (state == MarkState.Checking) return Checking(start);
        var cells = (DotKind[,])Cells(state).Clone();
        double from = 6 + 24 * start, to = 6 + 24 * (start + SegmentLength);
        for (var j = 0; j < Rows; j++)
        {
            for (var i = 0; i < Columns; i++)
            {
                double x = 6 + 2 * i + 1, y = 4 + 2 * j + 1;
                var stem = Inside(x, y, LeftStem) || Inside(x, y, RightStem);
                if (!stem && Inside(x, y, Band) && x >= from && x <= to) cells[i, j] = DotKind.Accent;
            }
        }
        return cells;
    }

    private static DotKind[,] Build(MarkState state, double segment)
    {
        double from = 6 + 24 * segment, to = 6 + 24 * (segment + SegmentLength);
        var cells = new DotKind[Columns, Rows];
        for (var j = 0; j < Rows; j++)
        {
            for (var i = 0; i < Columns; i++)
            {
                double x = 6 + 2 * i + 1, y = 4 + 2 * j + 1;
                var stem = Inside(x, y, LeftStem) || Inside(x, y, RightStem);
                var band = !stem && Inside(x, y, Band);
                var kind = DotKind.Grid;
                if (stem) kind = state == MarkState.Off ? DotKind.Ring : DotKind.Ink;
                else if (band)
                {
                    kind = state switch
                    {
                        MarkState.On => DotKind.Ink,
                        MarkState.Off => (y > 10 && y < 14) || (y > 22 && y < 26) ? DotKind.Grid : DotKind.Ring,
                        MarkState.Problem => y > 13 && y < 23 ? DotKind.Grid : DotKind.Ink,
                        _ => x >= from && x <= to ? DotKind.Accent : DotKind.Grid,
                    };
                }
                cells[i, j] = kind;
            }
        }
        return cells;
    }

    /// <summary>Even-odd point-in-polygon, the same test as panel.html <c>inPoly</c>.</summary>
    private static bool Inside(double x, double y, (double X, double Y)[] p)
    {
        var c = false;
        for (int i = 0, j = p.Length - 1; i < p.Length; j = i++)
        {
            var (xi, yi) = p[i];
            var (xj, yj) = p[j];
            if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) c = !c;
        }
        return c;
    }
}

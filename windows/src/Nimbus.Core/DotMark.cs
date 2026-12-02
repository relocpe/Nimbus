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
/// two gaps in the diagonal; fail = the diagonal broken in the middle; connecting = the «Челнок» frame 05 in red.
/// </summary>
public static class DotMark
{
    public const int Columns = 12, Rows = 14;

    private static readonly (double X, double Y)[] LeftStem = { (6, 4), (10, 4), (10, 32), (6, 32) };
    private static readonly (double X, double Y)[] RightStem = { (26, 4), (30, 4), (30, 32), (26, 32) };
    private static readonly (double X, double Y)[] Band = { (6, 4), (10, 4), (29, 32), (25, 32) };
    private const double ChelnokFrom = 10 + 16 * .41, ChelnokTo = 10 + 16 * .75;

    private static readonly Dictionary<MarkState, DotKind[,]> Cache = new();

    /// <summary>Cells [column, row] for a state; the array is shared, do not change it.</summary>
    public static DotKind[,] Cells(MarkState state)
    {
        lock (Cache)
        {
            if (Cache.TryGetValue(state, out var cached)) return cached;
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
                            _ => x >= ChelnokFrom && x <= ChelnokTo ? DotKind.Accent : DotKind.Grid,
                        };
                    }
                    cells[i, j] = kind;
                }
            }
            Cache[state] = cells;
            return cells;
        }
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

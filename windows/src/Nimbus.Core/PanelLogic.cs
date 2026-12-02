using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Nimbus.Core;

/// <summary>One parsed log line for the Логи page (mirror of LogLine in macos/App/NimbusSupport.swift).</summary>
public sealed record LogLine(int Id, string Source, string Time, string Level, string Text);

public static class LogParser
{
    private static readonly Regex Stamp = new(@"^\[?(\d{4}-\d{2}-\d{2}[T ])?\d{2}:\d{2}:\d{2}([.,]\d+)?([+-]\d{2}:?\d{2}|Z)?\]?\s*", RegexOptions.Compiled);
    private static readonly Regex Clock = new(@"\d{2}:\d{2}:\d{2}", RegexOptions.Compiled);
    private static readonly Regex Tag = new(@"^\[?(INF|INFO|WRN|WARN|WARNING|ERR|ERROR)\]?:?\s+", RegexOptions.Compiled | RegexOptions.IgnoreCase);

    /// <summary>A leading time stamp becomes the time column; the level comes from a tag or from error/warning keywords.</summary>
    public static IReadOnlyList<LogLine> Parse(string text, string source, int startId = 0)
    {
        var rows = new List<LogLine>();
        var id = startId;
        foreach (var raw in text.Replace("\r\n", "\n").Split('\n'))
        {
            var line = raw.Trim();
            if (line.Length == 0) continue;
            if (line.StartsWith("— ", StringComparison.Ordinal) && line.EndsWith(" —", StringComparison.Ordinal) && line.Contains(".log")) continue;
            var time = "--:--:--";
            var stamp = Stamp.Match(line);
            if (stamp.Success && stamp.Length > 0)
            {
                var clock = Clock.Match(stamp.Value);
                if (clock.Success) time = clock.Value;
                line = line[stamp.Length..];
            }
            var level = "INF";
            var tag = Tag.Match(line);
            if (tag.Success)
            {
                var word = tag.Groups[1].Value.ToUpperInvariant();
                level = word.StartsWith('E') ? "ERR" : word.StartsWith('W') ? "WRN" : "INF";
                line = line[tag.Length..];
            }
            else
            {
                var lower = line.ToLowerInvariant();
                if (lower.Contains("error") || lower.Contains("fail") || lower.Contains("ошибк") || lower.Contains("не удалось") || lower.Contains("fatal"))
                    level = "ERR";
                else if (lower.Contains("warn") || lower.Contains("timeout") || lower.Contains("retry") || lower.Contains("предупрежд"))
                    level = "WRN";
            }
            rows.Add(new LogLine(id++, source, time, level, line));
        }
        return rows;
    }

    private static int Rank(string level) => level.ToLowerInvariant() switch
    {
        "wrn" => 1,
        "err" => 2,
        "inf" => 0,
        _ => -1,
    };

    /// <summary>All plain words must appear; <c>level:wrn+</c> keeps warnings and errors, <c>level:err</c> errors only, <c>source:engine</c> one source.</summary>
    public static bool Matches(LogLine line, string query)
    {
        var q = query.Trim().ToLowerInvariant();
        if (q.Length == 0) return true;
        foreach (var token in q.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            if (token.StartsWith("level:", StringComparison.Ordinal))
            {
                var want = token["level:".Length..];
                var plus = want.EndsWith('+');
                var need = Rank(plus ? want[..^1] : want);
                var have = Rank(line.Level);
                if (need < 0) return false;
                if (plus ? have < need : have != need) return false;
                continue;
            }
            if (token.StartsWith("source:", StringComparison.Ordinal))
            {
                if (!string.Equals(line.Source, token["source:".Length..], StringComparison.OrdinalIgnoreCase)) return false;
                continue;
            }
            var hay = (line.Text + " " + line.Source + " " + line.Time).ToLowerInvariant();
            if (!hay.Contains(token)) return false;
        }
        return true;
    }

    /// <summary>52113 → "52 113" with a narrow no-break space.</summary>
    public static string GroupThousands(long value)
    {
        var digits = Math.Abs(value).ToString(CultureInfo.InvariantCulture);
        var sb = new StringBuilder();
        for (var i = 0; i < digits.Length; i++)
        {
            if (i > 0 && (digits.Length - i) % 3 == 0) sb.Append('\u202F');
            sb.Append(digits[i]);
        }
        return value < 0 ? "-" + sb : sb.ToString();
    }
}

public static class LatencyStats
{
    /// <summary>Linear-interpolated percentile (p in 0…1) over the finite samples.</summary>
    public static double Percentile(IEnumerable<double> values, double p)
    {
        var sorted = values.Where(double.IsFinite).OrderBy(v => v).ToArray();
        if (sorted.Length == 0) return 0;
        if (sorted.Length == 1) return sorted[0];
        var rank = Math.Clamp(p, 0, 1) * (sorted.Length - 1);
        var lo = (int)Math.Floor(rank);
        var hi = Math.Min(lo + 1, sorted.Length - 1);
        return sorted[lo] + (sorted[hi] - sorted[lo]) * (rank - lo);
    }

    /// <summary>"p50 61 ms · p95 88 ms", or "нет данных" with fewer than two samples.</summary>
    public static string Summary(IEnumerable<double> values)
    {
        var finite = values.Where(double.IsFinite).ToArray();
        if (finite.Length < 2) return "нет данных";
        return string.Create(CultureInfo.InvariantCulture, $"p50 {Math.Round(Percentile(finite, 0.5), MidpointRounding.AwayFromZero)} ms · p95 {Math.Round(Percentile(finite, 0.95), MidpointRounding.AwayFromZero)} ms");
    }
}

public static class EngineClock
{
    public static string Format(TimeSpan elapsed)
    {
        var s = Math.Max(0, (long)elapsed.TotalSeconds);
        return string.Create(CultureInfo.InvariantCulture, $"{s / 3600:00}:{s / 60 % 60:00}:{s % 60:00}");
    }

    /// <summary>"проверено 12 с назад" / "проверено 3 мин назад".</summary>
    public static string Since(TimeSpan elapsed)
    {
        var s = Math.Max(0, (long)elapsed.TotalSeconds);
        return s < 60 ? $"проверено {s} с назад" : $"проверено {s / 60} мин назад";
    }

    /// <summary>Uptime under the switch: "Работает меньше минуты" / "Работает 14 мин" / "Работает 2 ч 14 мин" / "Работает 3 д 5 ч".</summary>
    public static string Uptime(TimeSpan elapsed)
    {
        var m = Math.Max(0, (long)elapsed.TotalMinutes);
        if (m < 1) return "Работает меньше минуты";
        if (m < 60) return $"Работает {m} мин";
        if (m < 24 * 60) return $"Работает {m / 60} ч {m % 60} мин";
        return $"Работает {m / 1440} д {m / 60 % 24} ч";
    }
}

/// <summary>Panel / tray glyph states of the N mark.</summary>
public enum MarkState
{
    Off,
    Checking,
    On,
    Problem,
}

/// <summary>
/// Tray icons of r15 variant 1 «Ровные 5×5» (windows/tools/tray_icons.py): one set per taskbar theme
/// (<c>SystemUsesLightTheme</c>): <c>tray/dark/</c> for a dark taskbar, <c>tray/light/</c> for a light one.
/// Off and fail are monochrome (white / black); on shimmers through shades of red; connecting is the «Челнок» in dots.
/// </summary>
public static class TrayIcons
{
    /// <summary>«Челнок»: the diagonal runs out and back, 7 frames (r15 geom.py <c>frames('1')</c>).</summary>
    public const int ConnectingFrames = 7;

    /// <summary>Red shimmer while the bypass works: 20 frames over 3 s.</summary>
    public const int ShimmerFrames = 20;

    public static string Folder(bool systemUsesLightTheme) => "tray/" + (systemUsesLightTheme ? "light" : "dark") + "/";

    /// <summary>Still icon of a state; connecting is the still «подключается» frame, on the shimmer at t = 0.</summary>
    public static string ResourceName(bool systemUsesLightTheme, MarkState state) =>
        Folder(systemUsesLightTheme) + FileName(state);

    /// <summary>One frame of the connecting loop, 0…6.</summary>
    public static string FrameName(bool systemUsesLightTheme, int frame) =>
        Folder(systemUsesLightTheme) + $"nimbus-tray-connecting-{frame:00}.ico";

    /// <summary>One frame of the «on» shimmer, 0…19.</summary>
    public static string ShimmerName(bool systemUsesLightTheme, int frame) =>
        Folder(systemUsesLightTheme) + $"nimbus-tray-on-shimmer-{frame:00}.ico";

    public static string ResourceName(bool systemUsesLightTheme, TrayFrame frame) =>
        frame.Frame < 0 ? ResourceName(systemUsesLightTheme, frame.State)
        : frame.State == MarkState.On ? ShimmerName(systemUsesLightTheme, frame.Frame)
        : FrameName(systemUsesLightTheme, frame.Frame);

    /// <summary>Every icon of one taskbar theme: the set the tray preloads.</summary>
    public static IEnumerable<string> All(bool systemUsesLightTheme)
    {
        foreach (var state in Enum.GetValues<MarkState>())
            yield return ResourceName(systemUsesLightTheme, state);
        for (var k = 0; k < ConnectingFrames; k++)
            yield return FrameName(systemUsesLightTheme, k);
        for (var k = 0; k < ShimmerFrames; k++)
            yield return ShimmerName(systemUsesLightTheme, k);
    }

    public static string FileName(MarkState state) => state switch
    {
        MarkState.On => "nimbus-tray-on.ico",
        MarkState.Problem => "nimbus-tray-fail.ico",
        MarkState.Checking => "nimbus-tray-connecting-static.ico",
        _ => "nimbus-tray-off.ico",
    };
}

/// <summary>
/// What the tray shows: a still state icon (<see cref="Frame"/> = -1), a connecting frame 0…6 (<see cref="State"/>
/// = Checking) or a shimmer frame 0…19 (<see cref="State"/> = On).
/// </summary>
public readonly record struct TrayFrame(MarkState State, int Frame)
{
    public static TrayFrame Still(MarkState state) => new(state, -1);
}

/// <summary>
/// Timing of the «Челнок» connecting loop in the tray (r15: 7 frames, 120 ms a frame, 0.84 s cycle): at most 20 s,
/// then the still connecting frame; Reduce Motion or a pause shows the still frame at once. A failure or «off»
/// switches at once. On «on» the cycle plays out when at most 300 ms of it are left (the last frame is the whole N),
/// otherwise «on» shows at once. Pure: the caller passes the clock.
/// </summary>
public sealed class ConnectingClock
{
    public static readonly TimeSpan FrameTime = TimeSpan.FromMilliseconds(120);
    public static readonly TimeSpan Cycle = FrameTime * TrayIcons.ConnectingFrames;
    public static readonly TimeSpan Cap = TimeSpan.FromSeconds(20);
    public static readonly TimeSpan FinishWindow = TimeSpan.FromMilliseconds(300);

    private TimeSpan started, finishAt;
    private bool animating, finishing, held;

    public TrayFrame Current { get; private set; } = TrayFrame.Still(MarkState.Off);

    /// <summary>True while frames have to be advanced (the caller runs its timer only then).</summary>
    public bool Running => animating;

    /// <summary>The state the app is in now. Returns the frame to show.</summary>
    public TrayFrame Set(MarkState state, TimeSpan now, bool reduceMotion)
    {
        if (state == MarkState.Checking)
        {
            finishing = false;
            if (animating) return Tick(now);
            if (Current is { State: MarkState.Checking, Frame: < 0 }) return Current; // already capped, still or held
            started = now;
            if (reduceMotion)
            {
                held = true; // a pause may end within the cap
                return Current = TrayFrame.Still(MarkState.Checking);
            }
            animating = true;
            return Current = new TrayFrame(MarkState.Checking, 0);
        }
        held = false;
        if (state == MarkState.On && animating)
        {
            var elapsed = Max(now - started, TimeSpan.Zero);
            var cycleEnd = started + TimeSpan.FromTicks((elapsed.Ticks / Cycle.Ticks + 1) * Cycle.Ticks);
            if (finishing || cycleEnd - now <= FinishWindow)
            {
                if (!finishing) finishAt = cycleEnd;
                finishing = true;
                return Tick(now);
            }
        }
        animating = finishing = false;
        return Current = TrayFrame.Still(state);
    }

    /// <summary>Stops the loop on its still frame (a play-out towards «on» ends on «on»); <see cref="Resume"/> may restart it.</summary>
    public TrayFrame Hold()
    {
        if (!animating) return Current;
        animating = false;
        if (finishing)
        {
            finishing = false;
            return Current = TrayFrame.Still(MarkState.On);
        }
        held = true;
        return Current = TrayFrame.Still(MarkState.Checking);
    }

    /// <summary>Restarts a held loop if it is still within the 20 s cap of its start.</summary>
    public TrayFrame Resume(TimeSpan now)
    {
        if (!held || Current != TrayFrame.Still(MarkState.Checking)) return Current;
        held = false;
        if (now - started >= Cap) return Current;
        animating = true;
        return Tick(now);
    }

    /// <summary>Advances the loop to <paramref name="now"/>.</summary>
    public TrayFrame Tick(TimeSpan now)
    {
        if (!animating) return Current;
        var elapsed = Max(now - started, TimeSpan.Zero);
        if (finishing && now >= finishAt)
        {
            animating = finishing = false;
            return Current = TrayFrame.Still(MarkState.On);
        }
        if (!finishing && elapsed >= Cap)
        {
            animating = false;
            return Current = TrayFrame.Still(MarkState.Checking);
        }
        return Current = new TrayFrame(MarkState.Checking, FrameOf(elapsed));
    }

    private static TimeSpan Max(TimeSpan a, TimeSpan b) => a > b ? a : b;

    private static int FrameOf(TimeSpan elapsed) => (int)(elapsed.Ticks / FrameTime.Ticks % TrayIcons.ConnectingFrames);
}

/// <summary>
/// Geometry of the solid N (r10 V3, <c>icon/v3/mac/nimbus-menubar-*.svg</c>) on the 36-unit master grid:
/// two 4-wide stems 28 high, a 5-wide diagonal. Off = dashed diagonal, fail = diagonal broken in the middle.
/// The panel header draws these polygons scaled and tinted by the theme.
/// </summary>
public static class NMark
{
    public const double Size = 36;
    public const double Left = 6, Top = 4, Right = 30, Bottom = 32, Stem = 4, Diagonal = 5;

    private static readonly double Run = Right - Left - Diagonal;

    /// <summary>Slice of the diagonal between rows y1 and y2 (both on the master grid).</summary>
    public static (double X, double Y)[] DiagonalSlice(double y1, double y2)
    {
        double X(double y) => Left + (y - Top) * Run / (Bottom - Top);
        return new[] { (X(y1), y1), (X(y1) + Diagonal, y1), (X(y2) + Diagonal, y2), (X(y2), y2) };
    }

    public static IReadOnlyList<(double X, double Y)[]> Polygons(MarkState state)
    {
        var shapes = new List<(double X, double Y)[]>
        {
            new[] { (Left, Top), (Left + Stem, Top), (Left + Stem, Bottom), (Left, Bottom) },
            new[] { (Right - Stem, Top), (Right, Top), (Right, Bottom), (Right - Stem, Bottom) },
        };
        switch (state)
        {
            case MarkState.Off:
                shapes.Add(DiagonalSlice(Top, 10));
                shapes.Add(DiagonalSlice(14, 22));
                shapes.Add(DiagonalSlice(26, Bottom));
                break;
            case MarkState.Problem:
                shapes.Add(DiagonalSlice(Top, 14));
                shapes.Add(DiagonalSlice(22, Bottom));
                break;
            default:
                shapes.Add(DiagonalSlice(Top, Bottom));
                break;
        }
        return shapes;
    }
}

/// <summary>Critically damped spring (no overshoot), the same motion the Mac glyph uses.</summary>
public static class Spring
{
    /// <summary>Advances (value, velocity) towards target by dt seconds for a spring with the given response (period, s).</summary>
    public static (double Value, double Velocity) Step(double value, double velocity, double target, double response, double dt)
    {
        var omega = 2 * Math.PI / Math.Max(0.01, response);
        var x0 = value - target;
        var decay = Math.Exp(-omega * dt);
        var c = velocity + omega * x0;
        var x = (x0 + c * dt) * decay;
        var v = (velocity - c * omega * dt) * decay;
        return (target + x, v);
    }

    public static bool Settled(double value, double velocity, double target, double epsilon = 0.01) =>
        Math.Abs(value - target) < epsilon && Math.Abs(velocity) < epsilon * 10;
}

/// <summary>Which of the four states the panel and tray show (mirror of HUDModel.phase).</summary>
public static class PanelPhase
{
    public static MarkState Resolve(bool running, bool busy, bool? switchIntent, bool testing, bool anyServiceBad, bool anyServiceChecking)
    {
        if (!running) return busy || switchIntent == true ? MarkState.Checking : MarkState.Off;
        if (busy || testing) return MarkState.Checking;
        if (anyServiceBad) return MarkState.Problem;
        if (anyServiceChecking) return MarkState.Checking;
        return MarkState.On;
    }
}

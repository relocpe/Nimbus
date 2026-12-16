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
    /// <summary>Uptime without the leading «Работает»: the status word already says it.</summary>
    public static string UptimeShort(TimeSpan elapsed)
    {
        var text = Uptime(elapsed);
        return text.StartsWith("Работает ") ? text["Работает ".Length..] : text;
    }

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
/// Tray icons: the pixel N (motion build icon-build/n-pixel, packed by tools/mark_icons.py), one ICO per frame with
/// 16/20/24/32 px images (100/125/150/200 %), one set per taskbar theme (<c>SystemUsesLightTheme</c>):
/// <c>tray/light/</c> for a light taskbar, <c>tray/dark/</c> for a dark one.
/// </summary>
public static class TrayIcons
{
    public static string Folder(bool systemUsesLightTheme) => "tray/" + (systemUsesLightTheme ? "light" : "dark") + "/";

    public static string ResourceName(bool systemUsesLightTheme, TrayFrame frame) =>
        Folder(systemUsesLightTheme) + "nimbus-tray-" + frame.Name + ".ico";

    /// <summary>Still icon of a state.</summary>
    public static string ResourceName(bool systemUsesLightTheme, MarkState state) =>
        ResourceName(systemUsesLightTheme, TrayFrame.Pose(PixelN.Pose(state)));

    /// <summary>Every icon of one taskbar theme: the set the tray preloads.</summary>
    public static IEnumerable<string> All(bool systemUsesLightTheme) =>
        TrayFrame.All.Select(f => ResourceName(systemUsesLightTheme, f));
}

/// <summary>One tray image: a pose (<c>on</c>) or a sequence frame (<c>switch-on-03</c>).</summary>
public readonly record struct TrayFrame(string Name)
{
    public static TrayFrame Pose(string pose) => new(pose);
    public static TrayFrame Of(string sequence, int index) => new($"{sequence}-{index:00}");

    public static IEnumerable<TrayFrame> All =>
        PixelN.Poses.Select(Pose).Concat(PixelN.Sequences.SelectMany(s => Enumerable.Range(0, s.Value).Select(i => Of(s.Key, i))));
}

/// <summary>
/// The pixel N motion (motion README §8, tokens nicon.*): hard frames at 12 fps, the last frame of a sequence is the
/// target pose. Checking loops for 20 s (12 cycles), then plays on to frame 9 (every step lit = pose <c>check</c>)
/// and stops. Reduce Motion or a pause: the new pose at once, no frames, no loop.
/// </summary>
public static class PixelN
{
    public const double Fps = 12;
    public static readonly TimeSpan FrameTime = TimeSpan.FromTicks(TimeSpan.TicksPerSecond / 12);
    public static readonly TimeSpan CheckLimit = TimeSpan.FromSeconds(20);
    public const int LoopFrames = 20;
    public const int HoldFrame = 9;
    public const string Loop = "checking-loop";

    public static readonly string[] Poses = { "off", "on", "check", "fault" };

    public static readonly IReadOnlyDictionary<string, int> Sequences = new Dictionary<string, int>
    {
        ["switch-on"] = 7, ["switch-off"] = 4, ["off-to-checking"] = 5, [Loop] = 20, ["checking-to-on"] = 6,
        ["to-fault"] = 4, ["fault-to-off"] = 3, ["fault-to-checking"] = 5,
        ["click-off"] = 2, ["click-on"] = 2, ["click-fault"] = 2,
    };

    public static string Pose(MarkState s) => s switch
    {
        MarkState.On => "on",
        MarkState.Problem => "fault",
        MarkState.Checking => "check",
        _ => "off",
    };

    public static bool IsPose(string step) => Array.IndexOf(Poses, step) >= 0;

    /// <summary>Steps for a state change; a pose in the middle of a plan stands for one frame.</summary>
    public static string[] Plan(MarkState from, MarkState to, bool reduce)
    {
        if (reduce) return new[] { Pose(to) };
        return (from, to) switch
        {
            (MarkState.Off, MarkState.On) => new[] { "switch-on", "on" },
            (MarkState.On, MarkState.Off) => new[] { "switch-off", "off" },
            (MarkState.Off, MarkState.Checking) => new[] { "off-to-checking", Loop },
            (MarkState.Checking, MarkState.On) => new[] { "check", "checking-to-on", "on" },
            (MarkState.Checking, MarkState.Off) => new[] { "on", "switch-off", "off" },
            (MarkState.On, MarkState.Problem) or (MarkState.Checking, MarkState.Problem) => new[] { "to-fault", "fault" },
            (MarkState.Problem, MarkState.Off) => new[] { "fault-to-off", "off" },
            (MarkState.Problem, MarkState.Checking) => new[] { "fault-to-checking", Loop },
            (MarkState.On, MarkState.Checking) => new[] { "on", "off-to-checking", Loop },
            _ => new[] { Pose(to) },
        };
    }

    /// <summary>A click: two frames one pixel lower; nothing while checking.</summary>
    public static string? Click(MarkState s) => s switch
    {
        MarkState.Off => "click-off",
        MarkState.On => "click-on",
        MarkState.Problem => "click-fault",
        _ => null,
    };
}

/// <summary>
/// Which tray frame shows at a time (mirror of MarkPlayer in macos/App/StatusMark.swift). Pure: the caller passes
/// the clock and runs a timer only while <see cref="NextChange"/> returns a value, so a still icon costs nothing.
/// </summary>
public sealed class PixelPlayer
{
    private string[] steps = { "off" };
    private TimeSpan started;
    private TimeSpan? checkingSince;
    private bool still;

    public MarkState State { get; private set; } = MarkState.Off;

    public bool Still => still;

    public void Set(MarkState next, TimeSpan now)
    {
        if (next == State) return;
        var previous = State;
        State = next;
        steps = PixelN.Plan(previous, next, still);
        started = now;
        checkingSince = next == MarkState.Checking ? now : null;
    }

    /// <summary>A new 20 s limit for the loop; for explicit user actions only.</summary>
    public void RestartChecking(TimeSpan now)
    {
        if (State != MarkState.Checking || still) return;
        steps = new[] { PixelN.Loop };
        started = now;
        checkingSince = now;
    }

    public void Click(TimeSpan now)
    {
        if (still || PixelN.Click(State) is not { } seq) return;
        steps = new[] { seq, PixelN.Pose(State) };
        started = now;
    }

    /// <summary>Stops all motion (pause, Reduce Motion) or lets it run again.</summary>
    public void SetStill(bool value, TimeSpan now)
    {
        if (value == still) return;
        still = value;
        if (still)
        {
            steps = new[] { PixelN.Pose(State) };
            started = now;
        }
        else if (State == MarkState.Checking && checkingSince is { } since && now - since < PixelN.CheckLimit)
        {
            steps = new[] { PixelN.Loop };
            started = since;
        }
    }

    public TrayFrame Frame(TimeSpan now) => Position(now).Frame;

    /// <summary>Time to the next frame change, or null when the icon stands still.</summary>
    public TimeSpan? NextChange(TimeSpan now) => Position(now).Change is { } at ? Max(at - now, TimeSpan.FromMilliseconds(1)) : null;

    private (TrayFrame Frame, TimeSpan? Change) Position(TimeSpan now)
    {
        var frame = PixelN.FrameTime;
        var t0 = started;
        for (var i = 0; i < steps.Length; i++)
        {
            var step = steps[i];
            var last = i == steps.Length - 1;
            var n = (int)(Max(now - t0, TimeSpan.Zero).Ticks / frame.Ticks);
            if (PixelN.IsPose(step))
            {
                if (last) return (TrayFrame.Pose(step), null);
                if (n < 1) return (TrayFrame.Pose(step), t0 + frame);
                t0 += frame;
                continue;
            }
            if (step == PixelN.Loop)
            {
                var limit = (int)Math.Round(PixelN.CheckLimit.Ticks / (double)frame.Ticks);
                var freeze = limit + ((PixelN.HoldFrame - limit % PixelN.LoopFrames) % PixelN.LoopFrames + PixelN.LoopFrames) % PixelN.LoopFrames;
                if (n >= freeze) return (TrayFrame.Pose("check"), null);
                return (TrayFrame.Of(step, n % PixelN.LoopFrames), t0 + frame * (n + 1));
            }
            var count = PixelN.Sequences[step];
            if (n < count)
            {
                if (last && n == count - 1) return (TrayFrame.Of(step, n), null);
                return (TrayFrame.Of(step, n), t0 + frame * (n + 1));
            }
            if (last) return (TrayFrame.Of(step, count - 1), null);
            t0 += frame * count;
        }
        return (TrayFrame.Pose(PixelN.Pose(State)), null);
    }

    private static TimeSpan Max(TimeSpan a, TimeSpan b) => a > b ? a : b;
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

using Nimbus.Core;
using Xunit;

public class LogParserTests
{
    [Fact]
    public void ParsesStampLevelAndKeywords()
    {
        var rows = LogParser.Parse(
            "— nimbus.log —\r\n2026-11-22 17:40:01 started\n[12:03:12] ERROR desync rejected\n11:42:10 retry 1/2\nplain line\n\n",
            "engine", startId: 10);
        Assert.Equal(4, rows.Count);
        Assert.Equal(new LogLine(10, "engine", "17:40:01", "INF", "started"), rows[0]);
        Assert.Equal(("12:03:12", "ERR", "desync rejected"), (rows[1].Time, rows[1].Level, rows[1].Text));
        Assert.Equal("WRN", rows[2].Level);
        Assert.Equal(("--:--:--", "INF"), (rows[3].Time, rows[3].Level));
        Assert.Equal(13, rows[3].Id);
    }

    [Theory]
    [InlineData("", "INF", true)]
    [InlineData("level:wrn+", "INF", false)]
    [InlineData("level:wrn+", "WRN", true)]
    [InlineData("level:wrn+", "ERR", true)]
    [InlineData("level:err", "WRN", false)]
    [InlineData("level:inf", "INF", true)]
    [InlineData("level:bogus", "INF", false)]
    [InlineData("youtube timeout", "WRN", true)]
    [InlineData("youtube discord", "WRN", false)]
    [InlineData("source:probe", "WRN", true)]
    [InlineData("source:engine", "WRN", false)]
    public void FilterQueries(string query, string level, bool expected)
    {
        var line = new LogLine(0, "probe", "11:42:10", level, "www.youtube.com:443 retry 1/2 · timeout 3000 ms");
        Assert.Equal(expected, LogParser.Matches(line, query));
    }

    [Theory]
    [InlineData(0, "0")]
    [InlineData(491, "491")]
    [InlineData(1240, "1\u202F240")]
    [InlineData(52113, "52\u202F113")]
    [InlineData(-1284, "-1\u202F284")]
    public void GroupsThousands(long value, string expected) => Assert.Equal(expected, LogParser.GroupThousands(value));
}

public class LatencyTests
{
    [Fact]
    public void Percentiles()
    {
        Assert.Equal(25, LatencyStats.Percentile(new double[] { 10, 20, 30, 40 }, 0.5), 6);
        Assert.Equal(40, LatencyStats.Percentile(new double[] { 40, 10, 30, 20 }, 1), 6);
        Assert.Equal(0, LatencyStats.Percentile(Array.Empty<double>(), 0.5));
        Assert.Equal(7, LatencyStats.Percentile(new[] { 7, double.NaN }, 0.95));
    }

    [Fact]
    public void Summary()
    {
        Assert.Equal("нет данных", LatencyStats.Summary(new[] { 42.0 }));
        Assert.Equal("p50 25 ms · p95 39 ms", LatencyStats.Summary(new double[] { 10, 20, 30, 40, double.NaN }));
    }

    [Fact]
    public void Clock()
    {
        Assert.Equal("02:14:36", EngineClock.Format(TimeSpan.FromSeconds(8076)));
        Assert.Equal("00:00:00", EngineClock.Format(TimeSpan.FromSeconds(-5)));
        Assert.Equal("проверено 12 с назад", EngineClock.Since(TimeSpan.FromSeconds(12)));
        Assert.Equal("проверено 2 мин назад", EngineClock.Since(TimeSpan.FromSeconds(150)));
    }
}

public class MarkTests
{
    [Fact]
    public void Targets()
    {
        Assert.Equal(new MarkParams(0, 1, 0, null), MarkParams.Target(MarkState.Off));
        Assert.Equal(new MarkParams(16, 0, 0, null), MarkParams.Target(MarkState.On));
        Assert.Equal(new MarkParams(16, 0, 1, null), MarkParams.Target(MarkState.Problem));
        Assert.NotNull(MarkParams.Target(MarkState.Checking).Band);
    }

    [Fact]
    public void BandSweepsAcrossTheGrid()
    {
        Assert.Equal(-6, MarkGeometry.Band(0), 6);
        Assert.Equal(5, MarkGeometry.Band(MarkGeometry.SweepPeriod / 2), 6);
        Assert.Equal(-6, MarkGeometry.Band(MarkGeometry.SweepPeriod), 6);
        for (var t = 0.0; t < 2.3; t += 0.05)
        {
            var b = MarkGeometry.Band(t);
            Assert.InRange(b, -6, 16);
        }
    }

    [Fact]
    public void SweepIsTwelveCachedFrames()
    {
        var bands = Enumerable.Range(0, TrayMotion.SweepFrames).Select(TrayMotion.SweepBand).ToList();
        Assert.Equal(-6, bands[0], 6);
        Assert.Equal(TrayMotion.StaticBand, bands[6], 6);
        for (var i = 1; i < bands.Count; i++) Assert.True(bands[i] > bands[i - 1]);
        Assert.All(bands, b => Assert.InRange(b, -6, 16));
        Assert.Equal(bands[0], TrayMotion.SweepBand(TrayMotion.SweepFrames));
        var keys = Enumerable.Range(0, 1000).Select(TrayMotion.Sweep).Distinct().Count();
        Assert.Equal(TrayMotion.SweepFrames, keys);
        Assert.Equal(1.2, TrayMotion.SweepFrames * TrayMotion.SweepIntervalMs / 1000.0, 6);
        Assert.Equal(200, TrayMotion.SweepCapTicks);
        Assert.Equal(20, TrayMotion.SweepCapSeconds);
    }

    [Theory]
    [InlineData(MarkState.Off, MarkState.On)]
    [InlineData(MarkState.On, MarkState.Problem)]
    [InlineData(MarkState.Problem, MarkState.Off)]
    [InlineData(MarkState.On, MarkState.Checking)]
    public void MorphIsEightQuantisedFramesEndingOnTarget(MarkState from, MarkState to)
    {
        var frames = TrayMotion.Morph(MarkParams.Target(from), MarkParams.Target(to));
        Assert.Equal(TrayMotion.MorphFrames, frames.Length);
        Assert.Equal(TrayMotion.Quantize(MarkParams.Target(to)), frames[^1]);
        foreach (var f in frames)
        {
            Assert.Equal(f, TrayMotion.Quantize(f));
            Assert.Equal(Math.Round(f.Fill), f.Fill);
            Assert.InRange(f.Fill, 0, 16);
        }
        for (var i = 1; i < frames.Length; i++)
        {
            var dir = Math.Sign(MarkParams.Target(to).Fill - MarkParams.Target(from).Fill);
            Assert.True((frames[i].Fill - frames[i - 1].Fill) * dir >= 0, "no overshoot");
        }
        Assert.Equal(TrayMotion.MorphSeconds, TrayMotion.MorphFrames * 0.03, 6);
    }

    [Fact]
    public void MorphFramesComeFromASmallCache()
    {
        var keys = new HashSet<MarkParams>();
        var states = Enum.GetValues<MarkState>();
        foreach (var a in states)
        foreach (var b in states)
        foreach (var f in TrayMotion.Morph(TrayMotion.LeaveSweep(TrayMotion.Sweep(7)) with { Fill = MarkParams.Target(a).Fill }, MarkParams.Target(b)))
            keys.Add(f);
        Assert.True(keys.Count <= 17 * 3 * 5 + TrayMotion.SweepFrames);
    }

    [Fact]
    public void LeavingTheSweepContinuesTheWipeFromTheBand()
    {
        var start = TrayMotion.LeaveSweep(TrayMotion.Sweep(6));
        Assert.Null(start.Band);
        Assert.Equal(TrayMotion.StaticBand + MarkGeometry.BandWidth, start.Fill, 6);
        Assert.Equal(MarkParams.Target(MarkState.Off), TrayMotion.LeaveSweep(MarkParams.Target(MarkState.Off)));
        Assert.Equal(new MarkParams(0, 1, 0, TrayMotion.StaticBand), TrayMotion.Still(MarkState.Checking));
        Assert.Equal(MarkParams.Target(MarkState.On), TrayMotion.Still(MarkState.On));
    }

    [Fact]
    public void SpringIsCriticallyDampedAndSettles()
    {
        double x = 0, v = 0, max = 0;
        for (var i = 0; i < 120; i++)
        {
            (x, v) = Spring.Step(x, v, 16, 0.34, 1 / 60.0);
            max = Math.Max(max, x);
        }
        Assert.True(max <= 16 + 1e-9, "no overshoot");
        Assert.True(Spring.Settled(x, v, 16));
    }

    [Theory]
    [InlineData(false, false, null, false, false, false, MarkState.Off)]
    [InlineData(false, true, null, false, false, false, MarkState.Checking)]
    [InlineData(false, false, true, false, false, false, MarkState.Checking)]
    [InlineData(true, false, null, true, false, false, MarkState.Checking)]
    [InlineData(true, false, null, false, true, true, MarkState.Problem)]
    [InlineData(true, false, null, false, false, true, MarkState.Checking)]
    [InlineData(true, false, null, false, false, false, MarkState.On)]
    public void Phase(bool running, bool busy, bool? intent, bool testing, bool bad, bool checking, MarkState expected) =>
        Assert.Equal(expected, PanelPhase.Resolve(running, busy, intent, testing, bad, checking));
}

public class PanelPlacementTests
{
    private static readonly PixelRect Screen = new(0, 0, 1920, 1080);

    [Theory]
    [InlineData(0, 0, 1920, 1040, ScreenEdge.Bottom)]
    [InlineData(0, 40, 1920, 1080, ScreenEdge.Top)]
    [InlineData(60, 0, 1920, 1080, ScreenEdge.Left)]
    [InlineData(0, 0, 1860, 1080, ScreenEdge.Right)]
    [InlineData(0, 0, 1920, 1080, ScreenEdge.Bottom)]
    public void SideIsInferredFromTheWorkArea(int l, int t, int r, int b, ScreenEdge expected)
    {
        var work = new PixelRect(l, t, r, b);
        Assert.Equal(expected, PanelPlacement.Infer(Screen, work));
        Assert.Equal((expected, work), PanelPlacement.Resolve(Screen, work, null, false, 0, 48));
    }

    [Fact]
    public void ShellEdgeWinsOverInference()
    {
        var work = new PixelRect(0, 0, 1920, 1040);
        Assert.Equal((ScreenEdge.Top, work), PanelPlacement.Resolve(Screen, work, ScreenEdge.Top, false, 40, 48));
    }

    [Theory]
    [InlineData(ScreenEdge.Bottom, 72, 0, 0, 1920, 1008)]
    [InlineData(ScreenEdge.Top, 72, 0, 72, 1920, 1080)]
    [InlineData(ScreenEdge.Left, 72, 72, 0, 1920, 1080)]
    [InlineData(ScreenEdge.Right, 72, 0, 0, 1848, 1080)]
    public void AutoHideTakesTheTaskbarOffItsSide(ScreenEdge edge, int thickness, int l, int t, int r, int b)
    {
        var (resolved, work) = PanelPlacement.Resolve(Screen, Screen, edge, true, thickness, 48);
        Assert.Equal(edge, resolved);
        Assert.Equal(new PixelRect(l, t, r, b), work);
    }

    [Fact]
    public void ACollapsedAutoHideTaskbarUsesTheFallbackThickness()
    {
        var (_, work) = PanelPlacement.Resolve(Screen, Screen, ScreenEdge.Bottom, true, 2, 72);
        Assert.Equal(new PixelRect(0, 0, 1920, 1008), work);
    }

    [Fact]
    public void AutoHideNeverGrowsTheWorkArea()
    {
        var work = new PixelRect(0, 0, 1920, 1000);
        var (_, area) = PanelPlacement.Resolve(Screen, work, ScreenEdge.Bottom, true, 48, 48);
        Assert.Equal(work, area);
    }

    private static readonly PixelRect[] SecondaryBounds =
    {
        // a second display whose origin is not (0,0): to the right, to the left, or above
        new(1920, 0, 3840, 1080),
        new(-1920, 0, 0, 1080),
        new(0, -1080, 1920, 0),
        new(0, -1440, 1920, 0),
        new(-1920, -1080, 0, 0),
        new(-1920, -1440, 0, 0),
    };

    public static IEnumerable<object[]> SecondaryMonitors()
    {
        foreach (var bounds in SecondaryBounds)
        foreach (var edge in Enum.GetValues<ScreenEdge>())
            yield return new object[] { bounds, edge, 72 };
    }

    public static IEnumerable<object[]> SecondaryScreens()
    {
        foreach (var bounds in SecondaryBounds)
            yield return new object[] { bounds };
    }

    [Theory]
    [MemberData(nameof(SecondaryMonitors))]
    public void InfersTheTaskbarSideOnASecondaryMonitor(PixelRect bounds, ScreenEdge edge, int thickness)
    {
        var work = Inset(bounds, edge, thickness);
        Assert.Equal(edge, PanelPlacement.Infer(bounds, work));
        var (resolved, area) = PanelPlacement.Resolve(bounds, work, null, false, 0, 48);
        Assert.Equal(edge, resolved);
        Assert.Equal(work, area);
        AssertInsideAndPinned(bounds, area, edge, thickness);
    }

    [Theory]
    [MemberData(nameof(SecondaryMonitors))]
    public void AutoHideInsetsTheWorkAreaOnASecondaryMonitor(PixelRect bounds, ScreenEdge edge, int thickness)
    {
        var (resolved, area) = PanelPlacement.Resolve(bounds, bounds, edge, true, thickness, 48);
        Assert.Equal(edge, resolved);
        AssertInsideAndPinned(bounds, area, edge, thickness);
    }

    [Theory]
    [MemberData(nameof(SecondaryMonitors))]
    public void ACollapsedAutoHideTaskbarUsesTheFallbackOnASecondaryMonitor(PixelRect bounds, ScreenEdge edge, int _)
    {
        var (resolved, area) = PanelPlacement.Resolve(bounds, bounds, edge, true, 2, 72);
        Assert.Equal(edge, resolved);
        AssertInsideAndPinned(bounds, area, edge, 72);
    }

    [Theory]
    [MemberData(nameof(SecondaryScreens))]
    public void AFullWorkAreaOnASecondaryMonitorIsTheBottomEdge(PixelRect bounds)
    {
        Assert.Equal(ScreenEdge.Bottom, PanelPlacement.Infer(bounds, bounds));
        var (resolved, area) = PanelPlacement.Resolve(bounds, bounds, null, false, 0, 48);
        Assert.Equal(ScreenEdge.Bottom, resolved);
        Assert.Equal(bounds, area);
    }

    [Fact]
    public void ShellEdgeWinsOverInferenceOnASecondaryMonitor()
    {
        var bounds = new PixelRect(-1920, -1440, 0, 0);
        var work = Inset(bounds, ScreenEdge.Bottom, 40);
        Assert.Equal((ScreenEdge.Top, work), PanelPlacement.Resolve(bounds, work, ScreenEdge.Top, false, 40, 48));
    }

    private static PixelRect Inset(PixelRect bounds, ScreenEdge edge, int thickness) => edge switch
    {
        ScreenEdge.Top => bounds with { Top = bounds.Top + thickness },
        ScreenEdge.Left => bounds with { Left = bounds.Left + thickness },
        ScreenEdge.Right => bounds with { Right = bounds.Right - thickness },
        _ => bounds with { Bottom = bounds.Bottom - thickness },
    };

    /// <summary>The resolved work area stays inside the monitor and is inset only on the taskbar's side.</summary>
    private static void AssertInsideAndPinned(PixelRect bounds, PixelRect area, ScreenEdge edge, int thickness)
    {
        Assert.InRange(area.Left, bounds.Left, bounds.Right);
        Assert.InRange(area.Right, bounds.Left, bounds.Right);
        Assert.InRange(area.Top, bounds.Top, bounds.Bottom);
        Assert.InRange(area.Bottom, bounds.Top, bounds.Bottom);
        Assert.True(area.Width > 0 && area.Height > 0);
        Assert.Equal(edge == ScreenEdge.Left ? bounds.Left + thickness : bounds.Left, area.Left);
        Assert.Equal(edge == ScreenEdge.Top ? bounds.Top + thickness : bounds.Top, area.Top);
        Assert.Equal(edge == ScreenEdge.Right ? bounds.Right - thickness : bounds.Right, area.Right);
        Assert.Equal(edge == ScreenEdge.Bottom ? bounds.Bottom - thickness : bounds.Bottom, area.Bottom);
    }
}

public class SweepCapTests
{
    [Fact]
    public void OpenPanelKeepsSweepingAfterTheCap()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        Assert.Equal(0, start);
        Assert.True(SweepCap.ShouldSweep(true, panelOpen: true, start, 25));
        Assert.False(SweepCap.ShouldSweep(true, panelOpen: false, start, 25));
    }

    [Fact]
    public void ClosedPanelFreezesOnceTheCapElapses()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        Assert.True(SweepCap.ShouldSweep(true, false, start, 19.999));
        Assert.Equal(0.001, SweepCap.Remaining(start, 19.999), 6);
        Assert.False(SweepCap.ShouldSweep(true, false, start, 20));
        Assert.Equal(0, SweepCap.Remaining(start, 20));
        Assert.Equal(0, SweepCap.Remaining(start, 44));
    }

    [Fact]
    public void ClosedPanelUsesOnlyTheRemainingTime()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        Assert.Equal(13, SweepCap.Remaining(start, 7), 6);
        Assert.True(SweepCap.ShouldSweep(true, false, start, 7));
        Assert.Equal(13, SweepCap.Remaining(start, 7), 6);
    }

    [Fact]
    public void SleepAndWakeCountTowardTheCapAndDoNotResetIt()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 100);
        // the clock includes sleep: 30 s later the closed panel is already past the cap
        Assert.False(SweepCap.ShouldSweep(true, false, start, 130));
        Assert.Equal(start, SweepCap.StartOf(MarkState.Checking, MarkState.Checking, false, start, 130));
        Assert.True(SweepCap.ShouldSweep(true, panelOpen: true, start, 130));
    }

    [Fact]
    public void OpeningAndClosingThePanelDoesNotResetTheClock()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        var now = 0.0;
        var sawClosedSweep = false;
        for (var i = 0; i < 10; i++)
        {
            now += 0.4;
            Assert.Equal(start, SweepCap.StartOf(MarkState.Checking, MarkState.Checking, false, start, now));
            Assert.True(SweepCap.ShouldSweep(true, panelOpen: true, start, now));
            now += 2.1;
            Assert.Equal(start, SweepCap.StartOf(MarkState.Checking, MarkState.Checking, false, start, now));
            if (now < TrayMotion.SweepCapSeconds)
            {
                Assert.True(SweepCap.ShouldSweep(true, panelOpen: false, start, now));
                sawClosedSweep = true;
            }
            else
                Assert.False(SweepCap.ShouldSweep(true, panelOpen: false, start, now));
        }
        Assert.Equal(25, now, 6);
        Assert.True(sawClosedSweep);
        Assert.True(SweepCap.ShouldSweep(true, panelOpen: true, start, now));
        Assert.False(SweepCap.ShouldSweep(true, panelOpen: false, start, now));
    }

    [Fact]
    public void ANewCheckingResetsTheClock()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        Assert.Null(SweepCap.StartOf(MarkState.Checking, MarkState.On, false, start, 25));
        var again = SweepCap.StartOf(MarkState.On, MarkState.Checking, false, null, 25);
        Assert.Equal(25, again);
        Assert.True(SweepCap.ShouldSweep(true, false, again, 25.5));
        Assert.False(SweepCap.ShouldSweep(true, false, again, 45));
    }

    [Fact]
    public void AUserActionResetsTheClockWhileAlreadyChecking()
    {
        var start = SweepCap.StartOf(MarkState.Off, MarkState.Checking, false, null, 0);
        Assert.Equal(start, SweepCap.StartOf(MarkState.Checking, MarkState.Checking, false, start, 25));
        var again = SweepCap.StartOf(MarkState.Checking, MarkState.Checking, userAction: true, start, 25);
        Assert.Equal(25, again);
        Assert.True(SweepCap.ShouldSweep(true, false, again, 25.5));
        Assert.False(SweepCap.ShouldSweep(true, false, again, 45));
    }
}

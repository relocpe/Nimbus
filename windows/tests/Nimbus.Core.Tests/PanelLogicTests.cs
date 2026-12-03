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

    [Theory]
    [InlineData(0, "Работает меньше минуты")]
    [InlineData(59, "Работает меньше минуты")]
    [InlineData(14 * 60, "Работает 14 мин")]
    [InlineData(2 * 3600 + 14 * 60 + 5, "Работает 2 ч 14 мин")]
    [InlineData(3 * 86400 + 5 * 3600, "Работает 3 д 5 ч")]
    [InlineData(-5, "Работает меньше минуты")]
    public void UptimeReadsInWords(int seconds, string expected) =>
        Assert.Equal(expected, EngineClock.Uptime(TimeSpan.FromSeconds(seconds)));

    [Theory]
    [InlineData(0, "проверено 0 с назад")]
    [InlineData(59, "проверено 59 с назад")]
    [InlineData(60, "проверено 1 мин назад")]
    [InlineData(-3, "проверено 0 с назад")]
    public void SinceEdges(int seconds, string expected) =>
        Assert.Equal(expected, EngineClock.Since(TimeSpan.FromSeconds(seconds)));
}

public class MarkTests
{
    [Theory]
    [InlineData(false, MarkState.On, "tray/dark/nimbus-tray-on.ico")]
    [InlineData(true, MarkState.On, "tray/light/nimbus-tray-on.ico")]
    [InlineData(false, MarkState.Off, "tray/dark/nimbus-tray-off.ico")]
    [InlineData(true, MarkState.Off, "tray/light/nimbus-tray-off.ico")]
    [InlineData(false, MarkState.Problem, "tray/dark/nimbus-tray-fail.ico")]
    [InlineData(true, MarkState.Problem, "tray/light/nimbus-tray-fail.ico")]
    [InlineData(false, MarkState.Checking, "tray/dark/nimbus-tray-connecting-static.ico")]
    [InlineData(true, MarkState.Checking, "tray/light/nimbus-tray-connecting-static.ico")]
    public void ResourceNameFollowsTaskbarThemeAndState(bool light, MarkState state, string name) =>
        Assert.Equal(name, TrayIcons.ResourceName(light, state));

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void EveryStateHasAFourSizeIcon(bool light)
    {
        foreach (var state in Enum.GetValues<MarkState>())
        {
            var path = Path.Combine(AppContext.BaseDirectory, TrayIcons.ResourceName(light, state));
            var bytes = File.ReadAllBytes(path);
            Assert.Equal(1, BitConverter.ToUInt16(bytes, 2));
            var count = BitConverter.ToUInt16(bytes, 4);
            var sizes = Enumerable.Range(0, count).Select(i => bytes[6 + 16 * i] == 0 ? 256 : bytes[6 + 16 * i]).OrderBy(x => x);
            Assert.Equal(new[] { 16, 20, 24, 32 }, sizes);
        }
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void EveryConnectingFrameIsAFourSizeIcon(bool light)
    {
        for (var k = 0; k < TrayIcons.ConnectingFrames; k++)
        {
            var bytes = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, TrayIcons.FrameName(light, k)));
            Assert.Equal(4, BitConverter.ToUInt16(bytes, 4));
        }
        Assert.Equal("tray/dark/nimbus-tray-connecting-06.ico", TrayIcons.FrameName(false, 6));
        Assert.Equal("tray/light/nimbus-tray-connecting-11.ico", TrayIcons.FrameName(true, 11));
        Assert.Equal("tray/light/nimbus-tray-connecting-static.ico", TrayIcons.ResourceName(true, TrayFrame.Still(MarkState.Checking)));
        Assert.Equal("tray/light/nimbus-tray-connecting-03.ico", TrayIcons.ResourceName(true, new TrayFrame(MarkState.Checking, 3)));
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void EveryPreloadedIconExistsOnceWithFourSizes(bool light)
    {
        var names = TrayIcons.All(light).ToList();
        Assert.Equal(4 + TrayIcons.ConnectingFrames, names.Count);
        Assert.Equal(names.Count, names.Distinct().Count());
        foreach (var name in names)
        {
            var bytes = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, name));
            Assert.Equal(4, BitConverter.ToUInt16(bytes, 4));
        }
    }

    /// <summary>
    /// Every size of every tray icon is drawn on whole pixels (tools/mark_icons.py): a pixel is either empty or one
    /// of the dot alphas, never a blurred edge, and «on» covers 13 dots at 16/20/24/32 px.
    /// </summary>
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void TrayIconsAreHandPlacedPixels(bool light)
    {
        var dots = new Dictionary<int, int> { [16] = 2, [20] = 3, [24] = 3, [32] = 4 };
        foreach (var name in TrayIcons.All(light))
        {
            var bytes = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, name));
            foreach (var size in dots.Keys)
            {
                var (offset, _, got) = IcoFile.Pick(bytes, size);
                Assert.Equal(size, got);
                var alphas = new HashSet<byte>();
                var lit = 0;
                for (var i = 0; i < size * size; i++)
                {
                    var a = bytes[offset + 40 + 4 * i + 3];
                    alphas.Add(a);
                    if (a != 0) lit++;
                }
                Assert.Equal(0, lit % (dots[size] * dots[size])); // whole dots only
                if (name.EndsWith("nimbus-tray-on.ico"))
                {
                    Assert.Equal(13 * dots[size] * dots[size], lit);
                    Assert.Equal(new HashSet<byte> { 0, 255 }, alphas);
                }
            }
        }
    }

    [Fact]
    public void GeometryMatchesTheV3Svg()
    {
        var on = NMark.Polygons(MarkState.On);
        Assert.Equal(3, on.Count);
        Assert.Equal(new[] { (6.0, 4.0), (11.0, 4.0), (30.0, 32.0), (25.0, 32.0) }, on[2]);
        var off = NMark.Polygons(MarkState.Off);
        Assert.Equal(5, off.Count);
        Assert.Equal(15.0714, off[2][2].X, 4);
        Assert.Equal(12.7857, off[3][0].X, 4);
        Assert.Equal(20.9286, off[4][0].X, 4);
        var fail = NMark.Polygons(MarkState.Problem);
        Assert.Equal(4, fail.Count);
        Assert.Equal(17.7857, fail[2][2].X, 4);
        Assert.Equal(18.2143, fail[3][0].X, 4);
        Assert.Equal(on, NMark.Polygons(MarkState.Checking));
    }

    [Fact]
    public void MarkIsPointSymmetric()
    {
        foreach (var state in new[] { MarkState.On, MarkState.Off, MarkState.Problem })
        {
            var points = NMark.Polygons(state).SelectMany(p => p).ToList();
            foreach (var (x, y) in points)
                Assert.Contains(points, q => Math.Abs(q.X - (36 - x)) < 1e-9 && Math.Abs(q.Y - (36 - y)) < 1e-9);
        }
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

public class ConnectingClockTests
{
    private static TimeSpan Ms(double ms) => TimeSpan.FromMilliseconds(ms);

    [Fact]
    public void LoopsTwelveFramesAt100Ms()
    {
        var clock = new ConnectingClock();
        Assert.Equal(new TrayFrame(MarkState.Checking, 0), clock.Set(MarkState.Checking, Ms(1000), false));
        Assert.True(clock.Running);
        Assert.Equal(0, clock.Tick(Ms(1099)).Frame);
        Assert.Equal(1, clock.Tick(Ms(1100)).Frame);
        Assert.Equal(11, clock.Tick(Ms(1000 + 1199)).Frame);
        Assert.Equal(0, clock.Tick(Ms(1000 + 1200)).Frame);
        Assert.Equal(2, clock.Set(MarkState.Checking, Ms(1000 + 1200 + 250), false).Frame); // repeated Checking keeps the timeline
    }

    [Fact]
    public void StopsAtTheCapOnTheStillFrame()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        Assert.True(clock.Tick(Ms(19_999)).Frame >= 0);
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Tick(Ms(20_000)));
        Assert.False(clock.Running);
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Set(MarkState.Checking, Ms(25_000), false));
        Assert.False(clock.Running);
    }

    [Fact]
    public void ReduceMotionShowsTheStillFrameWithoutTimer()
    {
        var clock = new ConnectingClock();
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Set(MarkState.Checking, Ms(0), true));
        Assert.False(clock.Running);
    }

    [Theory]
    [InlineData(MarkState.Problem)]
    [InlineData(MarkState.Off)]
    public void FailureAndOffSwitchAtOnce(MarkState state)
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        clock.Tick(Ms(1160)); // 40 ms before the cycle ends: still no waiting for a failure
        Assert.Equal(TrayFrame.Still(state), clock.Set(state, Ms(1160), false));
        Assert.False(clock.Running);
    }

    [Fact]
    public void OnSwitchesAtOnceWithMoreThan300MsLeft()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        Assert.Equal(TrayFrame.Still(MarkState.On), clock.Set(MarkState.On, Ms(899), false)); // 301 ms left
        Assert.False(clock.Running);
    }

    [Fact]
    public void OnPlaysTheCycleOutWithin300Ms()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        var f = clock.Set(MarkState.On, Ms(1200 + 900), false); // exactly 300 ms left in the 2nd cycle
        Assert.Equal(new TrayFrame(MarkState.Checking, 9), f);
        Assert.True(clock.Running);
        Assert.Equal(11, clock.Tick(Ms(1200 + 1199)).Frame);
        Assert.Equal(11, clock.Set(MarkState.On, Ms(1200 + 1199), false).Frame); // repeated On keeps the same deadline
        Assert.Equal(TrayFrame.Still(MarkState.On), clock.Tick(Ms(2400)));
        Assert.False(clock.Running);
    }

    [Fact]
    public void ErrorDuringPlayOutWins()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        clock.Set(MarkState.On, Ms(950), false);
        Assert.True(clock.Running);
        Assert.Equal(TrayFrame.Still(MarkState.Problem), clock.Set(MarkState.Problem, Ms(1000), false));
        Assert.False(clock.Running);
    }

    [Fact]
    public void OnAfterTheCapIsImmediate()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        clock.Tick(Ms(21_000));
        Assert.Equal(TrayFrame.Still(MarkState.On), clock.Set(MarkState.On, Ms(21_100), false));
    }

    [Fact]
    public void ANewConnectRestartsTheLoop()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        clock.Tick(Ms(30_000));
        clock.Set(MarkState.Off, Ms(31_000), false);
        Assert.Equal(new TrayFrame(MarkState.Checking, 0), clock.Set(MarkState.Checking, Ms(40_000), false));
        Assert.True(clock.Running);
    }

    [Fact]
    public void HoldShowsTheStillFrameAndResumeContinuesWithinTheCap()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Hold());
        Assert.False(clock.Running);
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Set(MarkState.Checking, Ms(5000), false)); // held stays still
        Assert.Equal(new TrayFrame(MarkState.Checking, (int)(6000 / 100 % 12)), clock.Resume(Ms(6000)));
        Assert.True(clock.Running);
    }

    [Fact]
    public void ResumeAfterTheCapStaysStill()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        clock.Hold();
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Resume(Ms(20_000)));
        Assert.False(clock.Running);
    }

    [Fact]
    public void ConnectStartedWhilePausedAnimatesAfterTheResume()
    {
        var clock = new ConnectingClock();
        Assert.Equal(TrayFrame.Still(MarkState.Checking), clock.Set(MarkState.Checking, Ms(0), true));
        Assert.Equal(new TrayFrame(MarkState.Checking, 2), clock.Resume(Ms(250)));
        Assert.True(clock.Running);
    }

    [Fact]
    public void HoldDuringThePlayOutLandsOnOn()
    {
        var clock = new ConnectingClock();
        clock.Set(MarkState.Checking, Ms(0), false);
        Assert.True(clock.Set(MarkState.On, Ms(950), false).Frame >= 0);
        Assert.Equal(TrayFrame.Still(MarkState.On), clock.Hold());
        Assert.Equal(TrayFrame.Still(MarkState.On), clock.Resume(Ms(1000)));
        Assert.False(clock.Running);
    }
}

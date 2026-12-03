using System.Runtime.InteropServices;
using Nimbus.Core;
using Xunit;

public class TrayAnimatorTests
{
    private static TimeSpan Ms(double ms) => TimeSpan.FromMilliseconds(ms);

    [Fact]
    public void OnIsOneStillIconWithoutTimer()
    {
        var a = new TrayAnimator();
        Assert.Equal(TrayFrame.Still(MarkState.On), a.Set(MarkState.On, Ms(1000)));
        Assert.Null(a.Interval);
        Assert.Equal(TrayFrame.Still(MarkState.On), a.Tick(Ms(4000)));
        Assert.Equal(TrayFrame.Still(MarkState.On), a.Set(MarkState.On, Ms(4450)));
        Assert.Null(a.Interval);
    }

    [Fact]
    public void ChelnokIsTwelveFramesOfAHundredMs()
    {
        Assert.Equal(12, TrayIcons.ConnectingFrames);
        Assert.Equal(Ms(100), ConnectingClock.FrameTime);
        Assert.Equal(Ms(1200), ConnectingClock.Cycle);
        Assert.Equal(Ms(20_000), ConnectingClock.Cap);
    }

    [Theory]
    [InlineData(MarkState.Off)]
    [InlineData(MarkState.Problem)]
    public void OffAndFailAreStillWithoutTimer(MarkState state)
    {
        var a = new TrayAnimator();
        a.Set(MarkState.On, Ms(0));
        a.Tick(Ms(700));
        Assert.Equal(TrayFrame.Still(state), a.Set(state, Ms(710)));
        Assert.Null(a.Interval);
        Assert.Equal(TrayFrame.Still(state), a.Tick(Ms(5000)));
    }

    [Fact]
    public void ConnectingPlaysTheChelnokOutThenStandsStill()
    {
        var a = new TrayAnimator();
        Assert.Equal(new TrayFrame(MarkState.Checking, 0), a.Set(MarkState.Checking, Ms(0)));
        Assert.Equal(ConnectingClock.FrameTime, a.Interval);
        Assert.Equal(new TrayFrame(MarkState.Checking, 9), a.Set(MarkState.On, Ms(950))); // 250 ms left: play out
        Assert.Equal(ConnectingClock.FrameTime, a.Interval);
        Assert.Equal(TrayFrame.Still(MarkState.On), a.Tick(Ms(1200)));
        Assert.Null(a.Interval);
    }

    [Fact]
    public void FailWhileConnectingIsImmediate()
    {
        var a = new TrayAnimator();
        a.Set(MarkState.Checking, Ms(0));
        a.Set(MarkState.On, Ms(950));
        Assert.Equal(TrayFrame.Still(MarkState.Problem), a.Set(MarkState.Problem, Ms(960)));
        Assert.Null(a.Interval);
    }

    [Fact]
    public void PauseDuringThePlayOutEndsOnTheStillOnIcon()
    {
        var a = new TrayAnimator();
        a.Set(MarkState.Checking, Ms(0));
        a.Set(MarkState.On, Ms(950));
        Assert.Equal(TrayFrame.Still(MarkState.On), a.SetPaused(true, Ms(1000)));
        Assert.Null(a.Interval);
        Assert.Equal(TrayFrame.Still(MarkState.On), a.SetPaused(false, Ms(5000)));
        Assert.Null(a.Interval);
    }

    [Fact]
    public void PauseHoldsTheChelnokAndResumeContinuesWithinTheCap()
    {
        var a = new TrayAnimator();
        a.Set(MarkState.Checking, Ms(0));
        Assert.Equal(TrayFrame.Still(MarkState.Checking), a.SetPaused(true, Ms(100)));
        Assert.Null(a.Interval);
        Assert.Equal(new TrayFrame(MarkState.Checking, 2), a.SetPaused(false, Ms(250)));
        Assert.Equal(ConnectingClock.FrameTime, a.Interval);
    }

    [Fact]
    public void ResumeAfterTheCapStaysOnTheStillConnectingFrame()
    {
        var a = new TrayAnimator();
        a.Set(MarkState.Checking, Ms(0));
        a.SetPaused(true, Ms(100));
        Assert.Equal(TrayFrame.Still(MarkState.Checking), a.SetPaused(false, Ms(30_000)));
        Assert.Null(a.Interval);
    }

    [Fact]
    public void StateChangesWhilePausedShowStillIcons()
    {
        var a = new TrayAnimator();
        a.SetPaused(true, Ms(0));
        Assert.Equal(TrayFrame.Still(MarkState.Checking), a.Set(MarkState.Checking, Ms(10)));
        Assert.Equal(TrayFrame.Still(MarkState.On), a.Set(MarkState.On, Ms(20)));
        Assert.Equal(TrayFrame.Still(MarkState.Problem), a.Set(MarkState.Problem, Ms(30)));
        Assert.Null(a.Interval);
    }
}

public class MotionGateTests
{
    [Fact]
    public void AnyReasonPausesAndOnlyAllClearResumes()
    {
        var gate = new MotionGate();
        Assert.False(gate.Paused);
        Assert.True(gate.SetSessionLocked(true));
        Assert.False(gate.SetDisplayOff(true)); // already paused: no change
        Assert.False(gate.SetSessionLocked(false));
        Assert.True(gate.Paused);
        Assert.True(gate.SetDisplayOff(false));
        Assert.False(gate.Paused);
        Assert.True(gate.SetEnergySaver(true));
        Assert.True(gate.SetEnergySaver(false));
        Assert.True(gate.SetAnimationsOff(true));
        Assert.Equal("animations off", gate.ToString());
        Assert.True(gate.SetAnimationsOff(false));
        Assert.Equal("running", gate.ToString());
    }

    [Theory]
    [InlineData(0u, true)]
    [InlineData(1u, false)]
    [InlineData(2u, false)] // dimmed
    public void DisplayStatePausesOnlyWhenOff(uint value, bool paused)
    {
        var gate = new MotionGate();
        PowerSignals.Apply(gate, PowerSignals.ConsoleDisplayState, value);
        Assert.Equal(paused, gate.Paused);
        Assert.Equal(paused, gate.DisplayOff);
    }

    [Theory]
    [InlineData("E00958C0-C213-4ACE-AC77-FECCED2EEEA5", 1u, true)]
    [InlineData("E00958C0-C213-4ACE-AC77-FECCED2EEEA5", 0u, false)]
    [InlineData("550E8400-E29B-41D4-A716-446655440000", 1u, true)]
    [InlineData("550E8400-E29B-41D4-A716-446655440000", 2u, true)]
    [InlineData("550E8400-E29B-41D4-A716-446655440000", 0u, false)]
    [InlineData("00000000-0000-0000-0000-000000000001", 1u, false)]
    public void EnergySaverPauses(string guid, uint value, bool paused)
    {
        var gate = new MotionGate();
        PowerSignals.Apply(gate, new Guid(guid), value);
        Assert.Equal(paused, gate.Paused);
    }
}

public class IconReleaseTests
{
    private sealed class Counted : IDisposable
    {
        public static int Live;
        public int Disposals;
        public Counted() => Interlocked.Increment(ref Live);
        public void Dispose()
        {
            if (Disposals++ == 0) Interlocked.Decrement(ref Live);
        }
    }

    [Fact]
    public void SetDisposesEveryIconOnceAndNeverLoadsAgain()
    {
        var loaded = new List<Counted>();
        var set = new IconSet<Counted>(TrayIcons.All(false), _ => { var c = new Counted(); loaded.Add(c); return c; });
        Assert.Equal(4 + TrayIcons.ConnectingFrames, set.Count);
        for (var k = 0; k < 100; k++) _ = set[TrayIcons.FrameName(false, k % TrayIcons.ConnectingFrames)];
        Assert.Equal(set.Count, loaded.Count); // frames only swap references
        set.Dispose();
        set.Dispose();
        Assert.All(loaded, c => Assert.Equal(1, c.Disposals));
        Assert.Throws<ObjectDisposedException>(() => set[TrayIcons.ResourceName(false, MarkState.On)]);
    }

    [Fact]
    public void ThemeSwapsAndExitLeaveNoIconAlive()
    {
        var before = Counted.Live;
        IconSet<Counted>? current = null;
        foreach (var light in new[] { false, true, false, true, true, false })
        {
            var next = new IconSet<Counted>(TrayIcons.All(light), _ => new Counted());
            var old = current;
            current = next;
            old?.Dispose(); // the tray swaps to the new set first, then frees the old one
            Assert.Equal(before + next.Count, Counted.Live);
        }
        current!.Dispose();
        Assert.Equal(before, Counted.Live);
    }

    [Fact]
    public void AFailedLoadReleasesWhatWasLoaded()
    {
        var made = new List<Counted>();
        var n = 0;
        Assert.Throws<IOException>(() => new IconSet<Counted>(TrayIcons.All(true), _ =>
        {
            if (++n == 5) throw new IOException("broken");
            var c = new Counted();
            made.Add(c);
            return c;
        }));
        Assert.Equal(4, made.Count);
        Assert.All(made, c => Assert.Equal(1, c.Disposals));
    }

    [Theory]
    [InlineData(16, 16)]
    [InlineData(18, 20)]
    [InlineData(20, 20)]
    [InlineData(24, 24)]
    [InlineData(28, 32)]
    [InlineData(32, 32)]
    [InlineData(48, 32)]
    [InlineData(8, 16)]
    public void PicksTheNearestIconImageFromAbove(int want, int got)
    {
        var bytes = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, TrayIcons.ResourceName(false, MarkState.On)));
        var (offset, length, size) = IcoFile.Pick(bytes, want);
        Assert.Equal(got, size);
        Assert.Equal(40, BitConverter.ToInt32(bytes, offset)); // BITMAPINFOHEADER: a DIB image, not PNG
        Assert.Equal(40 + size * size * 4 + size * ((size + 31) / 32 * 4), length);
    }

    /// <summary>
    /// Real HICONs on Windows: every handle is destroyed and the process USER and GDI object counts return to the
    /// baseline. The baseline is taken after one warm-up round, because user32 creates a few GDI objects of its own
    /// on the first icon it makes (a one-off, not per icon).
    /// </summary>
    [Fact]
    public void NativeIconHandlesAreDestroyed()
    {
        if (!OperatingSystem.IsWindows()) return; // CI runs the tests on windows-latest (build.ps1)
        var process = GetCurrentProcess();
        void Round(int size, bool check)
        {
            foreach (var light in new[] { false, true })
            {
                var before = GetGuiResources(process, 1);
                using var set = new IconSet<IconHandle>(TrayIcons.All(light),
                    name => IconHandle.FromIco(File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, name)), size));
                Assert.All(TrayIcons.All(light), n => Assert.NotEqual(IntPtr.Zero, set[n].Handle));
                if (check) Assert.True(GetGuiResources(process, 1) >= before + (uint)set.Count);
            }
        }
        foreach (var size in new[] { 16, 20, 24, 28, 32 }) Round(size, false);
        var userBefore = GetGuiResources(process, 1);
        var gdiBefore = GetGuiResources(process, 0);
        for (var k = 0; k < 3; k++)
            foreach (var size in new[] { 16, 20, 24, 28, 32 }) Round(size, true);
        Assert.Equal(0, IconHandle.Live);
        Assert.Equal(userBefore, GetGuiResources(process, 1));
        Assert.Equal(gdiBefore, GetGuiResources(process, 0));
    }

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("user32.dll")]
    private static extern uint GetGuiResources(IntPtr process, uint flags);
}

public class DotMarkTests
{
    private static int Count(MarkState s, DotKind k)
    {
        var cells = DotMark.Cells(s);
        var n = 0;
        foreach (var c in cells) if (c == k) n++;
        return n;
    }

    [Fact]
    public void StemsAreTwoDotsWideAndFullHeight()
    {
        var on = DotMark.Cells(MarkState.On);
        for (var j = 0; j < DotMark.Rows; j++)
        {
            Assert.Equal(DotKind.Ink, on[0, j]);
            Assert.Equal(DotKind.Ink, on[1, j]);
            Assert.Equal(DotKind.Ink, on[10, j]);
            Assert.Equal(DotKind.Ink, on[11, j]);
        }
    }

    [Fact]
    public void StatesDifferAsInR12()
    {
        Assert.True(Count(MarkState.Off, DotKind.Ring) > 56); // stems and the dashed diagonal
        Assert.Equal(0, Count(MarkState.On, DotKind.Ring));
        Assert.True(Count(MarkState.On, DotKind.Ink) > Count(MarkState.Problem, DotKind.Ink)); // fail breaks the diagonal
        Assert.Equal(0, Count(MarkState.Off, DotKind.Ink)); // off is rings only
        Assert.True(Count(MarkState.Checking, DotKind.Accent) is > 0 and < 10); // a short red segment
        Assert.Equal(56, Count(MarkState.Checking, DotKind.Ink)); // stems only
        Assert.Equal(DotMark.Columns * DotMark.Rows, Count(MarkState.On, DotKind.Ink) + Count(MarkState.On, DotKind.Grid));
    }

    [Fact]
    public void ThePanelMarkSweepsOnceWhenOpened()
    {
        static int Accent(DotKind[,] cells) { var n = 0; foreach (var k in cells) if (k == DotKind.Accent) n++; return n; }
        Assert.Null(DotMark.SweepStart(TimeSpan.Zero, MarkState.Off));
        Assert.Null(DotMark.SweepStart(DotMark.SweepDuration, MarkState.On));
        Assert.Null(DotMark.SweepStart(TimeSpan.FromSeconds(30), MarkState.Checking));
        Assert.Equal(DotMark.SegmentStill, DotMark.SweepStart(DotMark.SweepDuration - TimeSpan.FromTicks(1), MarkState.Checking)!.Value, 3);
        Assert.Equal(0, Accent(DotMark.Sweep(MarkState.On, -DotMark.SegmentLength - 0.01)));
        Assert.InRange(Accent(DotMark.Sweep(MarkState.On, 0.4)), 1, 9);
        Assert.Equal(0, Accent(DotMark.Sweep(MarkState.Problem, 1.0)));
        Assert.Equal(0, Accent(DotMark.Cells(MarkState.On))); // the shared array is untouched
    }

    [Fact]
    public void TheConnectingSegmentTravelsOutAndBack()
    {
        Assert.Equal(0, DotMark.SegmentStart(0), 6);
        Assert.Equal(1 - DotMark.SegmentLength, DotMark.SegmentStart(0.5), 6);
        Assert.Equal(0, DotMark.SegmentStart(1), 6);
        var seen = new HashSet<string>();
        for (var k = 0; k <= 20; k++)
        {
            var cells = DotMark.Checking(DotMark.SegmentStart(k / 20.0));
            var accent = 0;
            var key = "";
            for (var j = 0; j < DotMark.Rows; j++)
                for (var i = 0; i < DotMark.Columns; i++)
                {
                    if (cells[i, j] == DotKind.Accent) { accent++; key += $"{i},{j};"; }
                    if (i < 2 || i > 9) Assert.Equal(DotKind.Ink, cells[i, j]); // stems stay
                }
            Assert.InRange(accent, 1, 9);
            seen.Add(key);
        }
        Assert.True(seen.Count >= 5); // it really moves
    }
}

using System.Runtime.InteropServices;

namespace Nimbus.Core;

/// <summary>
/// Why the tray animation must stand still. Any reason pauses it: the tray then shows a still frame and its timer is
/// stopped, so a locked session, a dark display, energy saver or «Animation effects» off cost no CPU at all.
/// </summary>
public sealed class MotionGate
{
    public bool SessionLocked { get; private set; }
    public bool DisplayOff { get; private set; }
    public bool EnergySaver { get; private set; }
    public bool AnimationsOff { get; private set; }

    public bool Paused => SessionLocked || DisplayOff || EnergySaver || AnimationsOff;

    /// <summary>Each setter returns true when <see cref="Paused"/> changed.</summary>
    public bool SetSessionLocked(bool value) => Change(() => SessionLocked = value);
    public bool SetDisplayOff(bool value) => Change(() => DisplayOff = value);
    public bool SetEnergySaver(bool value) => Change(() => EnergySaver = value);
    public bool SetAnimationsOff(bool value) => Change(() => AnimationsOff = value);

    private bool Change(Action set)
    {
        var before = Paused;
        set();
        return before != Paused;
    }

    public override string ToString() =>
        Paused ? string.Join(", ", new[] { (SessionLocked, "locked"), (DisplayOff, "display off"), (EnergySaver, "energy saver"), (AnimationsOff, "animations off") }.Where(r => r.Item1).Select(r => r.Item2)) : "running";
}

/// <summary>Power-setting notifications (WM_POWERBROADCAST / PBT_POWERSETTINGCHANGE) the tray listens to.</summary>
public static class PowerSignals
{
    /// <summary>GUID_CONSOLE_DISPLAY_STATE: 0 off, 1 on, 2 dimmed.</summary>
    public static readonly Guid ConsoleDisplayState = new("6FE69556-704A-47A0-8F24-C28D936FDA47");
    /// <summary>GUID_POWER_SAVING_STATUS: battery saver, 0 off, 1 on.</summary>
    public static readonly Guid PowerSavingStatus = new("E00958C0-C213-4ACE-AC77-FECCED2EEEA5");
    /// <summary>GUID_ENERGY_SAVER_STATUS (Windows 11): 0 off, 1 standard, 2 high savings.</summary>
    public static readonly Guid EnergySaverStatus = new("550E8400-E29B-41D4-A716-446655440000");

    public static readonly Guid[] All = { ConsoleDisplayState, PowerSavingStatus, EnergySaverStatus };

    /// <summary>A dimmed display still shows the tray: only «off» pauses.</summary>
    public static bool DisplayIsOff(uint value) => value == 0;

    public static bool SaverIsOn(uint value) => value != 0;

    /// <summary>Applies one notification to the gate; returns true when the pause changed.</summary>
    public static bool Apply(MotionGate gate, Guid setting, uint value)
    {
        if (setting == ConsoleDisplayState) return gate.SetDisplayOff(DisplayIsOff(value));
        if (setting == PowerSavingStatus || setting == EnergySaverStatus) return gate.SetEnergySaver(SaverIsOn(value));
        return false;
    }
}

/// <summary>
/// Which tray frame to show and how often to advance: the «Челнок» while connecting (<see cref="ConnectingClock"/>),
/// the red shimmer (3 s loop, 150 ms a frame) while on, still icons otherwise and whenever paused. Pure: the caller
/// passes the clock and runs its timer at <see cref="Interval"/>, stopping it when that is null.
/// </summary>
public sealed class TrayAnimator
{
    public static readonly TimeSpan ShimmerFrameTime = TimeSpan.FromMilliseconds(150);
    public static readonly TimeSpan ShimmerCycle = ShimmerFrameTime * TrayIcons.ShimmerFrames;

    private readonly ConnectingClock connecting = new();
    private MarkState state = MarkState.Off;
    private bool paused, shimmering;
    private TimeSpan shimmerStart;

    public TrayFrame Current { get; private set; } = TrayFrame.Still(MarkState.Off);

    public bool Paused => paused;

    /// <summary>Timer period for the current frame, or null: nothing moves, the timer must be stopped.</summary>
    public TimeSpan? Interval => paused ? null
        : connecting.Running ? ConnectingClock.FrameTime
        : shimmering ? ShimmerFrameTime
        : null;

    public TrayFrame Set(MarkState next, TimeSpan now)
    {
        state = next;
        connecting.Set(next, now, paused);
        return Compose(now);
    }

    public TrayFrame Tick(TimeSpan now)
    {
        if (paused) return Current;
        connecting.Tick(now);
        return Compose(now);
    }

    public TrayFrame SetPaused(bool value, TimeSpan now)
    {
        if (value == paused) return Current;
        paused = value;
        if (paused) connecting.Hold();
        else connecting.Resume(now);
        return Compose(now);
    }

    private TrayFrame Compose(TimeSpan now)
    {
        var frame = connecting.Current;
        var shimmer = !paused && state == MarkState.On && frame == TrayFrame.Still(MarkState.On);
        if (!shimmer)
        {
            shimmering = false;
            return Current = frame;
        }
        if (!shimmering)
        {
            shimmering = true;
            shimmerStart = now;
        }
        var elapsed = now - shimmerStart;
        if (elapsed < TimeSpan.Zero) elapsed = TimeSpan.Zero;
        return Current = new TrayFrame(MarkState.On, (int)(elapsed.Ticks / ShimmerFrameTime.Ticks % TrayIcons.ShimmerFrames));
    }
}

/// <summary>A set of preloaded icons (or any disposable) keyed by name, released together.</summary>
public sealed class IconSet<T> : IDisposable where T : class, IDisposable
{
    private readonly Dictionary<string, T> items = new();
    private bool disposed;

    public IconSet(IEnumerable<string> names, Func<string, T> load)
    {
        try
        {
            foreach (var name in names)
                if (!items.ContainsKey(name)) items[name] = load(name);
        }
        catch
        {
            Dispose();
            throw;
        }
    }

    public int Count => items.Count;

    public bool IsDisposed => disposed;

    /// <summary>A preloaded item; never loads on the fly (no per-frame loading).</summary>
    public T this[string name] => disposed ? throw new ObjectDisposedException(nameof(IconSet<T>)) : items[name];

    public bool Contains(string name) => items.ContainsKey(name);

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        foreach (var item in items.Values) item.Dispose();
        items.Clear();
    }
}

/// <summary>Picks the image of a multi-size ICO for a requested size.</summary>
public static class IcoFile
{
    /// <summary>Offset and length of the entry for <paramref name="size"/>: exact, else the next larger, else the largest.</summary>
    public static (int Offset, int Length, int Size) Pick(ReadOnlySpan<byte> ico, int size)
    {
        if (ico.Length < 6 || BitConverter.ToUInt16(ico[2..4]) != 1) throw new InvalidDataException("not an icon");
        var count = BitConverter.ToUInt16(ico[4..6]);
        (int Offset, int Length, int Size) best = default;
        for (var i = 0; i < count; i++)
        {
            var e = ico.Slice(6 + 16 * i, 16);
            var s = e[0] == 0 ? 256 : e[0];
            var entry = (BitConverter.ToInt32(e[12..16]), BitConverter.ToInt32(e[8..12]), s);
            if (best.Size == 0) best = entry;
            else if (best.Size < size ? s > best.Size : s >= size && s < best.Size) best = entry;
        }
        if (best.Size == 0 || best.Offset + best.Length > ico.Length) throw new InvalidDataException("empty icon");
        return best;
    }
}

/// <summary>An HICON made once from an ICO image and destroyed with <c>DestroyIcon</c> on dispose (Windows only).</summary>
public sealed class IconHandle : IDisposable
{
    public IntPtr Handle { get; private set; }

    /// <summary>Live handles made by this class in the process, for the leak tests.</summary>
    public static int Live => live;
    private static int live;

    private IconHandle(IntPtr handle)
    {
        Handle = handle;
        Interlocked.Increment(ref live);
    }

    /// <summary>The ICO image nearest to <paramref name="size"/>, scaled by the system to exactly that size.</summary>
    public static IconHandle FromIco(byte[] ico, int size)
    {
        var (offset, length, _) = IcoFile.Pick(ico, size);
        var handle = CreateIconFromResourceEx(ref ico[offset], (uint)length, true, 0x00030000, size, size, 0);
        if (handle == IntPtr.Zero) throw new InvalidDataException("CreateIconFromResourceEx failed: " + Marshal.GetLastWin32Error());
        return new IconHandle(handle);
    }

    public void Dispose()
    {
        if (Handle == IntPtr.Zero) return;
        DestroyIcon(Handle);
        Handle = IntPtr.Zero;
        Interlocked.Decrement(ref live);
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr CreateIconFromResourceEx(ref byte bits, uint size, bool icon, uint version, int cx, int cy, uint flags);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool DestroyIcon(IntPtr icon);
}

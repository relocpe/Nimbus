using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Notification-area glyph: the offset-N mark in four states — off (outline), checking (outline + sweeping band),
/// on (filled), problem (filled with a slot cut through the diagonal). Every frame is precomputed and cached
/// (motion spec §4.6): a state change plays 8 frames at 33 ms, the checking sweep 12 frames at 100 ms.
/// The sweep stops after 20 s of Checking while the panel is closed (the clock starts with Checking and
/// is not reset by opening the panel, sleep, or lock), and while the session is locked or the system sleeps.
/// Reduce Motion shows one still frame per state.
/// </summary>
internal sealed class TrayIcon : IDisposable
{
    private readonly NotifyIcon notifyIcon = new();
    private readonly Timer timer = new();
    private readonly Dictionary<MarkParams, Icon> cache = new();
    private readonly System.Threading.SynchronizationContext? ui = System.Threading.SynchronizationContext.Current;
    private Color ink;
    private int size;
    private MarkState state = MarkState.Off;
    private MarkParams shown = TrayMotion.Still(MarkState.Off);
    private MarkParams[]? morph;
    private int frame;
    private double sweepOrigin;
    private double? checkingStarted;
    private bool panelOpen, locked, suspended, disposed;

    public event Action? Clicked;

    public TrayIcon()
    {
        Measure();
        notifyIcon.Icon = IconFor(shown);
        notifyIcon.Text = "Nimbus — выключен";
        notifyIcon.Visible = true;
        notifyIcon.MouseUp += (_, e) =>
        {
            if (e.Button is MouseButtons.Left or MouseButtons.Right) Clicked?.Invoke();
        };
        timer.Tick += (_, _) => Tick();
        SystemEvents.SessionSwitch += OnSessionSwitch;
        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
        SystemEvents.UserPreferenceChanged += OnUserPreferenceChanged;
    }

    /// <summary>Kept for callers that only know on/off.</summary>
    public void Update(bool isRunning) => Update(isRunning ? MarkState.On : MarkState.Off, isRunning ? "включён" : "выключен");

    public void Update(MarkState next, string status, bool userAction = false)
    {
        var text = "Nimbus — " + status;
        if (text.Length > 63) text = text[..63];
        if (notifyIcon.Text != text) notifyIcon.Text = text;
        var started = SweepCap.StartOf(state, next, userAction, checkingStarted, SecondsNow());
        if (next == state)
        {
            if (started != checkingStarted)
            {
                checkingStarted = started;
                if (morph == null) Gate();
            }
            return;
        }
        checkingStarted = started;
        state = next;
        timer.Stop();
        var from = TrayMotion.LeaveSweep(shown);
        if (Theme.ReduceMotion)
        {
            morph = null;
            Show(TrayMotion.Still(next));
            return;
        }
        morph = TrayMotion.Morph(from, MarkParams.Target(next) with { Band = null });
        frame = 0;
        Show(morph[0]);
        timer.Interval = TrayMotion.MorphIntervalMs;
        timer.Start();
    }

    /// <summary>Opening the panel runs the sweep; closing it after the 20 s cap freezes the glyph at once.</summary>
    public bool PanelOpen
    {
        set
        {
            if (panelOpen == value) return;
            panelOpen = value;
            if (state == MarkState.Checking && morph == null) Gate();
        }
    }

    private void Tick()
    {
        if (morph != null)
        {
            frame++;
            if (frame < morph.Length) Show(morph[frame]);
            if (frame < morph.Length - 1) return;
            morph = null;
            timer.Stop();
            if (state == MarkState.Checking)
            {
                frame = 0;
                Gate();
            }
            return;
        }
        if (state != MarkState.Checking)
        {
            timer.Stop();
            return;
        }
        if (!SweepCap.ShouldSweep(true, panelOpen, checkingStarted, SecondsNow()))
        {
            Gate();
            return;
        }
        var step = TrayMotion.SweepIntervalMs / 1000.0;
        var elapsed = SecondsNow() - sweepOrigin;
        var index = (int)Math.Floor(elapsed / step) % TrayMotion.SweepFrames;
        if (index < 0) index += TrayMotion.SweepFrames;
        if (index == frame) return;
        frame = index;
        Show(TrayMotion.Sweep(frame));
    }

    /// <summary>Runs the checking sweep, or holds the still frame when it must not tick.</summary>
    private void Gate()
    {
        if (disposed || state != MarkState.Checking || morph != null) return;
        if (locked || suspended || Theme.ReduceMotion || !SweepCap.ShouldSweep(true, panelOpen, checkingStarted, SecondsNow()))
        {
            timer.Stop();
            Show(TrayMotion.Still(MarkState.Checking));
            return;
        }
        if (timer.Enabled) return;
        sweepOrigin = SecondsNow() - frame * (TrayMotion.SweepIntervalMs / 1000.0);
        Show(TrayMotion.Sweep(frame));
        timer.Interval = TrayMotion.SweepIntervalMs;
        timer.Start();
    }

    private void Show(MarkParams p)
    {
        shown = p;
        var icon = IconFor(p);
        if (!ReferenceEquals(notifyIcon.Icon, icon)) notifyIcon.Icon = icon;
    }

    private Icon IconFor(MarkParams p)
    {
        p = TrayMotion.Quantize(p);
        if (!cache.TryGetValue(p, out var icon))
        {
            icon = Render(size, ink, p);
            cache[p] = icon;
        }
        return icon;
    }

    private bool Measure()
    {
        var nextSize = Math.Max(16, SmallIconSize());
        var nextInk = Theme.SystemUsesLightTheme ? Color.FromArgb(0x11, 0x11, 0x11) : Color.White;
        var changed = nextSize != size || nextInk != ink;
        size = nextSize;
        ink = nextInk;
        return changed;
    }

    /// <summary>Small icon size at the primary monitor's current DPI (the process is per-monitor aware,
    /// so SystemInformation.SmallIconSize keeps the DPI the session started with).</summary>
    private static int SmallIconSize()
    {
        try
        {
            var monitor = MonitorFromPoint(default, 1 /* MONITOR_DEFAULTTOPRIMARY */);
            if (GetDpiForMonitor(monitor, 0 /* MDT_EFFECTIVE_DPI */, out var dpi, out _) == 0 && dpi > 0)
            {
                var px = GetSystemMetricsForDpi(49 /* SM_CXSMICON */, dpi);
                if (px > 0) return px;
            }
        }
        catch (Exception e) when (e is EntryPointNotFoundException or DllNotFoundException)
        {
        }
        return SystemInformation.SmallIconSize.Width;
    }

    public void RebuildForTheme() => Rebuild();

    private void Rebuild()
    {
        if (disposed || !Measure()) return;
        var stale = new List<Icon>(cache.Values);
        cache.Clear();
        Show(shown);
        foreach (var icon in stale) icon.Dispose();
    }

    private void OnUi(Action action)
    {
        if (ui == null) action();
        else ui.Post(_ => action(), null);
    }

    private void OnSessionSwitch(object? sender, SessionSwitchEventArgs e)
    {
        bool? next = e.Reason switch
        {
            SessionSwitchReason.SessionLock or SessionSwitchReason.ConsoleDisconnect or SessionSwitchReason.RemoteDisconnect => true,
            SessionSwitchReason.SessionUnlock or SessionSwitchReason.ConsoleConnect or SessionSwitchReason.RemoteConnect => false,
            _ => null,
        };
        if (next is bool value) OnUi(() => { locked = value; Gate(); });
    }

    private void OnPowerModeChanged(object? sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend) OnUi(() => { suspended = true; Gate(); });
        else if (e.Mode == PowerModes.Resume) OnUi(() => { suspended = false; Gate(); });
    }

    private void OnDisplaySettingsChanged(object? sender, EventArgs e) => OnUi(Rebuild);

    private void OnUserPreferenceChanged(object? sender, UserPreferenceChangedEventArgs e)
    {
        // DPI changes arrive as a desktop/window metrics change; Reduce Motion as accessibility/general
        OnUi(() => { Rebuild(); Gate(); });
    }

    private static Icon Render(int size, Color color, MarkParams p)
    {
        using var bitmap = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bitmap))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);
            var s = size / 16f;
            using var path = MarkPath(s);
            if (p.Outline > 0.001)
            {
                using var pen = new Pen(Color.FromArgb((int)Math.Round(Math.Clamp(p.Outline, 0, 1) * 255), color), (float)MarkGeometry.OutlineWidth * s) { LineJoin = LineJoin.Miter };
                g.DrawPath(pen, path);
            }
            using var clip = new Region(new RectangleF(0, 0, (float)Math.Clamp(p.Fill, 0, 16) * s, size));
            if (p.Band is double band)
                clip.Union(new RectangleF((float)band * s, 0, (float)MarkGeometry.BandWidth * s, size));
            if (p.Gap > 0.001)
            {
                using var slot = new GraphicsPath();
                var w = 2.2f * (float)p.Gap * s;
                slot.AddRectangle(new RectangleF(-w / 2, -1.75f * s, w, 3.5f * s));
                using var m = new Matrix();
                m.Translate(8 * s, 8 * s);
                m.Rotate((float)MarkGeometry.DiagonalDegrees);
                slot.Transform(m);
                clip.Exclude(slot);
            }
            g.Clip = clip;
            using var brush = new SolidBrush(color);
            g.FillPath(brush, path);
        }
        var handle = bitmap.GetHicon();
        try
        {
            return (Icon)Icon.FromHandle(handle).Clone();
        }
        finally
        {
            DestroyIcon(handle);
        }
    }

    private static GraphicsPath MarkPath(float s)
    {
        var pts = MarkGeometry.Points;
        var points = new PointF[pts.Length];
        for (var i = 0; i < pts.Length; i++) points[i] = new PointF((float)pts[i].X * s, (float)pts[i].Y * s);
        var path = new GraphicsPath(FillMode.Winding);
        path.AddPolygon(points);
        return path;
    }

    /// <summary>
    /// Monotonic seconds, including time spent asleep or hibernating (QueryInterruptTime).
    /// Stopwatch / QPC and QueryUnbiasedInterruptTime would pause during sleep and stretch the cap.
    /// </summary>
    private static double SecondsNow()
    {
        try
        {
            QueryInterruptTime(out var ticks);
            return ticks / 10_000_000.0;
        }
        catch (Exception e) when (e is EntryPointNotFoundException or DllNotFoundException)
        {
            return DateTime.UtcNow.Ticks / (double)TimeSpan.TicksPerSecond;
        }
    }

    [DllImport("kernel32.dll")]
    private static extern void QueryInterruptTime(out ulong time);

    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr handle);

    [DllImport("user32.dll")]
    private static extern IntPtr MonitorFromPoint(Point pt, uint flags);

    [DllImport("shcore.dll")]
    private static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint dpiX, out uint dpiY);

    [DllImport("user32.dll")]
    private static extern int GetSystemMetricsForDpi(int index, uint dpi);

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
        SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged;
        timer.Stop();
        timer.Dispose();
        notifyIcon.Visible = false;
        notifyIcon.Dispose();
        foreach (var icon in cache.Values) icon.Dispose();
        cache.Clear();
    }
}

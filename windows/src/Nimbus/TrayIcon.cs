using System;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using System.Windows.Threading;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Notification-area glyph, the r15 dot N: monochrome still icons for on, off and fail (amber only in the failed
/// diagonal), the «Челнок» alpha wave while connecting (<see cref="TrayAnimator"/>, <see cref="ConnectingClock"/>).
/// One icon set per taskbar theme (<see cref="Theme.SystemUsesLightTheme"/>) at the small-icon size is made once as
/// HICONs; frames only swap handles. A new theme or size builds the new set, shows it, then destroys the old one.
/// The timer runs only while something moves and stops when <see cref="MotionGate"/> pauses: locked session, display
/// off, energy/battery saver, or Windows «Animation effects» off.
/// </summary>
internal sealed class TrayIcon : IDisposable
{
    private readonly NotifyIcon notifyIcon = new();
    private readonly System.Threading.SynchronizationContext? ui = System.Threading.SynchronizationContext.Current;
    private readonly TrayAnimator animator = new();
    private readonly MotionGate gate = new();
    private readonly Stopwatch time = Stopwatch.StartNew();
    private readonly DispatcherTimer timer = new(DispatcherPriority.Background);
    private readonly PowerWindow power;
    private IconSet<TrayImage>? icons;
    private bool light;
    private int size;
    private bool disposed;

    /// <summary>Left click: the popover. Right click opens <see cref="Menu"/> (NotifyIcon does that itself).</summary>
    public event Action? Clicked;

    public ContextMenuStrip? Menu { set => notifyIcon.ContextMenuStrip = value; }

    public TrayIcon()
    {
        timer.Tick += (_, _) => Advance();
        LoadIcons();
        gate.SetAnimationsOff(!AnimationsEnabled());
        animator.SetPaused(gate.Paused, time.Elapsed);
        notifyIcon.Text = "Nimbus — выключен";
        Show();
        notifyIcon.Visible = true;
        notifyIcon.MouseUp += (_, e) =>
        {
            if (e.Button is not (MouseButtons.Left or MouseButtons.Right)) return;
            if (!disposed) { animator.Click(time.Elapsed); Show(); }
            if (e.Button == MouseButtons.Left) Clicked?.Invoke();
        };
        SystemEvents.UserPreferenceChanged += OnUserPreferenceChanged;
        SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
        SystemEvents.SessionSwitch += OnSessionSwitch;
        power = new PowerWindow((setting, value) => OnUi(() => { if (PowerSignals.Apply(gate, setting, value)) ApplyGate(); }));
    }

    /// <summary>Kept for callers that only know on/off.</summary>
    public void Update(bool isRunning) => Update(isRunning ? MarkState.On : MarkState.Off, isRunning ? "включён" : "выключен");

    public void Update(MarkState next, string status)
    {
        if (disposed) return;
        var text = "Nimbus — " + status;
        if (text.Length > 63) text = text[..63];
        if (notifyIcon.Text != text) notifyIcon.Text = text;
        animator.Set(next, time.Elapsed);
        Show();
    }

    public void RebuildForTheme() => OnUi(ApplyTheme);

    private void ApplyTheme()
    {
        if (disposed) return;
        if (Theme.SystemUsesLightTheme != light || SmallIconSize() != size) LoadIcons();
        Show();
    }

    /// <summary>Builds the set for the current taskbar theme and size, shows it, then frees the previous set.</summary>
    private void LoadIcons()
    {
        light = Theme.SystemUsesLightTheme;
        size = SmallIconSize();
        var wanted = size;
        var next = new IconSet<TrayImage>(TrayIcons.All(light), name => new TrayImage(IconHandle.FromIco(Payload.Read(name), wanted)));
        var old = icons;
        icons = next;
        if (old != null)
        {
            Show();
            old.Dispose();
        }
    }

    private void Advance()
    {
        if (disposed) return;
        animator.Tick(time.Elapsed);
        Show();
    }

    private void ApplyGate()
    {
        if (disposed) return;
        animator.SetPaused(gate.Paused, time.Elapsed);
        Log.Write("tray motion: " + gate);
        Show();
    }

    /// <summary>Shows the animator's frame and runs the timer only while it has a period.</summary>
    private void Show()
    {
        if (icons == null) return;
        var icon = icons[TrayIcons.ResourceName(light, animator.Current)].Icon;
        if (!ReferenceEquals(notifyIcon.Icon, icon)) notifyIcon.Icon = icon;
        if (animator.Interval is { } period)
        {
            if (timer.Interval != period) timer.Interval = period;
            if (!timer.IsEnabled) timer.Start();
        }
        else if (timer.IsEnabled) timer.Stop();
    }

    private void OnUi(Action action)
    {
        if (ui == null) action();
        else ui.Post(_ => { if (!disposed) action(); }, null);
    }

    private void OnDisplaySettingsChanged(object? sender, EventArgs e) => OnUi(ApplyTheme);

    private void OnUserPreferenceChanged(object? sender, UserPreferenceChangedEventArgs e) => OnUi(() =>
    {
        if (gate.SetAnimationsOff(!AnimationsEnabled())) ApplyGate();
        ApplyTheme();
    });

    private void OnSessionSwitch(object? sender, SessionSwitchEventArgs e)
    {
        bool? locked = e.Reason switch
        {
            SessionSwitchReason.SessionLock or SessionSwitchReason.ConsoleDisconnect or SessionSwitchReason.RemoteDisconnect => true,
            SessionSwitchReason.SessionUnlock or SessionSwitchReason.ConsoleConnect or SessionSwitchReason.RemoteConnect => false,
            _ => null,
        };
        if (locked is { } value) OnUi(() => { if (gate.SetSessionLocked(value)) ApplyGate(); });
    }

    /// <summary>SM_CXSMICON: 16 at 100 %, 20 at 125 %, 24 at 150 %, 32 at 200 %.</summary>
    private static int SmallIconSize() => Math.Max(16, SystemInformation.SmallIconSize.Width);

    /// <summary>Windows «Animation effects» (SPI_GETCLIENTAREAANIMATION), read fresh rather than from a cache.</summary>
    private static bool AnimationsEnabled()
    {
        if (Theme.ForceReduceMotion) return false;
        var on = 1;
        return !SystemParametersInfo(SpiGetClientAreaAnimation, 0, ref on, 0) || on != 0;
    }

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        timer.Stop();
        SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged;
        SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        power.Dispose();
        notifyIcon.Visible = false;
        notifyIcon.Icon = null;
        notifyIcon.Dispose();
        icons?.Dispose();
        icons = null;
    }

    private const uint SpiGetClientAreaAnimation = 0x1042;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SystemParametersInfo(uint action, uint param, ref int value, uint winIni);

    /// <summary>A WinForms icon over an HICON it does not own; the handle is destroyed with the image.</summary>
    private sealed class TrayImage : IDisposable
    {
        private readonly IconHandle handle;
        public Icon Icon { get; }

        public TrayImage(IconHandle handle)
        {
            this.handle = handle;
            Icon = Icon.FromHandle(handle.Handle);
        }

        public void Dispose()
        {
            Icon.Dispose(); // FromHandle: does not destroy the handle
            handle.Dispose();
        }
    }

    /// <summary>
    /// Hidden window that receives the power-setting notifications (display state, battery saver, energy saver).
    /// Windows sends the current value right after registration, so the gate starts right.
    /// </summary>
    private sealed class PowerWindow : NativeWindow, IDisposable
    {
        private readonly Action<Guid, uint> changed;
        private readonly IntPtr[] registrations;

        public PowerWindow(Action<Guid, uint> changed)
        {
            this.changed = changed;
            CreateHandle(new CreateParams { Caption = "Nimbus power" });
            registrations = new IntPtr[PowerSignals.All.Length];
            for (var i = 0; i < registrations.Length; i++)
            {
                var guid = PowerSignals.All[i];
                registrations[i] = RegisterPowerSettingNotification(Handle, ref guid, 0); // zero on systems without the setting
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WmPowerBroadcast && (long)m.WParam == PbtPowerSettingChange && m.LParam != IntPtr.Zero)
            {
                var setting = Marshal.PtrToStructure<Guid>(m.LParam);
                var length = Marshal.ReadInt32(m.LParam, 16);
                if (length >= 4) changed(setting, (uint)Marshal.ReadInt32(m.LParam, 20));
                m.Result = (IntPtr)1;
                return;
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            foreach (var r in registrations)
                if (r != IntPtr.Zero) UnregisterPowerSettingNotification(r);
            DestroyHandle();
        }

        private const int WmPowerBroadcast = 0x0218;
        private const int PbtPowerSettingChange = 0x8013;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr RegisterPowerSettingNotification(IntPtr recipient, ref Guid setting, int flags);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterPowerSettingNotification(IntPtr handle);
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Windows.Forms;
using System.Windows.Threading;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Notification-area glyph: the solid N (on, off, fail) and, while connecting, the «Челнок» loop
/// (16 frames, 75 ms, at most 20 s, then the still connecting frame; timing in <see cref="ConnectingClock"/>).
/// White icons on a dark taskbar, black on a light one (<see cref="Theme.SystemUsesLightTheme"/>).
/// Every icon of both sets is loaded once from the embedded multi-size ICO resources; frames only swap references.
/// </summary>
internal sealed class TrayIcon : IDisposable
{
    private readonly NotifyIcon notifyIcon = new();
    private readonly Dictionary<string, Icon> cache = new();
    private readonly System.Threading.SynchronizationContext? ui = System.Threading.SynchronizationContext.Current;
    private readonly ConnectingClock clock = new();
    private readonly Stopwatch time = Stopwatch.StartNew();
    private readonly DispatcherTimer timer = new(DispatcherPriority.Background) { Interval = ConnectingClock.FrameTime };
    private MarkState state = MarkState.Off;
    private bool light;
    private bool disposed;

    public event Action? Clicked;

    public TrayIcon()
    {
        light = Theme.SystemUsesLightTheme;
        foreach (var themeLight in new[] { false, true })
        {
            foreach (var s in Enum.GetValues<MarkState>())
                IconFor(TrayIcons.ResourceName(themeLight, s));
            for (var k = 0; k < TrayIcons.ConnectingFrames; k++)
                IconFor(TrayIcons.FrameName(themeLight, k));
        }
        timer.Tick += (_, _) => Advance();
        notifyIcon.Icon = IconFor(TrayIcons.ResourceName(light, clock.Current));
        notifyIcon.Text = "Nimbus — выключен";
        notifyIcon.Visible = true;
        notifyIcon.MouseUp += (_, e) =>
        {
            if (e.Button is MouseButtons.Left or MouseButtons.Right) Clicked?.Invoke();
        };
        SystemEvents.UserPreferenceChanged += OnUserPreferenceChanged;
        SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
    }

    /// <summary>Kept for callers that only know on/off.</summary>
    public void Update(bool isRunning) => Update(isRunning ? MarkState.On : MarkState.Off, isRunning ? "включён" : "выключен");

    public void Update(MarkState next, string status)
    {
        if (disposed) return;
        var text = "Nimbus — " + status;
        if (text.Length > 63) text = text[..63];
        if (notifyIcon.Text != text) notifyIcon.Text = text;
        light = Theme.SystemUsesLightTheme;
        if (next != state || !clock.Running)
        {
            state = next;
            clock.Set(next, time.Elapsed, Theme.ReduceMotion);
        }
        Show();
    }

    public void RebuildForTheme() => OnUi(ApplyTheme);

    private void ApplyTheme()
    {
        if (disposed) return;
        light = Theme.SystemUsesLightTheme;
        Show();
    }

    private void Advance()
    {
        if (disposed) return;
        clock.Tick(time.Elapsed);
        Show();
    }

    /// <summary>Shows the clock's frame and runs the 75 ms timer only while the loop is playing.</summary>
    private void Show()
    {
        var icon = IconFor(TrayIcons.ResourceName(light, clock.Current));
        if (!ReferenceEquals(notifyIcon.Icon, icon)) notifyIcon.Icon = icon;
        if (clock.Running && !timer.IsEnabled) timer.Start();
        else if (!clock.Running && timer.IsEnabled) timer.Stop();
    }

    private Icon IconFor(string name)
    {
        if (!cache.TryGetValue(name, out var icon))
        {
            using var stream = new MemoryStream(Payload.Read(name));
            using var loaded = new Icon(stream);
            icon = (Icon)loaded.Clone();
            cache[name] = icon;
        }
        return icon;
    }

    private void OnUi(Action action)
    {
        if (ui == null) action();
        else ui.Post(_ => { if (!disposed) action(); }, null);
    }

    private void OnDisplaySettingsChanged(object? sender, EventArgs e) => OnUi(Show);

    private void OnUserPreferenceChanged(object? sender, UserPreferenceChangedEventArgs e) => OnUi(ApplyTheme);

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        timer.Stop();
        SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged;
        SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
        notifyIcon.Visible = false;
        notifyIcon.Dispose();
        foreach (var icon in cache.Values) icon.Dispose();
        cache.Clear();
    }
}

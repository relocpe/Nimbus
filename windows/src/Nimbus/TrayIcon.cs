using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Notification-area glyph: the solid N in three still frames (on, off, fail; connecting shows on).
/// White icons on a dark taskbar, black on a light one (<see cref="Theme.SystemUsesLightTheme"/>).
/// Icons are loaded once from the embedded multi-size ICO resources and cached.
/// </summary>
internal sealed class TrayIcon : IDisposable
{
    private readonly NotifyIcon notifyIcon = new();
    private readonly Dictionary<string, Icon> cache = new();
    private readonly System.Threading.SynchronizationContext? ui = System.Threading.SynchronizationContext.Current;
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
                IconFor(themeLight, s);
        }
        notifyIcon.Icon = IconFor(light, state);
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
        var text = "Nimbus — " + status;
        if (text.Length > 63) text = text[..63];
        if (notifyIcon.Text != text) notifyIcon.Text = text;
        var nextLight = Theme.SystemUsesLightTheme;
        if (next == state && nextLight == light) return;
        state = next;
        light = nextLight;
        Show();
    }

    public void RebuildForTheme() => OnUi(ApplyTheme);

    private void ApplyTheme()
    {
        if (disposed) return;
        light = Theme.SystemUsesLightTheme;
        Show();
    }

    private void Show()
    {
        var icon = IconFor(light, state);
        if (!ReferenceEquals(notifyIcon.Icon, icon)) notifyIcon.Icon = icon;
    }

    private Icon IconFor(bool systemUsesLightTheme, MarkState s)
    {
        var name = TrayIcons.ResourceName(systemUsesLightTheme, s);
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
        SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged;
        SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
        notifyIcon.Visible = false;
        notifyIcon.Dispose();
        foreach (var icon in cache.Values) icon.Dispose();
        cache.Clear();
    }
}

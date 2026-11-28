using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Nimbus.Core;

namespace Nimbus;

/// <summary>The main taskbar (it holds the notification area): side, rectangle and auto-hide, from the shell.</summary>
internal readonly record struct TaskbarInfo(ScreenEdge Edge, Rectangle Bounds, bool AutoHide)
{
    public int Thickness => Edge is ScreenEdge.Left or ScreenEdge.Right ? Bounds.Width : Bounds.Height;

    /// <summary>The screen the tray lives on; null if the shell answered nothing usable.</summary>
    public static TaskbarInfo? Query()
    {
        try
        {
            var hwnd = FindWindow("Shell_TrayWnd", null);
            if (hwnd == IntPtr.Zero) return null;
            var data = new AppBarData { cbSize = Marshal.SizeOf<AppBarData>(), hWnd = hwnd };
            var state = (long)SHAppBarMessage(AbmGetState, ref data);
            data = new AppBarData { cbSize = Marshal.SizeOf<AppBarData>(), hWnd = hwnd };
            if (SHAppBarMessage(AbmGetTaskbarPos, ref data) == IntPtr.Zero) return null;
            var rc = Rectangle.FromLTRB(data.rc.Left, data.rc.Top, data.rc.Right, data.rc.Bottom);
            if (rc.Width <= 0 || rc.Height <= 0 || data.uEdge > 3) return null;
            return new TaskbarInfo((ScreenEdge)data.uEdge, rc, (state & AbsAutoHide) != 0);
        }
        catch (Exception e) when (e is DllNotFoundException or EntryPointNotFoundException)
        {
            return null;
        }
    }

    /// <summary>The screen holding the taskbar; the cursor's screen when the shell gave no rectangle.</summary>
    public static Screen ScreenOf(TaskbarInfo? bar) =>
        bar is { } b ? Screen.FromRectangle(b.Bounds) : Screen.FromPoint(Control.MousePosition);

    private const uint AbmGetState = 0x4;
    private const uint AbmGetTaskbarPos = 0x5;
    private const long AbsAutoHide = 0x1;

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct AppBarData
    {
        public int cbSize;
        public IntPtr hWnd;
        public uint uCallbackMessage;
        public uint uEdge;
        public Rect rc;
        public IntPtr lParam;
    }

    [DllImport("shell32.dll")]
    private static extern IntPtr SHAppBarMessage(uint message, ref AppBarData data);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string className, string? windowName);
}

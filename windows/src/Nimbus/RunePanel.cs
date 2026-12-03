using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Threading;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Runs nimbus-panel.exe (embedded, extracted next to the engine) and keeps it fed: the main page is drawn there,
/// with Rune, in a no-activate tool window next to the tray. Everything it shows comes from HudModel through
/// <see cref="PanelBridge"/>; presses come back as <see cref="ActionInvoked"/>. Without the helper (or with
/// NIMBUS_NATIVE_PANEL=1, or after two crashes) <see cref="Available"/> is false and the WPF panel does everything.
/// </summary>
internal sealed class RunePanel : IDisposable
{
    /// <summary>Gzipped by build.ps1: the lite exe doesn't compress its resources, and the panel shrinks to under half.</summary>
    public const string Resource = "panel/nimbus-panel.exe.gz";
    public const double Margin = 18;
    public const double WindowWidth = 300 + 2 * Margin;
    public const double WindowHeight = 520 + 2 * Margin;
    private const double DefaultTaskbarThickness = 48;

    private readonly Dispatcher dispatcher;
    private Process? process;
    private StreamWriter? input;
    private string lastState = "";
    private int crashes;
    private DateTime hiddenAt = DateTime.MinValue;

    public event Action<string, string?>? ActionInvoked;
    public event Action? Shown;

    public RunePanel(Dispatcher dispatcher)
    {
        this.dispatcher = dispatcher;
        Available = Environment.GetEnvironmentVariable("NIMBUS_NATIVE_PANEL") != "1"
            && typeof(RunePanel).Assembly.GetManifestResourceInfo(Resource) != null;
    }

    public bool Available { get; private set; }
    public bool IsVisible { get; private set; }

    /// <summary>The tray click that took focus away has already closed the panel; it shouldn't reopen it.</summary>
    public bool RecentlyHidden => (DateTime.UtcNow - hiddenAt).TotalMilliseconds < 350;

    private bool EnsureRunning()
    {
        if (!Available) return false;
        if (process is { HasExited: false }) return true;
        try
        {
            var info = new ProcessStartInfo(Extract())
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                StandardOutputEncoding = new UTF8Encoding(false),
                StandardInputEncoding = new UTF8Encoding(false),
            };
            var p = new Process { StartInfo = info, EnableRaisingEvents = true };
            p.OutputDataReceived += (_, e) =>
            {
                if (e.Data is { Length: > 0 } line) dispatcher.BeginInvoke(() => Receive(line));
            };
            p.Exited += (_, _) => dispatcher.BeginInvoke(() => Exited(p));
            p.Start();
            p.BeginOutputReadLine();
            process = p;
            input = p.StandardInput;
            input.AutoFlush = true;
            lastState = "";
            return true;
        }
        catch (Exception ex)
        {
            Log.Write("nimbus-panel did not start: " + ex.Message);
            Available = false;
            return false;
        }
    }

    /// <summary>Unpacks the helper next to the engine once per build (a hash file says which build is there).</summary>
    private static string Extract()
    {
        var dir = Path.Combine(Paths.Base, "panel");
        Directory.CreateDirectory(dir);
        var exe = Path.Combine(dir, "nimbus-panel.exe");
        var stamp = Path.Combine(dir, "nimbus-panel.sha256");
        var packed = Payload.Read(Resource);
        var hash = Convert.ToHexString(SHA256.HashData(packed));
        if (File.Exists(exe) && File.Exists(stamp) && File.ReadAllText(stamp).Trim() == hash) return exe;
        var tmp = exe + ".new";
        using (var source = new GZipStream(new MemoryStream(packed), CompressionMode.Decompress))
        using (var target = File.Create(tmp))
        {
            source.CopyTo(target);
        }
        File.Move(tmp, exe, true);
        File.WriteAllText(stamp, hash);
        return exe;
    }

    private void Exited(Process p)
    {
        if (!ReferenceEquals(p, process)) return;
        var code = p.ExitCode;
        process = null;
        input = null;
        IsVisible = false;
        if (code != 0)
        {
            crashes++;
            Log.Write($"nimbus-panel exited ({code}), {crashes} time(s)");
            if (crashes >= 2) Available = false;
        }
    }

    private void Write(string line)
    {
        try { input?.WriteLine(line); }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException) { Log.Write("nimbus-panel pipe: " + ex.Message); }
    }

    private void Receive(string line)
    {
        switch (PanelBridge.Parse(line))
        {
            case PanelBridge.Shown:
                Shown?.Invoke();
                break;
            case PanelBridge.Hidden:
                if (!IsVisible) break;
                IsVisible = false;
                hiddenAt = DateTime.UtcNow;
                break;
            case PanelBridge.Action a:
                ActionInvoked?.Invoke(a.Id, a.Value);
                break;
        }
    }

    public void Update(PanelBridge.State state)
    {
        if (!EnsureRunning()) return;
        var line = PanelBridge.Line(state);
        if (line == lastState) return;
        lastState = line;
        Write(line);
    }

    /// <summary>Opens the panel in the tray corner, as HudWindow.Reposition places the WPF one.</summary>
    public bool Show()
    {
        if (!EnsureRunning() || process == null) return false;
        var bar = TaskbarInfo.Query();
        var screen = TaskbarInfo.ScreenOf(bar);
        var scale = GetDpiForSystem() / 96.0;
        var (edge, work) = PanelPlacement.Resolve(
            Px(screen.Bounds), Px(screen.WorkingArea), bar?.Edge, bar?.AutoHide ?? false, bar?.Thickness ?? 0,
            (int)Math.Round(DefaultTaskbarThickness * scale));
        var height = Math.Min(WindowHeight, work.Height / scale + 2 * Margin - 24);
        var (x, y, align) = PanelBridge.Place(edge, work.Left / scale, work.Top / scale, work.Right / scale, work.Bottom / scale,
            WindowWidth, height, Margin);
        // the panel takes the keyboard when it opens; Windows lets it only with our say-so
        AllowSetForegroundWindow(process.Id);
        Write(PanelBridge.Show(x, y, WindowWidth, height, align));
        IsVisible = true;
        return true;
    }

    public void Hide()
    {
        if (!IsVisible) return;
        Write(PanelBridge.Hide);
        IsVisible = false;
        hiddenAt = DateTime.UtcNow;
    }

    public void Dispose()
    {
        Write(PanelBridge.Quit);
        try { input?.Close(); } catch (IOException) { }
    }

    private static PixelRect Px(System.Drawing.Rectangle r) => new(r.Left, r.Top, r.Right, r.Bottom);

    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int processId);

    [DllImport("user32.dll")]
    private static extern uint GetDpiForSystem();
}

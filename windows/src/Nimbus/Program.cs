using System;
using Nimbus.Core;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;

namespace Nimbus;

internal static class Program
{
    private const string MutexName = @"Local\Nimbus.Windows.Gui";
    private const string ShowEventName = @"Local\Nimbus.Windows.Show";
    private const int AsfwAny = -1;

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int processId);

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length >= 2 && args[0] == "--engine-host")
        {
            return EngineHost.Run(args[1]);
        }
        if (args.Length >= 2 && args[0] == "--self-test")
        {
            return SelfTest.Run(args[1]);
        }
        if (args.Length >= 2 && args[0] == "--probe-network")
        {
            return SelfTest.ProbeNetwork(args[1]);
        }
        if (args.Length >= 2 && args[0] == "--motion-bench")
        {
            return MotionBench.Run(args[1]);
        }
        if (args.Length >= 2 && args[0] == "--dns-watch" && int.TryParse(args[1], out var watchPid))
        {
            return DnsService.RunWatchdog(watchPid);
        }
        if (args.Length >= 3 && args[0] == "--update-watch")
        {
            return Updater.Watch(args[1], int.TryParse(args[2], out var pid) ? pid : 0);
        }
        if (args.Length >= 2 && args[0] == "--render-screens")
        {
            var errorFile = Path.Combine(args[1], "render-error.txt");
            AppDomain.CurrentDomain.UnhandledException += (_, e) =>
            {
                Directory.CreateDirectory(args[1]);
                File.WriteAllText(errorFile, e.ExceptionObject.ToString());
            };
            try
            {
                return Screens.Render(args[1]);
            }
            catch (Exception ex)
            {
                // a GUI exe has no console; CI prints this file
                Directory.CreateDirectory(args[1]);
                File.WriteAllText(Path.Combine(args[1], "render-error.txt"), ex.ToString());
                return 3;
            }
        }

        using var mutex = new Mutex(false, MutexName);
        var owns = false;
        try
        {
            owns = mutex.WaitOne(args.Contains("--updated") ? TimeSpan.FromSeconds(15) : TimeSpan.Zero);
        }
        catch (AbandonedMutexException)
        {
            owns = true;
        }
        using var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, ShowEventName);
        if (!owns)
        {
            // The second instance is the one the user just started, so it may hand the foreground right on:
            // without it the running instance's Activate() is refused, the panel opens unfocused and never gets Deactivated.
            AllowSetForegroundWindow(AsfwAny);
            showEvent.Set();
            return 0;
        }

        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        Motion.UseDisplayRate();
        // 1.7.x stored a panel theme («raycast», «minimal-glow»); «Сигнал» follows the system instead
        LegacyPanelTheme.Remove(Paths.PanelTheme);
        Theme.Apply(app.Resources, Theme.AppsUseLightTheme);
        var controller = new AppController();
        app.DispatcherUnhandledException += (_, e) =>
        {
            Log.Write("unhandled: " + e.Exception);
            e.Handled = true;
        };
        app.Startup += (_, _) =>
        {
            try
            {
                controller.Start(showOnLaunch: !args.Contains("--autostart"));
            }
            catch (Exception ex)
            {
                Log.Write("startup: " + ex);
                MessageBox.Show(ex.Message, "Nimbus", MessageBoxButton.OK, MessageBoxImage.Error);
                app.Shutdown(1);
                return;
            }
            var listener = new Thread(() =>
            {
                while (showEvent.WaitOne())
                {
                    app.Dispatcher.BeginInvoke(controller.ShowFromSecondInstance);
                }
            }) { IsBackground = true, Name = "show-listener" };
            listener.Start();
        };
        app.Exit += (_, _) => controller.Shutdown();
        // whatever happens to the process, the adapter gets its own DNS back
        AppDomain.CurrentDomain.ProcessExit += (_, _) => { try { DnsService.Restore(); } catch { } };
        var code = app.Run();
        mutex.ReleaseMutex();
        return code;
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Windows counterpart of install.sh / run.sh / stop.sh: winws.exe + WinDivert instead of utunws + pf.
/// winws runs under a small detached "engine host" (Nimbus.exe --engine-host) that pipes its output into
/// engine.log, so the engine keeps running after the window app quits, like the Mac LaunchDaemon.
/// </summary>
internal static class Engine
{
    private const string ProcessName = "winws2";

    public static bool IsRunning
    {
        get
        {
            var processes = Process.GetProcessesByName(ProcessName);
            foreach (var p in processes) p.Dispose();
            return processes.Length > 0;
        }
    }

    /// <summary>Interface plan the running engine was started with; empty when unknown.</summary>
    public static string RunningPlan => State.Read(Paths.EnginePlanFile);

    public static void Stop()
    {
        foreach (var process in Process.GetProcessesByName(ProcessName))
        {
            try
            {
                process.Kill(true);
                process.WaitForExit(3000);
            }
            catch (Exception ex)
            {
                Log.Write("stop: " + ex.Message);
            }
            finally
            {
                process.Dispose();
            }
        }
    }

    /// <summary>Starts winws with the given strategy; throws with the engine log tail when it does not stay up.</summary>
    public static void Start(string strategyId, string ipsetMode, bool prepare = true, string? gameFilterMode = null, string? youtubeWsMode = null, NetworkSnapshot? network = null)
    {
        if (!StrategyCatalog.IsValidId(strategyId)) strategyId = StrategyCatalog.DefaultId;
        var gameFilter = GameFilterModes.Normalize(gameFilterMode);
        var youtubeWs = YoutubeWsModes.Normalize(youtubeWsMode);
        Stop();
        if (prepare) PrepareFiles();
        CopyLists();
        var presetIpsets = CopyGamePresets();

        string template;
        try
        {
            template = Payload.ReadText($"payload/strategies/{strategyId}.conf.in");
        }
        catch (FileNotFoundException)
        {
            strategyId = StrategyCatalog.DefaultId;
            template = Payload.ReadText($"payload/strategies/{strategyId}.conf.in");
        }

        var ipset = EngineArguments.IpsetPath(ipsetMode, Paths.Base, Paths.RuntimeLists);
        var snapshot = network ?? Tunnels.Capture();
        Tunnels.WriteLeaveAloneFile(snapshot.Endpoints);
        Directory.CreateDirectory(Paths.LuaDir);
        Payload.Extract("payload/lua/", Paths.LuaDir);
        var args = EngineArguments.Build(template, Paths.Base, Paths.RuntimeLists, Paths.LuaDir, ipset, gameFilterMode: gameFilter,
            youtubeWsMode: youtubeWs, wfIface: snapshot.Plan.PinnedIfIndex, leaveAlone: true, gamePresetIpsets: presetIpsets);
        File.WriteAllLines(Paths.EngineArgs, args, new UTF8Encoding(false));
        State.Write(Paths.EnginePlanFile, snapshot.Plan.Signature);
        if (snapshot.Plan.TunnelIndexes.Count > 0)
        {
            Log.Append(Paths.EngineLog, $"VPN-адаптер «{snapshot.Plan.TunnelName}» не трогаем" +
                (snapshot.Plan.PinnedIfIndex is { } pinned ? $", движок привязан к интерфейсу {pinned}" : "") +
                (snapshot.Endpoints.Count > 0 ? $", исключено адресов: {snapshot.Endpoints.Count}" : ""));
        }

        Log.TrimIfLarge(Paths.EngineLog);
        Log.Append(Paths.EngineLog, $"— запуск: {strategyId}, пресет {IpsetModes.Normalize(ipsetMode)}, игровой фильтр {GameFilterModes.Title(gameFilter)}, YouTube WS {YoutubeWsModes.Title(youtubeWs)} —");

        var host = new ProcessStartInfo(Paths.ExecutablePath)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = Paths.Base,
        };
        host.ArgumentList.Add("--engine-host");
        host.ArgumentList.Add(Paths.EngineArgs);
        Process.Start(host)?.Dispose();

        var started = false;
        for (var i = 0; i < 50 && !started; i++)
        {
            Thread.Sleep(100);
            started = IsRunning;
        }
        if (started)
        {
            // winws exits right away on bad arguments or when WinDivert cannot be opened
            Thread.Sleep(1200);
            started = IsRunning;
        }
        if (!started)
        {
            throw new InvalidOperationException("winws2 не запустился.\n\n" + Log.Tail(Paths.EngineLog, 12));
        }
    }

    public static void PrepareFiles()
    {
        if (!Payload.HasEngine)
        {
            throw new InvalidOperationException("В этой сборке нет winws2.exe. Скачайте Nimbus-Windows-x64.exe из релизов.");
        }
        Directory.CreateDirectory(Paths.Base);
        foreach (var prefix in new[] { "engine/", "payload/bin/" })
        {
            try
            {
                Payload.Extract(prefix, Paths.BinDir);
            }
            catch (IOException ex)
            {
                // WinDivert64.sys can be held open by an already loaded driver; the existing copy keeps working
                Log.Write("extract " + prefix + ": " + ex.Message);
                if (!File.Exists(Paths.Winws)) throw;
            }
        }
        foreach (var name in new[] { "ipset-none.txt", "ipset-any.txt" })
        {
            File.WriteAllBytes(Path.Combine(Paths.Base, name), Payload.Read("payload/" + name));
        }
        EnableTcpTimestamps();
    }

    /// <summary>list-nimbus.txt ships inside the app and is rewritten on every start, so upgrades never miss it.</summary>
    public static void WriteNimbusHostlist()
    {
        Directory.CreateDirectory(Paths.RuntimeLists);
        File.WriteAllBytes(Path.Combine(Paths.RuntimeLists, EngineArguments.NimbusHostlist), Payload.Read("payload/default-lists/" + EngineArguments.NimbusHostlist));
    }

    private static void CopyLists()
    {
        Directory.CreateDirectory(Paths.RuntimeLists);
        WriteNimbusHostlist();
        foreach (var name in ListCatalog.Names)
        {
            var source = Path.Combine(Paths.UserLists, name);
            var info = new FileInfo(source);
            if (!info.Exists && EngineArguments.BuiltInIpsets.Contains(name))
            {
                // an older install that has not got the file yet: the one shipped inside the app
                File.WriteAllBytes(source, Payload.Read("payload/default-lists/" + name));
                info.Refresh();
            }
            if (!info.Exists || info.Attributes.HasFlag(FileAttributes.ReparsePoint))
            {
                throw new InvalidOperationException("Список не найден: " + source);
            }
            File.Copy(source, Path.Combine(Paths.RuntimeLists, name), true);
        }
    }

    public static IReadOnlyList<GamePreset> GameCatalog() => GamePresets.Parse(Payload.ReadText("payload/games/games.tsv"));

    /// <summary>Writes the built-in preset ipsets next to the other runtime lists; returns the ones the user turned on.</summary>
    private static IReadOnlyList<string> CopyGamePresets()
    {
        foreach (var name in Payload.Names("payload/games/").Where(n => n.EndsWith(".txt", StringComparison.Ordinal)))
        {
            var file = Path.Combine(Paths.RuntimeLists, name["payload/games/".Length..]);
            File.WriteAllBytes(file, Payload.Read(name));
        }
        return GamePresets.IpsetFiles(GameCatalog(), GamePresets.ParseSelection(State.Read(Paths.GamePresets)));
    }

    /// <summary>Strategies use --dpi-desync-fooling=ts, which needs TCP timestamps (off by default on Windows).</summary>
    internal static void EnableTcpTimestamps()
    {
        try
        {
            var psi = new ProcessStartInfo("netsh")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            foreach (var a in "interface tcp set global timestamps=enabled".Split(' ')) psi.ArgumentList.Add(a);
            using var p = Process.Start(psi);
            p?.WaitForExit(5000);
        }
        catch (Exception ex)
        {
            Log.Write("netsh timestamps: " + ex.Message);
        }
    }
}

internal static class EngineHost
{
    // winws2 is a Cygwin build; now and then Windows kills it at start with STATUS_DLL_INIT_FAILED
    // (0xC0000142) before it reads an argument. Starting it again works.
    internal const int DllInitFailed = unchecked((int)0xC0000142);

    public static int Run(string argsFile)
    {
        try
        {
            for (var attempt = 1; ; attempt++)
            {
                var started = DateTime.UtcNow;
                var code = RunOnce(argsFile);
                if (code != DllInitFailed || attempt >= 3 || DateTime.UtcNow - started > TimeSpan.FromSeconds(5)) return code;
                Thread.Sleep(300);
            }
        }
        catch (Exception ex)
        {
            Log.Append(Paths.EngineLog, "engine host: " + ex.Message);
            return 1;
        }
    }

    private static int RunOnce(string argsFile)
    {
        var psi = new ProcessStartInfo(Paths.Winws)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            WorkingDirectory = Paths.BinDir,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var arg in File.ReadAllLines(argsFile).Where(l => l.Length > 0)) psi.ArgumentList.Add(arg);
        using var process = Process.Start(psi) ?? throw new InvalidOperationException("winws2.exe не запустился");
        process.OutputDataReceived += (_, e) => { if (e.Data != null) Log.Append(Paths.EngineLog, e.Data); };
        process.ErrorDataReceived += (_, e) => { if (e.Data != null) Log.Append(Paths.EngineLog, e.Data); };
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();
        process.WaitForExit();
        Log.Append(Paths.EngineLog, $"winws2 завершился, код {process.ExitCode}");
        return process.ExitCode;
    }
}

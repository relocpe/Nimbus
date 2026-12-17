using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Nimbus.Core;

namespace Nimbus;

internal sealed record ReleaseInfo(string Tag, string DownloadUrl, string? Digest);

/// <summary>Same flow as the Mac updater: newest release of relocpe/Nimbus, its Windows asset, sha256 digest check, swap, relaunch.</summary>
internal static class Updater
{
#if NIMBUS_LITE
    public const string AssetName = "Nimbus-Windows-x64-lite.exe";
#else
    public const string AssetName = "Nimbus-Windows-x64.exe";
#endif
    private const string ReleasesUrl = "https://api.github.com/repos/relocpe/Nimbus/releases";
    public const string RepoUrl = "https://github.com/relocpe/Nimbus";

    public static string CurrentVersion
    {
        get
        {
            // InformationalVersion keeps the pre-release part ("1.6.0-beta.1"), AssemblyVersion does not
            var assembly = typeof(Updater).Assembly;
            var info = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            if (!string.IsNullOrWhiteSpace(info))
            {
                var plus = info.IndexOf('+');
                return plus >= 0 ? info[..plus] : info;
            }
            var v = assembly.GetName().Version;
            return v == null ? "—" : $"{v.Major}.{v.Minor}.{v.Build}";
        }
    }

    private static HttpClient Client()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Nimbus");
        client.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
        return client;
    }

    /// <summary>Returns the newer release, null when up to date; throws when the check itself failed.</summary>
    public static async Task<ReleaseInfo?> CheckAsync()
    {
        using var client = Client();
        // pre-releases count too: 1.5.0 gets 1.6.0-beta.1, and the beta later gets 1.6.0
        var json = await client.GetStringAsync($"{ReleasesUrl}?per_page=10&t={DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}");
        var pick = ReleaseFeed.PickUpdate(json, AssetName, CurrentVersion);
        return pick == null ? null : new ReleaseInfo(pick.Tag, pick.DownloadUrl, pick.Digest);
    }

    /// <summary>Downloads and verifies the new exe, swaps it in place and starts it. The caller exits afterwards.</summary>
    public static async Task InstallAsync(ReleaseInfo release)
    {
        var exe = Paths.ExecutablePath;
        var download = Path.Combine(Path.GetTempPath(), $"Nimbus-{Guid.NewGuid():N}.exe");
        try
        {
            using (var client = Client())
            {
                client.Timeout = TimeSpan.FromMinutes(3);
                using var response = await client.GetAsync(release.DownloadUrl, HttpCompletionOption.ResponseHeadersRead);
                response.EnsureSuccessStatusCode();
                await using var file = File.Create(download);
                await response.Content.CopyToAsync(file);
            }
            Verify(download, release);

            var old = exe + ".old";
            var bad = exe + ".bad";
            if (File.Exists(bad)) File.Delete(bad);
            if (File.Exists(old)) File.Delete(old);
            File.Move(exe, old); // a running exe can be renamed, not overwritten
            try
            {
                File.Copy(download, exe, false);
            }
            catch
            {
                File.Move(old, exe, true);
                throw;
            }
            State.Write(Paths.UpdatePending, release.Tag);
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe)! };
            psi.ArgumentList.Add("--updated");
            using var started = Process.Start(psi);
            // the old version, run from a copy, watches the new one and puts itself back if it never confirms
            var watcher = Path.Combine(Path.GetTempPath(), $"Nimbus-rollback-{Guid.NewGuid():N}.exe");
            File.Copy(old, watcher, true);
            var watch = new ProcessStartInfo(watcher) { UseShellExecute = false, WorkingDirectory = Path.GetTempPath() };
            watch.ArgumentList.Add("--update-watch");
            watch.ArgumentList.Add(exe);
            watch.ArgumentList.Add((started?.Id ?? 0).ToString(System.Globalization.CultureInfo.InvariantCulture));
            Process.Start(watch)?.Dispose();
        }
        finally
        {
            try { File.Delete(download); } catch { }
        }
    }

    private static void Verify(string file, ReleaseInfo release)
    {
        string actual;
        using (var stream = File.OpenRead(file)) actual = Convert.ToHexString(SHA256.HashData(stream));
        if (UpdateIntegrity.Check(release.Digest, actual) is { } refusal) throw new InvalidOperationException(refusal);
        var info = FileVersionInfo.GetVersionInfo(file);
        var version = $"{info.FileMajorPart}.{info.FileMinorPart}.{info.FileBuildPart}";
        var product = info.ProductVersion ?? "";
        if (info.ProductName != "Nimbus" || version != Versioning.Bundled(release.Tag) || Versioning.Compare(product, release.Tag) != 0)
        {
            throw new InvalidOperationException("Файл релиза содержит неподходящую версию приложения");
        }
    }

    /// <summary>Old binaries go only once this version has confirmed it runs (an update in flight keeps .old for the rollback).</summary>
    public static void CleanupOldBinary()
    {
        if (File.Exists(Paths.UpdatePending)) return;
        foreach (var file in new[] { Paths.ExecutablePath + ".old", Paths.ExecutablePath + ".bad" })
        {
            try { if (File.Exists(file)) File.Delete(file); }
            catch { /* still locked by the previous process; next start will retry */ }
        }
        try
        {
            foreach (var file in Directory.GetFiles(Path.GetTempPath(), "Nimbus-rollback-*.exe")) { try { File.Delete(file); } catch { } }
        }
        catch { }
    }

    /// <summary>The new version is up: the watcher stops, the old binary can go.</summary>
    public static void ConfirmUpdate()
    {
        if (!File.Exists(Paths.UpdatePending)) return;
        try { File.Delete(Paths.UpdatePending); } catch { }
        Log.Write("update: new version confirmed");
        CleanupOldBinary();
    }

    /// <summary>
    /// --update-watch: runs from a temp copy of the old exe. If the new one exits or never confirms in time,
    /// it is stopped and the old exe goes back in place and starts.
    /// </summary>
    public static int Watch(string exe, int pid)
    {
        var started = DateTime.UtcNow;
        while (true)
        {
            Thread.Sleep(1000);
            var alive = false;
            try { using var p = Process.GetProcessById(pid); alive = !p.HasExited; } catch { }
            switch (UpdateRollback.Decide(File.Exists(Paths.UpdatePending), alive, DateTime.UtcNow - started))
            {
                case UpdateRollback.Decision.Confirmed:
                    return 0;
                case UpdateRollback.Decision.Rollback:
                    try
                    {
                        try { using var p = Process.GetProcessById(pid); p.Kill(true); p.WaitForExit(5000); } catch { }
                        var old = exe + ".old";
                        if (!File.Exists(old)) return 1;
                        File.Move(exe, exe + ".bad", true);
                        File.Move(old, exe, true);
                        try { File.Delete(Paths.UpdatePending); } catch { }
                        State.Write(Paths.UpdateError, "Новая версия не запустилась, поэтому вернулась прежняя. Напишите нам, если это повторится.");
                        Log.Write("update: new version did not confirm, rolled back");
                        Process.Start(new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe)! })?.Dispose();
                    }
                    catch (Exception ex)
                    {
                        Log.Write("update rollback: " + ex.Message);
                    }
                    return 0;
            }
        }
    }
}

namespace Nimbus.Core;

/// <summary>Raw engine and system failures turned into what happened and what to do, in Russian.</summary>
public static class EngineErrors
{
    public sealed record Explained(string Text, bool OfferDiagnostics, bool Silent = false);

    public static Explained Explain(string? raw)
    {
        var text = (raw ?? "").Trim();
        var lower = text.ToLowerInvariant();
        if (lower.Contains("-60006") || lower.Contains("errauthorizationcanceled") || lower.Contains("user canceled") || lower.Contains("отменено пользователем"))
            return new Explained("", false, Silent: true);
        if (lower.Contains("access denied") || lower.Contains("отказано в доступе") || lower.Contains("error opening filter") || lower.Contains("windivert"))
            return new Explained("Windows или антивирус не дал запустить обход. Разрешите Nimbus в антивирусе и включите снова.", true);
        if (lower.Contains("winws2.exe") && (lower.Contains("не найден") || lower.Contains("not found")))
            return new Explained("Не хватает файла движка. Антивирус мог удалить winws2.exe: добавьте папку Nimbus в исключения и переустановите.", true);
        if (lower.Contains("pf did not load") || lower.Contains("pfctl"))
            return new Explained("macOS не приняла правила перенаправления. Выключите другие фильтры трафика и включите снова.", true);
        if (lower.Contains("did not stay running") || lower.Contains("не запустился") || lower.Contains("utunws2") || lower.Contains("winws2"))
            return new Explained("Обход не запустился. Попробуйте другой способ или откройте диагностику.", true);
        if (lower.Contains("контрольн") || lower.Contains("checksum"))
            return new Explained(text, false);
        if (lower.Contains("timed out") || lower.Contains("timeout") || lower.Contains("network is unreachable") || lower.Contains("no such host"))
            return new Explained("Нет связи с сервером. Проверьте интернет и повторите.", false);
        return new Explained(text, false);
    }
}

/// <summary>Release integrity before an update is installed.</summary>
public static class UpdateIntegrity
{
    /// <summary>Null when the file matches; otherwise the reason to refuse. A release without a sha256 digest is refused.</summary>
    public static string? Check(string? digest, string actualHex)
    {
        if (string.IsNullOrWhiteSpace(digest) || !digest.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase) || digest.Length != 7 + 64)
            return "У релиза нет контрольной суммы, обновление не установлено. Попробуйте позже.";
        return string.Equals(digest[7..], actualHex, StringComparison.OrdinalIgnoreCase)
            ? null
            : "Файл обновления повреждён: контрольная сумма не совпала. Попробуйте ещё раз.";
    }
}

/// <summary>After an update the new version has to say it started; otherwise the old one goes back.</summary>
public static class UpdateRollback
{
    public enum Decision { Wait, Confirmed, Rollback }

    public static readonly TimeSpan Deadline = TimeSpan.FromSeconds(90);

    public static Decision Decide(bool pending, bool newProcessAlive, TimeSpan elapsed)
    {
        if (!pending) return Decision.Confirmed;
        if (!newProcessAlive && elapsed > TimeSpan.FromSeconds(3)) return Decision.Rollback;
        return elapsed >= Deadline ? Decision.Rollback : Decision.Wait;
    }
}

/// <summary>Built-in lists shipped with the app: refreshed on update unless the user changed them.</summary>
public static class DefaultListRefresh
{
    /// <summary>Lists whose bundled copy is a real list (ipset-all.txt ships as a stub and is filled by «Обновить»).</summary>
    public static readonly string[] Managed = { "list-general.txt", "list-google.txt", "list-exclude.txt", "ipset-exclude.txt" };

    public enum Decision { Keep, Replace, Record }

    /// <param name="currentHash">hash of the user's copy, null when missing</param>
    /// <param name="recordedHash">hash of what we last put there, null for installs before this</param>
    public static Decision Decide(string? currentHash, string? recordedHash, string bundledHash, int currentLines, int bundledLines)
    {
        if (currentHash == null) return Decision.Replace;
        if (currentHash == bundledHash) return recordedHash == bundledHash ? Decision.Keep : Decision.Record;
        if (recordedHash != null) return currentHash == recordedHash ? Decision.Replace : Decision.Keep;
        // no record yet: a copy that is smaller than ours is an older default, a bigger one came from «Обновить» or the user
        return currentLines < bundledLines ? Decision.Replace : Decision.Keep;
    }
}

/// <summary>Background checks: a single failed probe is noise, two in a row is a fault.</summary>
public sealed class FaultDebounce
{
    private int failures;
    public int Needed { get; }

    public FaultDebounce(int needed = 2) => Needed = needed;

    /// <summary>Returns whether the service should show as failing.</summary>
    public bool Report(bool ok, bool visible)
    {
        failures = ok ? 0 : failures + 1;
        // someone is looking: show what the probe saw right away
        return !ok && (visible || failures >= Needed);
    }
}

/// <summary>Restart policy for an engine that died on its own.</summary>
public sealed class RestartBackoff
{
    private readonly List<DateTime> attempts = new();
    public static readonly TimeSpan Window = TimeSpan.FromMinutes(10);
    public const int MaxAttempts = 5;

    public TimeSpan? Next(DateTime now)
    {
        attempts.RemoveAll(t => now - t > Window);
        if (attempts.Count >= MaxAttempts) return null;
        var delay = TimeSpan.FromSeconds(Math.Min(60, 2 * Math.Pow(2, attempts.Count)));
        return attempts.Count == 0 || now - attempts[^1] >= delay ? TimeSpan.Zero : delay - (now - attempts[^1]);
    }

    public void Attempted(DateTime now) => attempts.Add(now);

    public void Reset() => attempts.Clear();
}

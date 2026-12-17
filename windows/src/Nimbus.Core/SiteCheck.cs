namespace Nimbus.Core;

/// <summary>«Не открывается сайт»: which step of opening a site fails, checked one by one.</summary>
public enum SiteStep { Dns, Tcp, Tls, Quic }

public enum SiteResult { Pending, Ok, Blocked, Timeout, Substituted, Skipped }

public static class SiteCheck
{
    /// <summary>The host to check and to add to the list: from a URL or a bare name, lower case, IDN as punycode, no www.</summary>
    public static string? Target(string? input)
    {
        var parsed = HostEntry.Parse(input);
        if (parsed == null) return null;
        if (parsed.Kind == HostKind.Domain)
        {
            var host = parsed.Value.ToLowerInvariant();
            if (host.StartsWith("www.", StringComparison.Ordinal) && host.Count(c => c == '.') >= 2) host = host[4..];
            return host;
        }
        // a subnet is not a site
        return parsed.Value.Contains('/') ? null : parsed.Value;
    }

    public static bool IsIp(string target) => System.Net.IPAddress.TryParse(target, out _);

    public static string Title(SiteStep step) => step switch
    {
        SiteStep.Dns => "Адрес сайта",
        SiteStep.Tcp => "Соединение",
        SiteStep.Tls => "Защищённое соединение",
        _ => "QUIC",
    };

    public static string Word(SiteResult result) => result switch
    {
        SiteResult.Ok => "проходит",
        SiteResult.Blocked => "сброс",
        SiteResult.Timeout => "нет ответа",
        SiteResult.Substituted => "подменён",
        SiteResult.Skipped => "—",
        _ => "проверяем",
    };

    /// <summary>One short line: the first step that fails, or that everything passed.</summary>
    public static string Verdict(IReadOnlyDictionary<SiteStep, SiteResult> results)
    {
        SiteResult Get(SiteStep s) => results.TryGetValue(s, out var r) ? r : SiteResult.Pending;
        if (results.Values.Any(r => r == SiteResult.Pending)) return "";
        if (Get(SiteStep.Dns) == SiteResult.Substituted) return "Провайдер подменяет адрес сайта. Поможет зашифрованный DNS.";
        if (Get(SiteStep.Dns) is SiteResult.Blocked or SiteResult.Timeout) return "Адрес сайта не находится. Возможно, сайт не существует.";
        if (Get(SiteStep.Tcp) is SiteResult.Blocked or SiteResult.Timeout) return "Сайт недоступен по адресу. Обход здесь не поможет.";
        if (Get(SiteStep.Tls) is SiteResult.Blocked or SiteResult.Timeout) return "Блокируют по имени сайта. Добавьте его в список обхода.";
        if (Get(SiteStep.Quic) is SiteResult.Blocked or SiteResult.Timeout) return "Блокируют QUIC. Браузер откроет сайт по TCP, но медленнее.";
        return "Сайт открывается.";
    }

    /// <summary>Adding to the list makes sense when the block is on the name (TLS or QUIC), not when the site is down.</summary>
    public static bool OfferAdd(IReadOnlyDictionary<SiteStep, SiteResult> results) =>
        results.TryGetValue(SiteStep.Tcp, out var tcp) && tcp == SiteResult.Ok &&
        ((results.TryGetValue(SiteStep.Tls, out var tls) && tls is SiteResult.Blocked or SiteResult.Timeout) ||
         (results.TryGetValue(SiteStep.Quic, out var quic) && quic is SiteResult.Blocked or SiteResult.Timeout));
}

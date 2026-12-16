using System.Net;
using System.Net.Sockets;
using System.Text.Json;

namespace Nimbus.Core;

public enum DnsVerdict
{
    /// <summary>Not checked yet.</summary>
    None,
    Checking,
    /// <summary>«В порядке».</summary>
    Ok,
    /// <summary>«Подменяется».</summary>
    Substituted,
    /// <summary>No answer to compare.</summary>
    Unknown,
}

/// <summary>What one host looked like through the system resolver and through DoH.</summary>
public readonly record struct DnsSample(bool SystemResolved, bool SystemReal, bool DohResolved, bool DohReal);

/// <summary>
/// DNS substitution check. For discord.com and youtube.com we resolve the name the way the system does and
/// over DNS-over-HTTPS, then open TLS to each address with the real host name. An address that answers with a
/// certificate for that host is real. If the system sends us somewhere else while DoH gives a real address,
/// the provider swaps DNS answers.
/// </summary>
public static class DnsSubstitution
{
    public static readonly string[] Hosts = { "discord.com", "www.youtube.com" };

    public const string OkText = "В порядке";
    public const string SubstitutedText = "Подменяется";
    public const string UnknownText = "Не удалось проверить";
    public const string CheckingText = "Проверяем…";

    public static DnsVerdict Classify(IReadOnlyList<DnsSample> samples)
    {
        var compared = 0;
        foreach (var s in samples)
        {
            if (s.SystemResolved && s.SystemReal) { compared++; continue; }
            if (!s.DohResolved || !s.DohReal) continue; // DoH blocked or no network: nothing to compare with
            compared++;
            return DnsVerdict.Substituted;
        }
        return compared > 0 ? DnsVerdict.Ok : DnsVerdict.Unknown;
    }

    public static string Text(DnsVerdict verdict) => verdict switch
    {
        DnsVerdict.Ok => OkText,
        DnsVerdict.Substituted => SubstitutedText,
        DnsVerdict.Unknown => UnknownText,
        DnsVerdict.Checking => CheckingText,
        _ => "Не проверено",
    };

    /// <summary>Diagnostics level for the DNS row.</summary>
    public static string Level(DnsVerdict verdict) => verdict switch
    {
        DnsVerdict.Substituted => "WARN",
        DnsVerdict.Unknown => "WARN",
        _ => "OK",
    };

    /// <summary>A records from a DoH JSON answer (application/dns-json).</summary>
    public static List<IPAddress> ParseDohJson(string json)
    {
        var result = new List<IPAddress>();
        try
        {
            using var doc = JsonDocument.Parse(json);
            if (!doc.RootElement.TryGetProperty("Answer", out var answers) || answers.ValueKind != JsonValueKind.Array) return result;
            foreach (var a in answers.EnumerateArray())
            {
                if (!a.TryGetProperty("type", out var type) || type.GetInt32() != 1) continue;
                if (!a.TryGetProperty("data", out var data)) continue;
                if (IPAddress.TryParse(data.GetString(), out var ip) && ip.AddressFamily == AddressFamily.InterNetwork) result.Add(ip);
            }
        }
        catch (JsonException)
        {
        }
        return result;
    }

    /// <summary>Addresses a block page or a dead end often uses; not worth a TLS probe.</summary>
    public static bool IsBogus(IPAddress ip)
    {
        if (IPAddress.IsLoopback(ip) || ip.Equals(IPAddress.Any)) return true;
        var b = ip.GetAddressBytes();
        if (b.Length != 4) return true;
        return b[0] == 10 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || b[0] == 0;
    }
}


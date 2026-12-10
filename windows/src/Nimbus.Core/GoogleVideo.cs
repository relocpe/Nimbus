namespace Nimbus.Core;

/// <summary>
/// The YouTube cache node this connection is sent to. redirector.googlevideo.com answers even when video does not,
/// so the strategy test also checks the real rrN---sn-*.googlevideo.com host.
/// </summary>
public static class GoogleVideo
{
    public const string MappingUrl = "https://redirector.googlevideo.com/report_mapping?di=no";

    // report_mapping names the node like "fra16s12" or "isp-led1"; the sn- host spells the same name with this cipher
    private const string Plain = "0123456789abcdefghijklmnopqrstuvwxyz";
    private const string Cipher = "7elsz6dkry5cjqx4bipw3ahov29gnu08fmt1";

    /// <summary>"203.0.113.5 => lax17s08 (203.0.113.0/24)" -> "rr1---sn-a5mekn7r.googlevideo.com"; null when it does not parse.</summary>
    public static string? CacheHost(string? mapping)
    {
        if (string.IsNullOrWhiteSpace(mapping)) return null;
        var arrow = mapping.IndexOf("=>", StringComparison.Ordinal);
        if (arrow < 0) return null;
        var rest = mapping[(arrow + 2)..].TrimStart();
        var end = 0;
        while (end < rest.Length && !char.IsWhiteSpace(rest[end]) && rest[end] != '(') end++;
        var name = rest[..end].ToLowerInvariant();
        if (name.Length < 3 || name.Length > 40 || name[0] == '-' || name[^1] == '-') return null;

        var sn = new char[name.Length];
        for (var i = 0; i < name.Length; i++)
        {
            var c = name[i];
            if (c == '-') { sn[i] = '-'; continue; }
            var at = Plain.IndexOf(c);
            if (at < 0) return null;
            sn[i] = Cipher[at];
        }
        return $"rr1---sn-{new string(sn)}.googlevideo.com";
    }
}

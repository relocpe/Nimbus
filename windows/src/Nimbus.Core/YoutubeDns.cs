using System.Buffers.Binary;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace Nimbus.Core;

public enum YoutubeDnsKind { None, Frontend, Ggc }

/// <summary>What the resolver should do with one answer.</summary>
public enum YoutubeDnsAction { Pass, Address, Empty, NxDomain }

public sealed record YoutubeDnsDecision(YoutubeDnsAction Action, IPAddress? Address = null)
{
    public static readonly YoutubeDnsDecision PassThrough = new(YoutubeDnsAction.Pass);
}

/// <summary>
/// YouTube routing inside the local encrypted DNS resolver.
/// Frontend domains: when the address DoH gives for www.youtube.com does not complete TLS with that name, but
/// another Google frontend address (from i.ytimg.com or www.gstatic.com) does, A answers point there and AAAA/HTTPS
/// answers come back empty so clients use that IPv4.
/// rrN---sn-*.googlevideo.com cache nodes: a node whose address does not complete TLS with its own name gets
/// NXDOMAIN, so the player moves on to another node. If many nodes in a row fail, suppression pauses.
/// </summary>
public sealed class YoutubeDnsRouter
{
    public const ushort TypeA = 1;
    public const ushort TypeAaaa = 28;
    public const ushort TypeHttps = 65;

    public static readonly string[] FrontendHosts =
    {
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be",
        "youtubei.googleapis.com", "yt3.ggpht.com",
    };

    /// <summary>Names whose A records are candidate frontend addresses.</summary>
    public static readonly string[] CandidateHosts = { "www.youtube.com", "i.ytimg.com", "www.gstatic.com" };

    private static readonly Regex GgcPattern = new(@"^rr[0-9]+---sn-.*\.googlevideo\.com$", RegexOptions.CultureInvariant);

    public static readonly TimeSpan FrontendTtl = TimeSpan.FromMinutes(12);
    public static readonly TimeSpan FrontendRetryTtl = TimeSpan.FromMinutes(2);
    public static readonly TimeSpan GgcTtl = TimeSpan.FromMinutes(5);
    public static readonly TimeSpan BypassFor = TimeSpan.FromMinutes(10);
    public const int BypassAfterFailures = 8;

    public const string ControlHost = "www.gstatic.com";

    private readonly Func<string, Task<IReadOnlyList<IPAddress>>> lookupA;
    private readonly Func<IPAddress, string, Task<bool>> probe;
    private readonly Func<DateTime> clock;
    private readonly Func<bool> isEngineActive;

    private readonly object gate = new();
    private Task<IPAddress?>? frontendRefresh;
    private IPAddress? frontendPick;
    private DateTime frontendUntil = DateTime.MinValue;
    private readonly Dictionary<string, (bool Dead, DateTime Until)> ggc = new();
    private readonly Dictionary<string, Task<bool>> ggcChecks = new();
    private readonly HashSet<string> failedRun = new();
    private DateTime bypassUntil = DateTime.MinValue;

    /// <param name="lookupA">A records for a name over DoH.</param>
    /// <param name="probe">TLS handshake to the address with the given SNI succeeds.</param>
    public YoutubeDnsRouter(Func<string, Task<IReadOnlyList<IPAddress>>> lookupA, Func<IPAddress, string, Task<bool>> probe, Func<DateTime>? clock = null, Func<bool>? isEngineActive = null)
    {
        this.lookupA = lookupA;
        this.probe = probe;
        this.clock = clock ?? (() => DateTime.UtcNow);
        this.isEngineActive = isEngineActive ?? (() => true);
    }

    /// <summary>Clears cached GGC dead-node and frontend verdicts (e.g. after wake or network change).</summary>
    public void ResetCache()
    {
        lock (gate)
        {
            ggc.Clear();
            failedRun.Clear();
            bypassUntil = DateTime.MinValue;
            frontendUntil = DateTime.MinValue;
        }
    }

    public static YoutubeDnsKind Classify(string name)
    {
        var host = name.TrimEnd('.').ToLowerInvariant();
        if (FrontendHosts.Contains(host)) return YoutubeDnsKind.Frontend;
        if (GgcPattern.IsMatch(host)) return YoutubeDnsKind.Ggc;
        return YoutubeDnsKind.None;
    }

    public bool FrontendOverrideActive
    {
        get { lock (gate) return frontendPick != null && frontendUntil > clock(); }
    }

    /// <summary>Decides for a query and its upstream answer. Null upstream (SERVFAIL) always passes.</summary>
    public async Task<YoutubeDnsDecision> DecideAsync(string name, ushort type, byte[]? upstream)
    {
        if (upstream == null || upstream.Length < 12) return YoutubeDnsDecision.PassThrough;
        var host = name.TrimEnd('.').ToLowerInvariant();
        switch (Classify(host))
        {
            case YoutubeDnsKind.Frontend:
                if (type != TypeA && type != TypeAaaa && type != TypeHttps) return YoutubeDnsDecision.PassThrough;
                var pick = await FrontendPickAsync(upstream, type).ConfigureAwait(false);
                if (pick == null) return YoutubeDnsDecision.PassThrough;
                return type == TypeA ? new YoutubeDnsDecision(YoutubeDnsAction.Address, pick) : new YoutubeDnsDecision(YoutubeDnsAction.Empty);
            case YoutubeDnsKind.Ggc:
                if (!isEngineActive()) return YoutubeDnsDecision.PassThrough;
                if (type != TypeA && type != TypeAaaa) return YoutubeDnsDecision.PassThrough;
                return await GgcDeadAsync(host, type, upstream).ConfigureAwait(false)
                    ? new YoutubeDnsDecision(YoutubeDnsAction.NxDomain)
                    : YoutubeDnsDecision.PassThrough;
            default:
                return YoutubeDnsDecision.PassThrough;
        }
    }

    /// <summary>The answer to send for a decision.</summary>
    public static byte[] Apply(byte[] query, byte[] upstream, YoutubeDnsDecision decision) => decision.Action switch
    {
        YoutubeDnsAction.Address when decision.Address != null => DnsWire.AnswerA(query, decision.Address, 60),
        YoutubeDnsAction.Empty => DnsWire.Empty(query),
        YoutubeDnsAction.NxDomain => DnsWire.NxDomain(query),
        _ => upstream,
    };

    private async Task<IPAddress?> FrontendPickAsync(byte[] upstream, ushort type)
    {
        Task<IPAddress?> refresh;
        lock (gate)
        {
            if (frontendUntil > clock()) return frontendPick;
            // stale: A queries refresh; other types keep the last pick meanwhile
            if (type != TypeA && frontendRefresh == null) return frontendPick;
            frontendRefresh ??= RefreshFrontendAsync(upstream);
            refresh = frontendRefresh;
        }
        try { return await refresh.ConfigureAwait(false); }
        catch { return null; }
    }

    private async Task<IPAddress?> RefreshFrontendAsync(byte[] upstreamAnswer)
    {
        await Task.Yield();
        IPAddress? pick = null;
        var ttl = FrontendRetryTtl;
        try
        {
            var lists = await Task.WhenAll(CandidateHosts.Select(h => SafeLookupAsync(h))).ConfigureAwait(false);
            // only the addresses in this answer count as upstream; other www.youtube.com addresses are candidates too
            var youtube = DnsWire.ARecords(upstreamAnswer).Distinct().ToList();
            var others = lists[0].Concat(lists[1]).Concat(lists[2]).Distinct().Where(ip => !youtube.Contains(ip)).ToList();
            var candidates = youtube.Concat(others).Where(ip => !DnsSubstitution.IsBogus(ip)).Take(12).ToList();
            var results = await Task.WhenAll(candidates.Select(ip => SafeProbeAsync(ip, "www.youtube.com"))).ConfigureAwait(false);
            var upstreamOk = youtube.Any(ip => { var i = candidates.IndexOf(ip); return i >= 0 && results[i]; });
            if (!upstreamOk)
            {
                var i = Array.FindIndex(results, ok => ok);
                if (i >= 0) pick = candidates[i];
            }
            if (candidates.Count > 0 && results.Any(ok => ok)) ttl = FrontendTtl;
        }
        catch
        {
            pick = null;
        }
        lock (gate)
        {
            frontendPick = pick;
            frontendUntil = clock() + ttl;
            frontendRefresh = null;
        }
        return pick;
    }

    private async Task<bool> GgcDeadAsync(string host, ushort type, byte[] upstream)
    {
        Task<bool> check;
        lock (gate)
        {
            if (ggc.TryGetValue(host, out var cached) && cached.Until > clock())
                return cached.Dead && bypassUntil <= clock();
            // an unknown node is only checked on its A query; AAAA alone passes
            if (type != TypeA) return false;
            var addresses = DnsWire.ARecords(upstream);
            if (addresses.Count == 0) return false;
            if (!ggcChecks.TryGetValue(host, out check!))
            {
                check = CheckGgcAsync(host, addresses);
                ggcChecks[host] = check;
            }
        }
        bool dead;
        try { dead = await check.ConfigureAwait(false); }
        catch { return false; }
        lock (gate) return dead && bypassUntil <= clock();
    }

    private async Task<bool> CheckGgcAsync(string host, List<IPAddress> addresses)
    {
        await Task.Yield();
        var sample = addresses.Take(3).ToList();
        var results = await Task.WhenAll(sample.Select(ip => SafeProbeAsync(ip, host))).ConfigureAwait(false);
        var alive = results.Any(ok => ok);
        if (!alive)
        {
            // Retry once before concluding the node is dead.
            var retry = await Task.WhenAll(sample.Select(ip => SafeProbeAsync(ip, host))).ConfigureAwait(false);
            alive = retry.Any(ok => ok);
        }
        if (!alive)
        {
            // Verify general connectivity against a control host so a brief network blip does not poison the cache.
            if (!await ProbeControlAsync().ConfigureAwait(false))
            {
                lock (gate) ggcChecks.Remove(host);
                return false;
            }
        }
        var dead = !alive;
        lock (gate)
        {
            var now = clock();
            if (ggc.Count > 500) ggc.Clear();
            ggc[host] = (dead, now + GgcTtl);
            ggcChecks.Remove(host);
            if (!dead)
            {
                failedRun.Clear();
                bypassUntil = DateTime.MinValue;
            }
            else if (bypassUntil <= now)
            {
                failedRun.Add(host);
                if (failedRun.Count > BypassAfterFailures)
                {
                    bypassUntil = now + BypassFor;
                    failedRun.Clear();
                }
            }
        }
        return dead;
    }

    private async Task<bool> ProbeControlAsync()
    {
        var ips = (await SafeLookupAsync(ControlHost).ConfigureAwait(false))
            .Where(ip => ip.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork && !DnsSubstitution.IsBogus(ip))
            .ToList();
        if (ips.Count == 0) return false;
        return await SafeProbeAsync(ips[0], ControlHost).ConfigureAwait(false);
    }

    private async Task<IReadOnlyList<IPAddress>> SafeLookupAsync(string host)
    {
        try { return await lookupA(host).ConfigureAwait(false); }
        catch { return Array.Empty<IPAddress>(); }
    }

    private async Task<bool> SafeProbeAsync(IPAddress ip, string sni)
    {
        try { return await probe(ip, sni).ConfigureAwait(false); }
        catch { return false; }
    }
}

/// <summary>Reading A records from answers and building small answers to a query.</summary>
public static class DnsWire
{
    public static List<IPAddress> ARecords(ReadOnlySpan<byte> message)
    {
        var result = new List<IPAddress>();
        if (message.Length < 12) return result;
        var questions = BinaryPrimitives.ReadUInt16BigEndian(message[4..]);
        var answers = BinaryPrimitives.ReadUInt16BigEndian(message[6..]);
        var pos = 12;
        for (var i = 0; i < questions; i++)
        {
            pos = SkipName(message, pos);
            if (pos < 0) return result;
            pos += 4;
        }
        for (var i = 0; i < answers && pos >= 0; i++)
        {
            pos = SkipName(message, pos);
            if (pos < 0 || pos + 10 > message.Length) return result;
            var type = BinaryPrimitives.ReadUInt16BigEndian(message[pos..]);
            var length = BinaryPrimitives.ReadUInt16BigEndian(message[(pos + 8)..]);
            pos += 10;
            if (pos + length > message.Length) return result;
            if (type == 1 && length == 4) result.Add(new IPAddress(message.Slice(pos, 4)));
            pos += length;
        }
        return result;
    }

    private static int SkipName(ReadOnlySpan<byte> m, int pos)
    {
        while (pos < m.Length)
        {
            var len = m[pos];
            if (len == 0) return pos + 1;
            if ((len & 0xC0) == 0xC0) return pos + 2 <= m.Length ? pos + 2 : -1;
            pos += len + 1;
        }
        return -1;
    }

    public static byte[] BuildQuery(string name, ushort type, ushort id = 0x1234)
    {
        var bytes = new List<byte> { (byte)(id >> 8), (byte)id, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0 };
        foreach (var label in name.Split('.', StringSplitOptions.RemoveEmptyEntries))
        {
            var raw = Encoding.ASCII.GetBytes(label);
            bytes.Add((byte)raw.Length);
            bytes.AddRange(raw);
        }
        bytes.Add(0);
        bytes.Add((byte)(type >> 8));
        bytes.Add((byte)type);
        bytes.Add(0);
        bytes.Add(1);
        return bytes.ToArray();
    }

    /// <summary>The question of the query as a response with the given rcode and answer count.</summary>
    private static List<byte> Header(ReadOnlySpan<byte> query, int rcode, int answers)
    {
        var r = EncryptedDns.ServFail(query).ToList();
        var rd = (ushort)(BinaryPrimitives.ReadUInt16BigEndian(query[2..]) & 0x0100);
        BinaryPrimitives.WriteUInt16BigEndian(System.Runtime.InteropServices.CollectionsMarshal.AsSpan(r)[2..], (ushort)(0x8000 | rd | 0x0080 | rcode));
        BinaryPrimitives.WriteUInt16BigEndian(System.Runtime.InteropServices.CollectionsMarshal.AsSpan(r)[6..], (ushort)answers);
        if (query.Length >= 2) { r[0] = query[0]; r[1] = query[1]; }
        return r;
    }

    /// <summary>NOERROR with one A record for the question name.</summary>
    public static byte[] AnswerA(ReadOnlySpan<byte> query, IPAddress ip, uint ttl)
    {
        var r = Header(query, 0, 1);
        r.AddRange(new byte[] { 0xC0, 0x0C, 0, 1, 0, 1 });
        r.AddRange(new[] { (byte)(ttl >> 24), (byte)(ttl >> 16), (byte)(ttl >> 8), (byte)ttl });
        r.AddRange(new byte[] { 0, 4 });
        r.AddRange(ip.GetAddressBytes());
        return r.ToArray();
    }

    /// <summary>NOERROR without answers, with an SOA-less short TTL hint is not needed.</summary>
    public static byte[] Empty(ReadOnlySpan<byte> query) => Header(query, 0, 0).ToArray();

    public static byte[] NxDomain(ReadOnlySpan<byte> query) => Header(query, 3, 0).ToArray();
}

using System.Buffers.Binary;
using System.Text;

namespace Nimbus.Core;

/// <summary>A DoH server reached by its own address, so resolving it never needs the system DNS we replace.</summary>
public sealed record DohServer(string Name, string Host, string[] Addresses)
{
    public string Url => "https://" + Host + "/dns-query";
}

/// <summary>Built-in encrypted DNS: a local resolver on 127.0.0.1:53 that forwards every query over DoH.</summary>
public static class EncryptedDns
{
    public static readonly DohServer[] Servers =
    {
        new("Cloudflare", "cloudflare-dns.com", new[] { "1.1.1.1", "1.0.0.1" }),
        new("Google", "dns.google", new[] { "8.8.8.8", "8.8.4.4" }),
        new("Quad9", "dns.quad9.net", new[] { "9.9.9.9", "149.112.112.112" }),
    };

    public const string Loopback = "127.0.0.1";

    /// <summary>Question of a DNS query: id, name and type. Null for anything that is not one plain query.</summary>
    public sealed record Question(ushort Id, string Name, ushort Type);

    public static Question? ParseQuery(ReadOnlySpan<byte> packet)
    {
        if (packet.Length < 12) return null;
        var id = BinaryPrimitives.ReadUInt16BigEndian(packet);
        var flags = BinaryPrimitives.ReadUInt16BigEndian(packet[2..]);
        if ((flags & 0x8000) != 0) return null; // a response
        if (((flags >> 11) & 0xF) != 0) return null; // not a standard query
        if (BinaryPrimitives.ReadUInt16BigEndian(packet[4..]) != 1) return null;
        var pos = 12;
        var name = new StringBuilder();
        while (true)
        {
            if (pos >= packet.Length) return null;
            var len = packet[pos++];
            if (len == 0) break;
            if ((len & 0xC0) != 0 || pos + len > packet.Length) return null; // no compression in a question
            if (name.Length > 0) name.Append('.');
            name.Append(Encoding.ASCII.GetString(packet.Slice(pos, len)));
            pos += len;
            if (name.Length > 253) return null;
        }
        if (pos + 4 > packet.Length) return null;
        var type = BinaryPrimitives.ReadUInt16BigEndian(packet[pos..]);
        return new Question(id, name.ToString().ToLowerInvariant(), type);
    }

    /// <summary>DoH answers carry id 0 (RFC 8484 asks for it); the client gets its own id back.</summary>
    public static byte[] WithId(ReadOnlySpan<byte> packet, ushort id)
    {
        var copy = packet.ToArray();
        if (copy.Length >= 2) BinaryPrimitives.WriteUInt16BigEndian(copy, id);
        return copy;
    }

    /// <summary>The query as it goes to DoH: same bytes with id 0, so answers cache well.</summary>
    public static byte[] ForDoh(ReadOnlySpan<byte> query) => WithId(query, 0);

    /// <summary>SERVFAIL for a query no server answered: the system tries again instead of waiting.</summary>
    public static byte[] ServFail(ReadOnlySpan<byte> query)
    {
        var questionEnd = QuestionEnd(query);
        var length = questionEnd > 0 ? questionEnd : 12;
        var r = query[..Math.Min(length, query.Length)].ToArray();
        if (r.Length < 12) Array.Resize(ref r, 12);
        var rd = (ushort)(BinaryPrimitives.ReadUInt16BigEndian(r.AsSpan(2)) & 0x0100);
        BinaryPrimitives.WriteUInt16BigEndian(r.AsSpan(2), (ushort)(0x8000 | rd | 0x0080 | 2));
        BinaryPrimitives.WriteUInt16BigEndian(r.AsSpan(4), (ushort)(questionEnd > 0 ? 1 : 0));
        BinaryPrimitives.WriteUInt16BigEndian(r.AsSpan(6), 0);
        BinaryPrimitives.WriteUInt16BigEndian(r.AsSpan(8), 0);
        BinaryPrimitives.WriteUInt16BigEndian(r.AsSpan(10), 0);
        return r;
    }

    public static bool IsResponseTo(ReadOnlySpan<byte> response, ReadOnlySpan<byte> query) =>
        response.Length >= 12 && (response[2] & 0x80) != 0 && QuestionEnd(response) > 0;

    private static int QuestionEnd(ReadOnlySpan<byte> packet)
    {
        if (packet.Length < 12 || BinaryPrimitives.ReadUInt16BigEndian(packet[4..]) < 1) return -1;
        var pos = 12;
        while (pos < packet.Length)
        {
            var len = packet[pos++];
            if (len == 0) return pos + 4 <= packet.Length ? pos + 4 : -1;
            if ((len & 0xC0) == 0xC0) return pos + 1 + 4 <= packet.Length ? pos + 1 + 4 : -1;
            pos += len;
        }
        return -1;
    }

    /// <summary>The original DNS of the interfaces we changed, kept on disk until it is put back.</summary>
    public sealed record Backup(IReadOnlyList<(string Interface, IReadOnlyList<string> Servers)> Entries)
    {
        /// <summary>One line per interface: name, tab, servers by commas; no servers means automatic (DHCP).</summary>
        public string Format() => string.Join("\n", Entries.Select(e => e.Interface + "\t" + string.Join(",", e.Servers))) + "\n";

        public static Backup Parse(string? text)
        {
            var entries = new List<(string, IReadOnlyList<string>)>();
            foreach (var line in (text ?? "").Split('\n'))
            {
                var trimmed = line.TrimEnd('\r');
                if (trimmed.Length == 0) continue;
                var tab = trimmed.IndexOf('\t');
                var name = tab < 0 ? trimmed : trimmed[..tab];
                if (name.Trim().Length == 0) continue;
                var servers = tab < 0 ? Array.Empty<string>() : trimmed[(tab + 1)..].Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                    // a backup that points at ourselves would never give the user's DNS back
                    .Where(s => s != Loopback && s != "::1").ToArray();
                entries.Add((name, servers));
            }
            return new Backup(entries);
        }
    }

    public enum Step { None, Apply, Restore, Reapply }

    /// <summary>
    /// What to do with the system DNS. On while no VPN: ours. A VPN, the toggle off, or the resolver down: the original.
    /// A changed network with ours in place: restore the old interface first, then set the new one.
    /// </summary>
    /// <summary>RFC 1035 §4.2.2: 2-byte big-endian length prefix for DNS over TCP.</summary>
    public static byte[] FrameTcp(ReadOnlySpan<byte> message)
    {
        var len = Math.Min(message.Length, 65535);
        var framed = new byte[2 + len];
        framed[0] = (byte)(len >> 8);
        framed[1] = (byte)(len & 0xFF);
        message[..len].CopyTo(framed.AsSpan(2));
        return framed;
    }

    /// <summary>Extracts one length-prefixed DNS message from a TCP stream buffer.</summary>
    public static bool TryUnframeTcp(ReadOnlySpan<byte> buffer, out byte[] message, out int consumed)
    {
        message = Array.Empty<byte>();
        consumed = 0;
        if (buffer.Length < 2) return false;
        var len = (buffer[0] << 8) | buffer[1];
        if (len < 12 || buffer.Length < 2 + len) return false;
        message = buffer.Slice(2, len).ToArray();
        consumed = 2 + len;
        return true;
    }

    public static Step Plan(bool enabled, bool vpnActive, bool resolverRunning, bool applied, bool networkChanged)
    {
        var want = enabled && !vpnActive && resolverRunning;
        if (!want) return applied ? Step.Restore : Step.None;
        if (!applied) return Step.Apply;
        return networkChanged ? Step.Reapply : Step.None;
    }
}

/// <summary>Order of DoH servers: the last one that answered goes first, a failed one sits out a cooldown.</summary>
public sealed class DohRotation
{
    private readonly int count;
    private readonly DateTime[] coolUntil;
    private int preferred;
    public static readonly TimeSpan Cooldown = TimeSpan.FromSeconds(60);

    public DohRotation(int count)
    {
        this.count = count;
        coolUntil = new DateTime[count];
    }

    public IReadOnlyList<int> Order(DateTime now)
    {
        var all = Enumerable.Range(0, count).Select(i => (preferred + i) % count).ToList();
        var ready = all.Where(i => coolUntil[i] <= now).ToList();
        // everyone failed lately: still try them all, the network may be back
        return ready.Count > 0 ? ready.Concat(all.Except(ready)).ToList() : all;
    }

    public void Success(int index) { preferred = index; coolUntil[index] = DateTime.MinValue; }

    public void Failure(int index, DateTime now) => coolUntil[index] = now + Cooldown;
}

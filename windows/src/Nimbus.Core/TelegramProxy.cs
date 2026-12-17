using System.Buffers.Binary;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace Nimbus.Core;

/// <summary>
/// The MTProto part of the local Telegram proxy, ported from Flowseal/tg-ws-proxy (MIT).
/// The client speaks obfuscated2 with our secret; we read the DC from its init packet, open our own
/// obfuscated2 stream to Telegram (no secret, like a plain client) and re-encrypt both ways.
/// </summary>
public static class TelegramProxy
{
    public const int DefaultPort = 1443;
    public const int HandshakeLength = 64;
    private const int SkipLength = 8;
    private const int PrekeyLength = 32;
    private const int IvLength = 16;
    private const int ProtoTagPos = 56;
    private const int DcIdxPos = 60;

    public const uint Abridged = 0xEFEFEFEF;
    public const uint Intermediate = 0xEEEEEEEE;
    public const uint PaddedIntermediate = 0xDDDDDDDD;

    /// <summary>The plain TCP addresses of the DCs, the last fallback.</summary>
    public static readonly IReadOnlyDictionary<int, string> DcIps = new Dictionary<int, string>
    {
        [1] = "149.154.175.50",
        [2] = "149.154.167.51",
        [3] = "149.154.175.100",
        [4] = "149.154.167.91",
        [5] = "149.154.171.5",
        [203] = "91.105.192.100",
    };

    public static readonly IReadOnlyDictionary<int, string> TestDcIps = new Dictionary<int, string>
    {
        [1] = "149.154.175.10",
        [2] = "149.154.167.40",
        [3] = "149.154.175.117",
    };

    /// <summary>DCs whose WebSocket front answers on a known address (the original's dc_redirects).</summary>
    public static readonly IReadOnlyDictionary<int, string> WsTargets = new Dictionary<int, string>
    {
        [2] = "149.154.167.220",
        [4] = "149.154.167.220",
    };

    public const string WsPath = "/apiws";
    public const string FrontingSni = "sprinthost.ru";

    /// <summary>Cloudflare proxy domains of the original, stored shifted there too.</summary>
    private static readonly string[] CfEncoded =
    {
        "virkgj.com", "vmmzovy.com", "mkuosckvso.com", "zaewayzmplad.com", "twdmbzcm.com",
        "awzwsldi.com", "clngqrflngqin.com", "tjacxbqtj.com", "bxaxtxmrw.com", "dmohrsgmohcrwb.com",
        "vwbmtmoi.com", "khgrre.com", "ulihssf.com", "tmhqsdqmfpmk.com", "xwuwoqbm.com",
        "orgcnunpj.com", "zhkuldz.com", "zypoljnslxa.com", "efabnxaowuzs.com", "zaftuzsftqdq.com",
    };

    public static IReadOnlyList<string> CfDomains { get; } = CfEncoded.Select(DecodeCfDomain).ToArray();

    public static string DecodeCfDomain(string s)
    {
        if (!s.EndsWith(".com", StringComparison.Ordinal)) return s;
        var p = s[..^4];
        var n = p.Count(char.IsAsciiLetter);
        var sb = new StringBuilder();
        foreach (var c in p)
        {
            if (!char.IsAsciiLetter(c)) { sb.Append(c); continue; }
            var a = char.IsAsciiLetterLower(c) ? 'a' : 'A';
            sb.Append((char)(((c - a - n) % 26 + 26) % 26 + a));
        }
        return sb + ".co.uk";
    }

    public static IReadOnlyList<string> WsDomains(int dc, bool media)
    {
        if (dc == 203) dc = 2;
        return media
            ? new[] { $"kws{dc}-1.web.telegram.org", $"kws{dc}.web.telegram.org" }
            : new[] { $"kws{dc}.web.telegram.org" };
    }

    public sealed record ClientInit(int Dc, bool Media, bool TestDc, uint Proto, byte[] PrekeyAndIv)
    {
        public short DcIndex => (short)(Media ? -Dc : Dc);
    }

    /// <summary>Reads the DC and protocol from the client's 64-byte init; null for a wrong secret or protocol.</summary>
    public static ClientInit? ParseInit(ReadOnlySpan<byte> handshake, ReadOnlySpan<byte> secret) => ParseInit(handshake, secret, false);

    /// <summary>A plain obfuscated2 client without an MTProxy secret, as Telegram talks through SOCKS5.</summary>
    public static ClientInit? ParseInitPlain(ReadOnlySpan<byte> handshake) => ParseInit(handshake, default, true);

    private static byte[] ClientKey(ReadOnlySpan<byte> prekey, ReadOnlySpan<byte> secret, bool plain) =>
        plain ? prekey.ToArray() : SHA256.HashData(Concat(prekey, secret));

    private static ClientInit? ParseInit(ReadOnlySpan<byte> handshake, ReadOnlySpan<byte> secret, bool noSecret)
    {
        if (handshake.Length < HandshakeLength) return null;
        var prekeyAndIv = handshake.Slice(SkipLength, PrekeyLength + IvLength).ToArray();
        var key = ClientKey(prekeyAndIv.AsSpan(0, PrekeyLength), secret, noSecret);
        var plain = new AesCtr(key, prekeyAndIv.AsSpan(PrekeyLength, IvLength)).Transform(handshake[..HandshakeLength]);
        var proto = BinaryPrimitives.ReadUInt32LittleEndian(plain.AsSpan(ProtoTagPos));
        if (proto is not (Abridged or Intermediate or PaddedIntermediate)) return null;
        var dcIdx = BinaryPrimitives.ReadInt16LittleEndian(plain.AsSpan(DcIdxPos));
        var dc = Math.Abs((int)dcIdx);
        var test = dc >= 10000;
        if (test) dc -= 10000;
        return new ClientInit(dc, dcIdx < 0, test, proto, prekeyAndIv);
    }

    /// <summary>Our init towards Telegram: random bytes that avoid the reserved starts, with the tail encrypted.</summary>
    public static byte[] RelayInit(uint proto, short dcIdx, Func<int, byte[]>? random = null)
    {
        random ??= RandomNumberGenerator.GetBytes;
        byte[] rnd;
        while (true)
        {
            rnd = random(HandshakeLength);
            if (rnd[0] == 0xEF) continue;
            var start = BinaryPrimitives.ReadUInt32BigEndian(rnd);
            if (start is 0x48454144 or 0x504F5354 or 0x47455420 or 0xEEEEEEEE or 0xDDDDDDDD or 0x16030102 or 0x4F505449) continue;
            if (rnd[4] == 0 && rnd[5] == 0 && rnd[6] == 0 && rnd[7] == 0) continue;
            break;
        }
        var stream = new AesCtr(rnd.AsSpan(SkipLength, PrekeyLength).ToArray(), rnd.AsSpan(SkipLength + PrekeyLength, IvLength)).Transform(rnd);
        var tail = new byte[8];
        BinaryPrimitives.WriteUInt32LittleEndian(tail, proto);
        BinaryPrimitives.WriteInt16LittleEndian(tail.AsSpan(4), dcIdx);
        random(2).AsSpan(0, 2).CopyTo(tail.AsSpan(6));
        var result = (byte[])rnd.Clone();
        for (var i = 0; i < 8; i++) result[ProtoTagPos + i] = (byte)(tail[i] ^ stream[ProtoTagPos + i] ^ rnd[ProtoTagPos + i]);
        return result;
    }

    public sealed class Ciphers
    {
        public required AesCtr ClientDecrypt { get; init; }
        public required AesCtr ClientEncrypt { get; init; }
        public required AesCtr TelegramEncrypt { get; init; }
        public required AesCtr TelegramDecrypt { get; init; }
    }

    public static Ciphers BuildCiphers(byte[] clientPrekeyAndIv, ReadOnlySpan<byte> secret, byte[] relayInit) =>
        BuildCiphers(clientPrekeyAndIv, secret, relayInit, false);

    public static Ciphers BuildCiphersPlain(byte[] clientPrekeyAndIv, byte[] relayInit) =>
        BuildCiphers(clientPrekeyAndIv, default, relayInit, true);

    private static Ciphers BuildCiphers(byte[] clientPrekeyAndIv, ReadOnlySpan<byte> secret, byte[] relayInit, bool plain)
    {
        var decKey = ClientKey(clientPrekeyAndIv.AsSpan(0, PrekeyLength), secret, plain);
        var reversed = Enumerable.Reverse(clientPrekeyAndIv).ToArray();
        var encKey = ClientKey(reversed.AsSpan(0, PrekeyLength), secret, plain);
        var clientDecrypt = new AesCtr(decKey, clientPrekeyAndIv.AsSpan(PrekeyLength, IvLength));
        var clientEncrypt = new AesCtr(encKey, reversed.AsSpan(PrekeyLength, IvLength));
        clientDecrypt.Transform(new byte[HandshakeLength]);

        var relay = relayInit.AsSpan(SkipLength, PrekeyLength + IvLength).ToArray();
        var relayReversed = Enumerable.Reverse(relay).ToArray();
        var telegramEncrypt = new AesCtr(relay.AsSpan(0, PrekeyLength).ToArray(), relay.AsSpan(PrekeyLength, IvLength));
        var telegramDecrypt = new AesCtr(relayReversed.AsSpan(0, PrekeyLength).ToArray(), relayReversed.AsSpan(PrekeyLength, IvLength));
        telegramEncrypt.Transform(new byte[HandshakeLength]);
        return new Ciphers { ClientDecrypt = clientDecrypt, ClientEncrypt = clientEncrypt, TelegramEncrypt = telegramEncrypt, TelegramDecrypt = telegramDecrypt };
    }

    public static string NewSecret() => Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();

    public static bool IsValidSecret(string? secret) =>
        secret is { Length: 32 } && secret.All(Uri.IsHexDigit);

    public static bool IsValidPort(int port) => port is >= 1024 and <= 65535;

    public static string Link(string host, int port, string secret) =>
        $"tg://proxy?server={host}&port={port.ToString(CultureInfo.InvariantCulture)}&secret={secret}";

    private static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b)
    {
        var r = new byte[a.Length + b.Length];
        a.CopyTo(r);
        b.CopyTo(r.AsSpan(a.Length));
        return r;
    }
}

/// <summary>AES-256-CTR with a 128-bit big-endian counter, as Python's cryptography does it.</summary>
public sealed class AesCtr
{
    private readonly Aes aes;
    private readonly byte[] counter = new byte[16];
    private readonly byte[] block = new byte[16];
    private int used = 16;

    public AesCtr(byte[] key, ReadOnlySpan<byte> iv)
    {
        aes = Aes.Create();
        aes.Key = key;
        iv.CopyTo(counter);
    }

    public byte[] Transform(ReadOnlySpan<byte> data)
    {
        var output = new byte[data.Length];
        Transform(data, output);
        return output;
    }

    public void Transform(ReadOnlySpan<byte> data, Span<byte> output)
    {
        for (var i = 0; i < data.Length; i++)
        {
            if (used == 16)
            {
                aes.EncryptEcb(counter, block, PaddingMode.None);
                for (var j = 15; j >= 0; j--) if (++counter[j] != 0) break;
                used = 0;
            }
            output[i] = (byte)(data[i] ^ block[used++]);
        }
    }
}

/// <summary>Splits the upstream byte stream into whole MTProto transport packets, one WebSocket frame each.</summary>
public sealed class MtProtoSplitter
{
    private readonly uint proto;
    private readonly List<byte> cipher = new();
    private readonly List<byte> plain = new();
    private bool disabled;

    public MtProtoSplitter(uint proto) => this.proto = proto;

    public List<byte[]> Split(ReadOnlySpan<byte> chunk, ReadOnlySpan<byte> plainChunk)
    {
        var parts = new List<byte[]>();
        if (chunk.IsEmpty) return parts;
        if (disabled) { parts.Add(chunk.ToArray()); return parts; }
        cipher.AddRange(chunk.ToArray());
        plain.AddRange(plainChunk.ToArray());
        var offset = 0;
        while (offset < cipher.Count)
        {
            var length = NextLength(offset, cipher.Count - offset);
            if (length == null) break;
            if (length <= 0)
            {
                parts.Add(cipher.GetRange(offset, cipher.Count - offset).ToArray());
                offset = cipher.Count;
                disabled = true;
                break;
            }
            parts.Add(cipher.GetRange(offset, length.Value).ToArray());
            offset += length.Value;
        }
        if (offset > 0)
        {
            cipher.RemoveRange(0, offset);
            plain.RemoveRange(0, offset);
        }
        return parts;
    }

    public List<byte[]> Flush()
    {
        var parts = new List<byte[]>();
        if (cipher.Count == 0) return parts;
        parts.Add(cipher.ToArray());
        cipher.Clear();
        plain.Clear();
        return parts;
    }

    private int? NextLength(int offset, int available)
    {
        if (available <= 0) return null;
        if (proto == TelegramProxy.Abridged)
        {
            var first = plain[offset];
            int payload, header;
            if (first is 0x7F or 0xFF)
            {
                if (available < 4) return null;
                payload = (plain[offset + 1] | plain[offset + 2] << 8 | plain[offset + 3] << 16) * 4;
                header = 4;
            }
            else
            {
                payload = (first & 0x7F) * 4;
                header = 1;
            }
            if (payload <= 0) return 0;
            return available < header + payload ? null : header + payload;
        }
        if (proto is TelegramProxy.Intermediate or TelegramProxy.PaddedIntermediate)
        {
            if (available < 4) return null;
            var payload = (int)((uint)(plain[offset] | plain[offset + 1] << 8 | plain[offset + 2] << 16 | plain[offset + 3] << 24) & 0x7FFFFFFF);
            if (payload <= 0) return 0;
            return available < 4 + payload ? null : 4 + payload;
        }
        return 0;
    }
}

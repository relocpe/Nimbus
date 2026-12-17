using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;

namespace Nimbus.Core;

/// <summary>One port for HTTP CONNECT / plain HTTP (Wi-Fi proxy on a phone) and SOCKS5 (Telegram), local network only.</summary>
public static class LanProxy
{
    public const int DefaultPort = 8080;

    public enum Kind { Socks5, Http }

    /// <summary>SOCKS5 opens with its version byte; anything else is read as an HTTP request.</summary>
    public static Kind Detect(byte first) => first == 5 ? Kind.Socks5 : Kind.Http;

    private static readonly (uint Net, int Bits)[] PrivateV4 =
        new[] { "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "127.0.0.0/8" }.Select(Cidr).ToArray();

    private static readonly (uint Net, int Bits)[] TelegramV4 = new[]
    {
        "91.108.4.0/22", "91.108.8.0/22", "91.108.12.0/22", "91.108.16.0/22", "91.108.20.0/22", "91.108.56.0/22",
        "91.105.192.0/23", "95.161.64.0/20", "149.154.160.0/20", "185.76.151.0/24",
    }.Select(Cidr).ToArray();

    private static (uint, int) Cidr(string s)
    {
        var parts = s.Split('/');
        return (V4(parts[0])!.Value, int.Parse(parts[1]));
    }

    public static uint? V4(string s)
    {
        var parts = s.Split('.');
        if (parts.Length != 4) return null;
        uint v = 0;
        foreach (var p in parts)
        {
            if (p.Length is 0 or > 3 || !p.All(char.IsAsciiDigit)) return null;
            var n = uint.Parse(p);
            if (n > 255) return null;
            v = v << 8 | n;
        }
        return v;
    }

    private static bool In(uint v, (uint Net, int Bits) r)
    {
        var mask = r.Bits == 0 ? 0u : uint.MaxValue << (32 - r.Bits);
        return (v & mask) == (r.Net & mask);
    }

    /// <summary>Clients we serve: private and link-local ranges (and loopback), nothing from outside.</summary>
    public static bool IsAllowedClient(string address)
    {
        var a = address.ToLowerInvariant();
        var pct = a.IndexOf('%');
        if (pct >= 0) a = a[..pct];
        if (a.StartsWith("::ffff:")) a = a[7..];
        if (V4(a) is uint v) return PrivateV4.Any(r => In(v, r));
        if (!a.Contains(':') || !IPAddress.TryParse(a, out var ip) || ip.AddressFamily != AddressFamily.InterNetworkV6) return false;
        if (IPAddress.IsLoopback(ip)) return true;
        var b = ip.GetAddressBytes();
        return (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) || (b[0] & 0xfe) == 0xfc;
    }

    public static bool IsAllowedClient(IPAddress address) =>
        IsAllowedClient(address.IsIPv4MappedToIPv6 ? address.MapToIPv4().ToString() : address.ToString());

    public static bool IsTelegram(string address) => V4(address) is uint v && TelegramV4.Any(r => In(v, r));

    public sealed record HttpRequest(bool Connect, string Host, int Port, string Forward);

    public static (string Host, int Port)? SplitHostPort(string s, int defaultPort)
    {
        var host = s;
        var port = defaultPort;
        if (s.StartsWith('['))
        {
            var end = s.IndexOf(']');
            if (end < 0) return null;
            host = s[1..end];
            var rest = s[(end + 1)..];
            if (rest.StartsWith(':') && !int.TryParse(rest[1..], out port)) return null;
        }
        else
        {
            var colon = s.LastIndexOf(':');
            if (colon >= 0)
            {
                host = s[..colon];
                if (!int.TryParse(s[(colon + 1)..], out port)) return null;
            }
        }
        if (host.Length == 0 || port is <= 0 or > 65535) return null;
        return (host, port);
    }

    public static HttpRequest? ParseHttp(string head)
    {
        var lines = head.Split("\r\n").ToList();
        var first = lines[0].Split(' ', StringSplitOptions.RemoveEmptyEntries);
        lines.RemoveAt(0);
        if (first.Length != 3) return null;
        if (first[0].Equals("CONNECT", StringComparison.OrdinalIgnoreCase))
        {
            var target = SplitHostPort(first[1], 443);
            return target is { } t ? new HttpRequest(true, t.Host, t.Port, "") : null;
        }
        if (!first[1].StartsWith("http://", StringComparison.OrdinalIgnoreCase)) return null;
        var rest = first[1][7..];
        var slash = rest.IndexOf('/');
        var authority = slash < 0 ? rest : rest[..slash];
        var path = slash < 0 ? "/" : rest[slash..];
        if (SplitHostPort(authority, 80) is not { } target2) return null;
        var headers = lines.Where(l => l.Length > 0
            && !l.StartsWith("proxy-connection:", StringComparison.OrdinalIgnoreCase)
            && !l.StartsWith("proxy-authorization:", StringComparison.OrdinalIgnoreCase));
        var forward = string.Join("\r\n", new[] { first[0] + " " + path + " " + first[2] }.Concat(headers)) + "\r\n\r\n";
        return new HttpRequest(false, target2.Host, target2.Port, forward);
    }

    /// <summary>Opens Telegram's "add proxy" screen when scanned with the phone camera.</summary>
    public static string TelegramLink(string host, int port) => $"tg://socks?server={host}&port={port}";
}

using System.Security.Cryptography;
using Nimbus.Core;
using Xunit;

namespace Nimbus.Core.Tests;

public class LanProxyTests
{
    [Theory]
    [InlineData("192.168.1.20")]
    [InlineData("10.0.0.7")]
    [InlineData("172.16.4.1")]
    [InlineData("172.31.255.254")]
    [InlineData("169.254.3.3")]
    [InlineData("127.0.0.1")]
    [InlineData("::1")]
    [InlineData("fe80::1%12")]
    [InlineData("fd12::5")]
    [InlineData("::ffff:192.168.0.9")]
    public void PrivateClientsAllowed(string ip) => Assert.True(LanProxy.IsAllowedClient(ip));

    [Theory]
    [InlineData("203.0.113.7")]
    [InlineData("172.32.0.1")]
    [InlineData("172.15.255.255")]
    [InlineData("192.169.0.1")]
    [InlineData("11.0.0.1")]
    [InlineData("2001:db8::1")]
    [InlineData("::ffff:203.0.113.7")]
    [InlineData("")]
    [InlineData("192.168.1")]
    [InlineData("192.168.1.256")]
    public void OutsideClientsRefused(string ip) => Assert.False(LanProxy.IsAllowedClient(ip));

    [Fact]
    public void MappedAddress() => Assert.True(LanProxy.IsAllowedClient(System.Net.IPAddress.Parse("192.168.5.5").MapToIPv6()));

    [Fact]
    public void DetectsProtocol()
    {
        Assert.Equal(LanProxy.Kind.Socks5, LanProxy.Detect(5));
        Assert.Equal(LanProxy.Kind.Http, LanProxy.Detect((byte)'C'));
        Assert.Equal(LanProxy.Kind.Http, LanProxy.Detect((byte)'G'));
    }

    [Fact]
    public void TelegramRanges()
    {
        Assert.True(LanProxy.IsTelegram("149.154.167.51"));
        Assert.True(LanProxy.IsTelegram("91.108.56.130"));
        Assert.False(LanProxy.IsTelegram("203.0.113.9"));
        Assert.False(LanProxy.IsTelegram("fd00::1"));
    }

    [Fact]
    public void ParsesHttp()
    {
        Assert.Equal(new LanProxy.HttpRequest(true, "www.youtube.com", 443, ""),
            LanProxy.ParseHttp("CONNECT www.youtube.com:443 HTTP/1.1\r\nHost: www.youtube.com:443\r\n\r\n"));
        Assert.Equal("2001:db8::1", LanProxy.ParseHttp("CONNECT [2001:db8::1]:8443 HTTP/1.1\r\n\r\n")?.Host);
        Assert.Equal(new LanProxy.HttpRequest(false, "example.com", 80, "GET /a?b=1 HTTP/1.1\r\nHost: example.com\r\n\r\n"),
            LanProxy.ParseHttp("GET http://example.com/a?b=1 HTTP/1.1\r\nHost: example.com\r\nProxy-Connection: keep-alive\r\n\r\n"));
        Assert.Equal("GET / HTTP/1.1\r\n\r\n", LanProxy.ParseHttp("GET http://203.0.113.4:8081 HTTP/1.1\r\n\r\n")?.Forward);
        Assert.Null(LanProxy.ParseHttp("GET /index.html HTTP/1.1\r\n\r\n"));
        Assert.Null(LanProxy.ParseHttp("CONNECT host:0 HTTP/1.1\r\n\r\n"));
        Assert.Null(LanProxy.ParseHttp("garbage"));
    }

    [Fact]
    public void TelegramLink() =>
        Assert.Equal("tg://socks?server=192.168.1.20&port=8080", LanProxy.TelegramLink("192.168.1.20", 8080));

    [Fact]
    public void PlainClientInit()
    {
        var h = new byte[64];
        for (var i = 0; i < 64; i++) h[i] = (byte)(i * 37 + 11);
        var ks = new AesCtr(h[8..40], h.AsSpan(40, 16)).Transform(new byte[64]);
        byte[] want = { 0xEE, 0xEE, 0xEE, 0xEE, 0x02, 0x00, 0, 0 };
        for (var i = 0; i < 8; i++) h[56 + i] = (byte)(want[i] ^ ks[56 + i]);
        Assert.Equal(2, TelegramProxy.ParseInitPlain(h)?.Dc);
        Assert.Null(TelegramProxy.ParseInit(h, RandomNumberGenerator.GetBytes(16)));
        Assert.NotNull(TelegramProxy.BuildCiphersPlain(h[8..56], TelegramProxy.RelayInit(0xEEEEEEEE, 2)));
    }
}

public class QrCodeTests
{
    // reference matrices from python-qrcode (byte mode, level L, mask 0, no border)
    private static readonly string[] Link =
    {
        "#######..#..##.##..##.#######",
        "#.....#...####.###.#..#.....#",
        "#.###.#.###.#.#....#..#.###.#",
        "#.###.#..###....#.....#.###.#",
        "#.###.#...#....##..##.#.###.#",
        "#.....#..#...#.#..##..#.....#",
        "#######.#.#.#.#.#.#.#.#######",
        "........###.##.###...........",
        "###.#####.##.##..##..##...#..",
        "#..#.#..#.##..#.#.#..##...###",
        "###...##.#....#.#.#..###.#..#",
        ".##........#.#...#.#...#.#.##",
        ".#....#.#...###..###.###.....",
        ".#.#.#...#.####.#.....#...#.#",
        ".##..####..##.#..#....##.#..#",
        ".##.#..##.#.##..##.#.##.#...#",
        ".##..###.###..#####..###.#.##",
        ".#.###...###....###...##.#.##",
        "#.##.###.....#..#.#..###.#.##",
        ".####....#.#...#.#######...#.",
        "#.##.###....#....########..##",
        "........#..###..#...#...#.#.#",
        "#######.##.##.#.##.##.#.##.##",
        "#.....#.###.###.##.##...#..#.",
        "#.###.#.####..#.###.#####....",
        "#.###.#..#.#..#..####...##.##",
        "#.###.#.#.#..#..###.#..###..#",
        "#.....#.#.##...#.#..#...#..#.",
        "#######.###.#....######....##",
    };

    private static readonly string[] Short =
    {
        "#######...#.#.#######",
        "#.....#.....#.#.....#",
        "#.###.#.#.#...#.###.#",
        "#.###.#.....#.#.###.#",
        "#.###.#..#.##.#.###.#",
        "#.....#..###..#.....#",
        "#######.#.#.#.#######",
        "........#.#..........",
        "###.#####.#.###...#..",
        ".##....#..##.#.#.####",
        ".#########.#.###.####",
        "..##.......###.###.#.",
        "#..#.##.#.##.###..#..",
        "........#.#...#...###",
        "#######.###.#...#..##",
        "#.....#.###...#...###",
        "#.###.#.##..#.#.#.#.#",
        "#.###.#..#.#.#.#.#.#.",
        "#.###.#.####.###.##.#",
        "#.....#.##.###.###.#.",
        "#######.#..#.###.####",
    };

    private static string[] Rows(bool[,] m)
    {
        var size = m.GetLength(0);
        var rows = new string[size];
        for (var y = 0; y < size; y++)
        {
            var chars = new char[size];
            for (var x = 0; x < size; x++) chars[x] = m[y, x] ? '#' : '.';
            rows[y] = new string(chars);
        }
        return rows;
    }

    [Fact]
    public void MatchesReferenceLink() => Assert.Equal(Link, Rows(QrCode.Encode("tg://socks?server=192.168.1.20&port=8080")!));

    [Fact]
    public void MatchesReferenceShort() => Assert.Equal(Short, Rows(QrCode.Encode("hi")!));

    [Fact]
    public void FormatBits() => Assert.Equal(0b111011111000100, QrCode.FormatBits());

    [Fact]
    public void SizesAndLimits()
    {
        Assert.Equal(21, QrCode.Encode("")!.GetLength(0));
        Assert.Equal(37, QrCode.Encode(new string('a', 106))!.GetLength(0));
        Assert.Null(QrCode.Encode(new string('a', 107)));
        Assert.Equal(25, QrCode.Encode(new string('a', 32))!.GetLength(0));
        Assert.Equal(29, QrCode.Encode(new string('a', 33))!.GetLength(0));
    }
}

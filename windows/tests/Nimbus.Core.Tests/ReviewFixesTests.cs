using System.Buffers.Binary;
using System.Text;
using Nimbus.Core;
using Xunit;

namespace Nimbus.Core.Tests;

public class StrategyCoverageTests
{
    private static string PayloadDir
    {
        get
        {
            var dir = AppContext.BaseDirectory;
            while (!Directory.Exists(Path.Combine(dir, "macos", "Payload"))) dir = Path.GetDirectoryName(dir)!;
            return Path.Combine(dir, "macos", "Payload");
        }
    }

    public static IEnumerable<object[]> Strategies() =>
        Directory.GetFiles(Path.Combine(PayloadDir, "strategies"), "*.conf.in").Select(f => new object[] { Path.GetFileName(f) });

    private static Dictionary<string, List<string>> Profiles(string file)
    {
        var args = EngineArguments.Build(File.ReadAllText(Path.Combine(PayloadDir, "strategies", file)), @"C:\PD\Nimbus", @"C:\PD\Nimbus\lists",
            @"C:\PD\Nimbus\lua", EngineArguments.IpsetPath("loaded", @"C:\PD\Nimbus", @"C:\PD\Nimbus\lists"), youtubeWsMode: "ws-disorder");
        var profiles = new Dictionary<string, List<string>>();
        List<string>? current = null;
        foreach (var a in args)
        {
            if (a == "--new") { current = null; continue; }
            if (a.StartsWith("--name=", StringComparison.Ordinal))
            {
                current = new List<string>();
                profiles[a["--name=".Length..]] = current;
            }
            current?.Add(a);
        }
        return profiles;
    }

    [Theory]
    [MemberData(nameof(Strategies))]
    public void QuicTakesGoogleList(string file)
    {
        var p = Profiles(file);
        Assert.Contains(p["Domain Quic"], a => a.EndsWith(@"\list-google.txt", StringComparison.Ordinal));
        Assert.Contains(p["Domain Quic"], a => a is "--filter-udp=443" or "--filter-l7=quic");
    }

    [Theory]
    [MemberData(nameof(Strategies))]
    public void GoogleOverTcpHasAProfile(string file)
    {
        var p = Profiles(file);
        var google = p.Where(kv => kv.Key is "Youtube" or "Domain TLS").SelectMany(kv => kv.Value);
        Assert.Contains(google, a => a.EndsWith(@"\list-google.txt", StringComparison.Ordinal));
        if (p.TryGetValue("Youtube", out var youtube))
        {
            Assert.Contains("--filter-tcp=443", youtube);
            Assert.Contains(youtube, a => a.EndsWith(@"\list-google.txt", StringComparison.Ordinal));
        }
    }

    [Theory]
    [MemberData(nameof(Strategies))]
    public void TelegramAndDohHostsRideDomainTls(string file)
    {
        var p = Profiles(file);
        Assert.Contains(@"--hostlist=C:\PD\Nimbus\lists\" + EngineArguments.NimbusHostlist, p["Domain TLS"]);
    }

    [Theory]
    [MemberData(nameof(Strategies))]
    public void NimbusListComesRightAfterEveryUserHostlist(string file)
    {
        var args = EngineArguments.Build(File.ReadAllText(Path.Combine(PayloadDir, "strategies", file)), @"C:\PD\Nimbus", @"C:\PD\Nimbus\lists",
            @"C:\PD\Nimbus\lua", EngineArguments.IpsetPath("loaded", @"C:\PD\Nimbus", @"C:\PD\Nimbus\lists"), youtubeWsMode: "ws-disorder");
        var user = 0;
        for (var i = 0; i < args.Count; i++)
        {
            if (!args[i].StartsWith("--hostlist=", StringComparison.Ordinal) || !args[i].EndsWith(@"\list-general-user.txt", StringComparison.Ordinal)) continue;
            user++;
            Assert.True(i + 1 < args.Count && args[i + 1] == @"--hostlist=C:\PD\Nimbus\lists\" + EngineArguments.NimbusHostlist,
                $"{file}: list-nimbus does not follow {args[i]}");
        }
        Assert.True(user >= 1, $"{file}: no user hostlist");
    }

    [Theory]
    [MemberData(nameof(Strategies))]
    public void DiscordProfilesArePresent(string file)
    {
        var p = Profiles(file);
        Assert.True(p.ContainsKey("Discord Voice"), $"{file}: no Discord Voice profile");
        Assert.True(p.ContainsKey("Discord Media"), $"{file}: no Discord Media profile");
    }

    [Fact]
    public void AllStrategiesAreListed()
    {
        var files = Directory.GetFiles(Path.Combine(PayloadDir, "strategies"), "*.conf.in").Select(f => Path.GetFileName(f).Replace(".conf.in", "")).OrderBy(n => n, StringComparer.Ordinal).ToArray();
        var listed = File.ReadAllLines(Path.Combine(PayloadDir, "strategies.tsv")).Where(l => l.Length > 0).Select(l => l.Split('\t')[0]).OrderBy(n => n, StringComparer.Ordinal).ToArray();
        Assert.Equal(listed, files);
    }

    [Fact]
    public void NimbusListCoversProxyAndDnsHosts()
    {
        var hosts = File.ReadAllLines(Path.Combine(PayloadDir, "default-lists", EngineArguments.NimbusHostlist)).Where(l => l.Length > 0).ToHashSet();
        Assert.Contains("web.telegram.org", hosts);
        foreach (var cf in TelegramProxy.CfDomains) Assert.Contains(cf, hosts);
        foreach (var s in EncryptedDns.Servers) Assert.Contains(s.Host, hosts);
    }
}

public class EncryptedDnsTests
{
    private static byte[] Query(ushort id, string name, ushort type = 1, ushort flags = 0x0100)
    {
        var bytes = new List<byte>();
        var header = new byte[12];
        BinaryPrimitives.WriteUInt16BigEndian(header, id);
        BinaryPrimitives.WriteUInt16BigEndian(header.AsSpan(2), flags);
        BinaryPrimitives.WriteUInt16BigEndian(header.AsSpan(4), 1);
        bytes.AddRange(header);
        foreach (var label in name.Split('.'))
        {
            bytes.Add((byte)label.Length);
            bytes.AddRange(Encoding.ASCII.GetBytes(label));
        }
        bytes.Add(0);
        bytes.AddRange(new byte[] { (byte)(type >> 8), (byte)type, 0, 1 });
        return bytes.ToArray();
    }

    [Fact]
    public void ParsesAQuestion()
    {
        var q = EncryptedDns.ParseQuery(Query(0xBEEF, "WWW.Example.com", 28));
        Assert.NotNull(q);
        Assert.Equal(0xBEEF, q!.Id);
        Assert.Equal("www.example.com", q.Name);
        Assert.Equal(28, q.Type);
    }

    [Fact]
    public void RefusesResponsesTruncatedAndCompressedQuestions()
    {
        Assert.Null(EncryptedDns.ParseQuery(Query(1, "example.com", flags: 0x8180)));
        Assert.Null(EncryptedDns.ParseQuery(Query(1, "example.com")[..15]));
        Assert.Null(EncryptedDns.ParseQuery(new byte[5]));
        var compressed = Query(1, "example.com");
        compressed[12] = 0xC0;
        Assert.Null(EncryptedDns.ParseQuery(compressed));
    }

    [Fact]
    public void DohGetsIdZeroAndTheClientGetsItsIdBack()
    {
        var query = Query(0x1234, "example.com");
        var doh = EncryptedDns.ForDoh(query);
        Assert.Equal(0, BinaryPrimitives.ReadUInt16BigEndian(doh));
        Assert.Equal(query[2..], doh[2..]);
        var back = EncryptedDns.WithId(doh, 0x1234);
        Assert.Equal(query, back);
    }

    [Fact]
    public void ServFailKeepsIdAndQuestion()
    {
        var query = Query(0x4242, "blocked.example");
        var fail = EncryptedDns.ServFail(query);
        Assert.Equal(0x4242, BinaryPrimitives.ReadUInt16BigEndian(fail));
        Assert.Equal(2, fail[3] & 0x0F);
        Assert.True((fail[2] & 0x80) != 0);
        Assert.Equal(query.Length, fail.Length);
        Assert.True(EncryptedDns.IsResponseTo(fail, query));
    }

    [Fact]
    public void RotationFallsBackAndComesBack()
    {
        var now = new DateTime(2026, 12, 17, 6, 0, 0, DateTimeKind.Utc);
        var r = new DohRotation(3);
        Assert.Equal(new[] { 0, 1, 2 }, r.Order(now));
        r.Failure(0, now);
        Assert.Equal(new[] { 1, 2, 0 }, r.Order(now));
        r.Success(2);
        Assert.Equal(2, r.Order(now)[0]);
        r.Failure(1, now);
        r.Failure(2, now);
        // all cooling down: still all three, none dropped
        Assert.Equal(3, r.Order(now).Count);
        Assert.Equal(new[] { 2, 0, 1 }, r.Order(now + DohRotation.Cooldown + TimeSpan.FromSeconds(1)));
    }

    [Fact]
    public void BackupRoundTripsAndNeverRestoresLoopback()
    {
        var b = new EncryptedDns.Backup(new List<(string, IReadOnlyList<string>)>
        {
            ("Wi-Fi", new[] { "192.0.2.53", "203.0.113.53" }),
            ("Ethernet", Array.Empty<string>()),
        });
        var parsed = EncryptedDns.Backup.Parse(b.Format());
        Assert.Equal(2, parsed.Entries.Count);
        Assert.Equal(new[] { "192.0.2.53", "203.0.113.53" }, parsed.Entries[0].Servers);
        Assert.Empty(parsed.Entries[1].Servers);
        Assert.Empty(EncryptedDns.Backup.Parse("Wi-Fi\t127.0.0.1\n").Entries[0].Servers);
        Assert.Empty(EncryptedDns.Backup.Parse("").Entries);
    }

    [Theory]
    [InlineData(true, false, true, false, false, EncryptedDns.Step.Apply)]
    [InlineData(true, false, true, true, false, EncryptedDns.Step.None)]
    [InlineData(true, false, true, true, true, EncryptedDns.Step.Reapply)]
    [InlineData(true, true, true, true, false, EncryptedDns.Step.Restore)]
    [InlineData(true, true, true, false, false, EncryptedDns.Step.None)]
    [InlineData(false, false, true, true, false, EncryptedDns.Step.Restore)]
    [InlineData(true, false, false, true, false, EncryptedDns.Step.Restore)]
    [InlineData(false, false, false, false, false, EncryptedDns.Step.None)]
    public void PlanRestoresWheneverOursIsNotWanted(bool enabled, bool vpn, bool running, bool applied, bool changed, EncryptedDns.Step step) =>
        Assert.Equal(step, EncryptedDns.Plan(enabled, vpn, running, applied, changed));
}

public class SiteCheckTests
{
    [Theory]
    [InlineData("https://www.Example.com/path?q=1", "example.com")]
    [InlineData("example.com", "example.com")]
    [InlineData("www.example.com", "example.com")]
    [InlineData("http://sub.example.com:8080/", "sub.example.com")]
    [InlineData("пример.рф", "xn--e1afmkfd.xn--p1ai")]
    [InlineData("https://www.пример.рф/", "xn--e1afmkfd.xn--p1ai")]
    [InlineData("www.com", "www.com")]
    [InlineData("example.com.", "example.com")]
    [InlineData("203.0.113.7", "203.0.113.7")]
    [InlineData("203.0.113.0/24", null)]
    [InlineData("not a site", null)]
    [InlineData("", null)]
    public void NormalizesTarget(string input, string? expected) => Assert.Equal(expected, SiteCheck.Target(input));

    private static Dictionary<SiteStep, SiteResult> R(SiteResult dns, SiteResult tcp, SiteResult tls, SiteResult quic) =>
        new() { [SiteStep.Dns] = dns, [SiteStep.Tcp] = tcp, [SiteStep.Tls] = tls, [SiteStep.Quic] = quic };

    [Fact]
    public void VerdictNamesTheFirstBlockedStep()
    {
        Assert.Contains("DNS", SiteCheck.Verdict(R(SiteResult.Substituted, SiteResult.Ok, SiteResult.Ok, SiteResult.Ok)));
        Assert.Contains("имени", SiteCheck.Verdict(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Blocked, SiteResult.Ok)));
        Assert.Contains("QUIC", SiteCheck.Verdict(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Ok, SiteResult.Timeout)));
        Assert.Contains("недоступен", SiteCheck.Verdict(R(SiteResult.Ok, SiteResult.Timeout, SiteResult.Skipped, SiteResult.Skipped)));
        Assert.Equal("Сайт открывается.", SiteCheck.Verdict(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Ok, SiteResult.Ok)));
        Assert.Equal("", SiteCheck.Verdict(R(SiteResult.Ok, SiteResult.Pending, SiteResult.Pending, SiteResult.Pending)));
    }

    [Fact]
    public void OffersTheListOnlyForNameBlocks()
    {
        Assert.True(SiteCheck.OfferAdd(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Blocked, SiteResult.Ok)));
        Assert.True(SiteCheck.OfferAdd(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Ok, SiteResult.Timeout)));
        Assert.False(SiteCheck.OfferAdd(R(SiteResult.Ok, SiteResult.Timeout, SiteResult.Skipped, SiteResult.Skipped)));
        Assert.False(SiteCheck.OfferAdd(R(SiteResult.Ok, SiteResult.Ok, SiteResult.Ok, SiteResult.Ok)));
    }
}

public class ReviewFixLogicTests
{
    [Fact]
    public void EngineErrorsAreRussianAndShort()
    {
        var denied = EngineErrors.Explain("winws2 не запустился.\nerror opening filter: access denied");
        Assert.True(denied.OfferDiagnostics);
        Assert.Contains("антивирус", denied.Text);
        Assert.DoesNotContain("access denied", denied.Text);
        Assert.True(EngineErrors.Explain("The operation couldn't be completed. (OSStatus error -60006.)").Silent);
        Assert.Contains("правила", EngineErrors.Explain("nimbus: pf did not load the redirect rules").Text);
        Assert.Equal("Список не найден", EngineErrors.Explain("Список не найден").Text);
    }

    [Fact]
    public void UpdateWithoutDigestIsRefused()
    {
        var hash = new string('a', 64);
        Assert.NotNull(UpdateIntegrity.Check(null, hash));
        Assert.NotNull(UpdateIntegrity.Check("", hash));
        Assert.NotNull(UpdateIntegrity.Check("md5:abc", hash));
        Assert.NotNull(UpdateIntegrity.Check("sha256:abc", hash));
        Assert.NotNull(UpdateIntegrity.Check("sha256:" + new string('b', 64), hash));
        Assert.Null(UpdateIntegrity.Check("sha256:" + hash.ToUpperInvariant(), hash));
    }

    [Theory]
    [InlineData(false, true, 1, UpdateRollback.Decision.Confirmed)]
    [InlineData(true, true, 10, UpdateRollback.Decision.Wait)]
    [InlineData(true, false, 1, UpdateRollback.Decision.Wait)]
    [InlineData(true, false, 5, UpdateRollback.Decision.Rollback)]
    [InlineData(true, true, 91, UpdateRollback.Decision.Rollback)]
    public void RollbackWhenTheNewVersionNeverConfirms(bool pending, bool alive, int seconds, UpdateRollback.Decision expected) =>
        Assert.Equal(expected, UpdateRollback.Decide(pending, alive, TimeSpan.FromSeconds(seconds)));

    [Theory]
    [InlineData(null, null, "B", 0, 10, DefaultListRefresh.Decision.Replace)]
    [InlineData("B", "B", "B", 10, 10, DefaultListRefresh.Decision.Keep)]
    [InlineData("B", null, "B", 10, 10, DefaultListRefresh.Decision.Record)]
    [InlineData("A", "A", "B", 8, 10, DefaultListRefresh.Decision.Replace)]
    [InlineData("U", "A", "B", 9, 10, DefaultListRefresh.Decision.Keep)]
    [InlineData("A", null, "B", 8, 10, DefaultListRefresh.Decision.Replace)]
    [InlineData("A", null, "B", 30, 10, DefaultListRefresh.Decision.Keep)]
    public void DefaultListsRefreshUnlessEdited(string? current, string? recorded, string bundled, int lines, int bundledLines, DefaultListRefresh.Decision expected) =>
        Assert.Equal(expected, DefaultListRefresh.Decide(current, recorded, bundled, lines, bundledLines));

    [Fact]
    public void BackgroundFaultNeedsTwoFailures()
    {
        var d = new FaultDebounce();
        Assert.False(d.Report(false, visible: false));
        Assert.True(d.Report(false, visible: false));
        Assert.False(d.Report(true, visible: false));
        Assert.True(d.Report(false, visible: true));
    }

    [Fact]
    public void RestartBacksOffAndGivesUp()
    {
        var t = new DateTime(2026, 12, 17, 6, 0, 0);
        var b = new RestartBackoff();
        Assert.Equal(TimeSpan.Zero, b.Next(t));
        b.Attempted(t);
        Assert.Equal(TimeSpan.FromSeconds(4), b.Next(t));
        Assert.Equal(TimeSpan.Zero, b.Next(t.AddSeconds(5)));
        for (var i = 1; i < RestartBackoff.MaxAttempts; i++) b.Attempted(t.AddSeconds(i * 70));
        Assert.Null(b.Next(t.AddSeconds(400)));
        Assert.Equal(TimeSpan.Zero, b.Next(t.AddMinutes(30)));
    }

    [Fact]
    public void TcpDnsFramingRoundTrips()
    {
        var msg = new byte[] { 0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0, 3, 119, 119, 119, 0, 0, 1, 0, 1 };
        var framed = EncryptedDns.FrameTcp(msg);
        Assert.Equal(msg.Length + 2, framed.Length);
        Assert.Equal(0, framed[0]);
        Assert.Equal(msg.Length, framed[1]);
        var withTrail = framed.Concat(new byte[] { 0xAA }).ToArray();
        Assert.True(EncryptedDns.TryUnframeTcp(withTrail, out var decoded, out var consumed));
        Assert.Equal(msg, decoded);
        Assert.Equal(framed.Length, consumed);
        Assert.False(EncryptedDns.TryUnframeTcp(framed.AsSpan(0, 5), out _, out _));
    }
}

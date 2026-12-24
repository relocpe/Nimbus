using System.Net;
using Nimbus.Core;
using Xunit;

namespace Nimbus.Core.Tests;

public class YoutubeDnsTests
{
    private sealed class Fake
    {
        public Dictionary<string, string[]> Records = new();
        public Dictionary<string, HashSet<string>> Live = new();
        public int Probes;
        public DateTime Now = new(2026, 12, 24, 0, 0, 0, DateTimeKind.Utc);
        public bool EngineActive = true;
        public HashSet<string> FailFirst = new();

        public YoutubeDnsRouter Router() => new(
            host => Task.FromResult<IReadOnlyList<IPAddress>>((Records.TryGetValue(host, out var r) ? r : Array.Empty<string>()).Select(IPAddress.Parse).ToList()),
            (ip, sni) =>
            {
                Interlocked.Increment(ref Probes);
                var key = $"{sni}@{ip}";
                lock (FailFirst) { if (FailFirst.Remove(key)) return Task.FromResult(false); }
                return Task.FromResult(Live.TryGetValue(sni, out var set) && set.Contains(ip.ToString()));
            },
            () => Now,
            () => EngineActive);
    }

    private static byte[] Answer(byte[] query, params string[] ips)
    {
        var r = DnsWire.Empty(query).ToList();
        r[7] = (byte)ips.Length;
        foreach (var ip in ips)
        {
            r.AddRange(new byte[] { 0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4 });
            r.AddRange(IPAddress.Parse(ip).GetAddressBytes());
        }
        return r.ToArray();
    }

    private static int Rcode(byte[] r) => r[3] & 0x0F;
    private static int Answers(byte[] r) => (r[6] << 8) | r[7];

    [Theory]
    [InlineData("youtube.com")]
    [InlineData("www.youtube.com")]
    [InlineData("m.youtube.com")]
    [InlineData("music.youtube.com")]
    [InlineData("youtu.be")]
    [InlineData("youtubei.googleapis.com")]
    [InlineData("yt3.ggpht.com")]
    [InlineData("WWW.YouTube.com")]
    [InlineData("www.youtube.com.")]
    public void FrontendDomainsMatch(string host) => Assert.Equal(YoutubeDnsKind.Frontend, YoutubeDnsRouter.Classify(host));

    [Theory]
    [InlineData("rr1---sn-a5mekn7r.googlevideo.com")]
    [InlineData("rr12---sn-4g5ednld.googlevideo.com")]
    [InlineData("RR3---SN-ABC.googlevideo.com")]
    public void GgcNodesMatch(string host) => Assert.Equal(YoutubeDnsKind.Ggc, YoutubeDnsRouter.Classify(host));

    [Theory]
    [InlineData("redirector.googlevideo.com")]
    [InlineData("rr---sn-x.googlevideo.com")]
    [InlineData("r1---sn-x.googlevideo.com")]
    [InlineData("rr1---sn-x.googlevideo.com.example.org")]
    [InlineData("i.ytimg.com")]
    [InlineData("www.gstatic.com")]
    [InlineData("discord.com")]
    [InlineData("studio.youtube.com")]
    [InlineData("googlevideo.com")]
    public void OtherDomainsDoNotMatch(string host) => Assert.Equal(YoutubeDnsKind.None, YoutubeDnsRouter.Classify(host));

    [Fact]
    public void WireFormat()
    {
        var q = DnsWire.BuildQuery("www.youtube.com", 1, 0xBEEF);
        Assert.Equal(new EncryptedDns.Question(0xBEEF, "www.youtube.com", 1), EncryptedDns.ParseQuery(q));
        var a = DnsWire.AnswerA(q, IPAddress.Parse("203.0.113.20"), 60);
        Assert.Equal(0xBE, a[0]);
        Assert.Equal(0xEF, a[1]);
        Assert.Equal(0, Rcode(a));
        Assert.Equal(1, Answers(a));
        Assert.Equal(new[] { "203.0.113.20" }, DnsWire.ARecords(a).Select(x => x.ToString()));
        Assert.Equal(new[] { "203.0.113.1", "203.0.113.2" }, DnsWire.ARecords(Answer(q, "203.0.113.1", "203.0.113.2")).Select(x => x.ToString()));
        var nx = DnsWire.NxDomain(q);
        Assert.Equal(3, Rcode(nx));
        Assert.Equal(0, Answers(nx));
        Assert.Equal(0xBE, nx[0]);
        var empty = DnsWire.Empty(q);
        Assert.Equal(0, Rcode(empty));
        Assert.Equal(0, Answers(empty));
    }

    [Fact]
    public async Task OverridesWhenUpstreamFailsAndCandidateWorks()
    {
        var f = new Fake
        {
            Records = { ["www.youtube.com"] = new[] { "203.0.113.10" }, ["i.ytimg.com"] = new[] { "203.0.113.20" }, ["www.gstatic.com"] = new[] { "203.0.113.21" } },
            Live = { ["www.youtube.com"] = new() { "203.0.113.20", "203.0.113.21" } },
        };
        var r = f.Router();
        var q = DnsWire.BuildQuery("www.youtube.com", 1);
        var up = Answer(q, "203.0.113.10");
        var d = await r.DecideAsync("www.youtube.com", 1, up);
        Assert.Equal(new YoutubeDnsDecision(YoutubeDnsAction.Address, IPAddress.Parse("203.0.113.20")), d);
        Assert.Equal(new[] { "203.0.113.20" }, DnsWire.ARecords(YoutubeDnsRouter.Apply(q, up, d)).Select(x => x.ToString()));

        var q6 = DnsWire.BuildQuery("m.youtube.com", 28);
        Assert.Equal(YoutubeDnsAction.Empty, (await r.DecideAsync("m.youtube.com", 28, DnsWire.Empty(q6))).Action);
        var qh = DnsWire.BuildQuery("youtu.be", 65);
        Assert.Equal(YoutubeDnsAction.Empty, (await r.DecideAsync("youtu.be", 65, DnsWire.Empty(qh))).Action);

        var before = f.Probes;
        await r.DecideAsync("music.youtube.com", 1, up);
        Assert.Equal(before, f.Probes);

        f.Now += TimeSpan.FromMinutes(13);
        await r.DecideAsync("music.youtube.com", 1, up);
        Assert.True(f.Probes > before);
    }

    [Fact]
    public async Task KeepsUpstreamWhenItWorks()
    {
        var f = new Fake
        {
            Records = { ["www.youtube.com"] = new[] { "203.0.113.10" }, ["i.ytimg.com"] = new[] { "203.0.113.20" } },
            Live = { ["www.youtube.com"] = new() { "203.0.113.10", "203.0.113.20" } },
        };
        var r = f.Router();
        var q = DnsWire.BuildQuery("www.youtube.com", 1);
        var up = Answer(q, "203.0.113.10");
        var d = await r.DecideAsync("www.youtube.com", 1, up);
        Assert.Equal(YoutubeDnsAction.Pass, d.Action);
        Assert.Equal(up, YoutubeDnsRouter.Apply(q, up, d));
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync("www.youtube.com", 28, up)).Action);
    }

    [Fact]
    public async Task FallsBackWhenNothingWorks()
    {
        var f = new Fake
        {
            Records = { ["www.youtube.com"] = new[] { "203.0.113.10" }, ["i.ytimg.com"] = new[] { "203.0.113.20" }, ["www.gstatic.com"] = new[] { "203.0.113.21" } },
        };
        var r = f.Router();
        var q = DnsWire.BuildQuery("www.youtube.com", 1);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync("www.youtube.com", 1, Answer(q, "203.0.113.10"))).Action);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync("www.youtube.com", 28, Answer(q))).Action);
    }

    [Fact]
    public async Task UnrelatedNamesAreNotProbed()
    {
        var f = new Fake();
        var q = DnsWire.BuildQuery("i.ytimg.com", 1);
        Assert.Equal(YoutubeDnsAction.Pass, (await f.Router().DecideAsync("i.ytimg.com", 1, Answer(q, "203.0.113.20"))).Action);
        Assert.Equal(0, f.Probes);
    }

    [Fact]
    public async Task DeadGgcNodeGetsNxDomainUntilTtlEnds()
    {
        var f = new Fake { Records = { ["www.gstatic.com"] = new[] { "203.0.113.99" } }, Live = { ["www.gstatic.com"] = new() { "203.0.113.99" }, ["rr2---sn-live.googlevideo.com"] = new() { "203.0.113.30" } } };
        var r = f.Router();
        const string dead = "rr1---sn-dead.googlevideo.com";
        var qd = DnsWire.BuildQuery(dead, 1);
        var d = await r.DecideAsync(dead, 1, Answer(qd, "203.0.113.40"));
        Assert.Equal(YoutubeDnsAction.NxDomain, d.Action);
        Assert.Equal(3, Rcode(YoutubeDnsRouter.Apply(qd, Answer(qd, "203.0.113.40"), d)));

        var probes = f.Probes;
        Assert.Equal(YoutubeDnsAction.NxDomain, (await r.DecideAsync(dead, 28, DnsWire.Empty(qd))).Action);
        Assert.Equal(YoutubeDnsAction.NxDomain, (await r.DecideAsync(dead, 1, Answer(qd, "203.0.113.40"))).Action);
        Assert.Equal(probes, f.Probes);

        f.Now += TimeSpan.FromMinutes(6);
        f.Live[dead] = new() { "203.0.113.40" };
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(dead, 1, Answer(qd, "203.0.113.40"))).Action);
        Assert.True(f.Probes > probes);

        const string live = "rr2---sn-live.googlevideo.com";
        var ql = DnsWire.BuildQuery(live, 1);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(live, 1, Answer(ql, "203.0.113.30"))).Action);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(live, 28, DnsWire.Empty(ql))).Action);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync("rr9---sn-unknown.googlevideo.com", 28, DnsWire.Empty(ql))).Action);
    }

    [Fact]
    public async Task SafetyValvePausesSuppressionAfterManyDeadNodes()
    {
        var f = new Fake();
        f.Records["www.gstatic.com"] = new[] { "203.0.113.99" };
        f.Live["www.gstatic.com"] = new() { "203.0.113.99" };
        var r = f.Router();
        var actions = new List<YoutubeDnsAction>();
        for (var i = 1; i <= 10; i++)
        {
            var h = $"rr{i}---sn-bad{i}.googlevideo.com";
            var qh = DnsWire.BuildQuery(h, 1);
            actions.Add((await r.DecideAsync(h, 1, Answer(qh, $"203.0.113.{50 + i}"))).Action);
        }
        Assert.All(actions.Take(8), a => Assert.Equal(YoutubeDnsAction.NxDomain, a));
        Assert.Equal(YoutubeDnsAction.Pass, actions[8]);
        Assert.Equal(YoutubeDnsAction.Pass, actions[9]);
        var q1 = DnsWire.BuildQuery("rr1---sn-bad1.googlevideo.com", 1);
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync("rr1---sn-bad1.googlevideo.com", 1, Answer(q1, "203.0.113.51"))).Action);

        f.Now += TimeSpan.FromMinutes(11);
        Assert.Equal(YoutubeDnsAction.NxDomain, (await r.DecideAsync("rr1---sn-bad1.googlevideo.com", 1, Answer(q1, "203.0.113.51"))).Action);
    }

    [Fact]
    public async Task FalseDeadProtectionSkipsWhenEngineOffOrControlDownAndRetriesOnce()
    {
        var f = new Fake();
        f.Records["www.gstatic.com"] = new[] { "203.0.113.99" };
        f.Live["www.gstatic.com"] = new() { "203.0.113.99" };
        f.EngineActive = false;
        var r = f.Router();
        const string host = "rr5---sn-off.googlevideo.com";
        var qh = DnsWire.BuildQuery(host, 1);

        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(host, 1, Answer(qh, "203.0.113.70"))).Action);
        Assert.Equal(0, f.Probes);

        f.EngineActive = true;
        f.Live["www.gstatic.com"] = new();
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(host, 1, Answer(qh, "203.0.113.70"))).Action);

        f.Live["www.gstatic.com"] = new() { "203.0.113.99" };
        Assert.Equal(YoutubeDnsAction.NxDomain, (await r.DecideAsync(host, 1, Answer(qh, "203.0.113.70"))).Action);

        f.Live[host] = new() { "203.0.113.70" };
        r.ResetCache();
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(host, 1, Answer(qh, "203.0.113.70"))).Action);

        const string flaky = "rr6---sn-flaky.googlevideo.com";
        var qf = DnsWire.BuildQuery(flaky, 1);
        f.Live[flaky] = new() { "203.0.113.71" };
        f.FailFirst.Add($"{flaky}@203.0.113.71");
        Assert.Equal(YoutubeDnsAction.Pass, (await r.DecideAsync(flaky, 1, Answer(qf, "203.0.113.71"))).Action);
    }
}

using Xunit;
using System.Net;
using Nimbus.Core;

namespace Nimbus.Core.Tests;

public class DnsSubstitutionTests
{
    [Fact]
    public void RealSystemAnswersAreOk()
    {
        var v = DnsSubstitution.Classify(new[] { new DnsSample(true, true, true, true), new DnsSample(true, true, false, false) });
        Assert.Equal(DnsVerdict.Ok, v);
    }

    [Fact]
    public void SystemElsewhereWhileDohIsRealIsSubstituted()
    {
        var v = DnsSubstitution.Classify(new[] { new DnsSample(true, true, true, true), new DnsSample(true, false, true, true) });
        Assert.Equal(DnsVerdict.Substituted, v);
    }

    [Fact]
    public void SystemNotResolvingWhileDohDoesIsSubstituted()
    {
        Assert.Equal(DnsVerdict.Substituted, DnsSubstitution.Classify(new[] { new DnsSample(false, false, true, true) }));
    }

    [Fact]
    public void SiteDownEverywhereIsUnknown()
    {
        Assert.Equal(DnsVerdict.Unknown, DnsSubstitution.Classify(new[] { new DnsSample(true, false, true, false), new DnsSample(false, false, false, false) }));
    }

    [Fact]
    public void ParsesDohJson()
    {
        var json = """{"Status":0,"Answer":[{"name":"discord.com","type":5,"data":"x.cdn."},{"name":"x.cdn.","type":1,"data":"203.0.113.10"}]}""";
        var ips = DnsSubstitution.ParseDohJson(json);
        Assert.Single(ips);
        Assert.Equal(IPAddress.Parse("203.0.113.10"), ips[0]);
        Assert.Empty(DnsSubstitution.ParseDohJson("not json"));
    }

    [Fact]
    public void PrivateAndLoopbackAreBogus()
    {
        Assert.True(DnsSubstitution.IsBogus(IPAddress.Loopback));
        Assert.True(DnsSubstitution.IsBogus(IPAddress.Parse("203.0.113.5")) == false);
        Assert.True(DnsSubstitution.IsBogus(IPAddress.Parse("192.168.1.1")));
        Assert.True(DnsSubstitution.IsBogus(IPAddress.Parse("10.0.0.1")));
    }
}


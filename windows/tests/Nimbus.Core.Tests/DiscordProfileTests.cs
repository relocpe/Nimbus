using Nimbus.Core;
using Xunit;

public class DiscordProfileTests
{
    private const string Base = @"C:\ProgramData\Nimbus";
    private const string Lists = @"C:\ProgramData\Nimbus\lists";
    private const string Ipset = @"C:\ProgramData\Nimbus\ipset-none.txt";
    private const string DiscordList = @"C:\ProgramData\Nimbus\lists\ipset-discord.txt";
    private const string ValveList = @"C:\ProgramData\Nimbus\lists\ipset-valve.txt";
    private const string Template = "--filter-udp=443\n--dpi-desync=fake\n--new\n--filter-tcp=80,443\n--ipset-exclude=\"@LISTS@/ipset-exclude-user.txt\"\n--dpi-desync=fake\n";

    private static string Payload(string name) => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "payload", name));

    private static List<string> Build(string? game = null, bool leaveAlone = false) =>
        EngineArguments.Build(Template, Base, Lists, Ipset, gameFilterMode: game, leaveAlone: leaveAlone, discordTemplate: Payload("discord-media.conf.in"));

    [Fact]
    public void WithoutTheTemplateNothingChanges()
    {
        var args = EngineArguments.Build(Template, Base, Lists, Ipset);
        Assert.DoesNotContain(args, a => a.Contains("ipset-discord.txt"));
    }

    [Fact]
    public void DiscordProfilesComeAfterTheStrategyAndBeforeTheGameProfiles()
    {
        var args = Build(GameFilterModes.Games);
        var strategyLast = args.LastIndexOf("--dpi-desync=fake", args.IndexOf("--filter-tcp=80,443"));
        var discordTcp = args.IndexOf("--filter-tcp=443,2053,2083,2087,2096,8443");
        var gameTcp = args.IndexOf("--filter-tcp=" + GameFilterModes.GamesTcp);
        Assert.True(strategyLast >= 0 && discordTcp > strategyLast);
        Assert.True(gameTcp > discordTcp);
        Assert.Equal("--new", args[discordTcp - 1]);
        Assert.Equal("--new", args[gameTcp - 1]);
        Assert.Equal("--ipset=" + DiscordList, args[discordTcp + 1]);
    }

    [Fact]
    public void BothDiscordProfilesUseTheDiscordList()
    {
        var args = Build();
        Assert.Equal(2, args.Count(a => a == "--ipset=" + DiscordList));
        Assert.Contains("--filter-udp=443", args.Skip(args.IndexOf("--ipset=" + DiscordList)));
    }

    [Fact]
    public void GameProfilesLeaveDiscordAlone()
    {
        var args = Build(GameFilterModes.Wide);
        var game = args.Skip(args.IndexOf("--filter-tcp=" + GameFilterModes.WidePorts)).ToList();
        Assert.Equal(2, game.Count(a => a == "--ipset-exclude=" + DiscordList));
    }

    [Fact]
    public void ValveIsExcludedWhereverTheUserExcludeIs()
    {
        var args = Build(GameFilterModes.Games);
        var user = args.Count(a => a.EndsWith("ipset-exclude-user.txt"));
        Assert.True(user >= 4);
        Assert.Equal(user, args.Count(a => a == "--ipset-exclude=" + ValveList));
        for (var i = 0; i < args.Count; i++)
        {
            if (args[i].EndsWith("ipset-exclude-user.txt"))
            {
                Assert.EndsWith("ipset-all-user.txt", args[i + 1]);
                Assert.Equal("--ipset-exclude=" + ValveList, args[i + 2]);
            }
        }
    }

    [Fact]
    public void LeaveAloneStillStartsEveryProfile()
    {
        var args = Build(GameFilterModes.Games, leaveAlone: true);
        Assert.Equal(args.Count(a => a == "--new") + 1, args.Count(a => a.EndsWith(EngineArguments.LeaveAloneFile)));
    }

    [Fact]
    public void EveryStrategyGetsTheDiscordProfilesOnce()
    {
        var dir = Path.Combine(AppContext.BaseDirectory, "payload", "strategies");
        foreach (var file in Directory.GetFiles(dir, "*.conf.in"))
        {
            foreach (var game in new[] { null, GameFilterModes.Games, GameFilterModes.Wide })
            {
                var args = EngineArguments.Build(File.ReadAllText(file), Base, Lists, Ipset, gameFilterMode: game, wfIface: 7, leaveAlone: true,
                    discordTemplate: Payload("discord-media.conf.in"));
                Assert.Equal(1, args.Count(a => a == "--filter-tcp=443,2053,2083,2087,2096,8443"));
                Assert.Equal(2, args.Count(a => a == "--ipset=" + DiscordList));
                Assert.Equal(args.Count(a => a.EndsWith("ipset-exclude-user.txt")), args.Count(a => a == "--ipset-exclude=" + ValveList));
                Assert.Equal(args.Count(a => a == "--new") + 1, args.Count(a => a.EndsWith(EngineArguments.LeaveAloneFile)));
                foreach (var a in args)
                {
                    Assert.StartsWith("--", a);
                    Assert.DoesNotContain("@", a);
                    Assert.DoesNotContain("\"", a);
                }
            }
        }
    }

    [Fact]
    public void ShippedListsAreRegisteredAndWellFormed()
    {
        foreach (var name in EngineArguments.BuiltInIpsets)
        {
            Assert.Contains(name, ListCatalog.Names);
            var lines = File.ReadAllLines(Path.Combine(AppContext.BaseDirectory, "payload", "default-lists", name)).Where(l => l.Trim().Length > 0).ToList();
            Assert.True(lines.Count >= 10, name);
            foreach (var line in lines) Assert.True(LeaveAlone.TryNormalize(line, out _) && line.Contains('/') && !line.Contains(':'), line);
        }
    }
}

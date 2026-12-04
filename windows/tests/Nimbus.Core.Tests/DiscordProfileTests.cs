using Nimbus.Core;
using Xunit;

/// <summary>Flowseal 2.0 / zapret2 strategy assembly (Discord profiles are inside each template).</summary>
public class Zapret2StrategyTests
{
    private const string Base = @"C:\ProgramData\Nimbus";
    private const string Lists = @"C:\ProgramData\Nimbus\lists";
    private const string Lua = @"C:\ProgramData\Nimbus\lua";
    private const string Ipset = @"C:\ProgramData\Nimbus\ipset-none.txt";
    private const string ValveList = @"C:\ProgramData\Nimbus\lists\ipset-valve.txt";

  private static List<string> Build(string? game = null, string? youtubeWs = null, bool leaveAlone = false) =>
        EngineArguments.Build(
            File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "payload", "strategies", StrategyCatalog.DefaultId + ".conf.in")),
            Base, Lists, Lua, Ipset, gameFilterMode: game, youtubeWsMode: youtubeWs, leaveAlone: leaveAlone);

    [Fact]
    public void StartsWithWinDivertOut()
    {
        var args = Build();
        Assert.StartsWith("--wf-tcp-out=", args[0]);
        Assert.StartsWith("--wf-udp-out=", args[1]);
        Assert.Contains(args, a => a.StartsWith("--lua-init=", StringComparison.Ordinal));
    }

    [Fact]
    public void YoutubeWsProfileIsInjectedByDefault()
    {
        var args = Build();
        Assert.Contains("--name=GooglevideoWS", args);
        Assert.Contains("--hostlist-domains=googlevideo.com", args);
    }

    [Fact]
    public void YoutubeWsCanBeDisabled()
    {
        var args = Build(youtubeWs: YoutubeWsModes.Disabled);
        Assert.DoesNotContain(args, a => a.Contains("GooglevideoWS"));
    }

    [Fact]
    public void GameFilterExpandsWinDivertPorts()
    {
        var args = Build(GameFilterModes.Games);
        Assert.Contains(GameFilterModes.GamesTcp, args[0]);
        Assert.Contains(GameFilterModes.GamesUdp, args[1]);
        Assert.Contains("--name=GameFilter TCP", args);
    }

    [Fact]
    public void ValveIsExcludedWhereverTheUserExcludeIs()
    {
        var args = Build(GameFilterModes.Games);
        var user = args.Count(a => a.EndsWith("ipset-exclude-user.txt"));
        Assert.True(user >= 1);
        Assert.Equal(user, args.Count(a => a == "--ipset-exclude=" + ValveList));
    }

    [Fact]
    public void LeaveAloneAddsVpnExcludeOnTemplateI()
    {
        var args = Build(leaveAlone: true);
        Assert.Contains(args, a => a.EndsWith(EngineArguments.LeaveAloneFile));
    }

    [Fact]
    public void EveryStrategyTranslatesWithoutPlaceholders()
    {
        var dir = Path.Combine(AppContext.BaseDirectory, "payload", "strategies");
        foreach (var file in Directory.GetFiles(dir, "*.conf.in"))
        {
            var args = EngineArguments.Build(File.ReadAllText(file), Base, Lists, Lua, Ipset, gameFilterMode: GameFilterModes.Games, wfIface: 7,
                youtubeWsMode: YoutubeWsModes.WsDisorder, leaveAlone: true);
            foreach (var a in args)
            {
                Assert.StartsWith("--", a);
                Assert.DoesNotContain("@", a.StartsWith("--lua-init=@", StringComparison.Ordinal) ? a.Replace("--lua-init=@", "--lua-init=") : a);
                Assert.DoesNotContain("\"", a);
            }
            Assert.Contains(args, a => a == "--name=Discord Media");
        }
    }
}
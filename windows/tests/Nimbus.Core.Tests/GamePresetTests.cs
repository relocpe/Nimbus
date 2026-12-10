using Nimbus.Core;
using Xunit;

public class GamePresetTests
{
    private const string Base = @"C:\ProgramData\Nimbus";
    private const string Lists = @"C:\ProgramData\Nimbus\lists";
    private const string Lua = @"C:\ProgramData\Nimbus\lua";
    private const string Ipset = @"C:\ProgramData\Nimbus\lists\ipset-all.txt";
    private const string Bf6 = "--ipset=" + Lists + @"\ipset-game-bf6.txt";

    private static string Payload(string name) => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "payload", name));

    private static IReadOnlyList<GamePreset> Catalog => GamePresets.Parse(Payload("games/games.tsv"));

    private static List<string> Build(string? game, params string[] presets) =>
        EngineArguments.Build(Payload("strategies/" + StrategyCatalog.DefaultId + ".conf.in"), Base, Lists, Lua, Ipset,
            gameFilterMode: game, gamePresetIpsets: GamePresets.IpsetFiles(Catalog, presets));

    [Fact]
    public void CatalogHasBattlefield6()
    {
        var bf6 = Assert.Single(Catalog, p => p.Id == "bf6");
        Assert.Equal("Battlefield 6", bf6.Name);
        Assert.Equal("ipset-game-bf6.txt", bf6.IpsetFile);
    }

    [Fact]
    public void Bf6FileHasTheSubnetsAndEveryLineParses()
    {
        var lines = Payload("games/ipset-game-bf6.txt").Split('\n', StringSplitOptions.RemoveEmptyEntries);
        Assert.Equal(new[] { "3.41.0.0/20", "5.60.104.0/20", "18.96.50.0/20", "34.104.35.0/23", "3.41.14.0/24" }, lines);
        Assert.All(lines, l => Assert.Equal(HostKind.IPv4, HostEntry.Parse(l)!.Kind));
    }

    [Fact]
    public void PresetOnAddsItsIpsetNextToTheUserOne()
    {
        var args = Build(GameFilterModes.Wide, "bf6");
        var user = args.Count(a => a.EndsWith("ipset-all-user.txt"));
        Assert.True(user >= 1);
        Assert.Equal(user, args.Count(a => a == Bf6));
        var at = args.FindIndex(a => a.EndsWith("ipset-all-user.txt"));
        Assert.Equal("--ipset=" + Ipset, args[at - 1]);
        Assert.Equal(Bf6, args[at + 1]);
    }

    [Fact]
    public void PresetStaysOutOfDomainProfiles()
    {
        var args = Build(GameFilterModes.Wide, "bf6");
        var i = args.IndexOf("--template=i");
        var end = args.IndexOf("--new", i);
        Assert.DoesNotContain(Bf6, args.Skip(i).Take(end - i));
    }

    [Fact]
    public void PresetOffLeavesNoTrace()
    {
        var args = Build(GameFilterModes.Wide);
        Assert.DoesNotContain(args, a => a.Contains("ipset-game-"));
        Assert.Equal(Build(GameFilterModes.Wide, "bf6").Count - Build(GameFilterModes.Wide, "bf6").Count(a => a == Bf6), args.Count);
    }

    [Fact]
    public void PresetNeedsGameFilter()
    {
        Assert.DoesNotContain(Build(GameFilterModes.Off, "bf6"), a => a.Contains("ipset-game-"));
    }

    [Fact]
    public void PresetDoesNotTouchValve()
    {
        var withPreset = Build(GameFilterModes.Wide, "bf6").Where(a => !a.Contains("ipset-game-"));
        Assert.Equal(Build(GameFilterModes.Wide), withPreset);
    }

    [Fact]
    public void UnknownPresetIsIgnored()
    {
        Assert.Equal(Build(GameFilterModes.Wide), Build(GameFilterModes.Wide, "nope"));
    }

    [Fact]
    public void ParseSkipsBadRows()
    {
        var list = GamePresets.Parse("# games\nbf6\tBattlefield 6\tipset-game-bf6.txt\nbad id\tX\tipset-game-x.txt\nx\tX\t..\\evil.txt\nx\tX\tother.txt\ncs\tCS\tipset-game-cs.txt\r\n");
        Assert.Equal(new[] { "bf6", "cs" }, list.Select(p => p.Id));
    }

    [Fact]
    public void SelectionRoundTrips()
    {
        var on = GamePresets.Toggle(Array.Empty<string>(), "bf6", true);
        Assert.Equal(new[] { "bf6" }, GamePresets.ParseSelection(GamePresets.FormatSelection(on)));
        Assert.Empty(GamePresets.Toggle(on, "bf6", false));
    }
}

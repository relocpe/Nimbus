using System.Text.Json;
using System.Text.Json.Nodes;
using Nimbus.Core;
using Xunit;

public class PanelBridgeTests
{
    private static readonly PanelBridge.StrategyItem[] Strategies =
    {
        new("general-simple-fake", "general (SIMPLE FAKE)"),
        new("general-alt3", "general (ALT3)"),
        new("general-fake-tls-auto-alt3", "general (FAKE TLS AUTO ALT3)"),
    };

    private static PanelBridge.Snapshot Problem => new()
    {
        Phase = "problem",
        Title = "YouTube не отвечает",
        Subtitle = "С 10:41 · Discord работает",
        Since = "проверено 14 с назад",
        SwitchOn = true,
        ToggleDetail = "Работает 2 ч 14 мин",
        DiscordShape = "ok",
        DiscordText = "42 мс",
        YouTubeShape = "bad",
        YouTubeText = "нет ответа",
        StrategyName = "general (ALT3)",
        SelectedStrategyId = "general-alt3",
        Strategies = Strategies,
    };

    private static JsonNode Fixture(string name) =>
        JsonNode.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fixtures", name)))!;

    [Fact]
    public void ProblemStateMatchesTheSharedFixture()
    {
        var line = PanelBridge.Line(PanelBridge.From(Problem));
        Assert.DoesNotContain('\n', line);
        var got = JsonNode.Parse(line)!.AsObject();
        var want = Fixture("state-win-problem.json").AsObject();
        Assert.Equal(want.Select(p => p.Key).OrderBy(k => k), got.Select(p => p.Key).OrderBy(k => k));
        foreach (var (key, value) in want)
            Assert.True(JsonNode.DeepEquals(value, got[key]), $"{key}: got {got[key]?.ToJsonString()}, expected {value?.ToJsonString()}");
    }

    [Fact]
    public void KeepsCyrillicReadableAndKeysSnakeCase()
    {
        var line = PanelBridge.Line(PanelBridge.From(Problem with { ReduceMotion = true }));
        Assert.Contains("\"title\":\"YouTube не отвечает\"", line);
        Assert.Contains("\"reduce_motion\":true", line);
        Assert.Contains("\"dark\":null", line);
        Assert.StartsWith("{\"phase\"", line.Replace("{\"type\":\"state\",", "{"));
    }

    [Theory]
    [InlineData("ok", "ok")]
    [InlineData("bad", "bad")]
    [InlineData("off", "off")]
    [InlineData("chk", "checking")]
    public void MapsRowShapes(string kind, string shape) => Assert.Equal(shape, PanelBridge.Shape(kind));

    [Fact]
    public void BusyLocksTheSwitchAndStrategyAndSpinsUpdate()
    {
        var s = PanelBridge.From(Problem with { Busy = true, UpdatingLists = true, CanUpdateLists = false, FullTestEnabled = false });
        Assert.False(s.Toggle.Enabled);
        Assert.False(s.Strategy.Enabled);
        var update = s.Actions.Single(a => a.Id == "update");
        Assert.True(update.Busy);
        Assert.False(update.Enabled);
        Assert.False(s.Actions.Single(a => a.Id == "test").Enabled);
        Assert.True(s.Pick.Accent);
    }

    [Fact]
    public void ParsesEvents()
    {
        Assert.Equal(new PanelBridge.Ready(1), PanelBridge.Parse("{\"type\":\"ready\",\"version\":1}"));
        Assert.Equal(new PanelBridge.Action("toggle", null), PanelBridge.Parse("{\"type\":\"action\",\"id\":\"toggle\"}"));
        Assert.Equal(new PanelBridge.Action("strategy", "general-alt3"), PanelBridge.Parse("{\"type\":\"action\",\"id\":\"strategy\",\"value\":\"general-alt3\"}"));
        Assert.Equal(new PanelBridge.Hidden("blur"), PanelBridge.Parse("{\"type\":\"hidden\",\"reason\":\"blur\"}"));
        Assert.IsType<PanelBridge.Shown>(PanelBridge.Parse("{\"type\":\"shown\"}"));
        Assert.Null(PanelBridge.Parse("not json"));
        Assert.Null(PanelBridge.Parse("{\"type\":\"action\"}"));
        Assert.Null(PanelBridge.Parse("[1]"));
    }

    [Fact]
    public void Commands()
    {
        var show = JsonNode.Parse(PanelBridge.Show(10, 20.5, 336, 556, "bottom"))!;
        Assert.Equal("show", (string?)show["type"]);
        Assert.Equal(20.5, (double)show["y"]!);
        Assert.Equal("bottom", (string?)show["align"]);
        Assert.Equal("hide", (string?)JsonNode.Parse(PanelBridge.Hide)!["type"]);
        Assert.Equal("quit", (string?)JsonNode.Parse(PanelBridge.Quit)!["type"]);
    }

    [Fact]
    public void PlacesTheWindowInTheTrayCorner()
    {
        // 1920×1080 at 100 %, taskbar 48 at the bottom
        var bottom = PanelBridge.Place(ScreenEdge.Bottom, 0, 0, 1920, 1032, 336, 556, 18);
        Assert.Equal((1920 - 336 + 6.0, 1032 - 556 + 6.0, "bottom"), bottom);
        var top = PanelBridge.Place(ScreenEdge.Top, 0, 48, 1920, 1080, 336, 556, 18);
        Assert.Equal((1920 - 336 + 6.0, 48 - 6.0, "top"), top);
        var left = PanelBridge.Place(ScreenEdge.Left, 48, 0, 1920, 1080, 336, 556, 18);
        Assert.Equal(48 - 6.0, left.X);
        // a work area shorter than the window: never above its top less the shadow
        var low = PanelBridge.Place(ScreenEdge.Bottom, 0, 0, 1920, 400, 336, 556, 18);
        Assert.Equal(-18.0, low.Y);
    }
}

using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.Unicode;

namespace Nimbus.Core;

/// <summary>
/// The pipe to nimbus-panel (panel/src/protocol.rs): one JSON object per line on stdin/stdout.
/// The app words everything (HudModel) and the panel draws it; presses come back as actions.
/// Mirrors macos/App/PanelBridge.swift; both test against panel/tests/fixtures.
/// </summary>
public static class PanelBridge
{
    public const int Version = 1;

    public sealed record Button(string Id, string Title, string Glyph, string Help, bool Enabled = true, bool Busy = false);
    public sealed record Toggle(bool On, bool Enabled, string Caption, string Hint, string Help);
    public sealed record Service(string Name, string Shape, string Value);
    public sealed record StrategyItem(string Id, string Name);
    public sealed record Strategy(string Name, string Selected, IReadOnlyList<StrategyItem> Items, bool Enabled);
    public sealed record Pick(string Title, bool Accent, bool Enabled, string Hint, string Help);
    public sealed record Notice(string Text, bool Error);

    public sealed record State(
        string Phase, string Title, string Subtitle, string Since,
        IReadOnlyList<Button> Header, Toggle Toggle, IReadOnlyList<Service> Services,
        Strategy Strategy, Pick Pick, IReadOnlyList<Button> Actions, Notice Notice,
        bool? Dark = null, bool ReduceMotion = false, string Platform = "win")
    {
        public string Type => "state";
    }

    /// <summary>What the main page needs from HudModel, already worded there.</summary>
    public sealed record Snapshot
    {
        public string Phase { get; init; } = "off";
        public string Title { get; init; } = "";
        public string Subtitle { get; init; } = "";
        public string Since { get; init; } = "";
        public bool SwitchOn { get; init; }
        public bool Busy { get; init; }
        public string ToggleDetail { get; init; } = "";
        public string DiscordShape { get; init; } = "off";
        public string DiscordText { get; init; } = "";
        public string YouTubeShape { get; init; } = "off";
        public string YouTubeText { get; init; } = "";
        public string StrategyName { get; init; } = "";
        public string SelectedStrategyId { get; init; } = "";
        public IReadOnlyList<StrategyItem> Strategies { get; init; } = Array.Empty<StrategyItem>();
        public string AutoTitle { get; init; } = "Подобрать";
        public bool FindEnabled { get; init; } = true;
        public bool FullTestEnabled { get; init; } = true;
        public bool CanUpdateLists { get; init; } = true;
        public bool UpdatingLists { get; init; }
        public string Notice { get; init; } = "";
        public bool NoticeError { get; init; }
        public bool? Dark { get; init; }
        public bool ReduceMotion { get; init; }
    }

    /// <summary>HudModel's row shapes (ok, bad, chk, off) in the protocol's words.</summary>
    public static string Shape(string kind) => kind switch
    {
        "ok" => "ok",
        "bad" => "bad",
        "off" => "off",
        _ => "checking",
    };

    /// <summary>The main page, worded as MainPage in HudWindow.xaml.</summary>
    public static State From(Snapshot s) => new(
        Phase: s.Phase,
        Title: s.Title,
        Subtitle: s.Subtitle,
        Since: s.Since,
        Header: new[]
        {
            new Button("more", "Ещё", "more", "Ещё (Ctrl+E)"),
            new Button("settings", "Настройки", "settings", "Настройки (Ctrl+,)"),
        },
        Toggle: new Toggle(s.SwitchOn, !s.Busy, s.ToggleDetail, "", "Включить / выключить (Ctrl+Enter)"),
        Services: new[]
        {
            new Service("Discord", Shape(s.DiscordShape), s.DiscordText),
            new Service("YouTube", Shape(s.YouTubeShape), s.YouTubeText),
        },
        Strategy: new Strategy(s.StrategyName, s.SelectedStrategyId, s.Strategies, !s.Busy),
        Pick: new Pick(s.AutoTitle, s.Phase == "problem", s.FindEnabled, "", "Подобрать стратегию (Ctrl+F)"),
        Actions: new[]
        {
            new Button("test", "Тест", "test", "Тест стратегий (Ctrl+T)", s.FullTestEnabled),
            new Button("lists", "Списки", "lists", "Какие сайты идут через обход (Ctrl+L)"),
            new Button("diagnostics", "Диагностика", "diagnostics", "Проверить сеть и службы (Ctrl+D)"),
            new Button("update", "Обновить", "update", "Обновить списки (Ctrl+U)", s.CanUpdateLists, s.UpdatingLists),
        },
        Notice: new Notice(s.Notice, s.NoticeError),
        Dark: s.Dark,
        ReduceMotion: s.ReduceMotion);

    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        DefaultIgnoreCondition = JsonIgnoreCondition.Never,
        Encoder = JavaScriptEncoder.Create(UnicodeRanges.All),
        WriteIndented = false,
    };

    public static string Line(State state) => JsonSerializer.Serialize(state, Options);

    /// <summary><paramref name="x"/>…<paramref name="height"/>: the window in points from the primary display's top-left.</summary>
    public static string Show(double x, double y, double width, double height, string align) =>
        JsonSerializer.Serialize(new { type = "show", x, y, width, height, align }, Options);

    public const string Hide = "{\"type\":\"hide\"}";
    public const string Quit = "{\"type\":\"quit\"}";

    public abstract record Event;
    public sealed record Ready(int Version) : Event;
    public sealed record Action(string Id, string? Value) : Event;
    public sealed record Shown : Event;
    public sealed record Hidden(string Reason) : Event;

    public static Event? Parse(string line)
    {
        try
        {
            using var doc = JsonDocument.Parse(line);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("type", out var type)) return null;
            string? Str(string name) => root.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
            return type.GetString() switch
            {
                "ready" => new Ready(root.TryGetProperty("version", out var v) && v.TryGetInt32(out var n) ? n : 0),
                "action" => Str("id") is { } id ? new Action(id, Str("value")) : null,
                "shown" => new Shown(),
                "hidden" => new Hidden(Str("reason") ?? ""),
                _ => null,
            };
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// The overlay window next to the tray: <paramref name="size"/> (panel plus shadow margin) against the corner of
    /// <paramref name="work"/> on the taskbar side, the panel <paramref name="gap"/> from the work-area edges, as
    /// HudWindow.Reposition places the WPF panel. All in DIPs. Returns the window rect and which edge the panel hugs.
    /// </summary>
    public static (double X, double Y, string Align) Place(ScreenEdge edge, double workLeft, double workTop, double workRight, double workBottom,
        double width, double height, double margin, double gap = 12)
    {
        var inset = gap - margin;
        var x = edge == ScreenEdge.Left ? workLeft + inset : workRight - width - inset;
        var y = edge == ScreenEdge.Top ? workTop + inset : workBottom - height - inset;
        return (Math.Max(workLeft - margin, x), Math.Max(workTop - margin, y), edge == ScreenEdge.Top ? "top" : "bottom");
    }
}

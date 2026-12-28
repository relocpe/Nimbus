using System.Text;

namespace Nimbus.Core;

public sealed record StrategyRestoreState(
    string Strategy,
    string Ipset,
    string GameFilter,
    string YoutubeWs,
    bool Running);

/// <summary>
/// Persists the pre-test strategy and engine state before a strategy sweep so the next launch can restore it
/// if the process crashes or the PC reboots mid-test (Windows counterpart of strategy-test-restore on macOS).
/// </summary>
public static class StrategyTestRestore
{
    public static string Serialize(StrategyRestoreState state)
    {
        var strategy = StrategyCatalog.IsValidId(state.Strategy) ? state.Strategy : StrategyCatalog.DefaultId;
        var ipset = IpsetModes.Normalize(state.Ipset);
        var gameFilter = GameFilterModes.Normalize(state.GameFilter);
        var youtubeWs = YoutubeWsModes.Normalize(state.YoutubeWs);
        var sb = new StringBuilder();
        sb.Append("strategy=").AppendLine(strategy);
        sb.Append("ipset=").AppendLine(ipset);
        sb.Append("gameFilter=").AppendLine(gameFilter);
        sb.Append("youtubeWs=").AppendLine(youtubeWs);
        sb.Append("running=").AppendLine(state.Running ? "1" : "0");
        return sb.ToString();
    }

    public static StrategyRestoreState? Parse(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        string? strategy = null, ipset = null, gameFilter = null, youtubeWs = null;
        bool? running = null;
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim();
            if (line.Length == 0) continue;
            var eq = line.IndexOf('=');
            if (eq <= 0) continue;
            var key = line[..eq].Trim();
            var value = line[(eq + 1)..].Trim();
            switch (key)
            {
                case "strategy": strategy = value; break;
                case "ipset": ipset = value; break;
                case "gameFilter": gameFilter = value; break;
                case "youtubeWs": youtubeWs = value; break;
                case "running": running = value == "1" || value.Equals("true", StringComparison.OrdinalIgnoreCase); break;
            }
        }
        if (string.IsNullOrEmpty(strategy) || !StrategyCatalog.IsValidId(strategy)) return null;
        return new StrategyRestoreState(
            strategy,
            IpsetModes.Normalize(ipset),
            GameFilterModes.Normalize(gameFilter),
            YoutubeWsModes.Normalize(youtubeWs),
            running ?? false);
    }

    /// <summary>Writes the marker only if absent, so a repeated crash never overwrites the original strategy.</summary>
    public static void SaveMarker(string markerPath, StrategyRestoreState state)
    {
        if (File.Exists(markerPath)) return;
        var dir = Path.GetDirectoryName(markerPath);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        File.WriteAllText(markerPath, Serialize(state), new UTF8Encoding(false));
    }

    /// <summary>Reads and deletes the marker if present; returns null when missing or corrupt.</summary>
    public static StrategyRestoreState? ConsumeMarker(string markerPath)
    {
        if (!File.Exists(markerPath)) return null;
        string? content = null;
        try { content = File.ReadAllText(markerPath); } catch { }
        ClearMarker(markerPath);
        return Parse(content);
    }

    public static void ClearMarker(string markerPath)
    {
        try { if (File.Exists(markerPath)) File.Delete(markerPath); } catch { }
    }
}

using System.Text.RegularExpressions;

namespace Nimbus.Core;

/// <summary>A one-click game: Game Filter plus the subnets in its own built-in ipset file.</summary>
public sealed record GamePreset(string Id, string Name, string IpsetFile);

public static partial class GamePresets
{
    [GeneratedRegex("^[a-z0-9]+(-[a-z0-9]+)*$")]
    private static partial Regex IdPattern();

    [GeneratedRegex(@"^ipset-game-[a-z0-9]+(-[a-z0-9]+)*\.txt$")]
    private static partial Regex FilePattern();

    /// <summary>Parses windows/games/games.tsv ("id\tname\tipset file" per line, # comments).</summary>
    public static IReadOnlyList<GamePreset> Parse(string tsv)
    {
        var result = new List<GamePreset>();
        foreach (var raw in tsv.Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            if (line.StartsWith('#')) continue;
            var parts = line.Split('\t');
            if (parts.Length < 3) continue;
            var id = parts[0].Trim();
            var name = parts[1].Trim();
            var file = parts[2].Trim();
            if (name.Length == 0 || !IdPattern().IsMatch(id) || !FilePattern().IsMatch(file)) continue;
            if (result.Any(p => p.Id == id)) continue;
            result.Add(new GamePreset(id, name, file));
        }
        return result;
    }

    /// <summary>The saved selection is one preset id per line.</summary>
    public static IReadOnlyList<string> ParseSelection(string text) =>
        text.Split(new[] { '\n', '\r', ',', ' ' }, StringSplitOptions.RemoveEmptyEntries).Distinct().ToList();

    public static string FormatSelection(IEnumerable<string> ids) => string.Join("\n", ids.Distinct().OrderBy(i => i, StringComparer.Ordinal));

    public static IReadOnlyList<string> Toggle(IEnumerable<string> ids, string id, bool on)
    {
        var rest = ids.Where(i => i != id).ToList();
        if (on) rest.Add(id);
        return rest.OrderBy(i => i, StringComparer.Ordinal).ToList();
    }

    /// <summary>Ipset files of the selected presets that exist in the catalog.</summary>
    public static IReadOnlyList<string> IpsetFiles(IEnumerable<GamePreset> catalog, IEnumerable<string> selected)
    {
        var chosen = new HashSet<string>(selected);
        return catalog.Where(p => chosen.Contains(p.Id)).Select(p => p.IpsetFile).ToList();
    }
}

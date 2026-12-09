namespace Nimbus.Core;

/// <summary>
/// Bulk add to the user lists: a pasted block or a picked file. One entry per line (commas, semicolons and spaces
/// split too), domains go to the list-*-user file, IPs and subnets to the ipset-*-user file.
/// </summary>
public static class ListImport
{
    public const long MaxFileBytes = 2_000_000;

    private static readonly char[] Separators = { ' ', '\t', ',', ';' };

    /// <param name="Files">Only the files that changed, with their new text.</param>
    public sealed record Outcome(IReadOnlyDictionary<string, string> Files, int Added, int Skipped)
    {
        public string Message => $"Добавлено {Added}, пропущено {Skipped}";
    }

    public static IEnumerable<string> Tokens(string text)
    {
        foreach (var raw in text.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n'))
        {
            var line = raw.Trim('\uFEFF', ' ', '\t');
            var hash = line.IndexOf('#');
            if (hash >= 0) line = line[..hash];
            foreach (var token in line.Split(Separators, StringSplitOptions.RemoveEmptyEntries))
                yield return token;
        }
    }

    /// <summary>
    /// Adds every valid entry of <paramref name="input"/> to the bypass (or exclusion) lists.
    /// <paramref name="read"/> returns the current text of a user list file ("" when it is missing).
    /// </summary>
    public static Outcome Import(string input, bool exclude, Func<string, string> read)
    {
        var bodies = new Dictionary<string, System.Text.StringBuilder>(StringComparer.OrdinalIgnoreCase);
        var seen = new Dictionary<string, HashSet<string>>(StringComparer.OrdinalIgnoreCase);
        var changed = new List<string>();
        var added = 0;
        var skipped = 0;
        foreach (var token in Tokens(input))
        {
            var parsed = HostEntry.Parse(token);
            if (parsed == null) { skipped++; continue; }

            var name = UserLists.FileFor(parsed.Kind, exclude);
            if (!bodies.TryGetValue(name, out var body))
            {
                var text = ListCatalog.NormalizeForSave(read(name));
                body = new System.Text.StringBuilder(text);
                bodies[name] = body;
                seen[name] = new HashSet<string>(UserLists.ReadEntries(text), StringComparer.OrdinalIgnoreCase);
            }
            if (!seen[name].Add(parsed.Value)) { skipped++; continue; }

            if (body.Length > 0 && body[^1] != '\n') body.Append('\n');
            body.Append(parsed.Value).Append('\n');
            if (!changed.Contains(name)) changed.Add(name);
            added++;
        }
        return new Outcome(changed.ToDictionary(n => n, n => bodies[n].ToString(), StringComparer.OrdinalIgnoreCase), added, skipped);
    }
}

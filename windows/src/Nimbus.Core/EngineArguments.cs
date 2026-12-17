namespace Nimbus.Core;

/// <summary>
/// Builds winws2 (zapret2) arguments from Flowseal-style strategy templates in macos/Payload/strategies/*.conf.in.
/// </summary>
public static class EngineArguments
{
    public const string WinDivertTcp = "80,443,2053,2083,2087,2096,8443";
    public const string WinDivertUdp = "443,19294-19344,50000-50100";
    private const string DisabledGamePort = "12";

    public const string LeaveAloneFile = "ipset-exclude-vpn.txt";
    public const string DiscordIpsetFile = "ipset-discord.txt";
    public const string ValveIpsetFile = "ipset-valve.txt";
    public static readonly string[] BuiltInIpsets = { DiscordIpsetFile, ValveIpsetFile };
    /// <summary>Telegram WebSocket and DoH hosts of the built-in proxy and DNS; shipped with the app, not edited.</summary>
    public const string NimbusHostlist = "list-nimbus.txt";

    public static List<string> Build(string template, string baseDir, string listsDir, string luaDir, string ipsetPath, char separator = '\\',
        string? gameFilterMode = null, string? youtubeWsMode = null, int? wfIface = null, bool leaveAlone = false,
        IReadOnlyList<string>? gamePresetIpsets = null)
    {
        var game = GameFilterModes.Ports(gameFilterMode);
        var gameTcp = game?.Tcp ?? DisabledGamePort;
        var gameUdp = game?.Udp ?? DisabledGamePort;
        var lists = TrimSeparators(listsDir);
        var lua = TrimSeparators(luaDir);
        var basePath = TrimSeparators(baseDir);

        var tcpOut = game == null ? WinDivertTcp : WinDivertTcp + "," + gameTcp;
        var udpOut = game == null ? WinDivertUdp : WinDivertUdp + "," + gameUdp;
        var args = new List<string>
        {
            "--wf-tcp-out=" + tcpOut,
            "--wf-udp-out=" + udpOut,
        };
        foreach (var flag in YoutubeWsModes.EngineFlags(youtubeWsMode))
            args.Add(TranslateFlag(flag, basePath, lists, lua, ipsetPath, separator));

        if (wfIface is { } index)
            args.Add("--wf-iface=" + index + ".0");

        var profileStart = leaveAlone;
        // preset subnets only matter while Game Filter is on
        var presetIpsets = game == null ? Array.Empty<string>() : (gamePresetIpsets ?? Array.Empty<string>());
        var ipsetAll = IpsetPathForProfiles(ipsetPath, lists, separator);
        foreach (var raw in ExpandTemplate(template, youtubeWsMode))
            foreach (var token in SplitCliTokens(raw))
                Append(args, token, basePath, lists, lua, ipsetAll, separator, leaveAlone, gameTcp, gameUdp, presetIpsets, ref profileStart);

        return args;
    }

    public static string IpsetPath(string mode, string baseDir, string listsDir, char separator = '\\') => IpsetModes.Normalize(mode) switch
    {
        IpsetModes.Loaded => TrimSeparators(listsDir) + separator + "ipset-all.txt",
        IpsetModes.Any => TrimSeparators(baseDir) + separator + "ipset-any.txt",
        _ => TrimSeparators(baseDir) + separator + "ipset-none.txt",
    };

    private static string IpsetPathForProfiles(string ipsetPath, string listsDir, char separator)
    {
        var loaded = TrimSeparators(listsDir) + separator + "ipset-all.txt";
        return string.Equals(NormalizePath(ipsetPath), NormalizePath(loaded), StringComparison.OrdinalIgnoreCase)
            ? ipsetPath
            : ipsetPath;
    }

    private static string NormalizePath(string path) => path.Replace('/', '\\');

    private static IEnumerable<string> ExpandTemplate(string template, string? youtubeWsMode)
    {
        foreach (var raw in template.Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            if (line.Trim() == "@YOUTUBE_WS_PROFILE@")
            {
                foreach (var ws in YoutubeWsModes.ProfileLines(youtubeWsMode))
                    yield return ws;
                continue;
            }
            yield return line;
        }
    }

    private static IEnumerable<string> SplitCliTokens(string raw)
    {
        var line = raw.Trim();
        if (line.Length == 0 || line.StartsWith('#')) yield break;
        line = line.TrimEnd('^').Trim();
        if (line.Length == 0) yield break;

        var i = 0;
        var found = false;
        while (i < line.Length)
        {
            while (i < line.Length && char.IsWhiteSpace(line[i])) i++;
            if (i >= line.Length) break;
            if (!line.AsSpan(i).StartsWith("--")) { i++; continue; }

            var start = i;
            i += 2;
            while (i < line.Length && line[i] != '=') i++;
            if (i >= line.Length || line[i] != '=')
            {
                while (i < line.Length && line[i] != ' ') i++;
                yield return line[start..i];
                found = true;
                continue;
            }
            i++;
            if (i < line.Length && line[i] == '"')
            {
                i++;
                while (i < line.Length)
                {
                    if (line[i] == '\\' && i + 1 < line.Length) { i += 2; continue; }
                    if (line[i] == '"') { i++; break; }
                    i++;
                }
            }
            else
            {
                while (i < line.Length && !char.IsWhiteSpace(line[i])) i++;
            }
            yield return line[start..i];
            found = true;
        }
        if (!found)
            yield return line;
    }

    private static void Append(List<string> args, string raw, string baseDir, string listsDir, string luaDir, string ipsetPath, char separator,
        bool leaveAlone, string gameTcp, string gameUdp, IReadOnlyList<string> presetIpsets, ref bool profileStart)
    {
        var line = Translate(raw, baseDir, listsDir, luaDir, ipsetPath, separator, gameTcp, gameUdp);
        if (line == null) return;

        if (line == "--new")
        {
            args.Add(line);
            profileStart = leaveAlone;
            return;
        }

        args.Add(line);

        if (leaveAlone && line == "--template=i")
            args.Add("--ipset-exclude=" + TrimSeparators(listsDir) + separator + LeaveAloneFile);

        if (line.StartsWith("--hostlist=", StringComparison.Ordinal) && line.EndsWith("list-general-user.txt", StringComparison.Ordinal))
            args.Add("--hostlist=" + TrimSeparators(listsDir) + separator + NimbusHostlist);

        if (line.StartsWith("--ipset-exclude=", StringComparison.Ordinal) && line.EndsWith("ipset-exclude-user.txt", StringComparison.Ordinal))
            args.Add("--ipset-exclude=" + TrimSeparators(listsDir) + separator + ValveIpsetFile);

        // User and preset subnets go next to the main ipset of the IP profiles only. In template i they were
        // imported into every domain profile too, and one IP there limited YouTube and Discord to that IP.
        if (line == "--ipset=" + ipsetPath)
        {
            args.Add("--ipset=" + TrimSeparators(listsDir) + separator + UserLists.BypassIpset);
            foreach (var file in presetIpsets)
                args.Add("--ipset=" + TrimSeparators(listsDir) + separator + file);
        }
    }

    private static string TranslateFlag(string line, string baseDir, string listsDir, string luaDir, string ipsetPath, char separator) =>
        Translate(line, baseDir, listsDir, luaDir, ipsetPath, separator, DisabledGamePort, DisabledGamePort) ?? line;

    private static string? Translate(string raw, string baseDir, string listsDir, string luaDir, string ipsetPath, char separator,
        string gameTcp, string gameUdp)
    {
        var line = raw.Trim();
        if (line.Length == 0 || line.StartsWith('#')) return null;

        var lists = TrimSeparators(listsDir);
        var lua = TrimSeparators(luaDir);
        var hasPath = line.Contains('@');
        line = line
            .Replace("@BASE@", TrimSeparators(baseDir))
            .Replace("@LISTS@", lists)
            .Replace("@LUA@", lua)
            .Replace("@IPSET@", ipsetPath)
            .Replace("@GAME_FILTER_TCP@", gameTcp)
            .Replace("@GAME_FILTER_UDP@", gameUdp);

        // Flowseal IP profiles always name ipset-all.txt; honor Nimbus ipset preset.
        var loadedIpset = lists + separator + "ipset-all.txt";
        // templates write "@LISTS@/ipset-all.txt", so match "/" as well, not only the separator
        if (!string.Equals(NormalizePath(ipsetPath), NormalizePath(loadedIpset), StringComparison.OrdinalIgnoreCase))
            line = line
                .Replace(lists + separator + "ipset-all.txt", ipsetPath, StringComparison.OrdinalIgnoreCase)
                .Replace(lists + "/ipset-all.txt", ipsetPath, StringComparison.OrdinalIgnoreCase);

        var eq = line.IndexOf('=');
        if (eq > 0)
        {
            var key = line[..eq];
            var value = line[(eq + 1)..];
            var atFile = value.Length >= 2 && value.StartsWith("@\"") && value.EndsWith("\"");
            if (atFile)
                value = value[2..^1];
            else if (value.Length >= 2 && value[0] == '"' && value[^1] == '"')
                value = value[1..^1];
            if (hasPath)
                value = value.Replace('/', separator).Replace('\\', separator);
            if (atFile)
                value = "@" + value;
            line = key + "=" + value;
        }
        return line;
    }

    private static string TrimSeparators(string path) => path.TrimEnd('\\', '/');
}
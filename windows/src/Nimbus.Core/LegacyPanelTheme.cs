using System;
using System.Collections.Generic;
using System.IO;

namespace Nimbus.Core;

/// <summary>One entry of the «Оформление» menu.</summary>
public sealed record AppearanceItem(string Id, string Title);

/// <summary>
/// Panel appearance (r12 «Сигнал»): follow the system, or force light or dark. The choice is one word in the
/// <c>panel-theme</c> state file. A missing, empty or unknown value means <see cref="Default"/>; the panel themes of
/// 1.7.x («raycast», «minimal-glow») are migrated to it by <see cref="LoadAndMigrate"/>.
/// </summary>
public static class Appearance
{
    public const string System = "system";
    public const string Light = "light";
    public const string Dark = "dark";
    public const string Default = System;

    public const string MenuTitle = "Оформление";

    public static IReadOnlyList<AppearanceItem> Items { get; } = new[]
    {
        new AppearanceItem(System, "Как в системе"),
        new AppearanceItem(Light, "Светлое"),
        new AppearanceItem(Dark, "Тёмное"),
    };

    public static bool IsKnown(string? id)
    {
        var value = (id ?? "").Trim().ToLowerInvariant();
        foreach (var item in Items)
            if (item.Id == value) return true;
        return false;
    }

    public static string Normalize(string? id)
    {
        var value = (id ?? "").Trim().ToLowerInvariant();
        return IsKnown(value) ? value : Default;
    }

    public static string Title(string? id)
    {
        var normalized = Normalize(id);
        foreach (var item in Items)
            if (item.Id == normalized) return item.Title;
        return "";
    }

    /// <summary>Whether the panel is light: the forced choice, or the system app theme for «Как в системе».</summary>
    public static bool IsLight(string? id, bool systemAppsUseLight) => Normalize(id) switch
    {
        Light => true,
        Dark => false,
        _ => systemAppsUseLight,
    };

    public static string Load(string path)
    {
        try { return Normalize(File.ReadAllText(path)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return Default; }
    }

    /// <summary>
    /// Loads the choice and rewrites a stored value that is not an appearance (an old panel theme or junk) as
    /// <see cref="Default"/>. A missing file stays missing. Returns the value in effect.
    /// </summary>
    public static string LoadAndMigrate(string path)
    {
        string raw;
        try { raw = File.ReadAllText(path); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return Default; }
        if (IsKnown(raw)) return Normalize(raw);
        try { Save(path, Default); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        return Default;
    }

    public static void Save(string path, string? id)
    {
        var dir = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, Normalize(id) + "\n");
        File.Move(tmp, path, true);
    }
}

using System;
using System.Collections.Generic;
using System.IO;

namespace Nimbus.Core;

/// <summary>One entry of the "Тема" menu. A disabled entry is shown with the "скоро" caption and cannot be picked.</summary>
public sealed record PanelThemeItem(string Id, string Title, bool Enabled, string Hint)
{
    /// <summary>Menu text: the title, and for a disabled entry the hint after it ("Другие темы скоро").</summary>
    public string Label => Enabled || Hint.Length == 0 ? Title : Title + " " + Hint;
}

/// <summary>Panel themes. The choice is one word in a state file; a missing, empty or unknown value means <see cref="Default"/>.</summary>
public static class PanelThemes
{
    public const string MinimalGlow = "minimal-glow";
    public const string Raycast = "raycast";
    /// <summary>The closest to the look the panel had before themes existed.</summary>
    public const string Default = MinimalGlow;

    public const string MenuTitle = "Тема";
    public const string SoonHint = "скоро";

    public static IReadOnlyList<PanelThemeItem> Items { get; } = new[]
    {
        new PanelThemeItem(Raycast, "Raycast", true, ""),
        new PanelThemeItem(MinimalGlow, "Minimal Glow", true, ""),
        new PanelThemeItem("soon", "Другие темы", false, SoonHint),
    };

    public static bool IsAvailable(string? id)
    {
        if (id is null) return false;
        foreach (var item in Items)
            if (item.Enabled && item.Id == id) return true;
        return false;
    }

    public static string Normalize(string? id)
    {
        var value = (id ?? "").Trim().ToLowerInvariant();
        return IsAvailable(value) ? value : Default;
    }

    public static string Title(string? id)
    {
        var normalized = Normalize(id);
        foreach (var item in Items)
            if (item.Id == normalized) return item.Title;
        return "";
    }

    /// <summary>Corner radius of the panel in DIPs: 8 for the Windows Raycast mock-up, 14 for Minimal Glow.</summary>
    public static double PanelRadius(string? id) => Normalize(id) == Raycast ? 8 : 14;

    /// <summary>Corner radius of rows and controls in DIPs.</summary>
    public static double RowRadius(string? id) => Normalize(id) == Raycast ? 4 : 6;

    public static string Load(string path)
    {
        try { return Normalize(File.ReadAllText(path)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return Default; }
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

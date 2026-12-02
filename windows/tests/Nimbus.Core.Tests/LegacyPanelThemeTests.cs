using Nimbus.Core;
using Xunit;

namespace Nimbus.Core.Tests;

public class LegacyPanelThemeTests
{
    private static string TempFile()
    {
        var dir = Path.Combine(Path.GetTempPath(), "nimbus-legacy-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        return Path.Combine(dir, "panel-theme");
    }

    [Theory]
    [InlineData("raycast\n")]
    [InlineData("minimal-glow")]
    [InlineData("Raycast\r\n")]
    [InlineData("system\n")]
    [InlineData("dark")]
    [InlineData("")]
    public void OldThemeFileIsRemoved(string content)
    {
        var path = TempFile();
        File.WriteAllText(path, content);
        Assert.True(LegacyPanelTheme.Remove(path));
        Assert.False(File.Exists(path));
    }

    [Fact]
    public void MissingFileIsFine()
    {
        var path = TempFile();
        Assert.False(LegacyPanelTheme.Remove(path));
        Assert.False(LegacyPanelTheme.Remove(Path.Combine(path, "nested", "panel-theme")));
    }

    [Fact]
    public void OtherStateFilesStay()
    {
        var path = TempFile();
        var ipset = Path.Combine(Path.GetDirectoryName(path)!, "ipset-mode");
        File.WriteAllText(path, "raycast");
        File.WriteAllText(ipset, "loaded");
        LegacyPanelTheme.Remove(path);
        Assert.Equal("loaded", File.ReadAllText(ipset));
    }
}

using Nimbus.Core;
using Xunit;

public class PanelThemeTests : IDisposable
{
    private readonly string dir = Path.Combine(Path.GetTempPath(), "nimbus-theme-" + Guid.NewGuid().ToString("N"));
    private string File_ => Path.Combine(dir, "panel-theme");

    public void Dispose()
    {
        try { Directory.Delete(dir, true); } catch { }
    }

    [Fact]
    public void MissingFileGivesTheDefault()
    {
        Assert.Equal(PanelThemes.Default, PanelThemes.Load(File_));
        Assert.Equal(PanelThemes.MinimalGlow, PanelThemes.Default);
    }

    [Theory]
    [InlineData("")]
    [InlineData("  \n")]
    [InlineData("neon")]
    [InlineData("soon")]
    public void EmptyOrUnknownValueGivesTheDefault(string text)
    {
        Directory.CreateDirectory(dir);
        System.IO.File.WriteAllText(File_, text);
        Assert.Equal(PanelThemes.Default, PanelThemes.Load(File_));
    }

    [Theory]
    [InlineData(PanelThemes.Raycast)]
    [InlineData(PanelThemes.MinimalGlow)]
    public void SavedThemeIsLoadedBack(string id)
    {
        PanelThemes.Save(File_, id);
        Assert.Equal(id, PanelThemes.Load(File_));
        Assert.False(System.IO.File.Exists(File_ + ".tmp"));
    }

    [Fact]
    public void SavingAnUnavailableThemeStoresTheDefault()
    {
        PanelThemes.Save(File_, "soon");
        Assert.Equal(PanelThemes.Default, PanelThemes.Load(File_));
        PanelThemes.Save(File_, null);
        Assert.Equal(PanelThemes.Default, PanelThemes.Load(File_));
    }

    [Fact]
    public void ValueIsCaseAndWhitespaceTolerant()
    {
        Directory.CreateDirectory(dir);
        System.IO.File.WriteAllText(File_, "  Raycast\r\n");
        Assert.Equal(PanelThemes.Raycast, PanelThemes.Load(File_));
    }

    [Fact]
    public void MenuHasTwoThemesAndNoSoonPromise()
    {
        Assert.Equal("Тема", PanelThemes.MenuTitle);
        var enabled = PanelThemes.Items.Where(i => i.Enabled).Select(i => i.Title).ToArray();
        Assert.Equal(new[] { "Raycast", "Minimal Glow" }, enabled);
        Assert.DoesNotContain(PanelThemes.Items, i => !i.Enabled);
        Assert.Equal("Minimal Glow скоро", new PanelThemeItem("x", "Minimal Glow", false, PanelThemes.SoonHint).Label);
        Assert.Equal("Raycast", PanelThemes.Items[0].Label);
        Assert.Equal("Minimal Glow", PanelThemes.Title(null));
    }

    [Fact]
    public void RadiiFollowTheMockups()
    {
        Assert.Equal(8, PanelThemes.PanelRadius(PanelThemes.Raycast));
        Assert.Equal(14, PanelThemes.PanelRadius(PanelThemes.MinimalGlow));
        Assert.Equal(14, PanelThemes.PanelRadius("junk"));
    }
}

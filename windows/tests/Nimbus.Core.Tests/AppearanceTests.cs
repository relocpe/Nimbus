using Nimbus.Core;
using Xunit;

public class AppearanceTests : IDisposable
{
    private readonly string dir = Path.Combine(Path.GetTempPath(), "nimbus-appearance-" + Guid.NewGuid().ToString("N"));
    private string File_ => Path.Combine(dir, "panel-theme");

    public void Dispose()
    {
        try { Directory.Delete(dir, true); } catch { }
    }

    [Fact]
    public void MissingFileGivesSystemAndIsNotCreated()
    {
        Assert.Equal(Appearance.System, Appearance.Default);
        Assert.Equal(Appearance.System, Appearance.Load(File_));
        Assert.Equal(Appearance.System, Appearance.LoadAndMigrate(File_));
        Assert.False(File.Exists(File_));
    }

    [Theory]
    [InlineData("raycast")]
    [InlineData("minimal-glow")]
    [InlineData("Raycast\r\n")]
    [InlineData("")]
    [InlineData("  \n")]
    [InlineData("neon")]
    public void OldThemesAndJunkMigrateToSystem(string stored)
    {
        Directory.CreateDirectory(dir);
        File.WriteAllText(File_, stored);
        Assert.Equal(Appearance.System, Appearance.LoadAndMigrate(File_));
        Assert.Equal("system\n", File.ReadAllText(File_));
        Assert.False(File.Exists(File_ + ".tmp"));
    }

    [Theory]
    [InlineData("system", Appearance.System)]
    [InlineData("light", Appearance.Light)]
    [InlineData(" Dark\r\n", Appearance.Dark)]
    public void KnownValuesAreKeptAsTheyAre(string stored, string expected)
    {
        Directory.CreateDirectory(dir);
        File.WriteAllText(File_, stored);
        Assert.Equal(expected, Appearance.LoadAndMigrate(File_));
        Assert.Equal(stored, File.ReadAllText(File_));
    }

    [Theory]
    [InlineData(Appearance.System)]
    [InlineData(Appearance.Light)]
    [InlineData(Appearance.Dark)]
    public void SavedChoiceIsLoadedBack(string id)
    {
        Appearance.Save(File_, id);
        Assert.Equal(id, Appearance.Load(File_));
        Assert.False(File.Exists(File_ + ".tmp"));
    }

    [Fact]
    public void SavingAnUnknownValueStoresSystem()
    {
        Appearance.Save(File_, "raycast");
        Assert.Equal(Appearance.System, Appearance.Load(File_));
        Appearance.Save(File_, null);
        Assert.Equal(Appearance.System, Appearance.Load(File_));
    }

    [Fact]
    public void MenuIsSystemLightDarkWithoutOldThemes()
    {
        Assert.Equal("Оформление", Appearance.MenuTitle);
        Assert.Equal(new[] { "Как в системе", "Светлое", "Тёмное" }, Appearance.Items.Select(i => i.Title).ToArray());
        Assert.DoesNotContain(Appearance.Items, i => i.Title.Contains("Raycast") || i.Title.Contains("Glow") || i.Title.Contains("скоро"));
        Assert.Equal("Как в системе", Appearance.Title("minimal-glow"));
    }

    [Theory]
    [InlineData(Appearance.System, true, true)]
    [InlineData(Appearance.System, false, false)]
    [InlineData(Appearance.Light, false, true)]
    [InlineData(Appearance.Dark, true, false)]
    [InlineData("raycast", true, true)]
    public void LightnessFollowsTheChoice(string id, bool systemLight, bool expected) =>
        Assert.Equal(expected, Appearance.IsLight(id, systemLight));
}

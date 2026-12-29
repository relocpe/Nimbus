using Nimbus.Core;
using Xunit;

public class StrategyTestRestoreTests
{
    [Fact]
    public void RoundTripsValidState()
    {
        var original = new StrategyRestoreState("general-alt3", IpsetModes.Loaded, GameFilterModes.Games, YoutubeWsModes.WsDisorder, true);
        var parsed = StrategyTestRestore.Parse(StrategyTestRestore.Serialize(original));
        Assert.Equal(original, parsed);
    }

    [Fact]
    public void SaveMarkerDoesNotOverwriteExistingMarker()
    {
        var dir = Path.Combine(Path.GetTempPath(), "nimbus-restore-test-" + Guid.NewGuid().ToString("N"));
        var marker = Path.Combine(dir, "strategy-test-restore");
        try
        {
            var first = new StrategyRestoreState("general-alt3", IpsetModes.Loaded, GameFilterModes.Off, YoutubeWsModes.WsDisorder, true);
            var second = new StrategyRestoreState("general-alt5", IpsetModes.Any, GameFilterModes.Wide, YoutubeWsModes.Disabled, false);
            StrategyTestRestore.SaveMarker(marker, first);
            StrategyTestRestore.SaveMarker(marker, second);

            var restored = StrategyTestRestore.ConsumeMarker(marker);
            Assert.Equal(first, restored);
            Assert.False(File.Exists(marker));
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void ConsumeMarkerReturnsNullWhenMissingOrCorrupt()
    {
        var dir = Path.Combine(Path.GetTempPath(), "nimbus-restore-test-" + Guid.NewGuid().ToString("N"));
        var marker = Path.Combine(dir, "strategy-test-restore");
        try
        {
            Assert.Null(StrategyTestRestore.ConsumeMarker(marker));
            Directory.CreateDirectory(dir);
            File.WriteAllText(marker, "strategy=../bad\nrunning=1\n");
            Assert.Null(StrategyTestRestore.ConsumeMarker(marker));
            Assert.False(File.Exists(marker));
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void ClearMarkerRemovesFileAndIsIdempotent()
    {
        var dir = Path.Combine(Path.GetTempPath(), "nimbus-restore-test-" + Guid.NewGuid().ToString("N"));
        var marker = Path.Combine(dir, "strategy-test-restore");
        try
        {
            StrategyTestRestore.SaveMarker(marker, new StrategyRestoreState("general-alt3", IpsetModes.None, GameFilterModes.Off, YoutubeWsModes.WsDisorder, false));
            Assert.True(File.Exists(marker));
            StrategyTestRestore.ClearMarker(marker);
            Assert.False(File.Exists(marker));
            StrategyTestRestore.ClearMarker(marker);
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }

    [Fact]
    public void NormalizesUnknownModesOnParse()
    {
        var parsed = StrategyTestRestore.Parse("strategy=general-alt3\nipset=bogus\ngameFilter=weird\nyoutubeWs=bad\nrunning=0\n");
        Assert.NotNull(parsed);
        Assert.Equal("general-alt3", parsed!.Strategy);
        Assert.Equal(IpsetModes.None, parsed.Ipset);
        Assert.Equal(GameFilterModes.Off, parsed.GameFilter);
        Assert.Equal(YoutubeWsModes.WsDisorder, parsed.YoutubeWs);
        Assert.False(parsed.Running);
    }
}

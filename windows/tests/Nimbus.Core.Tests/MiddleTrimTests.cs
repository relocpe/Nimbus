using Nimbus.Core;
using Xunit;

public class MiddleTrimTests
{
    private static double Chars(string s) => s.Length * 7.0;

    [Fact]
    public void ShortNamesStayWhole() =>
        Assert.Equal("general (ALT3)", MiddleTrim.Fit("general (ALT3)", 240, Chars));

    [Fact]
    public void LongNamesKeepTheirEnd()
    {
        var fit = MiddleTrim.Fit("general (FAKE TLS AUTO ALT3)", 140, Chars);
        Assert.Contains("…", fit);
        Assert.EndsWith("ALT3)", fit);
        Assert.StartsWith("gene", fit);
        Assert.True(Chars(fit) <= 140);
    }
}

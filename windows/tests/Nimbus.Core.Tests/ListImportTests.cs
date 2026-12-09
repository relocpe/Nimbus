using Nimbus.Core;
using Xunit;

public class ListImportTests
{
    private static string None(string name) => "";

    private static ListImport.Outcome Run(string input, bool exclude = false, Func<string, string>? read = null) =>
        ListImport.Import(input, exclude, read ?? None);

    [Fact]
    public void RoutesDomainsAndIpsToTheirFiles()
    {
        var r = Run("example.com\n203.0.113.5\n203.0.113.0/24\n2001:db8::/32\n");
        Assert.Equal(4, r.Added);
        Assert.Equal(0, r.Skipped);
        Assert.Equal("example.com\n", r.Files[UserLists.BypassDomains]);
        Assert.Equal("203.0.113.5\n203.0.113.0/24\n2001:db8::/32\n", r.Files[UserLists.BypassIpset]);
        Assert.Equal(2, r.Files.Count);
    }

    [Fact]
    public void ExclusionsGoToTheExcludeFiles()
    {
        var r = Run("example.com\n203.0.113.5", exclude: true);
        Assert.Equal(2, r.Added);
        Assert.True(r.Files.ContainsKey(UserLists.ExcludeDomains));
        Assert.True(r.Files.ContainsKey(UserLists.ExcludeIpset));
        Assert.False(r.Files.ContainsKey(UserLists.BypassDomains));
    }

    [Fact]
    public void IgnoresCommentsBlanksBomAndLineEndings()
    {
        var r = Run("\uFEFF# сайты\r\n\r\nexample.com\r\n  # ещё\r\nexample.org # тут\rexample.net\n");
        Assert.Equal(3, r.Added);
        Assert.Equal(0, r.Skipped);
        Assert.Equal("example.com\nexample.org\nexample.net\n", r.Files[UserLists.BypassDomains]);
    }

    [Fact]
    public void StripsSchemeAndPath()
    {
        var r = Run("https://Example.com/a/b?x=1\nhttp://example.org:8080/\nwww.example.net");
        Assert.Equal("example.com\nexample.org\nwww.example.net\n", r.Files[UserLists.BypassDomains]);
    }

    [Fact]
    public void DropsInvalidLinesAndCountsThem()
    {
        var r = Run("example.com\nnot_a_domain!\nlocalhost\n999.1.1.1\n203.0.113.0/33\n");
        Assert.Equal(1, r.Added);
        Assert.Equal(4, r.Skipped);
    }

    [Fact]
    public void DropsDuplicatesInTheInput()
    {
        var r = Run("example.com\nEXAMPLE.com\nhttps://example.com/x\n203.0.113.5\n203.0.113.5");
        Assert.Equal(2, r.Added);
        Assert.Equal(3, r.Skipped);
    }

    [Fact]
    public void DropsEntriesAlreadyInTheList()
    {
        var r = Run("example.com\nexample.org\n203.0.113.5", read: name =>
            name == UserLists.BypassDomains ? "# мои\nexample.com\n" : "");
        Assert.Equal(2, r.Added);
        Assert.Equal(1, r.Skipped);
        Assert.Equal("# мои\nexample.com\nexample.org\n", r.Files[UserLists.BypassDomains]);
    }

    [Fact]
    public void UnchangedFilesAreNotReturned()
    {
        var r = Run("example.com", read: name => name == UserLists.BypassDomains ? "example.com\n" : "");
        Assert.Equal(0, r.Added);
        Assert.Empty(r.Files);
    }

    [Fact]
    public void SplitsOnCommasSemicolonsAndSpaces()
    {
        var r = Run("example.com, example.org;example.net 203.0.113.5,203.0.113.0/24");
        Assert.Equal(5, r.Added);
        Assert.Equal(0, r.Skipped);
    }

    [Fact]
    public void MessageIsShort()
    {
        Assert.Equal("Добавлено 2, пропущено 1", Run("example.com\nexample.org\nnope").Message);
    }

    [Fact]
    public void EmptyInputAddsNothing()
    {
        var r = Run("\n# только комментарий\n");
        Assert.Equal(0, r.Added);
        Assert.Equal(0, r.Skipped);
        Assert.Empty(r.Files);
    }
}

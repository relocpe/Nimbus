namespace Nimbus.Core;

/// <summary>
/// Flowseal 2.0 «YouTube WS» — extra googlevideo.com profile (wssize) appended to every strategy.
/// </summary>
public static class YoutubeWsModes
{
    public const string Disabled = "disabled";
    public const string WsDisorder = "ws-disorder";
    public const string WsDisorder2 = "ws-disorder2";
    public const string WsFake = "ws-fake";

    public const string DefaultId = WsDisorder;

    public static string Normalize(string? mode) => mode switch
    {
        Disabled => Disabled,
        WsDisorder2 => WsDisorder2,
        WsFake => WsFake,
        _ => WsDisorder,
    };

    public static string Title(string? mode) => Normalize(mode) switch
    {
        Disabled => "Выкл",
        WsDisorder2 => "WS disorder 2",
        WsFake => "WS fake",
        _ => "WS disorder",
    };

    public static IReadOnlyList<string> Menu { get; } = new[] { WsDisorder, WsDisorder2, WsFake, Disabled };

    /// <summary>Extra winws2 flags on the WinDivert line (empty when disabled).</summary>
    public static IEnumerable<string> EngineFlags(string? mode)
    {
        if (Normalize(mode) == Disabled) yield break;
        yield return "--wf-tcp-empty=1";
        yield return "--ipcache-hostname=1";
        yield return "--lua-init=@\"@LUA@/wssize-compensate.lua\"";
        yield return "--lua-init=@\"@LUA@/wssize-retry.lua\"";
        if (Normalize(mode) == WsFake)
            yield return "--blob=gz:0x00000000";
    }

    /// <summary>Lines substituted for <c>@YOUTUBE_WS_PROFILE@</c> in strategy templates.</summary>
    public static IEnumerable<string> ProfileLines(string? mode)
    {
        if (Normalize(mode) == Disabled) yield break;
        var actions = Normalize(mode) switch
        {
            WsFake => "--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 --lua-desync=multidisorder:pos=1,midsld:ip_id=zero",
            WsDisorder2 => "--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero",
            _ => "--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero",
        };
        yield return "--name=GooglevideoWS";
        yield return "--filter-tcp=443";
        yield return "--hostlist-domains=googlevideo.com";
        yield return "--payload=all";
        yield return "--in-range=-s1";
        yield return "--lua-desync=wssize_first_retry";
        yield return "--lua-desync=wssize_compensate";
        yield return "--in-range=x";
        yield return "--lua-desync=wssize:wsize=1:scale=1";
        yield return "--payload=tls_client_hello";
        foreach (var part in actions.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            yield return part;
        yield return "--new";
    }
}
using Nimbus.Core;
using Xunit;

namespace Nimbus.Core.Tests;

/// <summary>Vectors produced by Flowseal/tg-ws-proxy's own _try_handshake, _generate_relay_init and _build_crypto_ctx.</summary>
public class TelegramProxyTests
{
    private const string Secret = "00112233445566778899aabbccddeeff";

    public sealed record Vector(string Handshake, int Dc, bool Media, bool Test, uint Proto, string Relay, string Payload, string Up, string ToTelegram, string Down, string ToClient);

    public static readonly Vector[] Vectors =
    {
        new("72667e012a9a10c775fe6d3c633ec330793620d6291301586c216bdf20c0280ce60d0fdc49aa008527c00fc2bbaa65327ff76097c29cefe79422b7fb2f49b0a9", 2, false, false, 0xEFEFEFEFu, "110e0a2a106b5d05c655975356808f7a8e2d8be67bbcb1b12f2e5cbdfd544a72cf15f941641e7c4ba9c9bb904c41a52f76d142bb0a3646adf37a5a6983792368", "499fce1e1e30f2d9f7a76f6045c27855aafe551136b9268806bc6639a6fbf503eb5f91082ca79f5e69c294ae4663509e443c1f9c8eac18f93e0c9313a339a8f9499fce1e1e30f2d9f7a76f6045c27855aafe551136b9268806bc6639a6fbf503eb5f91082ca79f5e69c294ae4663509e443c1f9c8eac18f93e0c9313a339a8f9", "3c136ca5d5a562fcfb55777fd9c9782f972b93ad878a505e3304bb2df5cdca76ac42b2e305b088e259a9c06563eea8f0b84b684cf49240fe8a15f9cbe09437c945fc0b3e079419d19da215168322a7cbfaa1f93cf58f562efed3022233a3d4f7bddae4d744f20ed9cc10c14412ed495c4795654519be56ed96ce1d4f33d4374e", "3d1c4e69d947f624647c94bb1bf910c7586de6a1ded89e5f0e0b737a435601ded4bd75ba78aa4f8170e809de103bd16276984de77412d82096baf02e89b9f21364e4d70396184ef78ebeb378028fc9897c06b58110f622b258c16984da9c9d7ac408df6b14cb4c175a8067fc4176e3ae3f7094658beb30d3038ed423bd336d4a", "cb2d8d37fc0667a90785fdf504dfb27da82e0bdde28bc2a740b6cb21426a85679e9938c91f0c4b657136e62e5e09f7654831ceeb169b73c98e7e54b159e47905", "2509d7ca8c028b0fc16c0cec7e1725545d9da8be21d74b7f56375ecf2093277d385b4b97475ad276a5b606defaa13ce8daa1ef6b0554302562a57fda42d62929"),
        new("81fa032dbbf19cfef623cc46513939637fc8f0ddc2e5d9a064ad769928394bc0aa4d030dd3b97085ee434f9b88615d4737083f1b0b9c6bbb3d84dcb08176d8b6", 4, true, false, 0xEEEEEEEEu, "11daeeef37b5ae5a286d599b159d3c843e31a521b448a5c1b4c042be499c3277610f2bf83b2b3afe3cfd42afe9f0181446f68bdca838944659b41c7d881ec5b4", "df07f1226d992d001ec95929a405c82875411179792905057ce9b897e9594039a42da8630e7688ff6f189b5a632762c0492d711428f82e3ee5c13c38bb3b4f66df07f1226d992d001ec95929a405c82875411179792905057ce9b897e9594039a42da8630e7688ff6f189b5a632762c0492d711428f82e3ee5c13c38bb3b4f66", "b5ba73e8ae413bcb402a239d4a653b05197e8d4d12d1fc61d9698e674df0f0a7dd36d2571253ca3c302fa8bb4219b2869291fed089ecd26cf7504615a853bff8d3bfbdf9043ddddf1551af6771f257a128e7bbdabefc491ca91ec9f5d6f18df33c41b5353a0262b9ed6ad13a75ad21929cb146ddd5b81bad38cb506c6ee3e241", "ff19a1160597642bad650ffcd3407b68e4718adfd73d6b2ebe8af446d711b52538dc5d8df7e2eab51e9c0e8eaf89d2a875d6372c438a7897c14fadff746115ce02f9c16ad53a8f4058709598f70fcadf095b4adc5c699175206135071ac90c908b0545895ea500811eabb5c28e9c1958279d18a7ca15a8ee7afde634ad7d042f", "65f44f499e2cffc4dc9624ae91a895ab01e5b804758ea195fb8bd91d59e2c000c63bb4fd0aceb45d280383b85c72257bb32a315a223ff17cd602fcfeec842707", "013269fdd1c2adde392c6f22eb6f4666e801b08ec10d958f9c454b134ab989ba91eb620a226ab68f0448595939a199694f048f759bf05573f42b8c57b3f38063"),
        new("3a9b46deb6aee5c83e494be13bba1f2c509239b17230736122c6f66067c4e3ac516d718eabd2f7c2e9e6cef476dfe44c630e4bfb23e9c8d996a613d62201253a", 3, false, true, 0xDDDDDDDDu, "11de5aa44f18234f6366486313137b906966fc2c5b93bb15e1abc025419f07910cc45bd497d39277b4580e967bc60a0805d7389c60164d3ab35903f88009dd8a", "a96dbd64ab26488a389de94c33362ba2abb7977751a093433e904a715eb4639570afa7b6b9e702208aa7388c1409d92e8a4d4bad85af554f614cf7cad098fe17a96dbd64ab26488a389de94c33362ba2abb7977751a093433e904a715eb4639570afa7b6b9e702208aa7388c1409d92e8a4d4bad85af554f614cf7cad098fe17", "c6c7a93eee7867b728d9a1bd99998bf3ea149775a03cd32690fde8495be0ae5c14d875d56abb20cb5f47f434450b256741841fa3e64725244cbfc9fc985f08e3df5abb22d9920bfa1074e0eb5b5f0d9be993dd3c0a796a63190ff6c0defe0b765b32a30496a6cb8a1b8617812bfac8a9146891d04d0bb9fa6617c1796e6a656b", "31218048d35e3e8e136fdfc76ca7e680d7e5e4d2c80459192fc475b5acf32f1000b9a88e811790b9ea434565d94a762f976549130dbb4bc35d9b5701506b3ad7ac36bfa2017f903525333fff66e83756bbae608b9d3a76e1b0583031221c55a18dd0675dad29579317b4b8bc6b43e84a04786be456aca3c77ce7bf94c873a885", "a265579de45405563161ce6ea93201bb54feb011b7137e0ee4b7009af649536419a741a82a277a47cdfe9ea64fc8ca16adc3bade8c7f12e9c22b9a69fd8b5aa9", "6dcd69e19a392c354c2c7190553f38d49092e4cca174982e633072e55433b0899c05b4576a100d320572699f8e31f1af73ee40263f71e11d4608db2e13916b56"),
        new("6719a66866fe93bf2acbc6816dc78cbc09c8d5ad4bd13e557780150938eef7d283913233fcc881564dddbad32ef9fad8e96210abce7c352a4d7b88956c3ffcaf", 203, false, false, 0xEEEEEEEEu, "110232816a5c1579ecad3111676d523a9345974ec1a827b7249ba6b8a2a058f7589962ae8002f26d9245ce8a9aa933175d4a985a957c85b504ca34e0040a2d0f", "c1bcc88c5c867baf7b1e6f59fe989ee3627160a2be79f2575cb372ea8a59398f5b47a93ae6e463033b4546ecdac60d7b618a5956852ef9415cdeaf0816611b98c1bcc88c5c867baf7b1e6f59fe989ee3627160a2be79f2575cb372ea8a59398f5b47a93ae6e463033b4546ecdac60d7b618a5956852ef9415cdeaf0816611b98", "da5efcab7755ed737c1940b5b41041e89cad35c3d1fdbdcaf09032eeb0e27e34649487a3bc65fadd0647227862c8a7ea0ed1e318b0d1ab3d88f4a0f96bb7141a725cff52106f1093569dcfbbd7c10970c06377cb848d566d0fa3898cc20b375813dde78a77c38d0b266c5faabf0452b0ada10ac08ab37fc17c71c8722a882f8b", "841b56850a659a0a7b33777277c4555a152adfef24468ce12b418c0c8119aa96754cc4905978ad8b5ef69f77d809729a592b4eae6c0ca915268addfce5037e997a3fbba9a61687a6314f1911dd27efe65970616b61593a432ea76ed9cf1736c474b1306c70d15523a89596db44730e24aefbf67fecb07d0d74f5af49b5d35d59", "626a642b914471be960d7fcb3e01f8e5b052240608aaad69f108b62aa37fb0b6663463fdd7a9bdaf9baaca1249c9ebd23acbd47504c9cfcf6d02dcb9cabea4b7", "77d9c474d15f0c5ce9a7857105c46b9a5ec990fefc89b9f5a2371b71add7d398ece818e4ef51937b9594c30ede75ac641ff68d88d0dc9ceaca6031657673b998"),
    };

    public static IEnumerable<object[]> Cases() => Vectors.Select((_, i) => new object[] { i });

    private static byte[] Hex(string s) => Convert.FromHexString(s);

    [Theory]
    [MemberData(nameof(Cases))]
    public void ReadsDcAndProtocolFromTheInit(int index)
    {
        var v = Vectors[index];
        var init = TelegramProxy.ParseInit(Hex(v.Handshake), Hex(Secret));
        Assert.NotNull(init);
        Assert.Equal(v.Dc, init!.Dc);
        Assert.Equal(v.Media, init.Media);
        Assert.Equal(v.Test, init.TestDc);
        Assert.Equal(v.Proto, init.Proto);
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void RelayInitAndCiphersMatchTheOriginal(int index)
    {
        var v = Vectors[index];
        var init = TelegramProxy.ParseInit(Hex(v.Handshake), Hex(Secret))!;
        var relayRandom = Hex(v.Relay);
        var calls = 0;
        // the same random bytes the Python run got: 64 for the init, then 2 for the tail
        var relay = TelegramProxy.RelayInit(init.Proto, (short)(init.Media ? -(init.Dc + (init.TestDc ? 10000 : 0)) : init.Dc + (init.TestDc ? 10000 : 0)), n =>
        {
            calls++;
            if (n == 64)
            {
                var r = (byte[])relayRandom.Clone();
                return r;
            }
            return new byte[] { 0xAA, 0xBB };
        });
        Assert.Equal(v.Relay.Substring(0, 112), Convert.ToHexString(relay).ToLowerInvariant().Substring(0, 112));
        Assert.Equal(v.Relay, Convert.ToHexString(relay).ToLowerInvariant());
        var c = TelegramProxy.BuildCiphers(init.PrekeyAndIv, Hex(Secret), relay);
        Assert.Equal(v.ToTelegram, Convert.ToHexString(c.TelegramEncrypt.Transform(c.ClientDecrypt.Transform(Hex(v.Up)))).ToLowerInvariant());
        Assert.Equal(v.ToClient, Convert.ToHexString(c.ClientEncrypt.Transform(c.TelegramDecrypt.Transform(Hex(v.Down)))).ToLowerInvariant());
    }

    [Fact]
    public void WrongSecretOrBrokenTagIsRefused()
    {
        Assert.Null(TelegramProxy.ParseInit(Hex("cfd4aeb37e86243d2fb115e715dca3b870c1cd319f6b3f2bf0ea62e711ecd88f3936c6086cfc320659707f92d6e17ead37e5d339d5df9f89bfc6fc2412ddccf8"), Hex(Secret)));
        Assert.Null(TelegramProxy.ParseInit(Hex(Vectors[0].Handshake), Hex("ffeeddccbbaa99887766554433221100")));
        Assert.Null(TelegramProxy.ParseInit(new byte[10], Hex(Secret)));
    }

    [Fact]
    public void RelayInitSkipsReservedStarts()
    {
        var queue = new Queue<byte[]>(new[]
        {
            Enumerable.Repeat((byte)0xEF, 64).ToArray(),
            new byte[] { 0x47, 0x45, 0x54, 0x20 }.Concat(Enumerable.Repeat((byte)1, 60)).ToArray(),
            new byte[] { 1, 2, 3, 4, 0, 0, 0, 0 }.Concat(Enumerable.Repeat((byte)1, 56)).ToArray(),
            Enumerable.Repeat((byte)7, 64).ToArray(),
            new byte[] { 0, 0 },
        });
        var relay = TelegramProxy.RelayInit(TelegramProxy.Abridged, 2, _ => queue.Dequeue());
        Assert.Equal(7, relay[0]);
        Assert.Empty(queue);
    }

    [Fact]
    public void WsDomainsAndCfDomainsMatchTheOriginal()
    {
        Assert.Equal(new[] { "kws2.web.telegram.org" }, TelegramProxy.WsDomains(2, false));
        Assert.Equal(new[] { "kws4-1.web.telegram.org", "kws4.web.telegram.org" }, TelegramProxy.WsDomains(4, true));
        Assert.Equal(new[] { "kws2-1.web.telegram.org", "kws2.web.telegram.org" }, TelegramProxy.WsDomains(203, true));
        Assert.Equal(new[] { "pclead.co.uk", "offshor.co.uk", "cakeisalie.co.uk" }, TelegramProxy.CfDomains.Take(3));
        Assert.Equal(20, TelegramProxy.CfDomains.Count);
    }

    [Fact]
    public void LinkSecretAndPort()
    {
        var secret = TelegramProxy.NewSecret();
        Assert.True(TelegramProxy.IsValidSecret(secret));
        Assert.False(TelegramProxy.IsValidSecret("xyz"));
        Assert.NotEqual(secret, TelegramProxy.NewSecret());
        Assert.Equal("tg://proxy?server=127.0.0.1&port=1443&secret=" + secret, TelegramProxy.Link("127.0.0.1", 1443, secret));
        Assert.True(TelegramProxy.IsValidPort(1443));
        Assert.False(TelegramProxy.IsValidPort(80));
        Assert.False(TelegramProxy.IsValidPort(70000));
    }

    // MsgSplitter cases from tg-ws-proxy tests/test_bridge.py
    private static byte[] AbridgedPacket(byte[] payload) => new[] { (byte)(payload.Length / 4) }.Concat(payload).ToArray();
    private static byte[] IntermediatePacket(byte[] payload) => BitConverter.GetBytes(payload.Length).Concat(payload).ToArray();
    private static byte[] Fill(byte b, int n) => Enumerable.Repeat(b, n).ToArray();

    private static (byte[] Stream, List<byte[]> Parts) Split(uint proto, IEnumerable<byte[]> packets, int[]? chunks = null)
    {
        var plain = packets.SelectMany(p => p).ToArray();
        var enc = new AesCtr(Fill(3, 32), Fill(4, 16));
        var stream = enc.Transform(plain);
        var splitter = new MtProtoSplitter(proto);
        var parts = new List<byte[]>();
        var offset = 0;
        foreach (var size in (chunks ?? new[] { stream.Length }).Append(int.MaxValue))
        {
            if (offset >= stream.Length) break;
            var n = Math.Min(size, stream.Length - offset);
            parts.AddRange(splitter.Split(stream.AsSpan(offset, n), plain.AsSpan(offset, n)));
            offset += n;
        }
        return (stream, parts);
    }

    [Fact]
    public void AbridgedStreamSplitsIntoPackets()
    {
        var (stream, parts) = Split(TelegramProxy.Abridged, new[] { AbridgedPacket(Fill(1, 4)), AbridgedPacket(Fill(2, 16)), AbridgedPacket(Fill(3, 40)) });
        Assert.Equal(new[] { 5, 17, 41 }, parts.Select(p => p.Length));
        Assert.Equal(stream, parts.SelectMany(p => p));
    }

    [Fact]
    public void IntermediateSplitsAcrossArbitraryChunks()
    {
        var packets = Enumerable.Range(0, 8).Select(i => IntermediatePacket(Fill((byte)i, 16))).ToArray();
        var (stream, parts) = Split(TelegramProxy.Intermediate, packets, new[] { 7, 3, 50, 11 });
        Assert.Equal(8, parts.Count);
        Assert.Equal(stream, parts.SelectMany(p => p));
    }

    [Fact]
    public void PartialPacketWaitsAndFlushReturnsTailOnce()
    {
        var packet = AbridgedPacket(Fill(1, 20));
        var (stream, parts) = Split(TelegramProxy.Abridged, new[] { packet }, Enumerable.Repeat(1, packet.Length - 1).ToArray());
        Assert.Single(parts);
        Assert.Equal(stream, parts[0]);

        var splitter = new MtProtoSplitter(TelegramProxy.Intermediate);
        var plain = IntermediatePacket(Fill(9, 32))[..10];
        Assert.Empty(splitter.Split(plain, plain));
        Assert.Single(splitter.Flush());
        Assert.Empty(splitter.Flush());
    }

    [Fact]
    public void ZeroLengthPacketTurnsSplittingOff()
    {
        var splitter = new MtProtoSplitter(TelegramProxy.Intermediate);
        var plain = new byte[] { 0, 0, 0, 0, 1, 2, 3, 4 };
        Assert.Single(splitter.Split(plain, plain));
        Assert.Equal(new byte[] { 5 }, Assert.Single(splitter.Split(new byte[] { 5 }, new byte[] { 5 })));
    }

    [Fact]
    public void ExtendedAndQuickAckHeadersCrossChunks()
    {
        foreach (var proto in new[] { TelegramProxy.Abridged, TelegramProxy.Intermediate, TelegramProxy.PaddedIntermediate })
            foreach (var size in new[] { 16, 512, 65536 })
                foreach (var headerSplit in new[] { 1, 2, 3 })
                {
                    byte[] packet;
                    if (proto == TelegramProxy.Abridged)
                    {
                        packet = size / 4 >= 0x7F
                            ? new byte[] { 0x7F, (byte)(size / 4), (byte)(size / 4 >> 8), (byte)(size / 4 >> 16) }.Concat(Fill(0x70, size)).ToArray()
                            : AbridgedPacket(Fill(0x70, size));
                        packet[0] |= 0x80;
                    }
                    else
                    {
                        packet = IntermediatePacket(Fill(0x70, size));
                        packet[3] |= 0x80;
                    }
                    var tail = proto == TelegramProxy.Abridged ? AbridgedPacket(Fill(0x74, 8)) : IntermediatePacket(Fill(0x74, 8));
                    var (stream, parts) = Split(proto, new[] { packet, tail }, new[] { headerSplit, 1, 11, size - 8 });
                    Assert.Equal(2, parts.Count);
                    Assert.Equal(stream[..packet.Length], parts[0]);
                }
    }
}

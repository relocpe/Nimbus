using System;
using System.Buffers.Binary;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Local MTProto proxy for Telegram on 127.0.0.1, ported from Flowseal/tg-ws-proxy (MIT).
/// Telegram connects with our secret; we re-encrypt and carry it over WebSocket/TLS to Telegram's own WS fronts,
/// then the Cloudflare proxy domains, then plain TCP to the DC. With the bypass on, those TLS connections go through
/// winws like any other site (list-nimbus.txt); with it off they go as they are.
/// </summary>
internal sealed class TelegramService
{
    private TcpListener? listener;
    private CancellationTokenSource? cancel;
    private byte[] secret = Array.Empty<byte>();
    private static readonly Random Shuffle = new();

    public bool Running => listener != null;
    public int Port { get; private set; }

    public void Start(int port, string secretHex)
    {
        Stop();
        secret = Convert.FromHexString(secretHex);
        var l = new TcpListener(IPAddress.Loopback, port);
        l.Start();
        listener = l;
        Port = port;
        cancel = new CancellationTokenSource();
        var token = cancel.Token;
        _ = Task.Run(async () =>
        {
            while (!token.IsCancellationRequested)
            {
                TcpClient client;
                try { client = await l.AcceptTcpClientAsync(token); }
                catch { break; }
                _ = Task.Run(() => HandleAsync(client, token));
            }
        });
        Log.Write($"telegram: proxy on 127.0.0.1:{port}");
    }

    public void Stop()
    {
        cancel?.Cancel();
        try { listener?.Stop(); } catch { }
        listener = null;
    }

    /// <summary>Can we reach Telegram's WebSocket front at all: TLS and the upgrade to DC 2.</summary>
    /// <summary>TLS plus the WebSocket upgrade to DC 2; the time in ms, null when Telegram does not answer.</summary>
    public static async Task<int?> ProbeAsync(CancellationToken token = default)
    {
        var watch = System.Diagnostics.Stopwatch.StartNew();
        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(6));
            using var ws = await RawWebSocket.ConnectAsync(TelegramProxy.WsTargets[2], TelegramProxy.WsDomains(2, false)[0], null, timeout.Token);
            return (int)Math.Round(watch.Elapsed.TotalMilliseconds);
        }
        catch
        {
            return null;
        }
    }

    private async Task HandleAsync(TcpClient client, CancellationToken token)
    {
        using (client)
        {
            client.NoDelay = true;
            var stream = client.GetStream();
            try
            {
                var handshake = new byte[TelegramProxy.HandshakeLength];
                using (var first = CancellationTokenSource.CreateLinkedTokenSource(token))
                {
                    first.CancelAfter(TimeSpan.FromSeconds(10));
                    await stream.ReadExactlyAsync(handshake, first.Token);
                }
                var init = TelegramProxy.ParseInit(handshake, secret);
                if (init == null)
                {
                    Log.Write("telegram: wrong secret or protocol");
                    return;
                }
                await RelayAsync(stream, init, secret, token);
            }
            catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException or EndOfStreamException or System.Security.Authentication.AuthenticationException)
            {
            }
            catch (Exception ex)
            {
                Log.Write("telegram: " + ex.Message);
            }
        }
    }

    /// <summary>Carries a parsed client to Telegram: WebSocket first, plain TCP to the DC last. Secret null: a plain
    /// client from the phone proxy.</summary>
    internal static async Task RelayAsync(NetworkStream stream, TelegramProxy.ClientInit init, byte[]? secret, CancellationToken token)
    {
        var relay = TelegramProxy.RelayInit(init.Proto, init.DcIndex);
        var ciphers = secret == null
            ? TelegramProxy.BuildCiphersPlain(init.PrekeyAndIv, relay)
            : TelegramProxy.BuildCiphers(init.PrekeyAndIv, secret, relay);

        var ws = await ConnectWebSocketAsync(init, token);
        if (ws != null)
        {
            using (ws)
            {
                await ws.SendAsync(relay, token);
                await BridgeWebSocketAsync(stream, ws, ciphers, new MtProtoSplitter(init.Proto), token);
            }
            return;
        }
        var table = init.TestDc ? TelegramProxy.TestDcIps : TelegramProxy.DcIps;
        if (!table.TryGetValue(init.Dc, out var ip)) return;
        using var tcp = new TcpClient { NoDelay = true };
        using (var connect = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            connect.CancelAfter(TimeSpan.FromSeconds(10));
            await tcp.ConnectAsync(IPAddress.Parse(ip), 443, connect.Token);
        }
        var upstream = tcp.GetStream();
        await upstream.WriteAsync(relay, token);
        await BridgeTcpAsync(stream, upstream, ciphers, token);
    }

    /// <summary>The original's order: Telegram's WS front (direct SNI, then fronted), then the Cloudflare proxy domains.</summary>
    private static async Task<RawWebSocket?> ConnectWebSocketAsync(TelegramProxy.ClientInit init, CancellationToken token)
    {
        if (!init.TestDc && TelegramProxy.WsTargets.TryGetValue(init.Dc, out var target))
        {
            foreach (var domain in TelegramProxy.WsDomains(init.Dc, init.Media))
                foreach (var fronting in new[] { false, true })
                {
                    var ws = await TryConnect(target, domain, fronting ? TelegramProxy.FrontingSni : null, fronting ? 7 : 8, token);
                    if (ws != null) return ws;
                }
        }
        if (!init.TestDc)
        {
            foreach (var base_ in TelegramProxy.CfDomains.OrderBy(_ => Shuffle.Next()).Take(4))
            {
                var host = $"kws{init.Dc}.{base_}";
                var ws = await TryConnect(host, host, null, 5, token);
                if (ws != null) return ws;
            }
        }
        return null;
    }

    private static async Task<RawWebSocket?> TryConnect(string target, string domain, string? sni, int seconds, CancellationToken token)
    {
        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(seconds));
            return await RawWebSocket.ConnectAsync(target, domain, sni, timeout.Token);
        }
        catch
        {
            return null;
        }
    }

    private static async Task BridgeWebSocketAsync(NetworkStream client, RawWebSocket ws, TelegramProxy.Ciphers c, MtProtoSplitter splitter, CancellationToken token)
    {
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(token);
        var up = Task.Run(async () =>
        {
            var buffer = new byte[65536];
            try
            {
                while (true)
                {
                    var n = await client.ReadAsync(buffer, stop.Token);
                    if (n == 0)
                    {
                        foreach (var tail in splitter.Flush()) await ws.SendAsync(tail, stop.Token);
                        break;
                    }
                    var plain = c.ClientDecrypt.Transform(buffer.AsSpan(0, n));
                    var encrypted = c.TelegramEncrypt.Transform(plain);
                    foreach (var part in splitter.Split(encrypted, plain)) await ws.SendAsync(part, stop.Token);
                }
            }
            catch { }
        });
        var down = Task.Run(async () =>
        {
            try
            {
                while (true)
                {
                    var data = await ws.ReceiveAsync(stop.Token);
                    if (data == null) break;
                    var plain = c.TelegramDecrypt.Transform(data);
                    await client.WriteAsync(c.ClientEncrypt.Transform(plain), stop.Token);
                }
            }
            catch { }
        });
        await Task.WhenAny(up, down);
        stop.Cancel();
    }

    private static async Task BridgeTcpAsync(NetworkStream client, NetworkStream upstream, TelegramProxy.Ciphers c, CancellationToken token)
    {
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(token);
        async Task Pump(Stream from, Stream to, Func<byte[], byte[]> transform)
        {
            var buffer = new byte[65536];
            try
            {
                while (true)
                {
                    var n = await from.ReadAsync(buffer, stop.Token);
                    if (n == 0) break;
                    await to.WriteAsync(transform(buffer[..n]), stop.Token);
                }
            }
            catch { }
        }
        var up = Pump(client, upstream, d => c.TelegramEncrypt.Transform(c.ClientDecrypt.Transform(d)));
        var down = Pump(upstream, client, d => c.ClientEncrypt.Transform(c.TelegramDecrypt.Transform(d)));
        await Task.WhenAny(up, down);
        stop.Cancel();
    }
}

/// <summary>Just enough of a WebSocket client: binary frames over TLS to a chosen address with a chosen SNI.</summary>
internal sealed class RawWebSocket : IDisposable
{
    private readonly TcpClient tcp;
    private readonly Stream stream;
    private readonly SemaphoreSlim writeLock = new(1, 1);

    private RawWebSocket(TcpClient tcp, Stream stream)
    {
        this.tcp = tcp;
        this.stream = stream;
    }

    /// <param name="target">address or host to connect to</param>
    /// <param name="domain">Host header (and SNI unless <paramref name="sni"/> is given)</param>
    /// <param name="sni">domain fronting: a different TLS name; the certificate is then not checked against the domain</param>
    public static async Task<RawWebSocket> ConnectAsync(string target, string domain, string? sni, CancellationToken token, string path = TelegramProxy.WsPath)
    {
        var tcp = new TcpClient { NoDelay = true };
        try
        {
            await tcp.ConnectAsync(target, 443, token);
            var fronted = sni != null;
            var ssl = new SslStream(tcp.GetStream(), false, (_, _, _, errors) => fronted || errors == SslPolicyErrors.None);
            await ssl.AuthenticateAsClientAsync(new SslClientAuthenticationOptions { TargetHost = sni ?? domain }, token);
            var key = Convert.ToBase64String(RandomNumberGenerator.GetBytes(16));
            var request = $"GET {path} HTTP/1.1\r\nHost: {domain}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Protocol: binary\r\n\r\n";
            await ssl.WriteAsync(Encoding.ASCII.GetBytes(request), token);
            var status = await ReadLineAsync(ssl, token);
            while ((await ReadLineAsync(ssl, token)).Length > 0) { }
            var parts = status.Split(' ', 3);
            if (parts.Length < 2 || parts[1] != "101") throw new IOException("WebSocket: " + status);
            return new RawWebSocket(tcp, ssl);
        }
        catch
        {
            tcp.Dispose();
            throw;
        }
    }

    private static async Task<string> ReadLineAsync(Stream s, CancellationToken token)
    {
        var sb = new StringBuilder();
        var one = new byte[1];
        while (true)
        {
            if (await s.ReadAsync(one, token) == 0) throw new EndOfStreamException();
            if (one[0] == '\n') break;
            if (one[0] != '\r') sb.Append((char)one[0]);
            if (sb.Length > 8192) throw new IOException("header too long");
        }
        return sb.ToString();
    }

    public Task SendAsync(byte[] data, CancellationToken token) => SendFrameAsync(0x2, data, token);

    private async Task SendFrameAsync(byte opcode, byte[] data, CancellationToken token)
    {
        var header = new byte[14];
        var n = 0;
        header[n++] = (byte)(0x80 | opcode);
        if (data.Length < 126) header[n++] = (byte)(0x80 | data.Length);
        else if (data.Length <= 0xFFFF)
        {
            header[n++] = 0x80 | 126;
            BinaryPrimitives.WriteUInt16BigEndian(header.AsSpan(n), (ushort)data.Length);
            n += 2;
        }
        else
        {
            header[n++] = 0x80 | 127;
            BinaryPrimitives.WriteUInt64BigEndian(header.AsSpan(n), (ulong)data.Length);
            n += 8;
        }
        var mask = RandomNumberGenerator.GetBytes(4);
        var frame = new byte[n + 4 + data.Length];
        header.AsSpan(0, n).CopyTo(frame);
        mask.CopyTo(frame, n);
        for (var i = 0; i < data.Length; i++) frame[n + 4 + i] = (byte)(data[i] ^ mask[i & 3]);
        await writeLock.WaitAsync(token);
        try { await stream.WriteAsync(frame, token); }
        finally { writeLock.Release(); }
    }

    /// <summary>Next data message; null when the server closed.</summary>
    public async Task<byte[]?> ReceiveAsync(CancellationToken token)
    {
        var message = new MemoryStream();
        while (true)
        {
            var head = new byte[2];
            await stream.ReadExactlyAsync(head, token);
            var fin = (head[0] & 0x80) != 0;
            var opcode = head[0] & 0x0F;
            long length = head[1] & 0x7F;
            if (length == 126)
            {
                var ext = new byte[2];
                await stream.ReadExactlyAsync(ext, token);
                length = BinaryPrimitives.ReadUInt16BigEndian(ext);
            }
            else if (length == 127)
            {
                var ext = new byte[8];
                await stream.ReadExactlyAsync(ext, token);
                length = (long)BinaryPrimitives.ReadUInt64BigEndian(ext);
            }
            byte[]? mask = null;
            if ((head[1] & 0x80) != 0)
            {
                mask = new byte[4];
                await stream.ReadExactlyAsync(mask, token);
            }
            if (length > 16 * 1024 * 1024) throw new IOException("frame too large");
            var payload = new byte[length];
            await stream.ReadExactlyAsync(payload, token);
            if (mask != null) for (var i = 0; i < payload.Length; i++) payload[i] ^= mask[i & 3];
            switch (opcode)
            {
                case 0x8:
                    return null;
                case 0x9:
                    await SendFrameAsync(0xA, payload, token);
                    continue;
                case 0xA:
                    continue;
            }
            message.Write(payload);
            if (fin) return message.ToArray();
        }
    }

    public void Dispose()
    {
        try { stream.Dispose(); } catch { }
        tcp.Dispose();
    }
}

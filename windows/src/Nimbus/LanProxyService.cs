using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// HTTP CONNECT / plain HTTP and SOCKS5 on one port for phones on the same Wi-Fi. Connections leave from this computer,
/// so winws applies to them; SOCKS5 to Telegram goes the way of the local Telegram proxy.
/// </summary>
internal sealed class LanProxyService
{
    private const string RuleName = "Nimbus LAN proxy";
    private TcpListener? listener;
    private CancellationTokenSource? cancel;

    public bool Running => listener != null;
    public bool FirewallBlocked { get; private set; }

    public void Start(int port)
    {
        Stop();
        var l = new TcpListener(IPAddress.IPv6Any, port);
        l.Server.DualMode = true;
        l.Start();
        listener = l;
        cancel = new CancellationTokenSource();
        var token = cancel.Token;
        _ = Task.Run(async () =>
        {
            while (!token.IsCancellationRequested)
            {
                TcpClient client;
                try { client = await l.AcceptTcpClientAsync(token); }
                catch { break; }
                if (client.Client.RemoteEndPoint is not IPEndPoint remote || !LanProxy.IsAllowedClient(remote.Address))
                {
                    client.Dispose();
                    continue;
                }
                _ = Task.Run(() => HandleAsync(client, token));
            }
        });
        EnsureFirewallRule(port);
        Log.Write($"lan proxy: on port {port}");
    }

    public void Stop()
    {
        if (listener == null) return;
        cancel?.Cancel();
        try { listener.Stop(); } catch { }
        listener = null;
        FirewallBlocked = false;
        DeleteFirewallRule();
    }

    /// <summary>Inbound rule for the local subnet only; verifies exit code and rule presence.</summary>
    public bool EnsureFirewallRule(int port)
    {
        try
        {
            Netsh($"advfirewall firewall delete rule name=\"{RuleName}\"");
            var addCode = Netsh($"advfirewall firewall add rule name=\"{RuleName}\" dir=in action=allow protocol=TCP localport={port} remoteip=localsubnet");
            var ok = addCode == 0 && IsFirewallRulePresent();
            FirewallBlocked = !ok;
            if (!ok) Log.Write($"lan proxy firewall: add exited {addCode}, rule missing or blocked");
            return ok;
        }
        catch (Exception ex)
        {
            FirewallBlocked = true;
            Log.Write("lan proxy firewall: " + ex.Message);
            return false;
        }
    }

    public static bool IsFirewallRulePresent()
    {
        try
        {
            return Netsh($"advfirewall firewall show rule name=\"{RuleName}\"") == 0;
        }
        catch
        {
            return false;
        }
    }

    public static void RemoveFirewallRule() => DeleteFirewallRule();

    private static void DeleteFirewallRule()
    {
        try
        {
            Netsh($"advfirewall firewall delete rule name=\"{RuleName}\"");
        }
        catch (Exception ex)
        {
            Log.Write("lan proxy firewall: " + ex.Message);
        }
    }

    private static int Netsh(string arguments)
    {
        var psi = new ProcessStartInfo("netsh.exe", arguments) { CreateNoWindow = true, UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
        using var p = Process.Start(psi);
        if (p == null) return -1;
        p.StandardOutput.ReadToEnd();
        p.StandardError.ReadToEnd();
        return p.WaitForExit(10000) ? p.ExitCode : -1;
    }

    /// <summary>The Wi-Fi or Ethernet address phones should use; empty when there is none.</summary>
    public static string LanAddress()
    {
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                if (nic.NetworkInterfaceType is not (NetworkInterfaceType.Wireless80211 or NetworkInterfaceType.Ethernet or NetworkInterfaceType.GigabitEthernet)) continue;
                var props = nic.GetIPProperties();
                if (!props.GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any))) continue;
                foreach (var a in props.UnicastAddresses)
                {
                    var ip = a.Address.ToString();
                    if (a.Address.AddressFamily == AddressFamily.InterNetwork && LanProxy.IsAllowedClient(ip) && !ip.StartsWith("169.254.") && !ip.StartsWith("127."))
                        return ip;
                }
            }
        }
        catch { }
        return "";
    }

    private static async Task HandleAsync(TcpClient client, CancellationToken token)
    {
        using (client)
        {
            client.NoDelay = true;
            var stream = client.GetStream();
            try
            {
                var first = new byte[1];
                using (var t = CancellationTokenSource.CreateLinkedTokenSource(token))
                {
                    t.CancelAfter(TimeSpan.FromSeconds(15));
                    await stream.ReadExactlyAsync(first, t.Token);
                }
                if (LanProxy.Detect(first[0]) == LanProxy.Kind.Socks5) await SocksAsync(stream, token);
                else await HttpAsync(stream, first[0], token);
            }
            catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException or EndOfStreamException or System.Security.Authentication.AuthenticationException)
            {
            }
            catch (Exception ex)
            {
                Log.Write("lan proxy: " + ex.Message);
            }
        }
    }

    private static async Task<byte[]> ReadAsync(NetworkStream s, int count, CancellationToken token)
    {
        var b = new byte[count];
        await s.ReadExactlyAsync(b, token);
        return b;
    }

    private static readonly byte[] SocksOk = { 5, 0, 0, 1, 0, 0, 0, 0, 0, 0 };

    private static async Task SocksAsync(NetworkStream client, CancellationToken token)
    {
        var methods = await ReadAsync(client, 1, token);
        await ReadAsync(client, methods[0], token);
        await client.WriteAsync(new byte[] { 5, 0 }, token);
        var request = await ReadAsync(client, 4, token);
        if (request[0] != 5) return;
        string host;
        switch (request[3])
        {
            case 1: host = new IPAddress(await ReadAsync(client, 4, token)).ToString(); break;
            case 3:
                var length = await ReadAsync(client, 1, token);
                host = Encoding.ASCII.GetString(await ReadAsync(client, length[0], token));
                break;
            case 4: host = new IPAddress(await ReadAsync(client, 16, token)).ToString(); break;
            default: return;
        }
        var p = await ReadAsync(client, 2, token);
        var port = p[0] << 8 | p[1];
        if (request[1] != 1)
        {
            await client.WriteAsync(new byte[] { 5, 7, 0, 1, 0, 0, 0, 0, 0, 0 }, token);
            return;
        }
        if (LanProxy.IsTelegram(host))
        {
            await client.WriteAsync(SocksOk, token);
            // Telegram sends an obfuscated2 init: carry it like the local Telegram proxy does
            var handshake = new byte[TelegramProxy.HandshakeLength];
            var read = 0;
            using (var t = CancellationTokenSource.CreateLinkedTokenSource(token))
            {
                t.CancelAfter(TimeSpan.FromSeconds(5));
                try { while (read < handshake.Length) { var n = await client.ReadAsync(handshake.AsMemory(read), t.Token); if (n == 0) return; read += n; } }
                catch (OperationCanceledException) when (!token.IsCancellationRequested) { }
            }
            var init = read == handshake.Length ? TelegramProxy.ParseInitPlain(handshake) : null;
            if (init != null)
            {
                await TelegramService.RelayAsync(client, init, null, token);
                return;
            }
            using var direct = await ConnectAsync(host, port, token);
            var upstream = direct.GetStream();
            await upstream.WriteAsync(handshake.AsMemory(0, read), token);
            await PipeAsync(client, upstream, token);
            return;
        }
        TcpClient tcp;
        try { tcp = await ConnectAsync(host, port, token); }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException)
        {
            await client.WriteAsync(new byte[] { 5, 5, 0, 1, 0, 0, 0, 0, 0, 0 }, token);
            return;
        }
        using (tcp)
        {
            await client.WriteAsync(SocksOk, token);
            await PipeAsync(client, tcp.GetStream(), token);
        }
    }

    private static async Task HttpAsync(NetworkStream client, byte first, CancellationToken token)
    {
        var head = new StringBuilder().Append((char)first);
        using (var t = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            t.CancelAfter(TimeSpan.FromSeconds(15));
            var one = new byte[1];
            while (!head.ToString().EndsWith("\r\n\r\n"))
            {
                if (head.Length > 16384) return;
                await client.ReadExactlyAsync(one, t.Token);
                head.Append((char)one[0]);
            }
        }
        var request = LanProxy.ParseHttp(head.ToString());
        if (request == null)
        {
            await client.WriteAsync(Encoding.ASCII.GetBytes("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"), token);
            return;
        }
        TcpClient tcp;
        try { tcp = await ConnectAsync(request.Host, request.Port, token); }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException)
        {
            await client.WriteAsync(Encoding.ASCII.GetBytes("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"), token);
            return;
        }
        using (tcp)
        {
            var upstream = tcp.GetStream();
            if (request.Connect) await client.WriteAsync(Encoding.ASCII.GetBytes("HTTP/1.1 200 Connection Established\r\n\r\n"), token);
            else await upstream.WriteAsync(Encoding.Latin1.GetBytes(request.Forward), token);
            await PipeAsync(client, upstream, token);
        }
    }

    private static async Task<TcpClient> ConnectAsync(string host, int port, CancellationToken token)
    {
        var tcp = new TcpClient(AddressFamily.InterNetworkV6) { NoDelay = true };
        tcp.Client.DualMode = true;
        using var t = CancellationTokenSource.CreateLinkedTokenSource(token);
        t.CancelAfter(TimeSpan.FromSeconds(10));
        try { await tcp.ConnectAsync(host, port, t.Token); }
        catch { tcp.Dispose(); throw; }
        return tcp;
    }

    private static async Task PipeAsync(NetworkStream a, NetworkStream b, CancellationToken token)
    {
        using var done = CancellationTokenSource.CreateLinkedTokenSource(token);
        var up = a.CopyToAsync(b, done.Token);
        var down = b.CopyToAsync(a, done.Token);
        try { await Task.WhenAny(up, down); }
        finally { done.Cancel(); }
        try { await Task.WhenAll(up, down); } catch { }
    }
}

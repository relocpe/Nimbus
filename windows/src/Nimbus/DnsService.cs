using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// «Зашифрованный DNS»: a resolver on 127.0.0.1:53 and [::1]:53 that sends every query over DoH (Cloudflare, Google,
/// Quad9, by their own addresses), and the system DNS of the active adapter pointed at it. The adapter's own settings
/// are saved to dns-backup before the change and put back on off, quit, a VPN, sleep, a network change, and on the next
/// start after a crash.
/// </summary>
internal sealed class DnsService
{
    private readonly List<UdpClient> sockets = new();
    private readonly List<TcpListener> tcpListeners = new();
    private CancellationTokenSource? cancel;
    private readonly DohRotation rotation = new(EncryptedDns.Servers.Length);
    private readonly HttpClient[] clients;
    private string appliedInterface = "";
    private readonly YoutubeDnsRouter youtube;
    private volatile bool engineActive;
    private Process? watchdog;

    public bool YoutubeDnsPicked => youtube.FrontendOverrideActive;
    public bool Running => sockets.Count > 0;
    public bool Applied => File.Exists(Paths.DnsBackup);
    public bool EngineActive { get => engineActive; set => engineActive = value; }
    public void ResetYoutubeCache() => youtube.ResetCache();

    public DnsService()
    {
        clients = EncryptedDns.Servers.Select(server =>
        {
            var handler = new SocketsHttpHandler
            {
                ConnectTimeout = TimeSpan.FromSeconds(3),
                PooledConnectionLifetime = TimeSpan.FromMinutes(5),
                // never through the system resolver: that is us
                ConnectCallback = async (context, token) =>
                {
                    Exception? last = null;
                    foreach (var address in server.Addresses)
                    {
                        var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                        try
                        {
                            await socket.ConnectAsync(IPAddress.Parse(address), context.DnsEndPoint.Port, token);
                            return new NetworkStream(socket, true);
                        }
                        catch (Exception ex)
                        {
                            last = ex;
                            socket.Dispose();
                        }
                    }
                    throw last ?? new IOException("no address");
                },
            };
            return new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(4) };
        }).ToArray();
        youtube = new YoutubeDnsRouter(LookupAAsync, ProbeTlsAsync, isEngineActive: () => engineActive);
    }

    /// <summary>A records for a name over DoH, straight from upstream (no YouTube routing).</summary>
    private async Task<IReadOnlyList<IPAddress>> LookupAAsync(string host)
    {
        var answer = await UpstreamAsync(DnsWire.BuildQuery(host, YoutubeDnsRouter.TypeA), CancellationToken.None);
        return answer == null ? Array.Empty<IPAddress>() : DnsWire.ARecords(answer);
    }

    /// <summary>TLS to the address with the given name; true when the handshake completes with a valid certificate.</summary>
    private static async Task<bool> ProbeTlsAsync(IPAddress ip, string sni)
    {
        var timeout = sni == "www.youtube.com" ? TimeSpan.FromSeconds(2) : TimeSpan.FromSeconds(1.5);
        using var cts = new CancellationTokenSource(timeout);
        using var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
        try
        {
            await socket.ConnectAsync(ip, 443, cts.Token);
            using var ssl = new System.Net.Security.SslStream(new NetworkStream(socket, false));
            await ssl.AuthenticateAsClientAsync(new System.Net.Security.SslClientAuthenticationOptions { TargetHost = sni }, cts.Token);
            return ssl.IsAuthenticated;
        }
        catch
        {
            return false;
        }
    }

    public void Start()
    {
        if (Running) return;
        cancel = new CancellationTokenSource();
        foreach (var endpoint in new[] { new IPEndPoint(IPAddress.Loopback, 53), new IPEndPoint(IPAddress.IPv6Loopback, 53) })
        {
            try
            {
                var udp = new UdpClient(endpoint);
                sockets.Add(udp);
                var token = cancel.Token;
                _ = Task.Run(() => ServeAsync(udp, token));
            }
            catch (Exception ex)
            {
                Log.Write($"dns: cannot listen on {endpoint}: {ex.Message}");
            }
        }
        if (!sockets.Any(s => ((IPEndPoint)s.Client.LocalEndPoint!).AddressFamily == AddressFamily.InterNetwork))
        {
            Stop();
            throw new InvalidOperationException("Порт 53 занят другой программой. Закройте её или выключите зашифрованный DNS.");
        }
        foreach (var endpoint in new[] { new IPEndPoint(IPAddress.Loopback, 53), new IPEndPoint(IPAddress.IPv6Loopback, 53) })
        {
            try
            {
                var tcp = new TcpListener(endpoint);
                tcp.Start();
                tcpListeners.Add(tcp);
                var token = cancel.Token;
                _ = Task.Run(() => ServeTcpAsync(tcp, token));
            }
            catch (Exception ex)
            {
                Log.Write($"dns: cannot listen TCP on {endpoint}: {ex.Message}");
            }
        }
    }

    public void Stop()
    {
        cancel?.Cancel();
        foreach (var s in sockets) s.Dispose();
        sockets.Clear();
        foreach (var t in tcpListeners) { try { t.Stop(); } catch { } }
        tcpListeners.Clear();
        StopWatchdog();
    }

    private async Task ServeTcpAsync(TcpListener listener, CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            TcpClient client;
            try { client = await listener.AcceptTcpClientAsync(token); }
            catch { break; }
            _ = Task.Run(() => HandleTcpClientAsync(client, token));
        }
    }

    private async Task HandleTcpClientAsync(TcpClient client, CancellationToken token)
    {
        using (client)
        {
            try
            {
                client.NoDelay = true;
                using var stream = client.GetStream();
                var header = new byte[2];
                while (!token.IsCancellationRequested)
                {
                    using var readCts = CancellationTokenSource.CreateLinkedTokenSource(token);
                    readCts.CancelAfter(TimeSpan.FromSeconds(10));
                    if (!await ReadExactAsync(stream, header, readCts.Token)) break;
                    var len = (header[0] << 8) | header[1];
                    if (len < 12 || len > 65535) break;
                    var query = new byte[len];
                    if (!await ReadExactAsync(stream, query, readCts.Token)) break;
                    var answer = await ResolveAsync(query, readCts.Token);
                    if (answer == null || answer.Length > 65535) continue;
                    var framed = EncryptedDns.FrameTcp(answer);
                    await stream.WriteAsync(framed, readCts.Token);
                }
            }
            catch { }
        }
    }

    private static async Task<bool> ReadExactAsync(NetworkStream stream, byte[] buffer, CancellationToken token)
    {
        var offset = 0;
        while (offset < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(offset, buffer.Length - offset), token);
            if (n == 0) return false;
            offset += n;
        }
        return true;
    }

    private async Task ServeAsync(UdpClient udp, CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            UdpReceiveResult packet;
            try { packet = await udp.ReceiveAsync(token); }
            catch { break; }
            _ = Task.Run(async () =>
            {
                var answer = await ResolveAsync(packet.Buffer, token);
                if (answer == null) return;
                try { await udp.SendAsync(answer, packet.RemoteEndPoint, token); } catch { }
            });
        }
    }

    /// <summary>One query over DoH, trying the servers in rotation order; SERVFAIL when none answered.</summary>
    public async Task<byte[]?> ResolveAsync(byte[] query, CancellationToken token)
    {
        var answer = await UpstreamAsync(query, token);
        var question = EncryptedDns.ParseQuery(query);
        if (answer == null || question == null || YoutubeDnsRouter.Classify(question.Name) == YoutubeDnsKind.None) return answer;
        try
        {
            var decision = await youtube.DecideAsync(question.Name, question.Type, answer);
            return YoutubeDnsRouter.Apply(query, answer, decision);
        }
        catch (Exception ex)
        {
            Log.Write("dns: youtube routing: " + ex.Message);
            return answer;
        }
    }

    private async Task<byte[]?> UpstreamAsync(byte[] query, CancellationToken token)
    {
        var question = EncryptedDns.ParseQuery(query);
        if (question == null) return null;
        var body = EncryptedDns.ForDoh(query);
        foreach (var index in rotation.Order(DateTime.UtcNow))
        {
            try
            {
                using var request = new HttpRequestMessage(HttpMethod.Post, EncryptedDns.Servers[index].Url) { Content = new ByteArrayContent(body) };
                request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/dns-message");
                request.Headers.Accept.ParseAdd("application/dns-message");
                using var response = await clients[index].SendAsync(request, token);
                if (!response.IsSuccessStatusCode) throw new HttpRequestException(((int)response.StatusCode).ToString());
                var bytes = await response.Content.ReadAsByteArrayAsync(token);
                if (!EncryptedDns.IsResponseTo(bytes, body)) throw new IOException("not a DNS answer");
                rotation.Success(index);
                return EncryptedDns.WithId(bytes, question.Id);
            }
            catch (Exception) when (!token.IsCancellationRequested)
            {
                rotation.Failure(index, DateTime.UtcNow);
            }
        }
        return EncryptedDns.ServFail(query);
    }

    /// <summary>Points the active adapter at us, after saving what it had.</summary>
    public void Apply(string interfaceName)
    {
        if (string.IsNullOrEmpty(interfaceName)) return;
        if (!Applied)
        {
            var backup = Capture(interfaceName);
            File.WriteAllText(Paths.DnsBackup, backup.Format());
        }
        Netsh($"interface ipv4 set dnsservers name=\"{interfaceName}\" source=static address={EncryptedDns.Loopback} register=none validate=no");
        Netsh($"interface ipv6 set dnsservers name=\"{interfaceName}\" source=static address=::1 register=none validate=no");
        appliedInterface = interfaceName;
        EnsureWatchdog();
        Flush();
        Log.Write("dns: encrypted DNS on " + interfaceName);
    }

    private void EnsureWatchdog()
    {
        try
        {
            if (watchdog != null && !watchdog.HasExited) return;
            watchdog?.Dispose();
            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe)) return;
            var psi = new ProcessStartInfo(exe, $"--dns-watch {Environment.ProcessId}")
            {
                CreateNoWindow = true,
                UseShellExecute = false,
                WindowStyle = ProcessWindowStyle.Hidden,
            };
            watchdog = Process.Start(psi);
        }
        catch (Exception ex)
        {
            Log.Write("dns: watchdog start failed: " + ex.Message);
        }
    }

    public void StopWatchdog()
    {
        try
        {
            if (watchdog != null && !watchdog.HasExited) watchdog.Kill();
        }
        catch { }
        finally
        {
            watchdog?.Dispose();
            watchdog = null;
        }
    }

    /// <summary>Detached watchdog entry point: waits for the parent Nimbus process to exit and restores DNS if still applied.</summary>
    public static int RunWatchdog(int parentPid)
    {
        try
        {
            using var parent = Process.GetProcessById(parentPid);
            parent.WaitForExit();
        }
        catch { }
        try
        {
            if (File.Exists(Paths.DnsBackup)) Restore();
        }
        catch { }
        return 0;
    }

    /// <summary>Puts back what dns-backup holds. Safe to call any time; does nothing without a backup.</summary>
    public static void Restore()
    {
        if (!File.Exists(Paths.DnsBackup)) return;
        var backup = EncryptedDns.Backup.Parse(File.ReadAllText(Paths.DnsBackup));
        foreach (var (name, servers) in backup.Entries)
        {
            var v6 = name.EndsWith("#6", StringComparison.Ordinal);
            var adapter = v6 ? name[..^2] : name;
            var family = v6 ? "ipv6" : "ipv4";
            if (servers.Count == 0)
            {
                Netsh($"interface {family} set dnsservers name=\"{adapter}\" source=dhcp");
                continue;
            }
            Netsh($"interface {family} set dnsservers name=\"{adapter}\" source=static address={servers[0]} register=primary validate=no");
            for (var i = 1; i < servers.Count; i++)
                Netsh($"interface {family} add dnsservers name=\"{adapter}\" address={servers[i]} index={i + 1} validate=no");
        }
        File.Delete(Paths.DnsBackup);
        Flush();
        Log.Write("dns: system DNS restored");
    }

    public string AppliedInterface => appliedInterface;

    /// <summary>Static servers from the registry; none means the adapter gets DNS automatically.</summary>
    private static EncryptedDns.Backup Capture(string interfaceName)
    {
        var entries = new List<(string, IReadOnlyList<string>)>();
        var nic = NetworkInterface.GetAllNetworkInterfaces().FirstOrDefault(n => n.Name == interfaceName);
        var id = nic?.Id ?? "";
        entries.Add((interfaceName, ReadStatic(@"SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\" + id)));
        entries.Add((interfaceName + "#6", ReadStatic(@"SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\" + id)));
        return new EncryptedDns.Backup(entries);
    }

    private static IReadOnlyList<string> ReadStatic(string key)
    {
        try
        {
            using var k = Registry.LocalMachine.OpenSubKey(key);
            var value = k?.GetValue("NameServer") as string ?? "";
            return value.Split(new[] { ',', ' ' }, StringSplitOptions.RemoveEmptyEntries)
                .Where(s => s != EncryptedDns.Loopback && s != "::1").ToArray();
        }
        catch
        {
            return Array.Empty<string>();
        }
    }

    private static void Netsh(string arguments)
    {
        var psi = new ProcessStartInfo("netsh.exe", arguments) { CreateNoWindow = true, UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
        using var p = Process.Start(psi);
        if (p == null) return;
        p.WaitForExit(8000);
        if (p.ExitCode != 0) Log.Write("netsh " + arguments + ": " + p.StandardOutput.ReadToEnd().Trim());
    }

    private static void Flush()
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo("ipconfig.exe", "/flushdns") { CreateNoWindow = true, UseShellExecute = false });
            p?.WaitForExit(4000);
        }
        catch { }
    }
}

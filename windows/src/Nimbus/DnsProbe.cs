using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Security;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Runs the DNS substitution check (see DnsSubstitution). Only runs when asked.</summary>
internal static class DnsProbe
{
    private static readonly string[] DohServers =
    {
        "https://cloudflare-dns.com/dns-query?type=A&name=",
        "https://dns.google/resolve?type=A&name=",
    };

    public static async Task<DnsVerdict> RunAsync(CancellationToken cancel = default)
    {
        var samples = new List<DnsSample>();
        foreach (var host in DnsSubstitution.Hosts)
        {
            var system = await SystemResolveAsync(host);
            var doh = await DohResolveAsync(host, cancel);
            var systemReal = await AnyRealAsync(host, system, cancel);
            var dohReal = systemReal && doh.Intersect(system).Any() || await AnyRealAsync(host, doh.Except(system).ToList(), cancel);
            samples.Add(new DnsSample(system.Count > 0, systemReal, doh.Count > 0, dohReal));
        }
        return DnsSubstitution.Classify(samples);
    }

    internal static async Task<List<IPAddress>> SystemResolveAsync(string host)
    {
        try
        {
            var task = System.Net.Dns.GetHostAddressesAsync(host);
            var done = await Task.WhenAny(task, Task.Delay(4000));
            if (done != task) return new List<IPAddress>();
            return (await task).Where(a => a.AddressFamily == AddressFamily.InterNetwork).ToList();
        }
        catch
        {
            return new List<IPAddress>();
        }
    }

    internal static async Task<List<IPAddress>> DohResolveAsync(string host, CancellationToken cancel)
    {
        foreach (var server in DohServers)
        {
            try
            {
                using var handler = new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(3) };
                using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(5) };
                client.DefaultRequestHeaders.Accept.ParseAdd("application/dns-json");
                var json = await client.GetStringAsync(server + Uri.EscapeDataString(host), cancel);
                var ips = DnsSubstitution.ParseDohJson(json);
                if (ips.Count > 0) return ips;
            }
            catch (Exception) when (!cancel.IsCancellationRequested)
            {
            }
        }
        return new List<IPAddress>();
    }

    internal static async Task<bool> AnyRealAsync(string host, IReadOnlyList<IPAddress> ips, CancellationToken cancel)
    {
        foreach (var ip in ips.Where(ip => !DnsSubstitution.IsBogus(ip)).Take(3))
        {
            if (await TlsOkAsync(host, ip, cancel)) return true;
        }
        return false;
    }

    /// <summary>TLS to this address with the host name; true when the certificate is valid for it.</summary>
    private static async Task<bool> TlsOkAsync(string host, IPAddress ip, CancellationToken cancel)
    {
        try
        {
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            cts.CancelAfter(TimeSpan.FromSeconds(4));
            using var tcp = new TcpClient(AddressFamily.InterNetwork);
            await tcp.ConnectAsync(ip, 443, cts.Token);
            await using var ssl = new SslStream(tcp.GetStream(), false);
            await ssl.AuthenticateAsClientAsync(new SslClientAuthenticationOptions { TargetHost = host }, cts.Token);
            return ssl.IsAuthenticated;
        }
        catch
        {
            return false;
        }
    }
}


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

/// <summary>«Не открывается сайт»: DNS (system vs DoH), TCP 443, TLS with the name, QUIC; one step at a time.</summary>
internal static class SiteProbe
{
    public static async Task RunAsync(string host, Action<SiteStep, SiteResult> report, CancellationToken cancel)
    {
        IPAddress? ip;
        if (SiteCheck.IsIp(host))
        {
            ip = IPAddress.Parse(host);
            report(SiteStep.Dns, SiteResult.Skipped);
        }
        else
        {
            var system = await DnsProbe.SystemResolveAsync(host);
            var doh = await DnsProbe.DohResolveAsync(host, cancel);
            var systemReal = system.Count > 0 && await DnsProbe.AnyRealAsync(host, system, cancel);
            var dohReal = !systemReal && doh.Count > 0 && await DnsProbe.AnyRealAsync(host, doh.Except(system).ToList(), cancel);
            if (system.Count == 0 && doh.Count == 0)
            {
                report(SiteStep.Dns, SiteResult.Blocked);
                foreach (var s in new[] { SiteStep.Tcp, SiteStep.Tls, SiteStep.Quic }) report(s, SiteResult.Skipped);
                return;
            }
            var substituted = !systemReal && dohReal && !doh.Intersect(system).Any();
            report(SiteStep.Dns, substituted ? SiteResult.Substituted : SiteResult.Ok);
            ip = substituted ? doh.First() : (system.FirstOrDefault() ?? doh.First());
        }
        cancel.ThrowIfCancellationRequested();

        var tcp = await TcpAsync(ip, cancel);
        report(SiteStep.Tcp, tcp);
        if (tcp != SiteResult.Ok)
        {
            report(SiteStep.Tls, SiteResult.Skipped);
            report(SiteStep.Quic, SiteResult.Skipped);
            return;
        }
        report(SiteStep.Tls, await TlsAsync(host, ip, cancel));
        report(SiteStep.Quic, await QuicAsync(host, cancel));
    }

    private static async Task<SiteResult> TcpAsync(IPAddress ip, CancellationToken cancel)
    {
        try
        {
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            cts.CancelAfter(TimeSpan.FromSeconds(5));
            using var tcp = new TcpClient(ip.AddressFamily);
            await tcp.ConnectAsync(ip, 443, cts.Token);
            return SiteResult.Ok;
        }
        catch (OperationCanceledException) when (!cancel.IsCancellationRequested) { return SiteResult.Timeout; }
        catch (SocketException) { return SiteResult.Blocked; }
    }

    /// <summary>A reset or a certificate for another name (a stub page) is a block by name; silence is a timeout.</summary>
    private static async Task<SiteResult> TlsAsync(string host, IPAddress ip, CancellationToken cancel)
    {
        try
        {
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            cts.CancelAfter(TimeSpan.FromSeconds(6));
            using var tcp = new TcpClient(ip.AddressFamily);
            await tcp.ConnectAsync(ip, 443, cts.Token);
            await using var ssl = new SslStream(tcp.GetStream(), false);
            await ssl.AuthenticateAsClientAsync(new SslClientAuthenticationOptions { TargetHost = SiteCheck.IsIp(host) ? null : host }, cts.Token);
            return SiteResult.Ok;
        }
        catch (OperationCanceledException) when (!cancel.IsCancellationRequested) { return SiteResult.Timeout; }
        catch (Exception) { return SiteResult.Blocked; }
    }

    private static async Task<SiteResult> QuicAsync(string host, CancellationToken cancel)
    {
        if (SiteCheck.IsIp(host)) return SiteResult.Skipped;
        try
        {
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(cancel);
            cts.CancelAfter(TimeSpan.FromSeconds(6));
            using var client = new HttpClient();
            using var request = new HttpRequestMessage(HttpMethod.Head, "https://" + host + "/")
            {
                Version = HttpVersion.Version30,
                VersionPolicy = HttpVersionPolicy.RequestVersionExact,
            };
            using var response = await client.SendAsync(request, cts.Token);
            return SiteResult.Ok;
        }
        catch (OperationCanceledException) when (!cancel.IsCancellationRequested) { return SiteResult.Timeout; }
        catch (HttpRequestException ex) when (ex.InnerException is PlatformNotSupportedException || ex.Message.Contains("HTTP/3", StringComparison.OrdinalIgnoreCase) && ex.Message.Contains("not supported", StringComparison.OrdinalIgnoreCase))
        {
            return SiteResult.Skipped;
        }
        catch (PlatformNotSupportedException) { return SiteResult.Skipped; }
        catch (Exception) { return SiteResult.Blocked; }
    }
}

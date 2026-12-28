using System;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Proxy for phones on the local network.</summary>
internal sealed partial class HudModel
{
    private bool lanProxyOn;
    private string lanProxyHost = "";
    private bool lanProxyFirewallBlocked;
    private bool phonePlatformAndroid;
    public bool LanProxyOn { get => lanProxyOn; set { if (Set(ref lanProxyOn, value)) { Raise(nameof(ShowPhoneHelp)); Raise(nameof(ShowFirewallAllow)); } } }
    public string LanProxyHost { get => lanProxyHost; set { if (Set(ref lanProxyHost, value)) { Raise(nameof(LanProxyAddress)); Raise(nameof(LanProxyHasHost)); Raise(nameof(ShowPhoneHelp)); } } }
    public bool LanProxyFirewallBlocked { get => lanProxyFirewallBlocked; set { if (Set(ref lanProxyFirewallBlocked, value)) Raise(nameof(ShowFirewallAllow)); } }
    public bool PhonePlatformAndroid { get => phonePlatformAndroid; set { if (Set(ref phonePlatformAndroid, value)) Raise(nameof(PhonePlatformIos)); } }
    public bool PhonePlatformIos => !phonePlatformAndroid;
    public int LanProxyPort => LanProxy.DefaultPort;
    public bool LanProxyHasHost => lanProxyHost.Length > 0;
    public bool ShowPhoneHelp => lanProxyOn && lanProxyHost.Length > 0;
    public bool ShowFirewallAllow => lanProxyOn && lanProxyFirewallBlocked;
    public string LanProxyAddress => lanProxyHost.Length == 0 ? "нет сети" : $"{lanProxyHost}:{LanProxyPort}";
    public Action ToggleLanProxy = () => { };
    public Action CopyLanProxy = () => { };
    public Action AllowLanProxyFirewall = () => { };
}

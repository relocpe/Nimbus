using System;
using Nimbus.Core;

namespace Nimbus;

/// <summary>Proxy for phones on the local network.</summary>
internal sealed partial class HudModel
{
    private bool lanProxyOn;
    private string lanProxyHost = "";
    public bool LanProxyOn { get => lanProxyOn; set => Set(ref lanProxyOn, value); }
    public string LanProxyHost { get => lanProxyHost; set { if (Set(ref lanProxyHost, value)) { Raise(nameof(LanProxyAddress)); Raise(nameof(LanProxyHasHost)); } } }
    public int LanProxyPort => LanProxy.DefaultPort;
    public bool LanProxyHasHost => lanProxyHost.Length > 0;
    public string LanProxyAddress => lanProxyHost.Length == 0 ? "нет сети" : $"{lanProxyHost}:{LanProxyPort}";
    public Action ToggleLanProxy = () => { };
    public Action CopyLanProxy = () => { };
}

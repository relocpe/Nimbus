using System;
using System.ComponentModel;
using System.Text.RegularExpressions;
using System.Windows;
using Nimbus.Core;

namespace Nimbus;

/// <summary>First run: intro, system check with DNS, strategy pick. Same three steps as on the Mac.</summary>
internal partial class WizardWindow : Window
{
    private readonly HudModel model;
    private readonly Action startPick;
    private readonly Action finished;
    private int step = 1;
    private bool done;

    public WizardWindow(HudModel model, Action startPick, Action finished)
    {
        this.model = model;
        this.startPick = startPick;
        this.finished = finished;
        InitializeComponent();
        model.PropertyChanged += OnModelChanged;
        Closed += (_, _) =>
        {
            model.PropertyChanged -= OnModelChanged;
            // the pick goes on without the window: closing on the last step is the same as «Готово»
            if (step == 3) done = true;
            finished();
        };
        ShowStep(1);
    }

    public bool Finished => done;

    /// <summary>--render-screens: open on a given step.</summary>
    // screenshots: no live checks, there is no dispatcher loop to come back to
    private bool preview;

    internal void Preview(int n)
    {
        preview = true;
        ShowStep(n);
    }

    private void ShowStep(int n)
    {
        step = n;
        StepNumber.Text = n.ToString();
        IntroStep.Visibility = n == 1 ? Visibility.Visible : Visibility.Collapsed;
        CheckStep.Visibility = n == 2 ? Visibility.Visible : Visibility.Collapsed;
        PickStep.Visibility = n == 3 ? Visibility.Visible : Visibility.Collapsed;
        BackButton.Visibility = n == 1 ? Visibility.Hidden : Visibility.Visible;
        NextButton.Content = n == 1 ? "Начать" : n == 2 ? "Продолжить" : "Готово";
        NextButton.Style = (Style)FindResource("BtnPri");
        var dots = new[] { Dot1, Dot2, Dot3 };
        for (var i = 0; i < dots.Length; i++)
        {
            dots[i].Width = i == n - 1 ? 34 : 6;
            dots[i].Background = (System.Windows.Media.Brush)FindResource(i == n - 1 ? "InkBrush" : "LineBrush");
        }
        if (n == 2 && !preview) RunChecks();
        if (n == 3)
        {
            if (!preview && !model.Testing && model.TestBest.Length == 0) startPick();
            UpdatePick();
        }
    }

    private async void RunChecks()
    {
        VpnValue.Text = "Проверяем…";
        DnsValue.Text = "Проверяем…";
        DnsFix.Visibility = Visibility.Collapsed;
        try
        {
            var vpn = await System.Threading.Tasks.Task.Run(SystemDiagnostics.DetectVpn);
            VpnValue.Text = vpn.IsVpn ? "Найден" : "Не найден";
        }
        catch { VpnValue.Text = "Не удалось проверить"; }
        DnsVerdict dns;
        try { dns = await DnsProbe.RunAsync(); } catch { dns = DnsVerdict.Unknown; }
        model.Dns = dns;
        DnsValue.Text = DnsSubstitution.Text(dns);
        DnsNote.Text = dns == DnsVerdict.Substituted ? "Провайдер подменяет адреса" : "";
        DnsNote.Visibility = dns == DnsVerdict.Substituted ? Visibility.Visible : Visibility.Collapsed;
        DnsFix.Visibility = dns == DnsVerdict.Substituted ? Visibility.Visible : Visibility.Collapsed;
    }

    private void SetPickBar(double fraction)
    {
        var target = Math.Clamp(fraction, 0, 1);
        if (Motion.Reduce)
        {
            PickBarScale.BeginAnimation(System.Windows.Media.ScaleTransform.ScaleXProperty, null);
            PickBarScale.ScaleX = target;
            return;
        }
        var anim = new System.Windows.Media.Animation.DoubleAnimation(target, TimeSpan.FromMilliseconds(320))
        {
            EasingFunction = new System.Windows.Media.Animation.CubicEase { EasingMode = System.Windows.Media.Animation.EasingMode.EaseOut },
        };
        PickBarScale.BeginAnimation(System.Windows.Media.ScaleTransform.ScaleXProperty, anim);
    }

    private void UpdatePick()
    {
        var progress = model.TestProgress ?? "";
        var m = Regex.Match(progress, @"(\d+)\s*/\s*(\d+)");
        if (model.Testing)
        {
            StartPick.Visibility = Visibility.Collapsed;
            if (m.Success)
            {
                PickCount.Text = $"{m.Groups[1].Value} из {m.Groups[2].Value}";
                SetPickBar(Math.Max(0.08, double.Parse(m.Groups[1].Value) / Math.Max(1, double.Parse(m.Groups[2].Value))));
            }
            else
            {
                SetPickBar(0.08);
            }
            var colon = progress.IndexOf(": ", StringComparison.Ordinal);
            PickName.Text = colon >= 0 ? progress[(colon + 2)..] : progress;
        }
        else if (model.TestBest.Length > 0)
        {
            StartPick.Visibility = Visibility.Collapsed;
            PickName.Text = model.StrategyName;
            PickId.Text = model.TestBest;
            SetPickBar(1);
        }
        else
        {
            StartPick.Visibility = Visibility.Visible;
            StartPick.IsEnabled = true;
            StartPick.Content = "Подобрать";
            SetPickBar(0);
        }
        DiscordValue.Text = model.DiscordText;
        YouTubeValue.Text = model.YouTubeText;
        NextButton.IsEnabled = !model.Testing;
        NextButton.Style = (Style)FindResource(StartPick.Visibility == Visibility.Visible ? "Btn" : "BtnPri");
    }

    private void OnModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (step == 3) UpdatePick();
    }

    private void Next_Click(object sender, RoutedEventArgs e)
    {
        if (step < 3) { ShowStep(step + 1); return; }
        done = true;
        Close();
    }

    private void Back_Click(object sender, RoutedEventArgs e)
    {
        if (step > 1) ShowStep(step - 1);
    }

    private void StartPick_Click(object sender, RoutedEventArgs e)
    {
        startPick();
        UpdatePick();
    }

    private void DnsFix_Click(object sender, RoutedEventArgs e) => model.OpenDnsSettings();

    protected override void OnClosing(CancelEventArgs e)
    {
        // closing early is fine: the wizard comes back next launch until it is finished
        base.OnClosing(e);
        _ = done;
    }
}


using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;
using Nimbus.Core;

namespace Nimbus;

/// <summary>
/// Spring easing curve matching macOS Dictator springs (underdamped when DampingFraction &lt; 1, critically damped at 1).
/// </summary>
internal sealed class SpringEase : EasingFunctionBase
{
    public double Response { get; set; } = 0.34;

    // the curve below is already the whole spring; EaseOut (the default) would flip it
    public SpringEase() => EasingMode = EasingMode.EaseIn;
    public double DurationSeconds { get; set; } = 0.6;
    public double DampingFraction { get; set; } = 0.78;

    protected override double EaseInCore(double t)
    {
        var omega = 2 * Math.PI / Response;
        var z = Math.Clamp(DampingFraction, 0.2, 1.0);
        double F(double x)
        {
            if (z >= 0.999) return 1 - (1 + omega * x) * Math.Exp(-omega * x);
            var wd = omega * Math.Sqrt(1 - z * z);
            return 1 - Math.Exp(-z * omega * x) * (Math.Cos(wd * x) + z * omega / wd * Math.Sin(wd * x));
        }
        var end = F(DurationSeconds);
        return Math.Abs(end) < 1e-6 ? t : F(t * DurationSeconds) / end;
    }

    protected override Freezable CreateInstanceCore() => new SpringEase();
}

/// <summary>
/// Underdamped spring for the switch (B v2, Dictator): k = 178.7, c = 18.72, mass 1, i.e. response 0.47 s and
/// ζ 0.70: 4.6 % overshoot peaking at 325 ms, at rest after about 750 ms (<see cref="Settle"/>).
/// </summary>
internal sealed class DampedSpringEase : EasingFunctionBase
{
    public double Stiffness { get; set; } = 178.7;
    public double Damping { get; set; } = 18.72;
    public double Settle { get; set; } = 0.75;

    // the curve below is already the whole spring; EaseOut (the default) would flip it
    public DampedSpringEase() => EasingMode = EasingMode.EaseIn;

    protected override double EaseInCore(double t)
    {
        if (Motion.Reduce) return Math.Min(1.0, t * 5.0);
        var w = Math.Sqrt(Stiffness);
        var z = Damping / (2 * w);
        var x = t * Settle;
        if (z >= 1) return 1 - (1 + w * x) * Math.Exp(-w * x);
        var wd = w * Math.Sqrt(1 - z * z);
        return 1 - Math.Exp(-z * w * x) * (Math.Cos(wd * x) + z * w / wd * Math.Sin(wd * x));
    }

    protected override Freezable CreateInstanceCore() => new DampedSpringEase();
}

/// <summary>True when the bound value equals the converter parameter (sidebar selection).</summary>
internal sealed class EqualsConverter : System.Windows.Data.IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, System.Globalization.CultureInfo culture) =>
        Equals(value?.ToString(), parameter?.ToString());

    public object ConvertBack(object value, Type targetType, object parameter, System.Globalization.CultureInfo culture) =>
        System.Windows.Data.Binding.DoNothing;
}

/// <summary>Sidebar item glyph (Segoe Fluent Icons code point).</summary>
internal static class Side
{
    public static readonly DependencyProperty GlyphProperty =
        DependencyProperty.RegisterAttached("Glyph", typeof(string), typeof(Side), new PropertyMetadata(""));

    public static string GetGlyph(DependencyObject o) => (string)o.GetValue(GlyphProperty);
    public static void SetGlyph(DependencyObject o, string value) => o.SetValue(GlyphProperty, value);
}

internal enum SpringKind { Snappy, Smooth, Panel }

internal static class Motion
{
    public static bool Reduce => Theme.ReduceMotion;
    public const double StaggerStep = 0.022;

    private static (double Response, double Duration) Params(SpringKind kind) => kind switch
    {
        SpringKind.Snappy => (0.24, 0.42),
        SpringKind.Panel => (0.42, 0.72),
        _ => (0.34, 0.58),
    };

    public static DoubleAnimation To(double to, SpringKind kind = SpringKind.Smooth, double delay = 0)
    {
        if (Reduce)
            return new DoubleAnimation(to, TimeSpan.FromMilliseconds(130)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
        var (response, duration) = Params(kind);
        return new DoubleAnimation(to, TimeSpan.FromSeconds(duration))
        {
            EasingFunction = new SpringEase { Response = response, DurationSeconds = duration },
            BeginTime = TimeSpan.FromSeconds(delay),
        };
    }

    /// <summary>Non-overshooting opacity animation so Opacity never dips below 0 or clips above 1.</summary>
    public static DoubleAnimation Fade(double from, double to, double durationMs = 150, double delay = 0)
    {
        var a = new DoubleAnimation(from, to, TimeSpan.FromMilliseconds(Reduce ? 130 : durationMs))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            BeginTime = TimeSpan.FromSeconds(delay),
        };
        if (a.BeginTime > TimeSpan.Zero) a.FillBehavior = FillBehavior.HoldEnd;
        return a;
    }

    public static DoubleAnimation FromTo(double from, double to, SpringKind kind = SpringKind.Smooth, double delay = 0)
    {
        var a = To(to, kind, delay);
        a.From = from;
        if (a.BeginTime > TimeSpan.Zero) a.FillBehavior = FillBehavior.HoldEnd;
        return a;
    }

    /// <summary>Offset + blur + fade in (page morphs, panel open). Reduce Motion: fade only.</summary>
    public static void BlurShiftIn(UIElement element, double dx, double dy, double blur, SpringKind kind = SpringKind.Smooth, double delay = 0, double scaleFrom = 1)
    {
        element.BeginAnimation(UIElement.OpacityProperty, Fade(0, 1, 220, delay));
        if (Reduce)
        {
            element.RenderTransform = Transform.Identity;
            element.Effect = null;
            return;
        }
        var translate = new TranslateTransform(dx, dy);
        var scale = new ScaleTransform(scaleFrom, scaleFrom);
        element.RenderTransform = new TransformGroup { Children = { scale, translate } };
        translate.BeginAnimation(TranslateTransform.XProperty, FromTo(dx, 0, kind, delay));
        translate.BeginAnimation(TranslateTransform.YProperty, FromTo(dy, 0, kind, delay));
        if (Math.Abs(scaleFrom - 1) > 0.0001)
        {
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, FromTo(scaleFrom, 1, kind, delay));
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, FromTo(scaleFrom, 1, kind, delay));
        }
        if (blur > 0)
        {
            var effect = new BlurEffect { Radius = blur, RenderingBias = RenderingBias.Performance };
            element.Effect = effect;
            var anim = FromTo(blur, 0, kind, delay);
            // a lingering blur effect softens text: drop it once the animation has landed
            anim.Completed += (_, _) => { if (element.Effect == effect) element.Effect = null; };
            effect.BeginAnimation(BlurEffect.RadiusProperty, anim);
        }
    }

    /// <summary>
    /// Locks storyboard motion to 60 fps. Asking WPF for the monitor rate (120/144) switches the
    /// animation clock off vsync, so presents bunch up and the panel skips frames. 60 lands on
    /// every refresh of a 60 Hz panel and on every other refresh of a 120 Hz one.
    /// Call once at startup.
    /// </summary>
    public static void UseDisplayRate()
    {
        try
        {
            Timeline.DesiredFrameRateProperty.OverrideMetadata(typeof(Timeline), new FrameworkPropertyMetadata { DefaultValue = (int?)60 });
        }
        catch (ArgumentException)
        {
            // already set for this process
        }
    }

    /// <summary>Endless decorative loops (status pulse, spinner, skeleton) tick at 60 fps, on the vsync.</summary>
    public static T Decorative<T>(T timeline) where T : Timeline
    {
        Timeline.SetDesiredFrameRate(timeline, 60);
        return timeline;
    }

    /// <summary>Rows fade + lift in one after another (22 ms apart).</summary>
    public static void Stagger(Panel? panel, double start = 0)
    {
        if (panel == null) return;
        var i = 0;
        foreach (UIElement child in panel.Children)
        {
            if (child.Visibility != Visibility.Visible) continue;
            var delay = Reduce ? 0 : start + Math.Min(i, 14) * StaggerStep;
            child.BeginAnimation(UIElement.OpacityProperty, Fade(0, 1, 150, delay));
            if (!Reduce)
            {
                var t = new TranslateTransform(0, 6);
                child.RenderTransform = t;
                t.BeginAnimation(TranslateTransform.YProperty, FromTo(6, 0, SpringKind.Smooth, delay));
            }
            i++;
        }
    }
}

/// <summary>Endless decorative motion (pulses, spinners) that must stop when the panel is closed.</summary>
internal interface IAmbient
{
    void RefreshAmbient();
}

/// <summary>Inherited flag the panel sets when it starts closing; ambient controls stop at once.</summary>
internal static class Ambient
{
    public static readonly DependencyProperty PausedProperty = DependencyProperty.RegisterAttached(
        "Paused", typeof(bool), typeof(Ambient),
        new FrameworkPropertyMetadata(false, FrameworkPropertyMetadataOptions.Inherits, (d, _) => (d as IAmbient)?.RefreshAmbient()));

    public static bool GetPaused(DependencyObject d) => (bool)d.GetValue(PausedProperty);
    public static void SetPaused(DependencyObject d, bool value) => d.SetValue(PausedProperty, value);

    /// <summary>True while the element is on screen and its panel is not closing.</summary>
    public static bool Active(UIElement element) => element.IsVisible && !GetPaused(element) && !Motion.Reduce;
}

/// <summary>Skeleton row that pulses only while it is on screen.</summary>
internal sealed class SkeletonRow : DockPanel, IAmbient
{
    private bool pulsing;

    public SkeletonRow()
    {
        IsVisibleChanged += (_, _) => RefreshAmbient();
        Unloaded += (_, _) => RefreshAmbient();
    }

    public void RefreshAmbient()
    {
        var run = Ambient.Active(this);
        if (run == pulsing) return;
        pulsing = run;
        if (run)
            BeginAnimation(OpacityProperty, Motion.Decorative(new DoubleAnimation(1, 0.55, TimeSpan.FromSeconds(0.8)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever }));
        else
        {
            BeginAnimation(OpacityProperty, null);
            Opacity = 1;
        }
    }
}

/// <summary>The solid N in the panel header: one still frame per state, tinted by the theme fill.</summary>
internal sealed class MarkView : FrameworkElement
{
    public static readonly DependencyProperty StateProperty = DependencyProperty.Register(
        nameof(State), typeof(MarkState), typeof(MarkView),
        new FrameworkPropertyMetadata(MarkState.Off, FrameworkPropertyMetadataOptions.AffectsRender));
    public static readonly DependencyProperty FillProperty = DependencyProperty.Register(
        nameof(Fill), typeof(Brush), typeof(MarkView),
        new FrameworkPropertyMetadata(Brushes.White, FrameworkPropertyMetadataOptions.AffectsRender));

    public MarkView()
    {
        Width = 16;
        Height = 16;
    }

    public MarkState State { get => (MarkState)GetValue(StateProperty); set => SetValue(StateProperty, value); }
    public Brush Fill { get => (Brush)GetValue(FillProperty); set => SetValue(FillProperty, value); }

    protected override void OnRender(DrawingContext dc) =>
        MarkShape.Draw(dc, Math.Min(ActualWidth, ActualHeight), Fill, State);
}

/// <summary>
/// The panel's dotted N (<see cref="DotMark"/>): 12×14 cells at pitch 3 with 2 px dots = 36×42 DIP, no grid dots at
/// this size. It plays the red segment once when the panel opens (<see cref="OpenEpoch"/>) and then stays a still
/// picture, so nothing keeps redrawing in the panel. Reduce Motion skips the sweep.
/// </summary>
internal sealed class DotMarkView : FrameworkElement
{
    public static readonly DependencyProperty StateProperty = DependencyProperty.Register(
        nameof(State), typeof(MarkState), typeof(DotMarkView),
        new FrameworkPropertyMetadata(MarkState.Off, FrameworkPropertyMetadataOptions.AffectsRender, (d, _) => ((DotMarkView)d).StopSweep()));

    public const double Pitch = 3, Dot = 2;

    /// <summary>Bumped by the window each time the panel is opened.</summary>
    public static int OpenEpoch { get; set; }

    private static int playedEpoch = -1;
    private readonly DispatcherTimer timer = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(16) };
    private readonly Stopwatch sweep = new();

    public DotMarkView()
    {
        Width = DotMark.Columns * Pitch;
        Height = DotMark.Rows * Pitch;
        SnapsToDevicePixels = true;
        timer.Tick += (_, _) => { if (SweepStart is null) StopSweep(); InvalidateVisual(); };
        Loaded += (_, _) => { Theme.Changed += InvalidateVisual; PlayIfOpened(); };
        Unloaded += (_, _) => { Theme.Changed -= InvalidateVisual; StopSweep(); };
        IsVisibleChanged += (_, _) => { if (IsVisible) PlayIfOpened(); else StopSweep(); };
    }

    public MarkState State { get => (MarkState)GetValue(StateProperty); set => SetValue(StateProperty, value); }

    private double? SweepStart => sweep.IsRunning ? DotMark.SweepStart(sweep.Elapsed, State) : null;

    private void PlayIfOpened()
    {
        if (!IsVisible || playedEpoch == OpenEpoch) return;
        playedEpoch = OpenEpoch;
        if (Theme.ReduceMotion || !DotMark.PlaysSweep(State)) return;
        sweep.Restart();
        timer.Start();
    }

    private void StopSweep()
    {
        timer.Stop();
        sweep.Reset();
        InvalidateVisual();
    }

    private Brush Res(string key) => TryFindResource(key) as Brush ?? Brushes.Gray;

    protected override void OnRender(DrawingContext dc)
    {
        var cells = SweepStart is { } start ? DotMark.Sweep(State, start) : DotMark.Cells(State);
        Brush ink = Res("T1Brush"), off = Res("DotOffBrush"), accent = Res("AccentBrush");
        const double r = Dot / 2;
        for (var j = 0; j < DotMark.Rows; j++)
        {
            for (var i = 0; i < DotMark.Columns; i++)
            {
                var c = new Point(i * Pitch + Pitch / 2, j * Pitch + Pitch / 2);
                switch (cells[i, j])
                {
                    case DotKind.Ink: dc.DrawEllipse(ink, null, c, r, r); break;
                    case DotKind.Accent: dc.DrawEllipse(accent, null, c, r, r); break;
                    case DotKind.Ring: dc.DrawEllipse(off, null, c, r, r); break; // off = t1 at 30 %
                }
            }
        }
    }
}

/// <summary>
/// Service state glyph in a 16 box (signal-spec §5): ok dot 8, bad triangle 11×10 amber, chk a 10 arc that turns while
/// shown (still under Reduce Motion), off ring 9 with a 1.5 stroke.
/// </summary>
internal sealed class StateShape : FrameworkElement
{
    public static readonly DependencyProperty KindProperty = DependencyProperty.Register(
        nameof(Kind), typeof(string), typeof(StateShape),
        new FrameworkPropertyMetadata("off", FrameworkPropertyMetadataOptions.AffectsRender, (d, _) => ((StateShape)d).SyncSpin()));

    private readonly RotateTransform spin = new();

    public StateShape()
    {
        Width = 16;
        Height = 16;
        VerticalAlignment = VerticalAlignment.Center;
        RenderTransformOrigin = new Point(0.5, 0.5);
        RenderTransform = spin;
        Loaded += (_, _) => { Theme.Changed += InvalidateVisual; SyncSpin(); };
        Unloaded += (_, _) => { Theme.Changed -= InvalidateVisual; spin.BeginAnimation(RotateTransform.AngleProperty, null); };
        IsVisibleChanged += (_, _) => SyncSpin();
    }

    public string Kind { get => (string)GetValue(KindProperty); set => SetValue(KindProperty, value); }

    private void SyncSpin()
    {
        if (Kind == "chk" && IsVisible && !Theme.ReduceMotion)
            spin.BeginAnimation(RotateTransform.AngleProperty, new System.Windows.Media.Animation.DoubleAnimation(0, 360, TimeSpan.FromSeconds(1)) { RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever });
        else
            spin.BeginAnimation(RotateTransform.AngleProperty, null);
    }

    private Brush Res(string key) => TryFindResource(key) as Brush ?? Brushes.Gray;

    protected override void OnRender(DrawingContext dc)
    {
        var c = new Point(ActualWidth / 2, ActualHeight / 2);
        switch (Kind)
        {
            case "ok":
                dc.DrawEllipse(Res("T1Brush"), null, c, 4, 4);
                break;
            case "bad":
            {
                var g = new StreamGeometry();
                using (var ctx = g.Open())
                {
                    ctx.BeginFigure(new Point(c.X, c.Y - 5), true, true);
                    ctx.LineTo(new Point(c.X + 5.5, c.Y + 5), false, false);
                    ctx.LineTo(new Point(c.X - 5.5, c.Y + 5), false, false);
                }
                g.Freeze();
                dc.DrawGeometry(Res("WarnBrush"), null, g);
                break;
            }
            case "chk":
            {
                var pen = new Pen(Res("T2Brush"), 1.5) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
                const double r = 4.25;
                var g = new StreamGeometry();
                using (var ctx = g.Open())
                {
                    ctx.BeginFigure(new Point(c.X, c.Y - r), false, false);
                    ctx.ArcTo(new Point(c.X - r, c.Y), new Size(r, r), 0, true, SweepDirection.Clockwise, true, false);
                }
                g.Freeze();
                dc.DrawGeometry(null, pen, g);
                break;
            }
            default:
                dc.DrawEllipse(null, new Pen(Res("RingBrush"), 1.5), c, 3.75, 3.75);
                break;
        }
    }
}

/// <summary>Holds a TextBlock and trims <see cref="FullText"/> in the middle to fit it, keeping the end («…ALT3)»).</summary>
internal sealed class MiddleTrimBlock : Decorator
{
    public static readonly DependencyProperty FullTextProperty = DependencyProperty.Register(
        nameof(FullText), typeof(string), typeof(MiddleTrimBlock),
        new FrameworkPropertyMetadata("", FrameworkPropertyMetadataOptions.AffectsMeasure, (d, e) => ((MiddleTrimBlock)d).ToolTip = e.NewValue));

    public string FullText { get => (string)GetValue(FullTextProperty); set => SetValue(FullTextProperty, value); }

    protected override Size MeasureOverride(Size constraint)
    {
        if (Child is TextBlock block)
        {
            var max = Math.Min(constraint.Width, MaxWidth);
            var dpi = VisualTreeHelper.GetDpi(this).PixelsPerDip;
            var face = new Typeface(block.FontFamily, block.FontStyle, block.FontWeight, block.FontStretch);
            var text = FullText ?? "";
            var fit = double.IsInfinity(max) ? text : MiddleTrim.Fit(text, max, t =>
                new FormattedText(t, System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, face, block.FontSize, block.Foreground, dpi).WidthIncludingTrailingWhitespace);
            if (block.Text != fit) block.Text = fit;
        }
        return base.MeasureOverride(constraint);
    }
}

/// <summary>40-bar latency history; bars grow in left → right, the newest bar is accented.</summary>
internal sealed class LatencyChart : FrameworkElement
{
    public static readonly DependencyProperty SamplesProperty = DependencyProperty.Register(
        nameof(Samples), typeof(IReadOnlyList<double>), typeof(LatencyChart), new PropertyMetadata(Array.Empty<double>(), (d, _) => ((LatencyChart)d).InvalidateVisual()));
    public static readonly DependencyProperty AlertProperty = DependencyProperty.Register(
        nameof(Alert), typeof(bool), typeof(LatencyChart), new FrameworkPropertyMetadata(false, FrameworkPropertyMetadataOptions.AffectsRender));
    public static readonly DependencyProperty GrowProperty = DependencyProperty.Register(
        nameof(Grow), typeof(double), typeof(LatencyChart), new FrameworkPropertyMetadata(1.0, FrameworkPropertyMetadataOptions.AffectsRender));

    public IReadOnlyList<double> Samples { get => (IReadOnlyList<double>)GetValue(SamplesProperty); set => SetValue(SamplesProperty, value); }
    public bool Alert { get => (bool)GetValue(AlertProperty); set => SetValue(AlertProperty, value); }
    public double Grow { get => (double)GetValue(GrowProperty); set => SetValue(GrowProperty, value); }

    public LatencyChart() => Height = 26;

    /// <summary>Re-run the left-to-right growth (page appear).</summary>
    public void Replay()
    {
        if (Motion.Reduce) { Grow = 1; return; }
        BeginAnimation(GrowProperty, new DoubleAnimation(0, 1, TimeSpan.FromSeconds(0.9)) { EasingFunction = new SpringEase { Response = 0.5, DurationSeconds = 0.9 } });
    }

    protected override void OnRender(DrawingContext dc)
    {
        const int count = 40;
        var values = (Samples ?? Array.Empty<double>()).TakeLast(count).ToList();
        while (values.Count < count) values.Insert(0, double.NaN);
        var finite = values.Where(double.IsFinite).ToList();
        var lo = Math.Max(0, (finite.Count > 0 ? finite.Min() : 0) - 20);
        var hi = Math.Max(lo + 40, finite.Count > 0 ? finite.Max() : 100);
        var line2 = (Brush)(TryFindResource("Line2Brush") ?? Brushes.Gray);
        var accent = (Brush)(TryFindResource(Alert ? "WarnBrush" : "AccentBrush") ?? Brushes.SlateBlue);
        var w = ActualWidth;
        var step = (w - 4) / (count - 1);
        for (var i = 0; i < count; i++)
        {
            var v = values[i];
            // each bar starts growing a little after its left neighbour
            var local = Math.Clamp(Grow * 1.6 - i / (double)count * 0.6, 0, 1);
            var h = double.IsFinite(v) ? 3 + (Math.Min(v, hi) - lo) / (hi - lo) * 23 : 2;
            h = 2 + (h - 2) * local;
            var last = i == count - 1 && double.IsFinite(v);
            dc.DrawRoundedRectangle(last ? accent : line2, null, new Rect(i * step, ActualHeight - h, 4, h), 1, 1);
        }
    }
}

/// <summary>Text that lifts + blurs out while the new value rises in (hero title, status line).</summary>
internal sealed class SwapText : Grid
{
    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(SwapText), new PropertyMetadata("", (d, e) => ((SwapText)d).Swap((string)e.OldValue, (string)e.NewValue)));

    public string Text { get => (string)GetValue(TextProperty); set => SetValue(TextProperty, value); }

    private TextBlock? shown;

    public SwapText() => ClipToBounds = false;

    /// <summary>Wrap onto more lines (the hero subtitle, capped by MaxHeight) instead of one trimmed line.</summary>
    public bool Wrap { get; set; }

    // font family/size/weight/colour are inherited from the TextElement.* attached properties set on this panel
    private TextBlock Make(string text) => new()
    {
        Text = text,
        TextTrimming = TextTrimming.CharacterEllipsis,
        TextWrapping = Wrap ? TextWrapping.Wrap : TextWrapping.NoWrap,
        LineHeight = Wrap ? 18 : double.NaN,
    };

    private void Swap(string? oldValue, string newValue)
    {
        var next = Make(newValue);
        Children.Add(next);
        if (shown == null || !IsLoaded)
        {
            if (shown != null) Children.Remove(shown);
            shown = next;
            return;
        }
        var old = shown;
        shown = next;
        var fade = Motion.To(0, SpringKind.Snappy);
        fade.Completed += (_, _) => Children.Remove(old);
        old.BeginAnimation(OpacityProperty, fade);
        if (!Motion.Reduce)
        {
            var t = new TranslateTransform();
            old.RenderTransform = t;
            t.BeginAnimation(TranslateTransform.YProperty, Motion.To(-5, SpringKind.Snappy));
        }
        Motion.BlurShiftIn(next, 0, 5, 2, SpringKind.Snappy);
    }
}

/// <summary>Numbers roll digit by digit: each changed character slides up out of a clipped cell while the new one rises in.</summary>
internal sealed class RollingText : StackPanel
{
    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(RollingText), new PropertyMetadata("", (d, e) => ((RollingText)d).Roll((string)e.OldValue ?? "", (string)e.NewValue ?? "")));

    public string Text { get => (string)GetValue(TextProperty); set => SetValue(TextProperty, value); }

    public RollingText() => Orientation = Orientation.Horizontal;

    private void Roll(string oldText, string newText)
    {
        var animate = IsLoaded && !Motion.Reduce && oldText.Length > 0;
        var up = CompareNumbers(oldText, newText);
        // align from the right so units stay put and digits line up
        var cells = Children.OfType<Grid>().ToList();
        while (cells.Count < newText.Length)
        {
            var cell = new Grid { ClipToBounds = true };
            Children.Insert(0, cell);
            cells.Insert(0, cell);
        }
        while (cells.Count > newText.Length)
        {
            Children.Remove(cells[0]);
            cells.RemoveAt(0);
        }
        var oldPadded = oldText.PadLeft(newText.Length);
        for (var i = 0; i < newText.Length; i++)
        {
            var cell = cells[i];
            var ch = newText[i].ToString();
            var previous = cell.Children.OfType<TextBlock>().LastOrDefault();
            if (previous != null && previous.Text == ch) continue;
            var tb = new TextBlock { Text = ch };
            cell.Children.Add(tb);
            if (previous == null || !animate || oldPadded[i] == newText[i])
            {
                if (previous != null) cell.Children.Remove(previous);
                continue;
            }
            var dy = up ? 9 : -9;
            var outT = new TranslateTransform();
            previous.RenderTransform = outT;
            var outAnim = Motion.To(-dy, SpringKind.Smooth, i * 0.015);
            outAnim.Completed += (_, _) => cell.Children.Remove(previous);
            outT.BeginAnimation(TranslateTransform.YProperty, outAnim);
            previous.BeginAnimation(OpacityProperty, Motion.To(0, SpringKind.Smooth, i * 0.015));
            var inT = new TranslateTransform(0, dy);
            tb.RenderTransform = inT;
            inT.BeginAnimation(TranslateTransform.YProperty, Motion.FromTo(dy, 0, SpringKind.Smooth, i * 0.015));
            tb.BeginAnimation(OpacityProperty, Motion.FromTo(0, 1, SpringKind.Smooth, i * 0.015));
        }
    }

    private static bool CompareNumbers(string a, string b)
    {
        static double? N(string s) => double.TryParse(new string(s.Where(c => char.IsDigit(c) || c == '.').ToArray()), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var v) ? v : null;
        return (N(b) ?? 0) >= (N(a) ?? 0);
    }
}

/// <summary>6 px status dot; pulses while checking.</summary>
internal sealed class StatusDot : FrameworkElement, IAmbient
{
    public static readonly DependencyProperty BrushKeyProperty = DependencyProperty.Register(
        nameof(BrushKey), typeof(string), typeof(StatusDot), new FrameworkPropertyMetadata("T3Brush", FrameworkPropertyMetadataOptions.AffectsRender));
    public static readonly DependencyProperty PulsingProperty = DependencyProperty.Register(
        nameof(Pulsing), typeof(bool), typeof(StatusDot), new PropertyMetadata(false, (d, _) => ((StatusDot)d).UpdatePulse()));

    public string BrushKey { get => (string)GetValue(BrushKeyProperty); set => SetValue(BrushKeyProperty, value); }
    public bool Pulsing { get => (bool)GetValue(PulsingProperty); set => SetValue(PulsingProperty, value); }

    public StatusDot()
    {
        Width = 6;
        Height = 6;
        VerticalAlignment = VerticalAlignment.Center;
        Loaded += (_, _) => UpdatePulse();
        IsVisibleChanged += (_, _) => UpdatePulse();
        Unloaded += (_, _) => UpdatePulse();
    }

    private bool pulsing;

    public void RefreshAmbient() => UpdatePulse();

    private void UpdatePulse()
    {
        var run = Pulsing && Ambient.Active(this);
        if (run == pulsing) return;
        pulsing = run;
        if (run)
            BeginAnimation(OpacityProperty, Motion.Decorative(new DoubleAnimation(1, 0.35, TimeSpan.FromSeconds(0.45)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever, EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } }));
        else
        {
            BeginAnimation(OpacityProperty, null);
            Opacity = 1;
        }
    }

    protected override void OnRender(DrawingContext dc)
    {
        var brush = (Brush)(TryFindResource(BrushKey) ?? Brushes.Gray);
        dc.DrawEllipse(brush, null, new Point(3, 3), 3, 3);
    }
}

/// <summary>Small arc spinner (diagnostics, tests).</summary>
internal sealed class ArcSpinner : FrameworkElement, IAmbient
{
    private readonly RotateTransform rotation = new();
    private bool spinning;

    public ArcSpinner()
    {
        Width = 12;
        Height = 12;
        VerticalAlignment = VerticalAlignment.Center;
        RenderTransformOrigin = new Point(0.5, 0.5);
        RenderTransform = rotation;
        Loaded += (_, _) => RefreshAmbient();
        IsVisibleChanged += (_, _) => RefreshAmbient();
        Unloaded += (_, _) => RefreshAmbient();
    }

    public void RefreshAmbient()
    {
        var run = Ambient.Active(this);
        if (run == spinning) return;
        spinning = run;
        rotation.BeginAnimation(RotateTransform.AngleProperty,
            run ? Motion.Decorative(new DoubleAnimation(0, 360, TimeSpan.FromSeconds(0.75)) { RepeatBehavior = RepeatBehavior.Forever }) : null);
    }

    protected override void OnRender(DrawingContext dc)
    {
        var track = new Pen((Brush)(TryFindResource("Line2Brush") ?? Brushes.Gray), 1.5);
        var head = new Pen((Brush)(TryFindResource("T2Brush") ?? Brushes.Gray), 1.5) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        var r = Math.Min(ActualWidth, ActualHeight) / 2 - 0.75;
        var c = new Point(ActualWidth / 2, ActualHeight / 2);
        dc.DrawEllipse(null, track, c, r, r);
        var arc = new StreamGeometry();
        using (var ctx = arc.Open())
        {
            ctx.BeginFigure(new Point(c.X, c.Y - r), false, false);
            ctx.ArcTo(new Point(c.X + r, c.Y), new Size(r, r), 0, false, SweepDirection.Clockwise, true, false);
        }
        dc.DrawGeometry(null, head, arc);
    }
}

/// <summary>Row of 18 px keycaps from a space-separated string ("Ctrl K").</summary>
internal sealed class KeyCaps : StackPanel
{
    public static readonly DependencyProperty KeysProperty = DependencyProperty.Register(
        nameof(Keys), typeof(string), typeof(KeyCaps), new PropertyMetadata("", (d, _) => ((KeyCaps)d).Build()));
    public static readonly DependencyProperty OnAccentProperty = DependencyProperty.Register(
        nameof(OnAccent), typeof(bool), typeof(KeyCaps), new PropertyMetadata(false, (d, _) => ((KeyCaps)d).Build()));

    public string Keys { get => (string)GetValue(KeysProperty); set => SetValue(KeysProperty, value); }
    public bool OnAccent { get => (bool)GetValue(OnAccentProperty); set => SetValue(OnAccentProperty, value); }

    public KeyCaps()
    {
        Orientation = Orientation.Horizontal;
        VerticalAlignment = VerticalAlignment.Center;
        Loaded += (_, _) => { Theme.Changed += Build; Build(); };
        Unloaded += (_, _) => Theme.Changed -= Build;
    }

    private void Build()
    {
        Children.Clear();
        // Windows 11 prints the shortcut as plain text ("Ctrl+K"), not as key badges
        var plain = new TextBlock { Text = string.Join("+", (Keys ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries)), FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
        if (OnAccent) plain.SetResourceReference(TextBlock.ForegroundProperty, "OnAccentBrush");
        else plain.SetResourceReference(TextBlock.ForegroundProperty, "T3Brush");
        Children.Add(plain);
    }
}

/// <summary>
/// Native ToggleButton for Nimbus switches: exposes UIA TogglePattern while keeping IsChecked driven by the model
/// (OnToggle is a no-op so Click asks the controller without breaking OneWay bindings), and respects Reduce Motion.
/// </summary>
internal sealed class NimbusSwitch : System.Windows.Controls.Primitives.ToggleButton
{
    public static readonly DependencyProperty KnobTravelProperty =
        DependencyProperty.Register(nameof(KnobTravel), typeof(double), typeof(NimbusSwitch), new PropertyMetadata(14.0));

    public double KnobTravel
    {
        get => (double)GetValue(KnobTravelProperty);
        set => SetValue(KnobTravelProperty, value);
    }

    private TranslateTransform? knobShift;
    private bool initialized;

    static NimbusSwitch()
    {
        IsCheckedProperty.OverrideMetadata(typeof(NimbusSwitch), new FrameworkPropertyMetadata(OnIsCheckedChanged));
    }

    protected override void OnToggle() { }

    public override void OnApplyTemplate()
    {
        base.OnApplyTemplate();
        knobShift = GetTemplateChild("KnobShift") as TranslateTransform;
        SnapKnob();
        initialized = true;
    }

    private static void OnIsCheckedChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is NimbusSwitch sw) sw.UpdateKnob(animate: sw.initialized && sw.IsLoaded);
    }

    private void SnapKnob()
    {
        if (knobShift == null) return;
        knobShift.BeginAnimation(TranslateTransform.XProperty, null);
        knobShift.X = IsChecked == true ? KnobTravel : 0;
    }

    private void UpdateKnob(bool animate)
    {
        if (knobShift == null) return;
        var target = IsChecked == true ? KnobTravel : 0.0;
        if (!animate || Theme.ForceReduceMotion)
        {
            SnapKnob();
            return;
        }
        if (Motion.Reduce)
        {
            var anim = new DoubleAnimation(target, TimeSpan.FromMilliseconds(150))
            {
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            };
            knobShift.BeginAnimation(TranslateTransform.XProperty, anim);
            return;
        }
        var spring = new DoubleAnimation(target, TimeSpan.FromMilliseconds(750))
        {
            EasingFunction = new DampedSpringEase { Stiffness = 178.7, Damping = 18.72, Settle = 0.75 },
        };
        knobShift.BeginAnimation(TranslateTransform.XProperty, spring);
    }
}

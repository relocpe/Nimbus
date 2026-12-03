namespace Nimbus.Core;

/// <summary>
/// Trims a long name in the middle so its end stays readable («general (FAKE…AUTO ALT3)»): WPF can only trim the end.
/// </summary>
public static class MiddleTrim
{
    public static string Fit(string text, double maxWidth, Func<string, double> measure)
    {
        if (string.IsNullOrEmpty(text) || maxWidth <= 0 || measure(text) <= maxWidth) return text;
        for (var keep = text.Length - 1; keep > 4; keep--)
        {
            int head = (keep + 1) / 2, tail = keep / 2;
            var candidate = text[..head].TrimEnd() + "…" + text[^tail..].TrimStart();
            if (measure(candidate) <= maxWidth) return candidate;
        }
        return text[..2] + "…" + text[^2..];
    }
}

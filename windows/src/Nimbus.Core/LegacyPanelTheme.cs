using System;
using System.IO;

namespace Nimbus.Core;

/// <summary>
/// «Сигнал» is the only look and follows the system light/dark setting. 1.7.x kept a panel theme id
/// («raycast», «minimal-glow») in the <c>panel-theme</c> state file; <see cref="Remove"/> deletes it at start.
/// </summary>
public static class LegacyPanelTheme
{
    /// <summary>Deletes the old state file. Returns true when there was one. Never throws.</summary>
    public static bool Remove(string path)
    {
        try
        {
            if (!File.Exists(path)) return false;
            File.Delete(path);
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            return false;
        }
    }
}

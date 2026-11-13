namespace PocketRoles.Core
{
    // Only chooses local title-screen text; it does not change either blocking flag.
    internal static class MenuStatusCore
    {
        internal static bool HasWarning(bool mismatch, bool update) => mismatch || update;
        internal static bool ShowLine(bool panelVisible, bool mismatch, bool update) => !panelVisible || HasWarning(mismatch, update);
        internal static bool ShowVersion(bool panelVisible) => !panelVisible;
    }
}

namespace PocketRoles.Core
{
    // Only chooses local title-screen text; it does not change either blocking flag.
    internal static class MenuStatusCore
    {
        internal static bool HasWarning(bool mismatch, bool update, bool refusing = false) => mismatch || update || refusing;
        internal static bool ShowLine(bool panelVisible, bool mismatch, bool update, bool refusing = false) => !panelVisible || HasWarning(mismatch, update, refusing);
        internal static bool HidesLine(bool panelVisible, bool mismatch, bool update, bool refusing = false) => panelVisible && !HasWarning(mismatch, update, refusing);
        internal static bool ShowVersion(bool panelVisible) => !panelVisible;
    }
}

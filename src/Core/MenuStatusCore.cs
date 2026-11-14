namespace PocketRoles.Core
{
    // Only chooses local title-screen text; it does not change either blocking flag.
    internal static class MenuStatusCore
    {
        internal static bool HasWarning(bool mismatch, bool update, bool refusing = false) => mismatch || update || refusing;
        internal static bool ShowLine(bool panelVisible, bool mismatch, bool update, bool refusing = false) => !panelVisible || HasWarning(mismatch, update, refusing);
        internal static bool HidesLine(bool panelVisible, bool mismatch, bool update, bool refusing = false) => panelVisible && !HasWarning(mismatch, update, refusing);
        internal static bool ShowVersion(bool panelVisible) => !panelVisible;

        internal static string BuildText(bool panelVisible, bool showCredits, string version, int year, string author, string url,
            bool mismatch, string mismatchNotice, bool update, string updateNotice, bool refusing, string refusingNotice)
        {
            string line = ShowVersion(panelVisible) ? "PocketRoles v" + version : "";
            if (!panelVisible && showCredits)
            {
                author = (author ?? "").Trim();
                if (author.Length > 0) line += "  © " + year + " " + author;
                if (url.Length > 0) line += "\n" + url;
            }
            if (mismatch) line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + mismatchNotice + "</color>";
            if (update) line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + updateNotice + "</color>";
            if (refusing) line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + refusingNotice + "</color>";
            return line;
        }
    }
}

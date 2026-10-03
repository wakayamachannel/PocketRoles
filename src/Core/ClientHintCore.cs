using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace PocketRoles.Core
{
    /// <summary>
    /// v0.5.6: the one line on the title screen 「新しいランチャー「StarPocket Client」があります」 — and the decision of WHO sees
    /// it (owner decision Q5, 2026-10-01: 「Client で入れた DLL ではない人にだけ出す」). System.* only (no Unity, IL2CPP or
    /// BepInEx), so the headless test project tools\ClientHintTests links this file as it is. src\UI\MenuPanel.cs
    /// draws the line.
    ///
    /// <para>How we know the Client put this DLL here: every time StarPocket Client puts a PocketRoles.dll into the game copy
    /// it writes ONE line, <c>%LOCALAPPDATA%\StarPocket\Client\mod-origin.txt</c> = <c>"&lt;sha256&gt;|&lt;kind&gt;|&lt;version&gt;|&lt;when&gt;"</c>
    /// (kind = release or dev; the Client's src\Core\ModOrigin.cs, ModOriginFile.Record). The file's SHA-256 has to be the
    /// one written down — the same comparison the Client itself makes (ModOriginFile.Read). We read that one small file
    /// and hash our own DLL; nothing is written, nothing is sent.</para>
    ///
    /// <para><b>When we cannot tell, the line is SHOWN</b> (no note, a note we cannot read, a broken note, our own DLL we
    /// cannot hash). Why that side: this line is almost the only way to reach the hosts of the old PowerShell launcher —
    /// nothing else that launcher shows can carry new words — while the cost of showing it to a Client user by mistake is
    /// one harmless sentence telling them about the app they already use. Missing the people it is for costs more.</para>
    /// </summary>
    internal static class ClientHintCore
    {
        // The words are lang key "menu.panel.client" (MenuPanel.ClientHintLine; tools\ClientHintTests checks the three tables).

        /// <summary>Under %LOCALAPPDATA% (the Client's AppInfo.DataFolderRelative + ModOriginFile.FileName).</summary>
        internal const string OriginRelative = @"StarPocket\Client\mod-origin.txt";

        internal enum Why
        {
            /// <summary>The note names this very file: StarPocket Client put it here. The only answer that hides the line.</summary>
            ClientInstalled,
            /// <summary>No note at all: the Client never put a DLL on this PC (the old launcher, a zip by hand, a build).</summary>
            NoNote,
            /// <summary>The note names another file: something other than the Client put what is there now.</summary>
            OtherFile,
            /// <summary>The note could not be read (locked, no permission, an exception).</summary>
            Unreadable,
            /// <summary>The note is there but not in the Client's shape (too few fields, an unknown kind, not a SHA-256).</summary>
            BrokenNote,
            /// <summary>We could not hash our own DLL (no location, read error).</summary>
            NoOwnHash,
        }

        /// <summary>Show the line? Only <see cref="Why.ClientInstalled"/> says no.</summary>
        internal static bool Shows(Why why) => why != Why.ClientInstalled;

        /// <summary>
        /// The decision itself, from what was read. <paramref name="noteText"/>: the file's text, null when there is no file.
        /// <paramref name="noteUnreadable"/>: the file exists but reading it failed. <paramref name="ownSha256"/>: this DLL's
        /// SHA-256 as hex (any case), null when it could not be computed.
        /// </summary>
        internal static Why Decide(string noteText, bool noteUnreadable, string ownSha256)
        {
            if (noteUnreadable) return Why.Unreadable;
            if (noteText == null) return Why.NoNote;
            // the Client's own reading rules (ModOriginFile.Read): 4 fields or more, kind dev / release, a real SHA-256
            string[] parts = noteText.Trim().Split('|');
            if (parts.Length < 4) return Why.BrokenNote;
            if (parts[1] != "dev" && parts[1] != "release") return Why.BrokenNote;
            string noted = (parts[0] ?? "").Trim().ToLowerInvariant();
            if (!LooksLikeSha256(noted)) return Why.BrokenNote;
            string own = (ownSha256 ?? "").Trim().ToLowerInvariant();
            if (!LooksLikeSha256(own)) return Why.NoOwnHash;
            return string.Equals(noted, own, StringComparison.Ordinal) ? Why.ClientInstalled : Why.OtherFile;
        }

        /// <summary>64 hex characters, lower case (the way the Client writes every fingerprint).</summary>
        internal static bool LooksLikeSha256(string hex)
        {
            if (hex == null || hex.Length != 64) return false;
            foreach (char c in hex)
                if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
            return true;
        }

        /// <summary>%LOCALAPPDATA% the way the Client finds it (the environment variable first, then the shell folder).</summary>
        internal static string LocalAppData()
        {
            string v = null;
            try { v = Environment.GetEnvironmentVariable("LOCALAPPDATA"); } catch (Exception) { }
            if (string.IsNullOrEmpty(v))
            {
                try { v = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); } catch (Exception) { }
            }
            return v;
        }

        /// <summary>The file's SHA-256 as 64 lower-case hex characters; null when it cannot be read.</summary>
        internal static string Sha256Hex(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            try
            {
                using (var s = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var sha = SHA256.Create())
                {
                    byte[] h = sha.ComputeHash(s);
                    var sb = new StringBuilder(h.Length * 2);
                    foreach (byte b in h) sb.Append(b.ToString("x2", System.Globalization.CultureInfo.InvariantCulture));
                    return sb.ToString();
                }
            }
            catch (Exception) { return null; }
        }

        /// <summary>Reads the note under <paramref name="localAppData"/> and hashes <paramref name="ownDll"/>. Never throws.</summary>
        internal static Why Evaluate(string localAppData, string ownDll)
        {
            string text = null;
            bool unreadable = false;
            try
            {
                if (!string.IsNullOrEmpty(localAppData))
                {
                    string path = Path.Combine(localAppData, OriginRelative);
                    if (File.Exists(path))
                    {
                        try
                        {
                            using (var s = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                            using (var r = new StreamReader(s, new UTF8Encoding(false), true))
                                text = r.ReadToEnd();
                        }
                        catch (Exception) { unreadable = true; }
                    }
                }
            }
            catch (Exception) { unreadable = true; }
            // hash our own DLL only when the note could tell us something (a note we cannot use is not worth 2 MB of reading)
            string own = (!unreadable && text != null) ? Sha256Hex(ownDll) : null;
            return Decide(text, unreadable, own);
        }
    }
}

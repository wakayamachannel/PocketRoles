using System;
using System.Collections.Generic;

namespace PocketRoles.Net
{
    /// <summary>
    /// B-91 (the shared ban on the account signed in on THIS PC): the rules with no Unity, IL2CPP or BepInEx in them
    /// (System.* only), so a headless test project can link this file. <see cref="SelfBan"/> applies them in the game.
    ///
    /// This is the same shared list as <see cref="AegisBans"/> uses for the people who JOIN a room, read the other way
    /// round: the host's own account against the signed <c>[bans]</c> section. The comparison happens entirely on this PC
    /// and nothing is sent (Play Rules, Article 9(6)). The hash is the one every part already agrees on,
    /// SHA-256("PocketRoles.Aegis.v1" + the lower-case PUID) — <see cref="AegisBans.HashOf"/>. The salt is a public
    /// constant in GPL source on purpose: it is not a key, and any host can already test a guess against it.
    ///
    /// What being listed does (spec: legal\SELF-BAN-SPEC.md, and error-codes.md B-91):
    ///   - PocketRoles will not create ONLINE rooms (public or private). Local rooms still work.
    ///   - Joining other people's rooms, practice and plain Steam Among Us are not stopped.
    ///   - A ban that arrives while hosting: in the lobby leave at once; during a match it depends on the reason —
    ///     see <see cref="LeavesMidMatch"/>, which is where the owner decision of 2026-09-25 lives.
    ///
    /// Nothing in this file stops anything by itself. It only decides WHAT IS TRUE. Everything here fails open:
    /// an unknown reason, a missing date or a line we cannot read gives the mildest answer, never a harsher one.
    /// </summary>
    internal static class SelfBanCore
    {
        /// <summary>What we know about the account signed in on this PC.</summary>
        internal enum SelfState
        {
            /// <summary>We could not tell (not signed in yet, no verified file, an exception). Nothing is stopped.</summary>
            Unknown = 0,
            /// <summary>We looked and this account is not on the list.</summary>
            Clear = 1,
            /// <summary>This account is on the list and the line still applies.</summary>
            Banned = 2,
        }

        // ------------------------------------------------------------------ reason codes

        /// <summary>
        /// The four detections the rules call "certain" (Play Rules, Article 9(5), all Article 2). Only these leave a match
        /// half-way through, because only these are about something happening IN THAT MATCH.
        /// </summary>
        internal static readonly string[] CertainDetections = { "killrole", "ventrole", "abilityrole", "taskimpostor" };

        /// <summary>
        /// The article of the Play Rules a reason belongs to, as the notices print it ("2", "2・3", "5", "6"), or "" when no
        /// article may be shown.
        ///
        /// "" is the right answer, not a gap, for: <c>other</c> (the author wrote the real article in their own record),
        /// <c>manual</c> and <c>speedhack</c> (neither is ever written into a line — Play Rules, Article 9(5) says so — and if
        /// one turns up by hand we treat it like a word we do not know), <c>test</c>, and anything unknown. Printing "Article 9"
        /// here would be wrong: 9 is the article of the shared ban itself, not of what the person did.
        /// </summary>
        internal static string ArticleOf(string reason)
        {
            switch (Normalize(reason))
            {
                case "killrole":
                case "ventrole":
                case "abilityrole":
                case "taskimpostor":
                    return "2";
                case "cheat":   return "2・3";
                case "chat":    return "5";
                case "harass":
                case "name":    return "6";
                default:        return "";
            }
        }

        /// <summary>
        /// The language key of the words shown for a reason ("selfban.cat.killrole"), and the key every reason we do not name
        /// falls back to. <paramref name="longForm"/> picks the sentence used in the window over the label's short words.
        /// </summary>
        internal static string CategoryKey(string reason, bool longForm = false)
        {
            string r = Normalize(reason);
            switch (r)
            {
                case "killrole":
                case "ventrole":
                case "abilityrole":
                case "taskimpostor":
                case "cheat":
                case "chat":
                case "harass":
                case "name":
                    break;
                case "test":
                    return longForm ? "selfban.cat.test.long" : "selfban.cat.test";
                default:
                    // other, manual, speedhack, an empty reason, a word we do not know
                    r = "other";
                    break;
            }
            return longForm ? "selfban.cat." + r + ".long" : "selfban.cat." + r;
        }

        /// <summary>
        /// Whether a ban that arrives DURING a match makes the host leave that match half-way through.
        ///
        /// <para>**Owner decision 2026-09-25**: only the four certain detections do. <c>cheat</c> waits for the match to end,
        /// like <c>chat</c>, <c>harass</c>, <c>name</c>, <c>other</c> and any word we do not know.</para>
        ///
        /// <para>Why they are not the same: a certain detection is something happening in THAT match, so there is a reason to
        /// stop it now. <c>cheat</c> is the author's decision made later from the records; the day the file is signed has
        /// nothing to do with the match being played. Leaving would wreck the match of fourteen other people over something
        /// from days ago, and cheating going on right now is already caught in real time by the four detections.</para>
        ///
        /// <para>In the lobby (no match) the room is left at once whatever the reason — that is not this decision.</para>
        /// </summary>
        internal static bool LeavesMidMatch(string reason)
        {
            string r = Normalize(reason);
            foreach (var c in CertainDetections) if (r == c) return true;
            return false;
        }

        // ------------------------------------------------------------------ when it ends

        /// <summary>
        /// A <c>[bans]</c> line's <c>expires</c> is a UTC DATE and the ban lasts THROUGH THE END of that day, so the moment it
        /// ends is midnight after it (the same rule as <c>AegisRules.SharedBan.ActiveAt</c>). null for a line with no end.
        ///
        /// <para>Getting this wrong shows the wrong day to the person: without the extra day a ban that runs to 2026-10-23
        /// reads as having ended on the 23rd while it is still on.</para>
        /// </summary>
        internal static DateTime? EndsAtUtc(DateTime? expiresUtcDate)
        {
            if (expiresUtcDate == null) return null;
            return DateTime.SpecifyKind(expiresUtcDate.Value.Date, DateTimeKind.Utc).AddDays(1);
        }

        /// <summary>The same moment on this PC's clock, for the game, the tray and the launcher (the Client shows UTC).</summary>
        internal static DateTime? EndsAtLocal(DateTime? expiresUtcDate)
        {
            var end = EndsAtUtc(expiresUtcDate);
            return end == null ? (DateTime?)null : end.Value.ToLocalTime();
        }

        /// <summary>Whether a line with this <c>expires</c> still applies at <paramref name="utcNow"/>.</summary>
        internal static bool AppliesAt(DateTime? expiresUtcDate, DateTime utcNow)
        {
            var end = EndsAtUtc(expiresUtcDate);
            return end == null || utcNow < end.Value;
        }

        /// <summary>
        /// "2026/10/23 09:00" for a notice, or null when there is no end (the caller then uses its own "no end date" words).
        /// Local time, minutes, no seconds — the same shape the launcher and the tray print.
        /// </summary>
        internal static string UntilText(DateTime? expiresUtcDate)
        {
            var end = EndsAtLocal(expiresUtcDate);
            return end == null ? null : end.Value.ToString("yyyy/MM/dd HH:mm", System.Globalization.CultureInfo.InvariantCulture);
        }

        // ------------------------------------------------------------------ helpers

        /// <summary>A reason as the parser leaves it: lower case and trimmed; "" becomes "other".</summary>
        private static string Normalize(string reason)
        {
            if (string.IsNullOrEmpty(reason)) return "other";
            string r = reason.Trim().ToLowerInvariant();
            return r.Length == 0 ? "other" : r;
        }

        /// <summary>
        /// Every language key this file can ask for, so a test can check the three language files have them all. Keeping the
        /// list here rather than in the test means a new reason cannot be added without its key turning up in the check.
        /// </summary>
        internal static IEnumerable<string> AllCategoryKeys()
        {
            var names = new List<string>(CertainDetections) { "cheat", "chat", "harass", "name", "other", "test" };
            foreach (var n in names)
            {
                yield return "selfban.cat." + n;
                yield return "selfban.cat." + n + ".long";
            }
        }
    }
}

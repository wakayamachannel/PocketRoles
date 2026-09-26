using System;
using BepInEx.Configuration;
using HarmonyLib;
using PocketRoles.Core;
using UnityEngine;

namespace PocketRoles.Net
{
    /// <summary>
    /// B-91, step 1 of the build: work out whether the account signed in on THIS PC is on the shared ban list, and say so on
    /// <c>/ac rules</c>. **Nothing is stopped yet.** Creating rooms, leaving a room and the on-screen notices come later, once
    /// this step has been seen to be right on a real PC. The rules themselves are in <see cref="SelfBanCore"/> (plain C#).
    ///
    /// <para>Why in this order: the one way this feature can do real harm is by stopping a host who is NOT banned. The check
    /// has to be shown to be correct before anything hangs off it — in particular that the PUID read from the menu
    /// (<c>EOSManager.Instance.ProductUserId</c>) is the same string as the one a room gives
    /// (<c>PlayerControl.Data.Puid</c>), which nothing has ever confirmed. With this step the host can run
    /// <c>/ac rules</c> and compare what it says with what they expect, and nothing they do is refused either way.</para>
    ///
    /// <para>Nothing leaves this PC. The account is compared against the <c>[bans]</c> section of the signed definitions file
    /// that is already on disk (Play Rules, Article 9(6)). The raw PUID is never logged: the log shows the first 8 hex digits
    /// of its hash, like everywhere else (<see cref="AegisBans.LogTag"/>).</para>
    ///
    /// <para>Everything fails open. Not signed in, no verified file, a null somewhere, an exception — all of them mean
    /// <see cref="SelfBanCore.SelfState.Unknown"/>, and Unknown must never stop anything.</para>
    /// </summary>
    internal static class SelfBan
    {
        /// <summary>How often the account and the list are looked at again (seconds, monotonic clock).</summary>
        private const float CheckEvery = 2f;

        /// <summary>
        /// A test setting for this PC only: act as if the signed file listed this account with this reason. Without it there is
        /// no way to try the feature at all — the real <c>[bans]</c> section has no active line in it
        /// (<c>aegis\definitions.txt</c>), and writing a real ban for yourself is not a test.
        /// </summary>
        internal static ConfigEntry<string> SimulateSelfBan;

        private static bool _bound;
        private static float _nextCheckAt;
        private static int _stampSeen = -1;
        private static bool _dirty = true;

        // ---- what we worked out last time (main thread only) ----
        private static SelfBanCore.SelfState _state = SelfBanCore.SelfState.Unknown;
        private static string _reason = "";
        private static DateTime? _expires;
        private static bool _fromTest;
        private static string _loggedTag;          // so the log says it once, not every 2 seconds
        private static SelfBanCore.SelfState _loggedState = (SelfBanCore.SelfState)(-1);

        /// <summary>The state worked out last tick. Unknown until the account and a verified file are both there.</summary>
        internal static SelfBanCore.SelfState State => _state;

        /// <summary>The reason word of the line that applies ("" when none).</summary>
        internal static string Reason => _reason;

        /// <summary>The UTC date the line expires (null: no end, or not listed).</summary>
        internal static DateTime? Expires => _expires;

        /// <summary>Whether what <see cref="State"/> says comes from the test setting rather than the signed file.</summary>
        internal static bool FromTest => _fromTest;

        // ------------------------------------------------------------------ setting

        /// <summary>Harmony Prepare during PatchAll (plugin Load): bind the test setting, so Options.cs stays as it is.</summary>
        internal static void Bind()
        {
            if (_bound) return;
            _bound = true;
            try
            {
                var cfg = PocketRolesPlugin.Instance?.Config;
                if (cfg == null) return;
                SimulateSelfBan = cfg.Bind("Diagnostics", "SimulateSelfBan", "",
                    "v0.5.6 test only: act as if the signed Aegis definitions file listed THIS PC's account in [bans], on this " +
                    "PC only. Write the reason word, optionally with the end date: \"chat\" or \"chat 2026-12-31\" (no date = no " +
                    "end). The reason words are the ones in the Play Rules, Article 9(5). Empty = off (default). It never " +
                    "hides a real listing.");
                SimulateSelfBan.SettingChanged += (_, __) => _dirty = true;   // /opt, /reload, /restore
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger?.LogWarning($"SelfBan: [Diagnostics] SimulateSelfBan not bound: {e.Message}");
            }
        }

        // ------------------------------------------------------------------ tick

        /// <summary>ModManager.LateUpdate: a clock compare per frame, the real work every <see cref="CheckEvery"/> seconds.</summary>
        internal static void Tick()
        {
            try
            {
                int st = AegisRules.VerifiedStamp;
                if (st != _stampSeen) { _stampSeen = st; _dirty = true; }
                if (!_dirty && Time.unscaledTime < _nextCheckAt) return;
                _nextCheckAt = Time.unscaledTime + CheckEvery;
                _dirty = false;
                Recompute();
            }
            catch (Exception e)
            {
                // fail open, and say so once rather than every frame
                if (_state != SelfBanCore.SelfState.Unknown)
                {
                    _state = SelfBanCore.SelfState.Unknown; _reason = ""; _expires = null; _fromTest = false;
                    PocketRolesPlugin.Logger?.LogWarning($"SelfBan: tick failed, treating as unknown: {e.Message}");
                }
            }
        }

        private static void Recompute()
        {
            string puid = null, friendCode = null;
            bool signedIn = TryReadSignedIn(out puid, out friendCode);

            // the test setting first: it is what makes the feature testable at all, and it never hides a real listing
            if (ReadTestSetting(out string testReason, out DateTime? testExpires)
                && SelfBanCore.AppliesAt(testExpires, DateTime.UtcNow))
            {
                Set(SelfBanCore.SelfState.Banned, testReason, testExpires, fromTest: true, tag: "test");
                return;
            }

            if (!signedIn) { Set(SelfBanCore.SelfState.Unknown, "", null, false, "not signed in"); return; }
            if (!AegisBans.SharedListKnown) { Set(SelfBanCore.SelfState.Unknown, "", null, false, "no verified list"); return; }

            var id = AegisBans.IdentityOf(puid, friendCode);
            if (!id.Valid) { Set(SelfBanCore.SelfState.Unknown, "", null, false, "no identity"); return; }

            var line = AegisBans.SelfLineOf(id, DateTime.UtcNow);
            if (line == null) { Set(SelfBanCore.SelfState.Clear, "", null, false, AegisBans.LogTag(id.PuidHash)); return; }
            Set(SelfBanCore.SelfState.Banned, line.Reason, line.Expires, false, AegisBans.LogTag(id.PuidHash));
        }

        private static void Set(SelfBanCore.SelfState state, string reason, DateTime? expires, bool fromTest, string tag)
        {
            _state = state; _reason = reason ?? ""; _expires = expires; _fromTest = fromTest;
            // one log line per change, never the raw account
            if (state != _loggedState || tag != _loggedTag)
            {
                _loggedState = state; _loggedTag = tag;
                string extra = state == SelfBanCore.SelfState.Banned
                    ? $", reason {(_reason.Length == 0 ? "-" : _reason)}, until {(expires == null ? "never" : expires.Value.ToString("yyyy-MM-dd"))}{(fromTest ? " (test)" : "")}"
                    : "";
                PocketRolesPlugin.Logger?.LogInfo($"SelfBan: {state} ({tag}){extra}");
            }
        }

        // ------------------------------------------------------------------ the assumption this whole feature rests on

        private static int _puidCompared;   // 0 not yet, 1 same, 2 different, 3 could not tell

        /// <summary>
        /// Whether the account read in the menu (<c>EOSManager.Instance.ProductUserId</c>) is the same one a room gives
        /// (<c>PlayerControl.LocalPlayer.Data.Puid</c>). Everything here rests on that, and nothing had ever checked it.
        ///
        /// <para>Answered once per session, the first time the local player exists, and written to the log — never the raw
        /// account, only the first 8 hex digits of its hash, like the rest of the log. If they turn out to be different the
        /// log says so loudly: the check would then be looking the wrong account up, and the feature must not be switched on.</para>
        ///
        /// <para>It costs one null check per tick after it has answered, and it is worth keeping: the day the game changes
        /// where a PUID comes from, this line is what says so.</para>
        /// </summary>
        private static void ComparePuidOnce()
        {
            if (_puidCompared != 0) return;
            try
            {
                var lp = PlayerControl.LocalPlayer;
                if (lp == null || lp.Data == null) return;
                string roomPuid = lp.Data.Puid;
                if (string.IsNullOrEmpty(roomPuid)) return;

                if (!TryReadSignedIn(out string menuPuid, out _) || string.IsNullOrEmpty(menuPuid))
                {
                    _puidCompared = 3;
                    PocketRolesPlugin.Logger?.LogInfo("SelfBan: the menu gave no account, so the room's could not be compared with it");
                    return;
                }

                string a = AegisBans.HashOf(menuPuid), b = AegisBans.HashOf(roomPuid);
                if (a == b)
                {
                    _puidCompared = 1;
                    PocketRolesPlugin.Logger?.LogInfo($"SelfBan: the menu and the room name the same account ({AegisBans.LogTag(a)})");
                }
                else
                {
                    _puidCompared = 2;
                    PocketRolesPlugin.Logger?.LogWarning(
                        "SelfBan: THE MENU AND THE ROOM NAME DIFFERENT ACCOUNTS " +
                        $"(menu {AegisBans.LogTag(a)}, room {AegisBans.LogTag(b)}). " +
                        "The self check is looking up the wrong one. It must not be allowed to stop anything until this is understood.");
                }
            }
            catch (Exception)
            {
                _puidCompared = 3;   // fail open and quietly: this is a check, not a feature
            }
        }

        // ------------------------------------------------------------------ this PC's account

        /// <summary>
        /// The account signed in on this PC, from EOS. False when we cannot tell (not signed in yet, the login flow is not
        /// finished, the auth expired, or anything at all threw) — and then nothing may be stopped.
        ///
        /// <para>Guarded the same way <c>Rehost</c> guards it: <c>InstanceExists</c> first, then the instance, then
        /// <c>loginFlowFinished</c> / <c>authExpiredCallbackTriggered</c>. Unlike Rehost this never starts a login flow: the
        /// host did not ask us for anything here.</para>
        /// </summary>
        internal static bool TryReadSignedIn(out string puid, out string friendCode)
        {
            puid = null; friendCode = null;
            try
            {
                if (!EOSManager.InstanceExists) return false;
                var eos = EOSManager.Instance;
                if (eos == null) return false;
                if (!eos.loginFlowFinished || eos.authExpiredCallbackTriggered) return false;
                puid = eos.ProductUserId;
                friendCode = eos.FriendCode;
                return !string.IsNullOrEmpty(puid) || !string.IsNullOrEmpty(friendCode);
            }
            catch (Exception)
            {
                puid = null; friendCode = null;
                return false;
            }
        }

        /// <summary>
        /// The test setting read as a reason and an optional end date ("chat", "chat 2026-12-31"). False when it is empty or
        /// cannot be read — a typo turns it off rather than banning with a reason nobody wrote.
        /// </summary>
        private static bool ReadTestSetting(out string reason, out DateTime? expires)
        {
            reason = ""; expires = null;
            try
            {
                string raw = SimulateSelfBan?.Value;
                if (string.IsNullOrEmpty(raw)) return false;
                var t = raw.Trim().Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                if (t.Length == 0) return false;
                reason = t[0].ToLowerInvariant();
                if (t.Length > 1)
                {
                    if (!DateTime.TryParseExact(t[1], "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture,
                            System.Globalization.DateTimeStyles.AdjustToUniversal | System.Globalization.DateTimeStyles.AssumeUniversal,
                            out var d))
                        return false;
                    expires = DateTime.SpecifyKind(d.Date, DateTimeKind.Utc);
                }
                return true;
            }
            catch (Exception) { reason = ""; expires = null; return false; }
        }

        // ------------------------------------------------------------------ /ac rules

        /// <summary>
        /// The one line <c>/ac rules</c> shows about this. Null while nothing is known and nothing is listed, so a host who is
        /// not banned sees no new line at all. Host-only, like the rest of that reply.
        /// </summary>
        internal static string RulesLine()
        {
            try
            {
                if (_state != SelfBanCore.SelfState.Banned) return null;
                string article = SelfBanCore.ArticleOf(_reason);
                string cat = Lang.T(SelfBanCore.CategoryKey(_reason), "ルールに合わないこと", "breaking the rules", "不符合规则的行为");
                string why = article.Length == 0
                    ? cat
                    : F("aegis.selfban.rules.why", "{0}（ルール 第{1}条）", "{0} (Play Rules, Article {1})", "{0}（规则 第{1}条）", cat, article);
                string until = SelfBanCore.UntilText(_expires);
                string when = until == null
                    ? Lang.T("aegis.selfban.noend", "期限なし", "no end date", "无期限")
                    : F("aegis.selfban.until", "{0} まで", "until {0}", "至 {0}", until);
                string line = F("aegis.selfban.rules",
                    "このアカウントは共有 BAN 中です（{0}・理由: {1}・コード B-91）",
                    "This account has a shared ban ({0}; reason: {1}; code B-91)",
                    "这个账号处于共享限制进入中（{0}・理由：{1}・代码 B-91）", when, why);
                if (_fromTest)
                    line += Lang.T("aegis.selfban.rules.test",
                        "（テスト用の設定 [Diagnostics] SimulateSelfBan から）",
                        " (from the test setting [Diagnostics] SimulateSelfBan)",
                        "（来自测试设置 [Diagnostics] SimulateSelfBan）");
                return line;
            }
            catch (Exception) { return null; }
        }

        private static string F(string key, string ja, string en, string zh, params object[] args)
        {
            string t = Lang.T(key, ja, en, zh);
            try { return string.Format(t, args); }
            catch (FormatException)
            {
                string inline = Lang.IsEn ? en : Lang.IsZh ? zh : ja;
                try { return string.Format(inline, args); } catch (FormatException) { return t; }
            }
        }
    }

    // ---------------------------------------------------------------------------------------------- patches

    /// <summary>Main-thread tick (ModManager.LateUpdate runs in every scene); Prepare binds the test setting during PatchAll.</summary>
    [HarmonyPatch(typeof(ModManager), nameof(ModManager.LateUpdate))]
    internal static class SelfBan_TickPatch
    {
        private static bool Prepare()
        {
            SelfBan.Bind();   // idempotent
            return true;
        }

        private static void Postfix() { SelfBan.Tick(); }
    }
}

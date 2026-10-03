using System;
using HarmonyLib;
using PocketRoles.Core;

namespace PocketRoles.Net
{
    /// <summary>
    /// Innersloth mod policy (2026-07-30): a host-only mod on official servers must register the lobby by adding 25 to
    /// the broadcast protocol revision ("host authority mode"). Only applied while WE create the lobby, so a PocketRoles
    /// user can still join other people's vanilla lobbies.
    /// </summary>
    public static class Registration
    {
        /// <summary>True between CoCreateOnlineGame and leaving that lobby (or the next join attempt).</summary>
        public static bool Hosting;

        /// <summary>The value of Options.HostAuthorityMode when the current lobby was created (a later /opt change applies to the next lobby).</summary>
        public static bool Registered;

        public static bool ShouldRegister => Hosting && Registered;

        /// <summary>True while the AU MCI mod GUID is set on the game (an invite-only closed-test build only).</summary>
        public static bool ModGuidActive;

        /// <summary>
        /// AU MCI (Among Us 18.0+, Innersloth's own mechanism): CurrentModRegistration.ModRegistrationGuidString.
        /// Empty = no registration and the normal HostGame path, which is what the released host-only build does:
        /// the people who join install nothing. A GUID makes the game create the lobby with the HostModdedGame tag
        /// carrying that GUID. Innersloth's document says clients without the same GUID then cannot join; MEASURED
        /// 2026-09-26 that is not what happens - an unmodified Android client joined by room code, on the same
        /// region, and was not kicked. Treat this as "the lobby is tagged", never as access control. Whether it
        /// hides the lobby from the public game list, or relaxes anti-cheat, is still untested.
        /// Set only while WE create an online lobby, so joining other people's lobbies is unaffected.
        /// </summary>
        public static void ApplyModGuid(string why)
        {
            string want = "";
            try
            {
                if (Hosting && Registered)
                {
                    string configured = Options.ClosedTestModGuid;
                    if (configured.Length > 0)
                    {
                        Guid parsed;
                        if (Guid.TryParse(configured, out parsed)) want = configured;
                        else PocketRolesPlugin.Logger.LogError($"Registration: [General] ClosedTestModGuid is not a valid GUID, ignored ({why})");
                    }
                }
                ModGuidActive = want.Length > 0;
                string now = CurrentModRegistration.ModRegistrationGuidString ?? "";
                if (now == want) return;
                CurrentModRegistration.ModRegistrationGuidString = want;
                if (want.Length > 0)
                    PocketRolesPlugin.Logger.LogWarning($"Registration: closed-test mod GUID ON ({why}) - the lobby is created as a HostModdedGame carrying the GUID. Measured 2026-09-26: this does NOT stop an unmodified client joining by room code, so it is not an access control");
                else
                    PocketRolesPlugin.Logger.LogInfo($"Registration: mod GUID cleared ({why})");
            }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration.ApplyModGuid: {e}"); }
        }

        /// <summary>
        /// Unregistered-compatible mode ("互換モード" / 便利ホスト, findings #21/#22/#28): we host an online lobby that
        /// was created with RegisterAsModdedLobby=false (no +25), so the lobby appears in the vanilla public list but
        /// the official server disconnects the host ("DC because Hacking") for ANY client-addressed message
        /// (GameDataTo / per-client RPC — verified live 2026-09-08). Same predicate as <see cref="Rpc.SafeMode"/>
        /// (kept in sync by <see cref="UpdateSafeMode"/>). In this mode the mod is a pure helper host: no custom
        /// roles (vanilla game), no SetName / SetRole / options / chat to individual clients; every mod message is
        /// ONE public SendChat from the host's own player ("[PocketRoles] …", replies to one player prefixed "@name"),
        /// the welcome is one public line per join, "/cmd …" replies are public and translation is broadcast only.
        /// </summary>
        public static bool CompatMode => Rpc.SafeMode;

        /// <summary>Recomputes <see cref="Rpc.SafeMode"/>: we host an online lobby that was created unregistered.</summary>
        public static void UpdateSafeMode(string reason)
        {
            var client = AmongUsClient.Instance;
            bool safe = client != null && client.AmHost && client.NetworkMode == NetworkModes.OnlineGame && Hosting && !Registered;
            if (safe != Rpc.SafeMode)
                PocketRolesPlugin.Logger.LogInfo($"Registration: safe/compat mode {(safe ? "ON (unregistered lobby)" : "off")} ({reason})");
            Rpc.SafeMode = safe;
            if (safe && reason == "OnGameJoined") LogCompatDetails();
        }

        /// <summary>One log block describing what the compat mode changes (lobby creation / join).</summary>
        internal static void LogCompatDetails()
        {
            PocketRolesPlugin.Logger.LogWarning(
                "Compat mode ON (RegisterAsModdedLobby=false, no +25): listed in the vanilla public list; the server disconnects the host for any client-addressed message, so: " +
                "no custom roles (vanilla game); no SetName / SetRole / options / chat to individual clients; " +
                "every mod message = ONE public SendChat from the host ('[PocketRoles] …', replies prefixed '@name'); welcome = 1 public line per join; " +
                "'/cmd …' replies are public; translation = broadcast only; " +
                "queue 0.3 s, packets ≤ 400 bytes, no silent Exiled, no dead-host revive trick.");
        }
    }

    /// <summary>Lobby created or joined: safe mode applies only to an unregistered lobby WE host.</summary>
    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.OnGameJoined))]
    internal static class Registration_OnGameJoinedPatch
    {
        /// <summary>The safe-mode notice was shown for this lobby (cleared on every join).</summary>
        internal static bool Warned;

        private static void Postfix()
        {
            try
            {
                Warned = false;
                Rpc.ResetCompatWarnings(); // compat-mode "send skipped" warnings: once per lobby
                Registration.UpdateSafeMode("OnGameJoined");
            }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_OnGameJoinedPatch: {e}"); }
        }
    }

    /// <summary>Host-local warning once per unregistered lobby (the lobby scene exists here, so chat is available).</summary>
    [HarmonyPatch(typeof(LobbyBehaviour), nameof(LobbyBehaviour.Start))]
    internal static class Registration_LobbyStartPatch
    {
        private static void Postfix()
        {
            try
            {
                Registration.UpdateSafeMode("LobbyBehaviour.Start");
                if (Registration.ModGuidActive)
                    Chat.Chat.LocalWhenReady(() => Lang.T("register.closedtest",
                        "限定テスト中: この部屋は MOD 部屋として作られます。ただし 2026-09-26 の実測では、MOD を入れていない人も部屋コードで入れました。入室制限にはなりません（設定の ClosedTestModGuid を空にすると元に戻ります）",
                        "Closed test: this lobby is created as a modded game. Measured 2026-09-26, an unmodified client still joined it by room code, so this is NOT an access control (clear ClosedTestModGuid in the config to go back).",
                        "限定测试中：本房间以 MOD 房间的形式创建。但据 2026-09-26 实测，未安装 MOD 的玩家仍可用房间代码加入，因此不能用于限制入室（将配置中的 ClosedTestModGuid 清空即可恢复）"));
                if (!Rpc.SafeMode || Registration_OnGameJoinedPatch.Warned) return;
                Registration_OnGameJoinedPatch.Warned = true;
                // The local player may not exist yet right after the lobby scene loaded: retry until it does.
                Chat.Chat.LocalWhenReady(() => Lang.T("register.safemode",
                    "登録オフ: 公開一覧に出ますが規約違反で、アンチチートで蹴られる可能性があります（/opt register on で戻せます）",
                    "Registration off: the lobby is listed publicly, but this violates the mod policy and the anti-cheat may kick you (/opt register on restores it)"));
                // What the compat mode changes for the host (the policy warning above stays).
                Chat.Chat.LocalWhenReady(() => Lang.T("compat.on.public",
                    "便利ホスト（登録オフ）: MODの追加役職なし（本来の役職は設定どおり）・個別メッセージなし（挨拶や /cmd の返信も全員に見えます）・翻訳は全体流しのみ",
                    "Helper-host (unregistered) lobby: no mod roles (usual roles as set), no private messages (the welcome and /cmd replies are public), translation is broadcast only",
                    "简易房（未注册）：无模组追加职业（原版职业按房间设置）、无私信（欢迎语和 /cmd 回复所有人可见）、翻译仅全体广播"));
            }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_LobbyStartPatch: {e}"); }
        }
    }

    [HarmonyPatch(typeof(Constants), nameof(Constants.GetBroadcastVersion))]
    internal static class Registration_GetBroadcastVersionPatch
    {
        private static void Postfix(ref int __result)
        {
            try
            {
                if (!Registration.ShouldRegister) return;
                int rev = __result % 50;
                if (rev < 25) __result += 25;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_GetBroadcastVersionPatch: {e}");
            }
        }
    }

    [HarmonyPatch(typeof(Constants), nameof(Constants.IsVersionModded))]
    internal static class Registration_IsVersionModdedPatch
    {
        private static bool Prefix(ref bool __result)
        {
            try
            {
                __result = Registration.ShouldRegister;
                return false;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_IsVersionModdedPatch: {e}");
                return true;
            }
        }
    }

    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.CoCreateOnlineGame))]
    internal static class Registration_CoCreateOnlineGamePatch
    {
        /// <summary>This prefix ran for the creation now starting (the routine's first step then skips the work).</summary>
        internal static bool MarkedByFactory;

        private static bool Prefix()
        {
            Mark("CoCreateOnlineGame");
            MarkedByFactory = true;
            return true;
        }

        /// <summary>Marks the online lobby being created as ours (Hosting) and takes its +25 decision (Registered).</summary>
        internal static void Mark(string via)
        {
            try
            {
                // Inert because of a game-version mismatch: a plain vanilla game is hosted, so behave like vanilla
                // (no +25, listed normally, no modded-lobby notice for the clients). Not gated on Options.ModEnabled:
                // /mod on inside the lobby must not run mod features in an unregistered lobby.
                bool inert = Core.Game.VersionMismatch && !Options.IgnoreVersionMismatch;
                Registration.Registered = Options.HostAuthorityMode && !inert;
                Registration.Hosting = true;
                Registration.ApplyModGuid("lobby creation");
                PocketRolesPlugin.Logger.LogInfo($"Registration: creating lobby ({via}), register(+25)={Registration.Registered}" + (inert && Options.HostAuthorityMode ? " (not registered: game version mismatch, the mod is inert)" : ""));
                try
                {
                    PocketRoles.Game.VanillaRanges.LogHealth("lobby creation");
                    if (!Registration.Registered && !inert)
                    {
                        if (Options.ClampInUnregistered) PocketRoles.Game.VanillaRanges.ClampToVanilla("unregistered lobby creation");
                        else PocketRolesPlugin.Logger.LogWarning("VanillaRanges: unregistered lobby creation: clamp skipped ([Vanilla] ClampInUnregistered=false) — extended values go to the server as they are");
                    }
                }
                catch (Exception) { }
                if (!Registration.Registered && !inert) Registration.LogCompatDetails();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_CoCreateOnlineGamePatch: {e}");
            }
        }
    }

    /// <summary>
    /// 64-bit game (2026.9.29): the prefixes on <c>AmongUsClient.CoCreateOnlineGame</c> (here, SelfScan, UpdateFloor) do
    /// not run - that method only builds its state machine, and the 64-bit build reaches the state machine without
    /// calling the hooked method. Measured 2026-10-03 on v0.5.6: no "Registration: creating lobby" line, Hosting stayed
    /// false, so the mod was inert in every online lobby (F7 / F8 "mod inactive", no compat-mode helpers, no +25).
    /// The state machine's MoveNext is a real call; its first step (state 0) runs before the connection to the server,
    /// so the lobby is marked here, with the same self-scan / update-floor refusals as those prefixes. When the factory
    /// prefix did run (the 32-bit game), this step only clears its flag.
    /// </summary>
    [HarmonyPatch]
    internal static class Registration_CreateRoutinePatch
    {
        private static System.Reflection.MethodBase _target;

        private static bool Prepare()
        {
            _target = RoutineStep.Find("_CoCreateOnlineGame_d__");
            return _target != null;
        }

        private static System.Reflection.MethodBase TargetMethod() => _target;

        private static bool Prefix(object __instance, ref bool __result)
        {
            try
            {
                if (RoutineStep.State(__instance) != 0) return true;
                if (Registration_CoCreateOnlineGamePatch.MarkedByFactory)
                {
                    Registration_CoCreateOnlineGamePatch.MarkedByFactory = false;
                    return true;
                }
                bool refuse = false;
                try { refuse = SelfScan.Refusing; }
                catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CreateRoutinePatch (self-scan): {e}"); }
                if (refuse)
                {
                    try { SelfScan.AbortPendingRehost(); SelfScan.OnHostRefused("lobby routine"); }
                    catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CreateRoutinePatch (self-scan refusal): {e}"); }
                    __result = false;   // ends the routine before it connects: no lobby
                    return false;
                }
                UpdateFloor.Recompute();
                if (UpdateFloor.Blocking && !UpdateFloor.InFreeplay())
                {
                    try { SelfScan.AbortPendingRehost(); UpdateFloor.OnRefused("lobby routine"); }
                    catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CreateRoutinePatch (update floor refusal): {e}"); }
                    __result = false;
                    return false;
                }
                Registration_CoCreateOnlineGamePatch.Mark("lobby routine");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_CreateRoutinePatch: {e}");
            }
            return true;
        }
    }

    /// <summary>The state machines (MoveNext) behind AmongUsClient's coroutines, found by their compiler-made names.</summary>
    internal static class RoutineStep
    {
        /// <summary>MoveNext of the nested AmongUsClient type whose name starts with <paramref name="prefix"/> (exactly one), or null.</summary>
        internal static System.Reflection.MethodBase Find(string prefix)
        {
            try
            {
                System.Reflection.MethodBase found = null;
                int n = 0;
                foreach (var t in typeof(AmongUsClient).GetNestedTypes(System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.NonPublic))
                {
                    if (!t.Name.StartsWith(prefix, StringComparison.Ordinal)) continue;
                    var m = AccessTools.DeclaredMethod(t, "MoveNext");
                    if (m == null) continue;
                    found = m;
                    n++;
                }
                if (n == 1) return found;
                PocketRolesPlugin.Logger?.LogWarning($"Registration: {prefix}* MoveNext not found as one method ({n} match(es)); that 64-bit fallback is skipped");
            }
            catch (Exception e) { PocketRolesPlugin.Logger?.LogError($"RoutineStep.Find({prefix}): {e}"); }
            return null;
        }

        /// <summary>The state machine's state (0 = the first step), or -99 when it cannot be read.</summary>
        internal static int State(object routine)
        {
            if (routine == null) return -99;
            var p = AccessTools.Property(routine.GetType(), "__1__state");
            return p != null && p.GetValue(routine) is int s ? s : -99;
        }
    }

    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.CoJoinOnlineGameFromCode))]
    internal static class Registration_CoJoinOnlineGameFromCodePatch
    {
        private static bool Prefix()
        {
            try { Registration.Hosting = false; Registration.ApplyModGuid("joining"); }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CoJoinOnlineGameFromCodePatch: {e}"); }
            return true;
        }
    }

    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.CoJoinOnlineGameFromListing))]
    internal static class Registration_CoJoinOnlineGameFromListingPatch
    {
        private static bool Prefix()
        {
            try { Registration.Hosting = false; Registration.ApplyModGuid("joining"); }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CoJoinOnlineGameFromListingPatch: {e}"); }
            return true;
        }
    }

    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.CoJoinOnlineGameDirect))]
    internal static class Registration_CoJoinOnlineGameDirectPatch
    {
        private static bool Prefix()
        {
            try { Registration.Hosting = false; Registration.ApplyModGuid("joining"); }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_CoJoinOnlineGameDirectPatch: {e}"); }
            return true;
        }
    }

    /// <summary>
    /// Leaving the lobby ends the hosting session: the +25 flag must not leak into later matchmaker requests.
    /// Prefix: the game state is still the lobby's here; a disconnect that happens before any lobby was joined
    /// (inside the create handshake) keeps the flag, otherwise the lobby would be created unregistered.
    /// </summary>
    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.OnDisconnected))]
    internal static class Registration_OnDisconnectedPatch
    {
        private static bool Prefix(AmongUsClient __instance)
        {
            try
            {
                if (__instance != null && __instance.GameState != InnerNet.InnerNetClient.GameStates.NotJoined)
                    Registration.Hosting = false;
                Rpc.SafeMode = false;
                Registration.ApplyModGuid("disconnected");
            }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_OnDisconnectedPatch: {e}"); }
            return true;
        }
    }

    /// <summary>
    /// Host migration into a lobby we did not create: the lobby is not registered, so PocketRoles stays inert
    /// (Game.IsHostActive requires Registration.Hosting for online games). Tell the host why.
    /// </summary>
    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.OnBecomeHost))]
    internal static class Registration_OnBecomeHostPatch
    {
        private static void Postfix(AmongUsClient __instance)
        {
            try
            {
                if (__instance == null || Registration.Hosting) return;
                if (__instance.NetworkMode != NetworkModes.OnlineGame) return;
                PocketRolesPlugin.Logger.LogWarning("Registration: became host of a lobby we did not create (not registered) - PocketRoles stays off in this lobby");
                Chat.Chat.Local(Chat.Chat.Title, Lang.T("register.migrated",
                    "ホストを引き継ぎましたが、この部屋はMOD登録されていないため PocketRoles は無効のままです。新しく部屋を作ってください。",
                    "You became host of an unregistered lobby: PocketRoles stays off here. Create a new lobby to use it."));
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_OnBecomeHostPatch: {e}");
            }
        }
    }

    /// <summary>
    /// 2026.8.18: the server kicks the host for "hacking" when Start is pressed while a player is not yet serialized.
    /// </summary>
    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.BeginGame))]
    internal static class Registration_BeginGamePatch
    {
        private static bool Prefix()
        {
            try
            {
                var client = AmongUsClient.Instance;
                if (client == null || !client.AmHost) return true; // the serialization guard is host-local: also with /mod off
                var all = PlayerControl.AllPlayerControls;
                if (all == null) return true;
                foreach (var pc in all)
                {
                    if (pc == null) continue;
                    if (!pc.hasBeenSerialized)
                    {
                        PocketRolesPlugin.Logger.LogWarning($"BeginGame blocked: player {pc.PlayerId} not yet serialized");
                        var hud = HudManager.Instance;
                        if (hud != null)
                            hud.ShowPopUp(Lang.T("start.wait", "プレイヤーの同期待ちです。数秒後にもう一度押してください。", "Waiting for player sync, press Start again in a few seconds."));
                        return false;
                    }
                }
                return true;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Registration_BeginGamePatch: {e}");
                return true;
            }
        }
    }

    /// <summary>
    /// Back at the main menu: no lobby is being created or joined any more, so the hosting flags and the AU MCI mod
    /// GUID must not survive. Without this, a lobby creation that fails before any lobby was joined would leave the
    /// GUID set - OnDisconnected deliberately keeps Hosting in that case (see above) - and the matchmaking filter
    /// would then hide every lobby in the public list.
    /// </summary>
    [HarmonyPatch(typeof(MainMenuManager), nameof(MainMenuManager.Start))]
    internal static class Registration_MainMenuPatch
    {
        private static void Postfix()
        {
            try
            {
                Registration.Hosting = false;
                Registration.ApplyModGuid("main menu");
            }
            catch (Exception e) { PocketRolesPlugin.Logger.LogError($"Registration_MainMenuPatch: {e}"); }
        }
    }
}

using System;
using System.Collections;
using AmongUs.GameOptions;
using BepInEx.Unity.IL2CPP.Utils.Collections;
using HarmonyLib;
using Il2CppInterop.Runtime.InteropTypes.Arrays;
using PocketRoles.Core;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace PocketRoles.Lobby
{
    /// <summary>
    /// Dleks (mirrored Skeld, MapNames.Dleks = 3) in the map pickers (DESIGN-v0.4 §H; EHR "DleksPatch" /
    /// Tommy-XL "Unlock-dlekS-ehT" pattern, which works with vanilla clients because the host spawns the ship).
    /// <para>
    /// How it works: a Dleks entry is inserted into every picker's <c>AllMapIcons</c> at index 3 reusing the Skeld
    /// sprites; the renderers showing it are flipped horizontally ("dlekS ehT"). The option keeps <c>MapId = 0</c> at
    /// ALL times (v0.4.2, AUR method): while Dleks is selected the host swaps <c>ShipPrefabs[0]</c> and
    /// <c>ShipPrefabs[3]</c>, so the vanilla start loads the Dleks prefab under MapId 0 and nothing non-vanilla is ever
    /// sent to the server (the old method wrote MapId 3 at the start and got the host disconnected in an unregistered
    /// lobby). Vanilla clients receive the spawned Dleks ship like any other map. A mirrored Airship does not exist in the
    /// game and cannot be offered.
    /// </para>
    /// </summary>
    public static class DleksMap
    {
        private const int DleksIndex = 3;

        /// <summary>Dleks is the chosen map (survives the lobby; the option itself stays MapId 0 until the start).</summary>
        public static bool Selected { get; private set; }

        /// <summary>Dleks was picked on the create-game screen: the choice must survive the creation of our own lobby.</summary>
        private static bool _createScreenChoice;

        private static bool Enabled => Options.EnableDleks;

        private static bool _compatLogged;

        /// <summary>
        /// v0.4.2: Dleks is offered in every lobby again. The 2026-09-08 "Hacking" disconnect happened with the old
        /// method (MapId = 3 written into the options at the start); the AUR method below never puts MapId 3 on the
        /// wire, so registered and unregistered lobbies are treated the same.
        /// </summary>
        private static bool AllowedInThisLobby => true;

        private static bool _flipped;

        /// <summary>
        /// AUR method (AmongUsRevamped CreateOptionsPickerPatch.FlippedSkeld): swap ShipPrefabs[0] (Skeld) and
        /// ShipPrefabs[3] (Dleks) on the HOST. The options keep MapId 0 everywhere — lobby, settings sync and the start —
        /// so nothing non-vanilla ever reaches the server; the vanilla CoStartGameHost loads ShipPrefabs[MapId = 0],
        /// which is now the Dleks prefab, and the clients instantiate the ship the host spawns as usual.
        /// </summary>
        private static void SetFlipped(bool on)
        {
            try
            {
                if (_flipped == on) return;
                var client = AmongUsClient.Instance;
                if (client == null || client.ShipPrefabs == null || client.ShipPrefabs.Count <= DleksIndex) return;
                var tmp = client.ShipPrefabs[DleksIndex];
                client.ShipPrefabs[DleksIndex] = client.ShipPrefabs[0];
                client.ShipPrefabs[0] = tmp;
                _flipped = on;
                PocketRolesPlugin.Logger.LogInfo($"DleksMap: ShipPrefabs[0] is now {(on ? "Dleks (swapped)" : "Skeld (restored)")}");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DleksMap.SetFlipped({on}): {e}");
            }
        }

        /// <summary>Compat mode (no +25): the server closes the host for anything non-vanilla, and a Dleks start spawns a non-vanilla ship.</summary>
        private static void CompatSkip(string where)
        {
            if (_compatLogged) return;
            _compatLogged = true;
            PocketRolesPlugin.Logger.LogInfo($"DleksMap: compat mode (no +25): Dleks not offered ({where})");
        }

        // ------------------------------------------------------------------ helpers

        private static MapIconByName FindIcon(Il2CppSystem.Collections.Generic.List<MapIconByName> icons, MapNames name)
        {
            if (icons == null) return null;
            for (int i = 0; i < icons.Count; i++)
            {
                var m = icons[i];
                if (m != null && m.Name == name) return m;
            }
            return null;
        }

        /// <summary>Adds the Dleks entry (Skeld sprites) at index 3 when missing.</summary>
        internal static void EnsureIcon(Il2CppSystem.Collections.Generic.List<MapIconByName> icons, string where)
        {
            if (icons == null) return;
            if (!AllowedInThisLobby) { CompatSkip(where); return; } // v0.4.1: never offer Dleks in an unregistered (compat) lobby
            if (FindIcon(icons, MapNames.Dleks) != null) return;
            var skeld = FindIcon(icons, MapNames.Skeld);
            if (skeld == null)
            {
                PocketRolesPlugin.Logger.LogWarning($"DleksMap: no Skeld icon in {where}, Dleks not added");
                return;
            }
            var entry = new MapIconByName
            {
                Name = MapNames.Dleks,
                MapIcon = skeld.MapIcon,
                MapImage = skeld.MapImage,
                NameImage = skeld.NameImage
            };
            int at = Math.Min(DleksIndex, icons.Count);
            icons.Insert(at, entry);
            PocketRolesPlugin.Logger.LogInfo($"DleksMap: Dleks icon added to {where} at {at}");
        }

        private static void Flip(SpriteRenderer r, bool flip)
        {
            if (r != null && r.flipX != flip) r.flipX = flip;
        }

        /// <summary>
        /// 本体の設定そのもの。<b>型の名前に本体の設定の版が入っている唯一の場所です</b>（2026.8.18 は V11、
        /// 2026.9.29 は V12）。ゲームが更新されて設定の形式が上がると、ここだけがビルドで落ちます。
        /// ほかの場所が版に依らない <c>IGameOptions</c> で書いてあるのは意図的で、
        /// <c>OptionsDesync</c> は本体が作った生のバイト列をそのまま複製する（形式を自分で組み立てない）ので、
        /// 版が上がっても直す所がありません。ここは地図の差し替え（Dleks）で MapId を直接読み書きするため、
        /// どうしても具体的な型が要ります。
        /// </summary>
        private static NormalGameOptionsV12 NormalOptions()
        {
            var gom = GameOptionsManager.Instance;
            if (gom == null || gom.currentGameMode != GameModes.Normal) return null;
            return gom.currentNormalGameOptions;
        }

        private static int CurrentMapId()
        {
            var opts = NormalOptions();
            return opts != null ? opts.MapId : -1;
        }

        private static void SetMapId(byte id, string why)
        {
            var opts = NormalOptions();
            if (opts == null) return;
            if (opts.MapId == id) return;
            opts.MapId = id;
            PocketRolesPlugin.Logger.LogInfo($"DleksMap: MapId = {id} ({why})");
        }

        private static bool AmHost()
        {
            var client = AmongUsClient.Instance;
            return client != null && client.AmHost;
        }

        // ------------------------------------------------------------------ start / cancel (called by AutoStart too)

        /// <summary>A start countdown began: make sure the prefab swap is in place (the option stays MapId 0).</summary>
        internal static void OnStartRequested()
        {
            try
            {
                if (!Enabled) { SetFlipped(false); return; }   // switched off while Dleks was selected: the next game must load the normal Skeld (review 2026-09-10)
                if (!Selected || !AmHost() || !AllowedInThisLobby) return;
                if (CurrentMapId() == DleksIndex) SetMapId(0, "start requested: MapId stays 0 (AUR method)");
                SetFlipped(true);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DleksMap.OnStartRequested: {e}");
            }
        }

        /// <summary>The countdown was cancelled: back to the lobby value (MapId 0) so vanilla never sees 3 in the lobby.</summary>
        internal static void OnStartCancelled()
        {
            try
            {
                if (!Selected || !AmHost()) return;
                if (CurrentMapId() == DleksIndex) SetMapId(0, "start cancelled");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DleksMap.OnStartCancelled: {e}");
            }
        }

        /// <summary>Lobby scene loaded: a leftover MapId 3 (previous Dleks game) becomes 0 + Selected.</summary>
        internal static void OnLobbyStart()
        {
            if (!AmHost()) return;
            if (CurrentMapId() == DleksIndex)
            {
                if (Enabled)
                {
                    Selected = true;
                    SetMapId(0, "lobby: Dleks stays selected");
                }
                else
                {
                    Selected = false;
                    SetMapId(0, "lobby: Dleks disabled");
                }
                var gsm = AutoStart.Gsm();
                if (gsm != null && gsm.MapImage != null)
                {
                    try { gsm.UpdateMapImage(MapNames.Skeld); } catch (Exception) { }
                }
            }
            if (!Enabled) Selected = false;
            SetFlipped(Selected);
            _createScreenChoice = false;
        }

        /// <summary>
        /// New lobby joined / created: forget the selection unless the options still carry MapId 3 or Dleks was just
        /// picked on the create-game screen for the lobby we are creating.
        /// </summary>
        internal static void OnGameJoined()
        {
            if (!Selected) return;
            if (CurrentMapId() == DleksIndex) return;
            if (_createScreenChoice && AmHost())
            {
                _createScreenChoice = false;
                PocketRolesPlugin.Logger.LogInfo("DleksMap: lobby created with Dleks picked");
                return;
            }
            Selected = false;
            SetFlipped(false);
            PocketRolesPlugin.Logger.LogInfo("DleksMap: new lobby, Dleks deselected");
        }

        /// <summary>Select / deselect Dleks from a picker.</summary>
        internal static void SetSelected(bool on)
        {
            if (!on) _createScreenChoice = false;
            if (Selected == on) return;
            Selected = on;
            SetFlipped(on);
            PocketRolesPlugin.Logger.LogInfo($"DleksMap: {(on ? "Dleks selected" : "Dleks deselected")}");
        }

        // ------------------------------------------------------------------ picker wiring

        /// <summary>After SetupMapButtons: wire button 3 to "Skeld + Selected" and mirror its icon.</summary>
        internal static void WirePicker(GameOptionsMapPicker picker)
        {
            if (picker == null) return;
            try
            {
                string scene = SceneManager.GetActiveScene().name;
                if (scene == "FindAGame") return; // the public-game filter list: never offer Dleks there
            }
            catch (Exception) { }
            var buttons = picker.mapButtons;
            if (buttons == null) return;
            var icons = picker.AllMapIcons;
            if (icons == null) return;
            var icon = FindIcon(icons, MapNames.Dleks);
            if (icon == null) return;
            // The buttons follow AllMapIcons by position: use the index where the Dleks entry actually is (the prefab
            // may already carry one at another index), not the enum value.
            int idx = -1;
            for (int i = 0; i < icons.Count; i++)
            {
                var m = icons[i];
                if (m != null && m.Name == MapNames.Dleks) { idx = i; break; }
            }
            if (idx < 0 || idx >= buttons.Count) return;
            var dleksButton = buttons[idx];
            if (dleksButton == null || dleksButton.Button == null) return;

            // Mirror the button's own sprites so it reads as the flipped Skeld.
            try
            {
                var sprites = dleksButton.MapIcon;
                if (sprites != null) foreach (var sr in sprites) Flip(sr, true);
            }
            catch (Exception) { }

            var skeldIcon = FindIcon(icons, MapNames.Skeld);
            dleksButton.Button.OnClick.RemoveAllListeners();
            dleksButton.Button.OnClick.AddListener((Action)(() =>
            {
                try
                {
                    if (skeldIcon != null) picker.SelectMap(skeldIcon); // option value 0 (Skeld) on the wire
                    if (picker.selectedButton != null) picker.selectedButton.Button.SelectButton(false);
                    picker.selectedButton = dleksButton;
                    dleksButton.Button.SelectButton(true);
                    picker.selectedMapId = DleksIndex;
                    SetSelected(true);
                    _createScreenChoice = LobbyBehaviour.Instance == null; // picked outside the lobby = create-game screen
                    SetMapId(0, "picker: Dleks");
                    Flip(picker.MapImage, true);
                    Flip(picker.MapName, true);
                }
                catch (Exception e)
                {
                    PocketRolesPlugin.Logger.LogError($"DleksMap: Dleks button click: {e}");
                }
            }));

            if (Selected)
            {
                if (picker.selectedButton != null) picker.selectedButton.Button.SelectButton(false);
                picker.selectedButton = dleksButton;
                dleksButton.Button.SelectButton(true);
                picker.selectedMapId = DleksIndex;
                Flip(picker.MapImage, true);
                Flip(picker.MapName, true);
            }
            else
            {
                dleksButton.Button.SelectButton(false);
            }
        }

        /// <summary>Managed replacement of AmongUsClient.CoStartGameHost (Unlock-dlekS-ehT), used only for a Dleks start.</summary>
        internal static IEnumerator CoStartGameHostDleks(AmongUsClient client)
        {
            LoadingBarManager bar = null;
            try { bar = LoadingBarManager.InstanceExists ? LoadingBarManager.Instance : null; } catch (Exception) { }
            try
            {
                if (bar != null)
                {
                    bar.ToggleLoadingBar(true);
                    bar.SetLoadingPercent(0f, StringNames.LoadingBarGameStart);
                }
                if (LobbyBehaviour.Instance != null) LobbyBehaviour.Instance.Despawn();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (prepare): {e}");
            }

            if (ShipStatus.Instance == null)
            {
                bool loading = false;
                try
                {
                    int max = Constants.MapNames != null ? Constants.MapNames.Length - 1 : DleksIndex;
                    int index = Mathf.Clamp(DleksIndex, 0, max);
                    var prefabs = client.ShipPrefabs;
                    if (prefabs == null || prefabs.Count <= index)
                    {
                        PocketRolesPlugin.Logger.LogError($"DleksMap: ShipPrefabs has no entry {index}");
                    }
                    else
                    {
                        client.ShipLoadingAsyncHandle = prefabs[index].InstantiateAsync();
                        loading = true;
                    }
                }
                catch (Exception e)
                {
                    PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (load): {e}");
                }
                if (loading)
                {
                    while (true)
                    {
                        bool done = true;
                        try
                        {
                            var handle = client.ShipLoadingAsyncHandle;
                            done = handle.IsDone;
                            if (!done && bar != null)
                                bar.SetLoadingPercent(Mathf.Lerp(0f, 10f, handle.PercentComplete), StringNames.LoadingBarGameStart);
                        }
                        catch (Exception e)
                        {
                            PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (wait): {e}");
                            done = true;
                        }
                        if (done) break;
                        yield return null;
                    }
                    try
                    {
                        var result = client.ShipLoadingAsyncHandle.Result;
                        ShipStatus.Instance = result.GetComponent<ShipStatus>();
                        client.Spawn(ShipStatus.Instance);
                        PocketRolesPlugin.Logger.LogInfo("DleksMap: Dleks ship spawned");
                    }
                    catch (Exception e)
                    {
                        PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (spawn): {e}");
                    }
                }
            }

            // Wait for every client to be ready (vanilla: 10 s, 15 s on Airship / Fungle), kicking late ones.
            DateTime start = DateTime.Now;
            while (true)
            {
                bool allReady = true;
                float total = (float)(DateTime.Now - start).TotalSeconds;
                const float maxTime = 10f;
                try
                {
                    var clients = client.allClients;
                    if (clients != null)
                    {
                        for (int i = 0; i < clients.Count; i++)
                        {
                            var cd = clients[i];
                            if (cd == null || cd.Id == client.ClientId || cd.IsReady) continue;
                            if (total < maxTime)
                            {
                                allReady = false;
                            }
                            else
                            {
                                client.SendLateRejection(cd.Id, DisconnectReasons.ClientTimeout);
                                cd.IsReady = true;
                                client.OnPlayerLeft(cd, DisconnectReasons.ClientTimeout);
                            }
                        }
                    }
                    if (total > 1f && total < maxTime && bar != null)
                    {
                        bar.ToggleLoadingBar(true);
                        bar.SetLoadingPercent(total / maxTime * 100f, StringNames.LoadingBarGameStartWaitingPlayers);
                    }
                }
                catch (Exception e)
                {
                    PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (ready wait): {e}");
                    allReady = true;
                }
                if (allReady) break;
                yield return null;
            }
            try
            {
                if (bar != null) bar.ToggleLoadingBar(false);
                RoleManager.Instance.SelectRoles();
                ShipStatus.Instance.Begin();
                client.SendClientReady();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DleksMap.CoStartGameHost (begin): {e}");
            }
        }
    }

    // ---------------------------------------------------------------------- patches: lobby computer

    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.Start))]
    [HarmonyPriority(Priority.First)]
    internal static class Dleks_GameStartManagerStartPatch
    {
        private static void Prefix(GameStartManager __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                DleksMap.EnsureIcon(__instance.AllMapIcons, "GameStartManager");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_GameStartManagerStartPatch prefix: {e}");
            }
        }

        private static void Postfix(GameStartManager __instance)
        {
            try
            {
                Scheduler.After(1f, DleksMap.OnLobbyStart, "dleks.lobby");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_GameStartManagerStartPatch postfix: {e}");
            }
        }
    }

    /// <summary>Lobby banner: mirrored while Dleks is selected.</summary>
    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.UpdateMapImage))]
    internal static class Dleks_UpdateMapImagePatch
    {
        private static void Postfix(GameStartManager __instance)
        {
            try
            {
                if (__instance == null || __instance.MapImage == null) return;
                bool flip = Options.EnableDleks && DleksMap.Selected;
                if (__instance.MapImage.flipX != flip) __instance.MapImage.flipX = flip;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_UpdateMapImagePatch: {e}");
            }
        }
    }

    /// <summary>Start button: the option carries MapId 3 from the countdown on.</summary>
    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.BeginGame))]
    internal static class Dleks_BeginGamePatch
    {
        private static void Postfix(GameStartManager __instance)
        {
            try
            {
                if (__instance == null || __instance.startState != GameStartManager.StartingStates.Countdown) return;
                DleksMap.OnStartRequested();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_BeginGamePatch: {e}");
            }
        }
    }

    /// <summary>Last chance before AmongUsClient.StartGame().</summary>
    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.FinallyBegin))]
    internal static class Dleks_FinallyBeginPatch
    {
        private static void Prefix()
        {
            try
            {
                DleksMap.OnStartRequested();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_FinallyBeginPatch: {e}");
            }
        }
    }

    [HarmonyPatch(typeof(GameStartManager), nameof(GameStartManager.ResetStartState))]
    internal static class Dleks_ResetStartStatePatch
    {
        private static void Postfix()
        {
            try
            {
                DleksMap.OnStartCancelled();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_ResetStartStatePatch: {e}");
            }
        }
    }

    // ---------------------------------------------------------------------- patches: map pickers (lobby settings + create game)

    [HarmonyPatch(typeof(GameOptionsMapPicker), nameof(GameOptionsMapPicker.SetupMapButtons))]
    internal static class Dleks_SetupMapButtonsPatch
    {
        private static void Prefix(GameOptionsMapPicker __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                DleksMap.EnsureIcon(__instance.AllMapIcons, "GameOptionsMapPicker");
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_SetupMapButtonsPatch prefix: {e}");
            }
        }

        private static void Postfix(GameOptionsMapPicker __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                DleksMap.WirePicker(__instance);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_SetupMapButtonsPatch postfix: {e}");
            }
        }
    }

    /// <summary>Vanilla would clamp map 3 to Skeld; keep that unless Dleks is our selection.</summary>
    [HarmonyPatch(typeof(GameOptionsMapPicker), nameof(GameOptionsMapPicker.SelectMap), typeof(int))]
    internal static class Dleks_SelectMapPatch
    {
        private static void Prefix(ref int mapId)
        {
            try
            {
                if (mapId == 3 && !(Options.EnableDleks && DleksMap.Selected)) mapId = 0;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_SelectMapPatch: {e}");
            }
        }
    }

    /// <summary>
    /// A new lobby (created or joined): the Dleks choice only survives a game → lobby return of the same lobby (MapId 3
    /// still in the options), never a previous hosting session.
    /// </summary>
    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.OnGameJoined))]
    internal static class Dleks_OnGameJoinedPatch
    {
        private static void Postfix()
        {
            try
            {
                DleksMap.OnGameJoined();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_OnGameJoinedPatch: {e}");
            }
        }
    }

    /// <summary>The picker's FixedUpdate re-syncs selectedMapId from the option (0) and would drop our selection.</summary>
    [HarmonyPatch(typeof(GameOptionsMapPicker), nameof(GameOptionsMapPicker.FixedUpdate))]
    internal static class Dleks_PickerFixedUpdatePatch
    {
        private static bool Prefix(GameOptionsMapPicker __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return true;
                if (__instance.MapName == null) return true;
                bool dleks = __instance.selectedMapId == 3;
                if (dleks)
                {
                    string scene = "";
                    try { scene = SceneManager.GetActiveScene().name; } catch (Exception) { }
                    if (scene == "FindAGame")
                    {
                        __instance.SelectMap(0);
                        DleksMap.SetSelected(false);
                        return true;
                    }
                    DleksMap.SetSelected(true);
                    if (__instance.MapImage != null && !__instance.MapImage.flipX) __instance.MapImage.flipX = true;
                    if (!__instance.MapName.flipX) __instance.MapName.flipX = true;
                    return false;
                }
                DleksMap.SetSelected(false);
                if (__instance.MapImage != null && __instance.MapImage.flipX) __instance.MapImage.flipX = false;
                if (__instance.MapName.flipX) __instance.MapName.flipX = false;
                return true;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_PickerFixedUpdatePatch: {e}");
                return true;
            }
        }
    }

    /// <summary>Map-name lookup by index needs an entry at 3 ("The Skeld"; the banner is mirrored instead).</summary>
    [HarmonyPatch(typeof(MapSelectionGameSetting), nameof(MapSelectionGameSetting.GetValueString))]
    [HarmonyPriority(Priority.VeryLow)]
    internal static class Dleks_MapSelectionValuesPatch
    {
        private static void Prefix(MapSelectionGameSetting __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                var values = __instance.Values;
                if (values == null) return;
                int count = values.Length;
                // Only patch the vanilla 5-map list (Skeld, Mira, Polus, Airship, Fungle); anything else is left alone.
                if (count != 5) return;
                for (int i = 0; i < count; i++) if (values[i] == StringNames.MapNameSkeld && i == 3) return;
                var list = new Il2CppStructArray<StringNames>(count + 1);
                int j = 0;
                for (int i = 0; i < count; i++)
                {
                    if (i == 3) list[j++] = StringNames.MapNameSkeld;
                    list[j++] = values[i];
                }
                __instance.Values = list;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_MapSelectionValuesPatch: {e}");
            }
        }
    }

    /// <summary>Vanilla clamps the map option's displayed value away from Dleks; show the real value.</summary>
    [HarmonyPatch(typeof(StringOption), nameof(StringOption.Start))]
    internal static class Dleks_StringOptionStartPatch
    {
        private static void Postfix(StringOption __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                if (__instance.Title != StringNames.GameMapName) return;
                var gom = GameOptionsManager.Instance;
                if (gom == null || gom.CurrentGameOptions == null) return;
                __instance.Value = gom.CurrentGameOptions.MapId;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_StringOptionStartPatch: {e}");
            }
        }
    }

    // ---------------------------------------------------------------------- patches: create-game screen

    [HarmonyPatch(typeof(CreateGameOptions), nameof(CreateGameOptions.MapChanged))]
    internal static class Dleks_CreateGameMapChangedPatch
    {
        private static bool Prefix(CreateGameOptions __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null || __instance.mapPicker == null) return true;
                if (__instance.mapPicker.GetSelectedID() != 3) return true;
                if (__instance.mapBanner != null)
                {
                    var banners = __instance.mapBanners;
                    if (banners != null && banners.Length > 0) __instance.mapBanner.sprite = banners[0];
                    __instance.mapBanner.flipX = true;
                }
                if (__instance.rendererBGCrewmates != null && __instance.bgCrewmates != null && __instance.bgCrewmates.Length > 0)
                    __instance.rendererBGCrewmates.sprite = __instance.bgCrewmates[0];
                __instance.TurnOffCrewmates();
                __instance.currentCrewSprites = __instance.skeldCrewSprites;
                if (__instance.capacityOption != null) __instance.SetCrewmateGraphic(__instance.capacityOption.Value - 1f);
                return false;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_CreateGameMapChangedPatch: {e}");
                return true;
            }
        }
    }

    [HarmonyPatch(typeof(CreateGameOptions), nameof(CreateGameOptions.Start))]
    internal static class Dleks_CreateGameStartPatch
    {
        private static void Prefix(CreateGameOptions __instance)
        {
            try
            {
                if (!Options.EnableDleks || __instance == null) return;
                if (__instance.currentCrewSprites == null) __instance.currentCrewSprites = __instance.skeldCrewSprites;
                var tips = __instance.mapTooltips;
                if (tips != null && tips.Length > 3) tips[3] = StringNames.ToolTipSkeld;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_CreateGameStartPatch: {e}");
            }
        }
    }

    /// <summary>Un-mirror the banners of the other maps (vanilla never resets flipX after our Dleks draw).</summary>
    [HarmonyPatch(typeof(CreateGameOptions), nameof(CreateGameOptions.MapChanged))]
    internal static class Dleks_CreateGameMapChangedUnflipPatch
    {
        private static void Postfix(CreateGameOptions __instance)
        {
            try
            {
                if (__instance == null || __instance.mapBanner == null || __instance.mapPicker == null) return;
                if (__instance.mapPicker.GetSelectedID() == 3 && Options.EnableDleks) return;
                if (__instance.mapBanner.flipX) __instance.mapBanner.flipX = false;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_CreateGameMapChangedUnflipPatch: {e}");
            }
        }
    }

    // ---------------------------------------------------------------------- patch: host ship load

    /// <summary>
    /// v0.4.2: no custom ship load any more — with the ShipPrefabs swap (AUR method) the vanilla CoStartGameHost loads
    /// ShipPrefabs[MapId = 0], which is the Dleks prefab while Dleks is selected. The prefix only logs.
    /// </summary>
    [HarmonyPatch(typeof(AmongUsClient), nameof(AmongUsClient.CoStartGameHost))]
    [HarmonyPriority(Priority.First)]
    internal static class Dleks_CoStartGameHostPatch
    {
        private static bool Prefix(AmongUsClient __instance)
        {
            try
            {
                if (Options.EnableDleks && DleksMap.Selected && __instance != null && __instance.AmHost)
                    PocketRolesPlugin.Logger.LogInfo("DleksMap: hosting a Dleks game (vanilla CoStartGameHost with swapped ShipPrefabs)");
                return true;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Dleks_CoStartGameHostPatch: {e}");
                return true;
            }
        }
    }
}

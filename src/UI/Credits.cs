using System;
using HarmonyLib;
using PocketRoles.Core;
using Il2CppInterop.Runtime.InteropTypes.Arrays;
using TMPro;
using UnityEngine;
using UnityEngine.Events;
using UnityEngine.UI;

namespace PocketRoles.UI
{
    /// <summary>
    /// Small credit line at the bottom-right of the main menu (any client, controlled by [Credits] ShowInMenu):
    /// "PocketRoles v{version}  © {year} {Author}" plus the repository URL on a second line when configured.
    /// The text is a clone of the vanilla version label (so it uses the same font/material); clicking it opens the URL.
    /// </summary>
    public static class Credits
    {
        private const float MarginX = 0.15f, MarginY = 0.08f;

        internal static TextMeshPro Label;
        internal static Transform Root;
        /// <summary>Frames left in which the text is re-asserted (a cloned translator/VersionShower could still reset it once).</summary>
        internal static int ReassertFrames;
        private static string _text;
        internal static BoxCollider2D _urlBox;

        internal static string Url
        {
            get
            {
                string u = (Options.CreditRepoUrl ?? "").Trim();
                if (u.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || u.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) return u;
                return "";
            }
        }

        internal static bool HasWarning => MenuStatusCore.HasWarning(Core.Game.VersionMismatch, Net.UpdateFloor.Blocking, Net.SelfScan.Refusing);

        internal static string BuildText()
        {
            string line = MenuStatusCore.ShowVersion(MenuPanel.Visible) ? "PocketRoles v" + PocketRolesPlugin.Version : "";
            if (!MenuPanel.Visible && Options.ShowCredits)
            {
                string author = (Options.CreditAuthor ?? "").Trim();
                if (author.Length > 0) line += "  © " + DateTime.Now.Year + " " + author;
                string url = Url;
                if (url.Length > 0) line += "\n" + url;
            }
            if (Core.Game.VersionMismatch)
            {
                string notice = Options.IgnoreVersionMismatch
                    ? Lang.T("menu.status.mismatch.ignored", "PocketRoles: 非対応の Among Us（不一致を無視して動作中）", "PocketRoles: Unsupported Among Us version (override is on)", "PocketRoles：Among Us 版本不受支持（已忽略不匹配）")
                    : Lang.T("menu.status.mismatch", "PocketRoles: 非対応の Among Us（MOD は停止中）", "PocketRoles: Unsupported Among Us version (mod disabled)", "PocketRoles：Among Us 版本不受支持（模组已禁用）");
                line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + notice + "</color>";
            }
            if (Net.UpdateFloor.Blocking)
            {
                string notice = Lang.T("menu.status.update", "PocketRoles のアップデートが必要です（ランチャーの「更新を確認」）", "PocketRoles update required (check for updates in the launcher)", "需要更新 PocketRoles（在启动器中检查更新）");
                line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + notice + "</color>";
            }
            if (Net.SelfScan.Refusing)
            {
                string notice = Lang.T("menu.status.refusing", "PocketRoles: この PC では部屋を作れません（理由は部屋を作る時の窓）", "PocketRoles: This PC cannot create a room (see the dialog when creating one)", "PocketRoles：此电脑无法创建房间（原因见创建房间时的窗口）");
                line += (line.Length > 0 ? "\n" : "") + "<color=#ff4040>" + notice + "</color>";
            }
            return line;
        }

        /// <summary>The vanilla version label (VersionShower) or any TMP under the menu; null when nothing usable exists.</summary>
        internal static TextMeshPro FindTemplate(MainMenuManager menu)
        {
            try
            {
                var shower = UnityEngine.Object.FindObjectOfType<VersionShower>();
                if (shower != null && shower.text != null) return shower.text;
            }
            catch (Exception) { }
            try
            {
                if (menu == null) return null;
                var all = menu.GetComponentsInChildren<TextMeshPro>(true);
                if (all == null) return null;
                TextMeshPro first = null;
                foreach (var t in all)
                {
                    if (t == null) continue;
                    if (first == null) first = t;
                    string n = t.gameObject.name ?? "";
                    if (n.IndexOf("version", StringComparison.OrdinalIgnoreCase) >= 0) return t;
                }
                return first;
            }
            catch (Exception) { return null; }
        }

        internal static void Create(MainMenuManager menu)
        {
            var template = FindTemplate(menu);
            if (template == null)
            {
                PocketRolesPlugin.Logger.LogWarning("Credits: no TextMeshPro found in the main menu, credit line skipped");
                return;
            }
            var go = UnityEngine.Object.Instantiate(template.gameObject, template.transform.parent);
            go.name = "PocketRolesCredits";
            // strip components that would overwrite the text or move it
            foreach (var c in go.GetComponents<Component>())
            {
                try
                {
                    if (c == null) continue;
                    if (c.TryCast<TextTranslatorTMP>() != null || c.TryCast<VersionShower>() != null || c.TryCast<AspectPosition>() != null)
                        UnityEngine.Object.DestroyImmediate(c);
                }
                catch (Exception) { }
            }
            var tmp = go.GetComponent<TextMeshPro>();
            if (tmp == null)
            {
                UnityEngine.Object.Destroy(go);
                return;
            }
            _text = BuildText();
            tmp.alignment = TextAlignmentOptions.BottomRight;
            tmp.enableWordWrapping = false;
            tmp.enableAutoSizing = false;
            tmp.overflowMode = TextOverflowModes.Overflow;
            tmp.richText = true;
            tmp.SetText(_text);
            try
            {
                var rt = tmp.rectTransform;
                if (rt != null)
                {
                    rt.pivot = new Vector2(1f, 0f);
                    rt.sizeDelta = new Vector2(6f, 0.6f);
                }
            }
            catch (Exception) { }
            go.transform.localScale = template.transform.localScale;
            Label = tmp;
            Root = go.transform;
            ReassertFrames = 60;
            Reposition();
            if (Options.ShowCredits && Url.Length > 0) MakeClickable(go, tmp);
        }

        /// <summary>Bottom-right corner of the main camera, at the template's depth.</summary>
        internal static void Reposition()
        {
            try
            {
                if (Root == null || Label == null) return;
                var cam = Camera.main;
                if (cam == null) return;
                float z = Root.position.z;
                Vector3 corner = cam.ViewportToWorldPoint(new Vector3(1f, 0f, Mathf.Abs(z - cam.transform.position.z)));
                Root.position = new Vector3(corner.x - MarginX, corner.y + MarginY, z);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Credits.Reposition: {e}");
            }
        }

        /// <summary>A BoxCollider2D over the rendered text plus a bare PassiveButton; on failure the text stays as is.</summary>
        internal static void MakeClickable(GameObject go, TextMeshPro tmp)
        {
            try
            {
                tmp.ForceMeshUpdate(false, false);
                var box = go.AddComponent<BoxCollider2D>();
                box.isTrigger = true;
                _urlBox = box;
                UpdateUrlBounds(tmp);
                var button = go.AddComponent<PassiveButton>();
                button.Colliders = new Il2CppReferenceArray<Collider2D>(new Collider2D[] { box });
                button.OnMouseOver = new UnityEvent();
                button.OnMouseOut = new UnityEvent();
                button.OnClick = new Button.ButtonClickedEvent();
                button.OnClick.AddListener((Action)OpenUrl);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogWarning($"Credits: click handler not attached ({e.Message})");
            }
        }

        // Bounds use only URL glyphs, never the warning lines. Recalculate after every text change.
        internal static void UpdateUrlBounds(TextMeshPro tmp)
        {
            if (_urlBox == null) return;
            _urlBox.enabled = false;
            string url = Url;
            int start = _text == null ? -1 : _text.IndexOf(url, StringComparison.Ordinal);
            if (url.Length == 0 || start < 0 || MenuPanel.Visible || !Options.ShowCredits) return;
            tmp.ForceMeshUpdate(false, false);
            float left = float.MaxValue, right = float.MinValue, bottom = float.MaxValue, top = float.MinValue;
            var info = tmp.textInfo;
            for (int i = 0; i < info.characterCount; i++)
            {
                var ch = info.characterInfo[i];
                if (!ch.isVisible || ch.index < start || ch.index >= start + url.Length) continue;
                left = Mathf.Min(left, ch.bottomLeft.x); right = Mathf.Max(right, ch.topRight.x);
                bottom = Mathf.Min(bottom, ch.bottomLeft.y); top = Mathf.Max(top, ch.topRight.y);
            }
            if (left >= right || bottom >= top) return;
            _urlBox.size = new Vector2(right - left, top - bottom);
            _urlBox.offset = new Vector2((left + right) / 2f, (bottom + top) / 2f);
            _urlBox.enabled = true;
        }

        internal static void OpenUrl()
        {
            try
            {
                string url = Url;
                if (url.Length == 0) return;
                PocketRolesPlugin.Logger.LogInfo($"Credits: opening {url}");
                Application.OpenURL(url);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"Credits.OpenUrl: {e}");
            }
        }

        internal static void LateTick()
        {
            if (Label == null) return;
            // the main-menu info panel (MenuPanel) replaces this line while it is visible
            if (Root != null)
            {
                bool show = MenuStatusCore.ShowLine(MenuPanel.Visible, Core.Game.VersionMismatch, Net.UpdateFloor.Blocking, Net.SelfScan.Refusing);
                if (Root.gameObject.activeSelf != show) Root.gameObject.SetActive(show);
                if (!show) return;
            }
            string text = BuildText();
            if (text != _text || (ReassertFrames > 0 && Label.text != text))
            {
                _text = text;
                Label.SetText(text);
                UpdateUrlBounds(Label);
            }
            if (ReassertFrames > 0) ReassertFrames--;
            Reposition();
        }
    }

    [HarmonyPatch(typeof(MainMenuManager), nameof(MainMenuManager.Start))]
    internal static class UI_CreditsMainMenuStartPatch
    {
        private static void Postfix(MainMenuManager __instance)
        {
            try
            {
                Credits.Label = null;
                Credits.Root = null;
                Credits._urlBox = null;
                // The version and local warnings remain visible even when optional credits are disabled.
                Credits.Create(__instance);
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"UI_CreditsMainMenuStartPatch: {e}");
                Credits.Label = null;
                Credits.Root = null;
            }
        }
    }

    /// <summary>Keeps the line in the corner across resolution changes and re-asserts the text for the first frames.</summary>
    [HarmonyPatch(typeof(MainMenuManager), nameof(MainMenuManager.LateUpdate))]
    internal static class UI_CreditsMainMenuLateUpdatePatch
    {
        private static void Postfix()
        {
            try
            {
                Credits.LateTick();
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"UI_CreditsMainMenuLateUpdatePatch: {e}");
                Credits.Label = null;
                Credits.Root = null;
            }
        }
    }
}

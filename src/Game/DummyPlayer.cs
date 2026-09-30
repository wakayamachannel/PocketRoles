using System;
using System.Collections.Generic;
using InnerNet;
using PocketRoles.Core;
using UnityEngine;

namespace PocketRoles.Game
{
    /// <summary>
    /// 試験用の「ダミー」= 本物の人が入っていない参加者（2026-10-01、持ち主の要望「一人で役職の検査をしたい」）。
    ///
    /// なぜ作れるのか:
    ///   Among Us 本体そのものに、練習モード用のダミーの仕組みが最初から入っています
    ///   （<c>GameData.AddDummy</c> / <c>PlayerControl.isDummy</c> / <c>DummyBehaviour</c>）。
    ///   新しい通信を発明しているわけではなく、本体が持っている物をホストから呼んでいるだけです。
    ///   2026.9.29（64bit）の interop で、使うメソッドの名前と引数の形をすべて実物で確認しました。
    ///
    /// なぜオンラインでは絶対に出さないのか（ここが一番大事です）:
    ///   1. **切られます。** 未登録の部屋では、相手を絞った送信をしただけでホストが「Hacking」で切断される
    ///      ことが実測で分かっています（src\Net\Rpc.cs の記録）。ダミーの生成は、本来クライアントが自分の分を
    ///      1 つ出すだけの物を、ホストがいくつも出す行為です。同じ扱いを受けてもおかしくありません。
    ///   2. **人数の水増しに見えます。** 登録済みの部屋は公開リストに出ないのでコードを配って人に来てもらいます。
    ///      来た人が「10 人いると思ったら半分が偽物だった」と感じたら、それは信用の問題になります。
    ///   だから <see cref="NetworkModes.OnlineGame"/> では、設定に関係なく必ず断ります。ここは設定で外せません。
    ///
    /// ローカル（LAN）とフリープレイなら、公式サーバーを一切使いません。PocketRoles はオンライン以外でも動くので
    /// （<c>Core.Game.IsHostActive</c> はオンラインの時だけ登録を要求します）、一人でロビーを立てて役職を配り、
    /// 会議まで回せます。規約もアンチチートも切断も、まったく関係ありません。
    ///
    /// 今できること・できないこと:
    ///   できる  … ロビーに立っているだけのダミーを出す・消す。人数合わせ。役職を配る相手になる。
    ///   まだ無い … 歩く／タスクをする／キルする／会議で喋る／投票する。
    ///              歩かせると 1 体ぶんの位置情報がホストから毎秒出ます。TECH-NOTES §通信量の決まり
    ///              （0.1 秒に 1 パケットまで）に触れるので、<see cref="CustomNetworkTransform"/> を止めた
    ///              「立っているだけ」から始めます。動かすのは通信量を測ってからです。
    /// </summary>
    public static class DummyPlayer
    {
        /// <summary>
        /// 本体の会議画面（投票の並び）と結果の画面は 15 人までしか想定していません。番号自体はもっと取れますが、
        /// それを超えると表示が崩れます。実際の人＋ダミーの合計でこの数です。
        /// </summary>
        internal const int MaxTotal = 15;

        /// <summary>出したダミーの PlayerId。<see cref="RemoveAll"/> で消すために覚えておきます。</summary>
        private static readonly List<byte> _ids = new List<byte>();

        internal static int Count => _ids.Count;

        /// <summary>今この部屋にいる人数（ダミーを含む）。</summary>
        private static int TotalPlayers()
        {
            try
            {
                var all = GameData.Instance?.AllPlayers;
                return all == null ? 0 : all.Count;
            }
            catch (Exception) { return 0; }
        }

        /// <summary>
        /// ダミーを 1 体出せる状態か。出せない時は、その理由（3 言語）を <paramref name="why"/> に入れて false。
        /// **断る順番は、危ない物から先**です。オンラインの判定を一番上に置いています。
        /// </summary>
        internal static bool CanAdd(out string why)
        {
            why = null;
            var client = AmongUsClient.Instance;

            if (client == null || !client.AmHost)
            {
                why = Lang.T("cmd.dummy.hostonly",
                    "部屋を作った人（ホスト）だけが使えます。",
                    "Only the host of the lobby can use this.",
                    "只有创建房间的人（房主）才能使用。");
                return false;
            }

            // ---- ここは設定で外せません。理由はこのクラスの説明のとおりです。
            if (client.NetworkMode == NetworkModes.OnlineGame)
            {
                why = Lang.T("cmd.dummy.online",
                    "オンラインの部屋では使えません。ダミーは試験用です。ローカル（LAN）かフリープレイで使ってください。",
                    "Not available in an online lobby. Dummies are for testing: use a local (LAN) game or Freeplay.",
                    "在线房间中无法使用。假人是用于测试的，请在本地（LAN）或自由模式中使用。");
                return false;
            }

            if (client.GameState != InnerNetClient.GameStates.Joined)
            {
                why = Lang.T("cmd.dummy.lobbyonly",
                    "ロビーでのみ使えます。",
                    "Only available in the lobby.",
                    "仅在大厅中可用。");
                return false;
            }

            if (TotalPlayers() >= MaxTotal)
            {
                why = Lang.TF("cmd.dummy.full",
                    "これ以上は増やせません（本体の画面が {0} 人までのため）。",
                    "No more can be added (the vanilla screens only fit {0} players).",
                    MaxTotal);
                return false;
            }

            return true;
        }

        /// <summary>
        /// ダミーを 1 体出します。うまくいったら true と、画面に出す文を <paramref name="message"/> に。
        /// 手順は本体の練習モードと同じで、<c>AddDummy</c> が返した記録と本体の 2 つを spawn します
        /// （この順番を守らないと、ほかの画面から見えない参加者になります）。
        /// </summary>
        internal static bool TryAdd(out string message)
        {
            if (!CanAdd(out message)) return false;

            try
            {
                var client = AmongUsClient.Instance;
                var pc = UnityEngine.Object.Instantiate(client.PlayerPrefab);
                pc.PlayerId = (byte)GameData.Instance.GetAvailableId();

                var data = GameData.Instance.AddDummy(pc);
                client.Spawn(data, -2, SpawnFlags.None);              // 記録の方が先
                client.Spawn(pc, -2, SpawnFlags.None);                // 次に本体

                pc.isDummy = true;
                pc.notRealPlayer = true;                              // 本体が「人ではない」として扱う印

                string name = NameFor(_ids.Count + 1);
                pc.SetName(name);
                pc.SetColor(NextColor());

                // 立っているだけ。位置の同期を止めて、ホストから出る通信を増やさないようにします。
                if (pc.NetTransform != null) pc.NetTransform.enabled = false;

                _ids.Add(pc.PlayerId);
                PocketRolesPlugin.Logger.LogInfo(
                    $"DummyPlayer: added #{pc.PlayerId} \"{name}\" (dummies={_ids.Count}, total={TotalPlayers()}, mode={client.NetworkMode})");

                message = Lang.TF("cmd.dummy.added",
                    "ダミーを 1 体出しました（{0}）。今のダミー: {1} 体 / 部屋の人数: {2} 人。/dummy clear で全部消します。",
                    "Added one dummy ({0}). Dummies: {1}, players in the lobby: {2}. /dummy clear removes them all.",
                    name, _ids.Count, TotalPlayers());
                return true;
            }
            catch (Exception ex)
            {
                PocketRolesPlugin.Logger.LogError($"DummyPlayer.TryAdd: {ex}");
                message = Lang.T("cmd.dummy.failed",
                    "ダミーを出せませんでした。ログを見てください。",
                    "Could not add the dummy. Check the log.",
                    "无法添加假人。请查看日志。");
                return false;
            }
        }

        /// <summary>出したダミーを全部消します。戻り値は消した数。</summary>
        internal static int RemoveAll()
        {
            int n = 0;
            foreach (var id in _ids.ToArray())
            {
                try
                {
                    var info = GameData.Instance?.GetPlayerById(id);
                    var pc = info != null ? info.Object : null;
                    if (pc != null) pc.Despawn();
                    GameData.Instance?.RemovePlayer(id);
                    n++;
                }
                catch (Exception ex) { PocketRolesPlugin.Logger.LogError($"DummyPlayer.RemoveAll #{id}: {ex}"); }
            }
            _ids.Clear();
            if (n > 0) PocketRolesPlugin.Logger.LogInfo($"DummyPlayer: removed {n} dummy player(s)");
            return n;
        }

        /// <summary>部屋を出た・試合が終わった時に、覚えている番号だけ捨てます（本体が消した後なので despawn はしません）。</summary>
        internal static void Forget()
        {
            if (_ids.Count > 0) PocketRolesPlugin.Logger.LogInfo($"DummyPlayer: forgetting {_ids.Count} dummy id(s)");
            _ids.Clear();
        }

        /// <summary>
        /// 名前。**一目でダミーと分かる名前にします。**人と間違えられる名前は付けません
        /// （オンラインでは出しませんが、動画や配信に映った時に誤解されないため）。
        /// </summary>
        private static string NameFor(int n) => "[TEST] " + n.ToString(System.Globalization.CultureInfo.InvariantCulture);

        /// <summary>まだ誰も使っていない色。全部埋まっていたら 0 番。</summary>
        private static int NextColor()
        {
            try
            {
                var used = new HashSet<int>();
                var all = GameData.Instance?.AllPlayers;
                if (all != null)
                    for (int i = 0; i < all.Count; i++)
                    {
                        var p = all[i];
                        if (p != null) used.Add(p.DefaultOutfit != null ? p.DefaultOutfit.ColorId : -1);
                    }
                int max = Palette.PlayerColors != null ? Palette.PlayerColors.Length : 12;
                for (int c = 0; c < max; c++) if (!used.Contains(c)) return c;
            }
            catch (Exception) { }
            return 0;
        }
    }
}

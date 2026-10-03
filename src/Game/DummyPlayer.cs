using System;
using System.Collections.Generic;
using Il2CppInterop.Runtime.InteropTypes.Arrays;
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
    ///   だから、本体の通信の形（<c>AmongUsClient.NetworkMode</c>）が <see cref="NetworkModes.LocalGame"/> か
    ///   <see cref="NetworkModes.FreePlay"/> の時**だけ**許し、ほかは全部断ります（<see cref="IsOfflineMode"/>）。
    ///   2026-10-02 に「オンラインなら断る」から「ローカルかプラクティスなら許す」の形に変えました。本体に新しい形が増えた日に、
    ///   知らない形を黙って通さないためです（断る側に倒れます）。読めない時も断ります。ここは設定で外せません。
    ///
    /// ローカル（LAN）とプラクティスなら、公式サーバーを一切使いません。PocketRoles はオンライン以外でも動くので
    /// （<c>Core.Game.IsHostActive</c> はオンラインの時だけ登録を要求します）、一人でロビーを立てて役職を配り、
    /// 会議まで回せます。規約もアンチチートも切断も、まったく関係ありません。
    ///
    /// 今できること・できないこと:
    ///   できる  … ロビーに立っているだけのダミーを出す・消す。人数合わせ。役職を配る相手になる。
    ///              会議で投票する（本体の練習モードと同じ <c>DummyBehaviour</c> が投票します）。
    ///   まだ無い … 歩く／タスクをする／キルする／会議で喋る。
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

        /// <summary>
        /// 試験用のダミーかどうか（<see cref="RemoveAll"/> のために覚えている番号か、本体の <c>isDummy</c>）。
        /// 2026-10-02: **ダミーには、相手を絞った送信（役職の説明・残り時間などの個別の知らせ）をしません。**
        /// ダミーの持ち主の番号は -2（船や会議の画面と同じ「ホストが持つ物」の番号）で、そこへ宛てた通信は届く相手がいないうえ、
        /// 死んだホストを「一時的に生き返らせる」処理まで走っていました（10/1 の実機の記録で to=-2 が 6 回）。
        /// 送る側（<c>Chat.To</c>・<c>Chat.SendRoleInfoToAll</c>）がここを見て飛ばし、<c>Rpc</c> も -2 宛ての通信を出しません
        /// （<c>Rpc.NoSuchClient</c>）。本物の参加者の分は今までどおりです（ダミーの分の待ち時間が無くなるので、むしろ早く届きます）。
        /// </summary>
        internal static bool IsDummy(PlayerControl pc)
        {
            if (pc == null) return false;
            try { if (pc.isDummy) return true; } catch (Exception) { }
            return _ids.Contains(pc.PlayerId);
        }

        internal static bool IsDummy(byte playerId)
        {
            if (_ids.Contains(playerId)) return true;
            try { return IsDummy(Core.Game.Player(playerId)); }
            catch (Exception) { return false; }
        }

        /// <summary>
        /// **この MOD が出した**ダミーか（<see cref="IsDummy(PlayerControl)"/> より狭い）。覚えている番号か、本体の印 <c>isDummy</c> と
        /// [TEST] の名前の両方がそろった時だけ true。判定そのものは <see cref="DummyPlayerCore.IsOurs"/>（ゲームの物を使わない。試験あり）。
        /// 2026-10-03: 本体の練習モード（プラクティス）のダミーにも <c>isDummy</c> が立っているので、投票のパッチ
        /// （<see cref="DummyPlayer_VotePatch"/>）はこちらで見分けます。本体のダミーは本体のまま（<c>DummyBehaviour.Update</c> が投票）です。
        /// </summary>
        internal static bool IsOurs(PlayerControl pc)
        {
            if (pc == null) return false;
            bool marked = false;
            try { marked = pc.isDummy; } catch (Exception) { }
            string name = null;
            try { name = pc.Data != null ? pc.Data.PlayerName : null; } catch (Exception) { }
            return DummyPlayerCore.IsOurs(_ids.Contains(pc.PlayerId), marked, name);
        }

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
        /// ダミーを出してよい通信の形か: 本体の <c>AmongUsClient.NetworkMode</c> が <see cref="NetworkModes.LocalGame"/>（ローカル / LAN）か
        /// <see cref="NetworkModes.FreePlay"/>（プラクティス）の時だけ true。**許す形を数えます。断る形は数えません**
        /// （<see cref="NetworkModes.OnlineGame"/> はもちろん、本体に新しい形が増えても、ここを直すまでは断ります）。
        /// 読めない（例外）時も false。2026.9.29 の interop の NetworkModes は LocalGame=0 / OnlineGame=1 / FreePlay=2 の 3 つです。
        /// </summary>
        internal static bool IsOfflineMode(AmongUsClient client)
        {
            if (client == null) return false;
            try
            {
                var mode = client.NetworkMode;
                return mode == NetworkModes.LocalGame || mode == NetworkModes.FreePlay;
            }
            catch (Exception) { return false; }
        }

        /// <summary>
        /// ダミーを 1 体出せる状態か。出せない時は、その理由（3 言語）を <paramref name="why"/> に入れて false。
        /// **断る順番は、危ない物から先**です。通信の形の判定を一番上（ホストかどうかの次）に置いています。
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
            // 2026-10-02: 「OnlineGame なら断る」ではなく「LocalGame か FreePlay なら許す」（IsOfflineMode）。それ以外は全部断ります。
            if (!IsOfflineMode(client))
            {
                string modeText;
                try { modeText = client.NetworkMode.ToString(); } catch (Exception) { modeText = "?"; }
                PocketRolesPlugin.Logger.LogInfo($"DummyPlayer: refused, not a local/practice game (mode={modeText})");
                why = Lang.T("cmd.dummy.online",
                    "オンラインの部屋では使えません。ダミーは試験用です。ローカル（LAN）かプラクティスで使ってください。",
                    "Not available in an online lobby. Dummies are for testing: use a local (LAN) game or Practice.",
                    "在线房间中无法使用。假人是用于测试的，请在本地（LAN）或练习模式中使用。");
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
                int color = NextColor();
                pc.SetName(name);
                pc.SetColor(color);

                // 2026-10-01: **服装の 5 つ（帽子・ペット・スキン・バイザー・ネームプレート）は必ず埋めること。**
                // 埋めないと記録が "missing" のまま「揃っていない」（NetworkedPlayerInfo.IsIncomplete）になり、
                // 本体（PlayerControl.ClientInitialize）が 30 秒待ったあと、**ホスト自身を部屋ごと切断します**
                // （"Timeout while waiting for other player data"）。
                // 実機で起きました: 13:04:45.66 に 1 体出して 13:05:15.62 に切断（ちょうど 30 秒）。送った記録の中身は
                // 5 つとも "missing" でした。本物の参加者は入った直後に自分で送ってくる物なので、ダミーの分はホストが入れます。
                // 手本: Reactor の Debugger（GameTab.SpawnDummy）と ExtremeRoles（GameSystem.SpawnDummyPlayer）。
                // 最初に ExtremeRoles を写した時、ここを写し漏らしました。**手本は最後の行まで写すこと。**
                // 中身は「何も着けていない」にします（一目でダミーと分かるように。有料の物も着せません）。
                bool incompleteBefore = data.IsIncomplete;
                pc.SetHat(HatData.EmptyId, color);
                pc.SetPet(PetData.EmptyId, color);
                pc.SetSkin(SkinData.EmptyId, color);
                pc.SetVisor(VisorData.EmptyId, color);
                pc.SetNamePlate(NamePlateData.EmptyId);
                pc.SetLevel(0);
                data.RpcSetTasks(new Il2CppStructArray<byte>(0));     // 手本どおり。空のタスク一覧

                // それでも「揃っていない」なら、30 秒後に部屋ごと切れるのが確定しています。出さなかったことにします。
                if (data.IsIncomplete)
                {
                    byte bad = pc.PlayerId;
                    PocketRolesPlugin.Logger.LogError(
                        $"DummyPlayer: #{bad} is still incomplete after setting the outfit; removed it so the lobby is not dropped 30 s later");
                    try { pc.Despawn(); } catch (Exception) { }
                    try { GameData.Instance.RemovePlayer(bad); } catch (Exception) { }
                    message = Lang.T("cmd.dummy.incomplete",
                        "ダミーを出せませんでした（このままだと 30 秒後に部屋ごと切断されるため、取り消しました）。ログを送ってください。",
                        "Could not add the dummy (it would have dropped the whole lobby 30 seconds later, so it was removed). Please send the log.",
                        "无法添加假人（如果保留，30 秒后整个房间都会断开，所以已撤销）。请发送日志。");
                    return false;
                }

                // 本体の練習モードのダミーと同じ動き: 会議で投票します（歩く・タスク・キル・発言はしません）。
                var behaviour = pc.GetComponent<DummyBehaviour>();
                if (behaviour != null) behaviour.enabled = true;

                // 立っているだけ。位置の同期を止めて、ホストから出る通信を増やさないようにします。
                if (pc.NetTransform != null) pc.NetTransform.enabled = false;

                _ids.Add(pc.PlayerId);
                PocketRolesPlugin.Logger.LogInfo(
                    $"DummyPlayer: added #{pc.PlayerId} \"{name}\" (dummies={_ids.Count}, total={TotalPlayers()}, mode={client.NetworkMode}, incomplete {incompleteBefore} -> {data.IsIncomplete})");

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

        /// <summary>
        /// /dummy clear を今使えるか。使えない時は、その理由（3 言語）を <paramref name="why"/> に入れて false。
        /// 2026-10-02: **ロビーの時だけ**です。出す方は <see cref="CanAdd"/> でロビーに絞っているのに、消す方が試合の段階を見ていませんでした。
        /// 試合中・会議中に消すと、役職を配った相手・会議の投票の並び・死体の記録から人が消えて本体の画面が崩れます。
        /// 判断は CanAdd と同じく、ここ 1 か所に置きます（Commands は結果を返すだけ）。
        /// </summary>
        internal static bool CanClear(out string why)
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

            // 本体の段階（Joined = ロビー）と、MOD 自身の「試合中」「終わりの画面」の印の両方を見ます（/mod の切り替えを断る時と同じ印）。
            if (client.GameState != InnerNetClient.GameStates.Joined || Core.Game.InProgress || Core.Game.Ending)
            {
                why = Lang.T("cmd.dummy.clear.ingame",
                    "試合中・会議中はダミーを消せません。試合が終わってロビーに戻ってから /dummy clear を打ってください。",
                    "Dummies cannot be removed during a game or a meeting. Use /dummy clear back in the lobby.",
                    "游戏进行中或会议中无法删除假人。请在游戏结束回到大厅后再使用 /dummy clear。");
                return false;
            }

            return true;
        }

        /// <summary>
        /// 出したダミーを全部消します。戻り値は消した数。ロビーかどうかは見ません（<see cref="CanClear"/> が見ます）。
        /// 2026-10-02: 覚えている番号（<see cref="_ids"/>）のほかに、**部屋の中にいる、この MOD が出した印の付いたダミー**
        /// （本体の <c>isDummy</c> が立っていて、名前が <see cref="NamePrefix"/> で始まる）も消します。試合が終わると
        /// <see cref="Forget"/> で番号を忘れるので、本体が試合のあともダミーを残していた場合、番号だけでは 1 体も消せず
        /// 「消すダミーはいません。」になっていました（残るかどうかは実機で未確認。残らなければ、この探し方は何も見つけません）。
        /// 本物の参加者に <c>isDummy</c> が立つことはなく、名前も [TEST] で始まらないので、次の部屋で人を消す心配はありません
        /// （本体のプラクティスのダミーは [TEST] の名前ではないので、消しません）。
        /// </summary>
        internal static int RemoveAll()
        {
            int remembered = _ids.Count;
            var ids = new List<byte>(_ids);
            try
            {
                var all = GameData.Instance?.AllPlayers;
                if (all != null)
                    for (int i = 0; i < all.Count; i++)
                    {
                        var p = all[i];
                        if (p == null || ids.Contains(p.PlayerId)) continue;
                        bool marked = false;
                        try { var pc = p.Object; marked = pc != null && pc.isDummy; } catch (Exception) { }
                        if (!marked) continue;
                        string name = null;
                        try { name = p.PlayerName; } catch (Exception) { }
                        if (!DummyPlayerCore.IsOurs(false, marked, name)) continue;   // 本体の印 ＋ [TEST] の名前（IsOurs と同じ 1 つの決まり）
                        ids.Add(p.PlayerId);
                    }
            }
            catch (Exception ex) { PocketRolesPlugin.Logger.LogError($"DummyPlayer.RemoveAll (scan): {ex}"); }

            int n = 0;
            foreach (var id in ids)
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
            if (n > 0) PocketRolesPlugin.Logger.LogInfo($"DummyPlayer: removed {n} dummy player(s) (remembered {remembered}, found by the isDummy mark {ids.Count - remembered})");
            return n;
        }

        /// <summary>
        /// 部屋を出た・試合が終わった時に、覚えている番号だけ捨てます（despawn はしません。部屋を出た時は本体が消した後です。
        /// 試合の終わりに本体がダミーを残していても、<see cref="RemoveAll"/> が印で見つけて消せます）。
        /// </summary>
        internal static void Forget()
        {
            if (_ids.Count > 0) PocketRolesPlugin.Logger.LogInfo($"DummyPlayer: forgetting {_ids.Count} dummy id(s)");
            _ids.Clear();
        }

        /// <summary>
        /// 名前。**一目でダミーと分かる名前にします。**人と間違えられる名前は付けません
        /// （オンラインでは出しませんが、動画や配信に映った時に誤解されないため）。
        /// </summary>
        private const string NamePrefix = DummyPlayerCore.NamePrefix;   // "[TEST] "（判定と同じ 1 か所に置く）

        private static string NameFor(int n) => NamePrefix + n.ToString(System.Globalization.CultureInfo.InvariantCulture);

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

        // ------------------------------------------------------------------ 投票のしかた（/dummy vote、2026-10-01）

        /// <summary>
        /// ダミーの投票のしかた。持ち主「（投票が）バラバラすぎないか」→「ダミーの投票を選べる」（2026-10-01）。
        ///   Host   … ホストが入れた人に、全員が続いて入れる（ホストがスキップならスキップ）。追放の動きを思いどおりに試せます。
        ///            ホストが死んでいる（投票できない）時は、スキップします
        ///   Skip   … 全員スキップ
        ///   Random … 本体の練習モードのまま（DummyBehaviour.DoVote が、決まった時間のあとで、だれかに入れます）
        /// 既定は Host。ゲームを開き直すと Host に戻ります（試験用なので、設定ファイルには書きません）。
        /// </summary>
        internal enum VoteMode { Host, Skip, Random }

        internal static VoteMode Vote = VoteMode.Host;

        /// <summary>
        /// 1 体ずつ間を空けて入れます（全員が同じフレームに入れると、会議の画面の音と表示が一度に重なり、何が起きたか見えないため。
        /// ローカルの部屋なので公式サーバーの通信量の決まりには当たりませんが、TECH-NOTES の 0.1 秒の間隔より広く取ります）。
        /// </summary>
        private const float VoteGapMin = 0.25f, VoteGapMax = 0.6f;

        /// <summary>この会議で、そのダミーが入れる時刻（Time.time）。会議が無い時に空にします。</summary>
        private static readonly Dictionary<byte, float> _voteAt = new Dictionary<byte, float>();
        private static float _lastVoteAt;
        private static readonly System.Random _rng = new System.Random();

        /// <summary>
        /// DummyBehaviour.Update の代わり（Random 以外の時）。毎フレーム、ダミー 1 体ぶん呼ばれます。
        /// 入れるのは本体の練習モードと同じ <c>MeetingHud.CmdCastVote</c>（ホストの上ではそのまま CastVote になります）。
        /// </summary>
        internal static void TickVote(DummyBehaviour b)
        {
            var hud = MeetingHud.Instance;
            if (hud == null) { if (_voteAt.Count > 0) _voteAt.Clear(); return; }
            var pc = b.myPlayer;
            if (pc == null || pc.Data == null || pc.Data.IsDead || pc.Data.Disconnected) return;
            if (hud.state != MeetingHud.MeetingStates.NotVoted && hud.state != MeetingHud.MeetingStates.Voted) return;   // 話し合いの間と結果の後は入れられない
            byte id = pc.PlayerId;
            if (hud.DidVote(id)) return;

            byte target;
            if (Vote == VoteMode.Skip) target = PlayerVoteArea.SkippedVote;
            else
            {
                var lp = PlayerControl.LocalPlayer;
                if (lp == null || lp.Data == null) return;
                if (lp.Data.IsDead) target = PlayerVoteArea.SkippedVote;   // ホストは投票できない: 待ち続けないでスキップ
                else
                {
                    if (!hud.DidVote(lp.PlayerId)) return;                 // ホストが入れるまで待つ
                    if (!TryHostVote(hud, lp.PlayerId, out target)) return;
                }
            }

            float now = Time.time;
            if (!_voteAt.TryGetValue(id, out float at))
            {
                at = Math.Max(now, _lastVoteAt) + VoteGapMin + (float)_rng.NextDouble() * (VoteGapMax - VoteGapMin);
                _lastVoteAt = at;
                _voteAt[id] = at;
                return;
            }
            if (now < at) return;
            _voteAt[id] = float.MaxValue;   // 1 回だけ（DidVote が立つ前のフレームでもう一度入れないように）
            hud.CmdCastVote(id, target);
        }

        /// <summary>ホストが入れた先（人の PlayerId か、スキップ）。まだ読めない時は false。</summary>
        private static bool TryHostVote(MeetingHud hud, byte host, out byte target)
        {
            target = PlayerVoteArea.SkippedVote;
            var areas = hud.playerStates;
            if (areas == null) return false;
            foreach (var ps in areas)
            {
                if (ps == null || ps.PlayerId != host || !ps.DidVote) continue;
                byte v = ps.VotedForId;
                if (v == PlayerVoteArea.HasNotVoted || v == PlayerVoteArea.MissedVote || v == PlayerVoteArea.DeadVote) return false;
                target = v;
                return true;
            }
            return false;
        }

        /// <summary>画面に出す名前（3 言語）。</summary>
        internal static string VoteModeName(VoteMode m)
        {
            switch (m)
            {
                case VoteMode.Skip: return Lang.T("cmd.dummy.vote.skip", "全員スキップ", "everyone skips", "全部跳过");
                case VoteMode.Random: return Lang.T("cmd.dummy.vote.random", "ばらばら（本体のプラクティスと同じ）", "random (like the game's Practice dummies)", "随机（与原版练习模式相同）");
                default: return Lang.T("cmd.dummy.vote.host", "ホストと同じ人に入れる", "vote the same as the host", "跟随房主投票");
            }
        }
    }

    /// <summary>
    /// ダミーの投票を <see cref="DummyPlayer.Vote"/> どおりにします。Random の時は本体のまま。
    /// DummyBehaviour は練習モードのダミーにだけ付いて有効になる部品です（人のプレイヤーでは無効のまま、Update は呼ばれません）。
    /// 本体の Update は投票しかしないので、止めても立っているだけのダミーには影響しません。引数の無いメソッドなので、
    /// 64bit の検査（tools\PatchAbiCheck）にも当たりません。
    /// 2026-10-03: **この MOD が出したダミー（<see cref="DummyPlayer.IsOurs"/>）にだけ効かせます。** 本体の練習モード（プラクティス）の
    /// ダミーにも同じ DummyBehaviour が付いているので、見分けないと /dummy を使っていない人の練習でも、本体のダミーがホストの投票を
    /// まねる（ホストが入れないと入れない）ようになっていました。本体のダミーは本体のまま（Update を通します）。
    /// </summary>
    [HarmonyLib.HarmonyPatch(typeof(DummyBehaviour), nameof(DummyBehaviour.Update))]
    internal static class DummyPlayer_VotePatch
    {
        private static bool Prefix(DummyBehaviour __instance)
        {
            try
            {
                if (DummyPlayer.Vote == DummyPlayer.VoteMode.Random || __instance == null) return true;
                if (!DummyPlayer.IsOurs(__instance.myPlayer)) return true;   // 本体の練習モードのダミー: 本体のまま
                DummyPlayer.TickVote(__instance);
                return false;
            }
            catch (Exception e)
            {
                PocketRolesPlugin.Logger.LogError($"DummyPlayer_VotePatch: {e}");
                return true;
            }
        }
    }
}

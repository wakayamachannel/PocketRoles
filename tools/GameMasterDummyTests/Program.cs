// ゲームマスターのホストに役が付かない事（2026-10-03 の直し）と、ダミーの「この MOD が出した物か」の判定の試験。ゲームは要りません。
//   dotnet run --project tools\GameMasterDummyTests            … リポジトリのフォルダで（PocketRoles.csproj を上にたどって探します）
//   dotnet run --project tools\GameMasterDummyTests -- <repo>  … 別のフォルダ（写し）の src\Game を見る時
//
// 見ていること:
//   A. DummyPlayerCore.IsOurs（ゲームの物を使わない判定。src\Game\DummyPlayerCore.cs をそのまま取り込む）
//   B. ソースの文字の検査: 役を配る道の全部がゲームマスターのホストを外しているか、投票のパッチが IsOurs を見ているか。
//      RoleAssignment.cs・TestMode.cs・Lovers.cs などは PlayerControl と Game の状態に依るので、ゲーム無しでは動かせません。
//      その代わり、判定の 1 行が消えていない事・順番（プールに入れる前に外す）を文字で見ます。
//      2026-10-03 11:27 の実機の記録で、ゲームマスターのホストにジャッカルフレンズが付いた（GameMaster.cs の印が
//      Game.Reset() で消えていた）ので、印の 1 か所に頼らず、配る道のそれぞれが自分で外す形にしています。
//
//   B の読み方（2026-10-03 午後、崩す係の指摘 1 で直した）:
//      最初の版は「決まった文字があるか」しか見ていなかったので、判定をコメントにした物・continue; だけ抜いた物を通していました
//      （崩す係が 21 通り壊して 7 通り見逃した）。今は、
//        - コメント（// … と /* … */）を消した「コードだけ」の文字で照らす（コメントに変えた行は数えない）
//        - 判定は「if (…) { … continue; }」「if (…) return false;」のように中身まで正規表現で見る（continue; が抜けたら NG）
//        - 同じ守りが 2 か所ある所（Designate）は 2 か所とも数える
//      ようにしました。それでも「文字」の検査です。ゲームの中の動きは実機テスト T1-7 の 10・12 で見ます。
using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using PocketRoles.Game;

internal static class Program
{
    private static int _ok, _ng;
    private static string _repo;

    private static void Check(string name, bool pass, string detail = null)
    {
        if (pass) { _ok++; Console.WriteLine("  ok   " + name); }
        else { _ng++; Console.WriteLine("  NG   " + name + (detail == null ? "" : "  … " + detail)); }
    }

    private static int Main(string[] args)
    {
        Console.OutputEncoding = Encoding.UTF8;

        // ----------------------------------------------------------------- A
        Console.WriteLine("■ A. DummyPlayerCore.IsOurs（この MOD が出したダミーか）");
        Check("名前の頭は \"[TEST] \"", DummyPlayerCore.NamePrefix == "[TEST] ");
        Check("覚えている番号 → true", DummyPlayerCore.IsOurs(true, false, null));
        Check("覚えている番号なら、名前が人の名前でも true", DummyPlayerCore.IsOurs(true, true, "Taro"));
        Check("本体の印 ＋ [TEST] 3 → true（試合のあと番号を忘れた残り）", DummyPlayerCore.IsOurs(false, true, "[TEST] 3"));
        Check("本体の印 ＋ [TEST] 14 → true", DummyPlayerCore.IsOurs(false, true, "[TEST] 14"));
        Check("本体の印だけ（練習モードの本体のダミー）→ false", !DummyPlayerCore.IsOurs(false, true, "Dummy 1"));
        Check("本体の印だけ・名前が null → false", !DummyPlayerCore.IsOurs(false, true, null));
        Check("本体の印だけ・名前が空 → false", !DummyPlayerCore.IsOurs(false, true, ""));
        Check("印なし ＋ [TEST] 1（[TEST] と名乗った本物の人）→ false", !DummyPlayerCore.IsOurs(false, false, "[TEST] 1"));
        Check("印なし・覚えていない → false", !DummyPlayerCore.IsOurs(false, false, "Taro"));
        Check("小文字の [test] 1 は別物（大文字・小文字を区別）→ false", !DummyPlayerCore.IsOurs(false, true, "[test] 1"));
        Check("[TEST] の後に空白が無い → false", !DummyPlayerCore.IsOurs(false, true, "[TEST]1"));
        Check("名前の途中の [TEST] は数えない → false", !DummyPlayerCore.IsOurs(false, true, "x [TEST] 1"));

        // ----------------------------------------------------------------- B
        Console.WriteLine();
        Console.WriteLine("■ B. ソースの文字の検査（役を配る道とゲームマスター・投票のパッチ。コメントを消したコードで照らす）");
        _repo = args.Length > 0 ? Path.GetFullPath(args[0]) : FindRepo();
        if (_repo == null || !Directory.Exists(Path.Combine(_repo, "src", "Game")))
            Check("リポジトリが見つかる（PocketRoles.csproj か <repo>\\src\\Game）", false, _repo ?? Directory.GetCurrentDirectory());
        else
        {
            Console.WriteLine("  (見るフォルダ: " + _repo + ")");

            // 判定の形（正規表現）。空白の数が変わっても同じ意味なら通し、continue; / return false; が抜けたら通さない
            const string GmHostId = @"Core\.Game\.GameMasterActive\s*&&\s*Core\.Game\.IsHost\(id\)";
            const string GmHostPc = @"Core\.Game\.GameMasterActive\s*&&\s*Core\.Game\.IsHost\(pc\.PlayerId\)";

            // ---- RoleAssignment: the pools, the impostor top-up, the two watches of vanilla's own selection
            string ra = Code("src/Game/RoleAssignment.cs");
            string pools = Between(ra, "private static void AssignCustomRoles(", "Lovers.Assign(plainCrew, plainImp, Rand);");
            Check("RoleAssignment.AssignCustomRoles がある", pools != null);
            Check("AssignCustomRoles: 先に Game.Roles の印（/assign・ゲームマスターの印）を見る",
                pools != null && Regex.IsMatch(pools, @"if \(Core\.Game\.Roles\.ContainsKey\(id\)\)\s*continue;"));
            //   ブロックの中にログの文 $"… #{id} {Core.Game.NameOf(id)} …" があるので、波かっこは 1 段だけ入れ子を許す
            var gmBlock = pools == null ? Match.Empty : Regex.Match(pools, @"if \(GameMasterHost\(id\)\)\s*\{(?:[^{}]|\{[^{}]*\})*?\bcontinue;\s*\}");
            Check("AssignCustomRoles: if (GameMasterHost(id)) { … continue; } の形で外す（2026-10-03。continue; が抜けたら NG）", gmBlock.Success);
            Check("AssignCustomRoles: その判定がプールに入れる（plainCrew.Add / plainImp.Add）より前",
                gmBlock.Success && gmBlock.Index < pools.IndexOf("plainCrew.Add(id)", StringComparison.Ordinal)
                && gmBlock.Index < pools.IndexOf("plainImp.Add(id)", StringComparison.Ordinal));
            Check("AssignCustomRoles: 外した時にログを 1 行出す（判定の中）", gmBlock.Success && gmBlock.Value.Contains("LogInfo(") && gmBlock.Value.Contains("kept out of the role pools"));
            Check("RoleAssignment.GameMasterHost = GameMasterActive && IsHost",
                Regex.IsMatch(ra, @"GameMasterHost\(byte id\)\s*=>\s*Core\.Game\.GameMasterActive\s*&&\s*Core\.Game\.IsHost\(id\);"));
            string fill = Between(ra, "internal static void FillImpostors(", "internal static int ExpectedImpostors(");
            Check("FillImpostors: ゲームマスターのホストを候補から外す（if (…) continue;）", fill != null && Regex.IsMatch(fill, @"if \(" + GmHostId + @"\)\s*continue;"));
            string take = Between(ra, "internal static bool TakeImpostorDefault(", "internal static bool WithholdForImpostorFill(");
            Check("TakeImpostorDefault: ゲームマスターのホストをインポスターにしない（if (…) return false;）", take != null && Regex.IsMatch(take, @"if \(" + GmHostPc + @"\)\s*return false;"));
            string withhold = Between(ra, "internal static bool WithholdForImpostorFill(", "private static bool GameMasterHost(");
            Check("WithholdForImpostorFill: ゲームマスターのホストを外す（2 か所）",
                withhold != null && Regex.IsMatch(withhold, @"GameMasterHost\(pc\.PlayerId\)") && Regex.IsMatch(withhold, @"GameMasterHost\(p\.PlayerId\)"));

            // ---- Lovers (the only pair role; drawn before the single-slot roles)
            string lv = Code("src/Game/Lovers.cs");
            string cand = Between(lv, "IsCandidate(byte id, byte first)", "TakeRandom(");
            Check("Lovers.IsCandidate: ゲームマスターのホストを外す（if (…) return false;）",
                cand != null && Regex.IsMatch(cand, @"if \(Game\.GameMasterActive\s*&&\s*Game\.IsHost\(id\)\)\s*return false;"));
            Check("Lovers.Assign: 1 人目も TakeRandom（IsCandidate）で引く", Regex.IsMatch(lv, @"a = TakeRandom\(plainCrew, rand, 255\);"));

            // ---- TestMode (/assign)
            string tm = Code("src/Game/TestMode.cs");
            string forced = Between(tm, "internal static HashSet<byte> ApplyForcedRoles(", "private static bool IsImpostorRole(");
            Check("TestMode.ApplyForcedRoles がある", forced != null);
            var tmBlock = forced == null ? Match.Empty : Regex.Match(forced, @"if \(" + GmHostId + @"\)\s*\{(?:[^{}]|\{[^{}]*\})*?\bcontinue;\s*\}");
            Check("TestMode.ApplyForcedRoles: ゲームマスターのホストへの /assign を if (…) { … continue; } で捨てる（2026-10-03）", tmBlock.Success);
            Check("TestMode.ApplyForcedRoles: その判定が Game.Roles[id] = role; より前",
                tmBlock.Success && tmBlock.Index < forced.IndexOf("Core.Game.Roles[id] = role;", StringComparison.Ordinal));
            Check("TestMode.ApplyForcedRoles: 捨てた時にログを 1 行出す（判定の中）", tmBlock.Success && tmBlock.Value.Contains("LogWarning(") && tmBlock.Value.Contains("dropped"));

            // ---- GameMaster itself
            string gm = Code("src/Game/GameMaster.cs");
            string onPrefix = Between(gm, "internal static void OnSelectRolesPrefix(", "internal static void OnSelectRolesPostfix(");
            Check("GameMaster.OnSelectRolesPrefix がある", onPrefix != null);
            Check("GameMaster: ForcedRoles からホストを外す", onPrefix != null && Regex.IsMatch(onPrefix, @"Core\.Game\.ForcedRoles\.Remove\(host\);"));
            Check("GameMaster: Game.Roles にホストの印を置く（2 つ目の守り）", onPrefix != null && Regex.IsMatch(onPrefix, @"Core\.Game\.Roles\[host\]\s*=\s*CustomRole\.None;"));
            Check("GameMaster: AssignRolesFromList のパッチでホストをインポスターの候補から外す",
                gm.Contains("nameof(LogicRoleSelectionNormal.AssignRolesFromList)") && gm.Contains("host removed from the impostor candidates"));
            Check("GameMaster: AssignRolesForTeam にはパッチを付けない（64bit で落ちる）", !Regex.IsMatch(gm, @"HarmonyPatch\([^)]*AssignRolesForTeam"));

            // ---- HostWish / Designate
            string hw = Code("src/Game/HostWish.cs");
            Check("HostWish: ゲームマスターの時は願いを受けない（GameMasterMode）", Regex.IsMatch(hw, @"GameMasterMode\s*=>\s*Core\.Game\.GameMasterActive\s*\|\|\s*Options\.GameMaster"));
            Check("HostWish: 願いの振り分けはゲームマスターの時は何もしない（… || Core.Game.GameMasterActive || …）",
                Regex.IsMatch(hw, @"if \(!_active \|\| Redirecting \|\| Core\.Game\.GameMasterActive \|\|"));
            string partner = Between(hw, "private static PlayerControl PickPartner()", "return list[");
            Check("HostWish.PickPartner: ゲームマスターのホストを相手にしない（if (…) continue;）", partner != null && Regex.IsMatch(partner, @"if \(" + GmHostPc + @"\)\s*continue;"));
            string dg = Code("src/Game/Designate.cs");
            string free = Between(dg, "private static bool Free(PlayerControl pc)", "return true;");
            Check("Designate.Free: ゲームマスターのホストは空いていない（if (…) return false;）", free != null && Regex.IsMatch(free, @"if \(" + GmHostPc + @"\)\s*return false;"));
            Check("Designate: 指名の判定でもゲームマスターのホストを外す（if (… IsHost(p)) return false;）",
                Regex.IsMatch(dg, @"if \(Core\.Game\.GameMasterActive\s*&&\s*Core\.Game\.IsHost\(p\)\)\s*return false;"));
            Check("Designate: ゲームマスターの判定は 2 か所とも残っている", Regex.Matches(dg, @"Core\.Game\.GameMasterActive\s*&&\s*Core\.Game\.IsHost\(").Count >= 2);

            // ---- DummyPlayer: the vote patch only for our own dummies
            string dp = Code("src/Game/DummyPlayer.cs");
            string vote = Between(dp, "internal static class DummyPlayer_VotePatch", "catch (Exception e)");
            Check("DummyPlayer_VotePatch がある", vote != null);
            var guard = vote == null ? Match.Empty : Regex.Match(vote, @"if \(!DummyPlayer\.IsOurs\(__instance\.myPlayer\)\)\s*return true;");
            Check("DummyPlayer_VotePatch: IsOurs でない体は本体のまま（if (!IsOurs(…)) return true;）（2026-10-03）", guard.Success);
            Check("DummyPlayer_VotePatch: その判定が TickVote より前で、TickVote の後は return false",
                guard.Success && guard.Index < vote.IndexOf("TickVote(", StringComparison.Ordinal)
                && Regex.IsMatch(vote, @"DummyPlayer\.TickVote\(__instance\);\s*return false;"));
            string ours = Between(dp, "internal static bool IsOurs(PlayerControl pc)", "private static int TotalPlayers()");
            Check("DummyPlayer.IsOurs(PlayerControl) がある", ours != null);
            Check("DummyPlayer.IsOurs: 本体の印は pc.isDummy から読む（marked = false で始め、try で pc.isDummy）",
                ours != null && Regex.IsMatch(ours, @"bool marked = false;") && Regex.IsMatch(ours, @"marked = pc\.isDummy;")
                && !Regex.IsMatch(ours, @"marked\s*=\s*true"));
            Check("DummyPlayer.IsOurs: 名前は pc.Data.PlayerName から読む", ours != null && Regex.IsMatch(ours, @"name = pc\.Data != null \? pc\.Data\.PlayerName : null;"));
            Check("DummyPlayer.IsOurs: DummyPlayerCore.IsOurs(覚えている番号, marked, name) を返す",
                ours != null && Regex.IsMatch(ours, @"return DummyPlayerCore\.IsOurs\(_ids\.Contains\(pc\.PlayerId\), marked, name\);") && !Regex.IsMatch(ours, @"IsOurs\(true,"));
            Check("DummyPlayer.NamePrefix は DummyPlayerCore.NamePrefix（1 か所）", Regex.IsMatch(dp, @"private const string NamePrefix = DummyPlayerCore\.NamePrefix;"));
            Check("RemoveAll も同じ判定で残りを探す（if (!DummyPlayerCore.IsOurs(false, marked, name)) continue;）",
                Regex.IsMatch(dp, @"if \(!DummyPlayerCore\.IsOurs\(false, marked, name\)\)\s*continue;"));
            Check("DummyPlayerCore.cs はゲームの物を使わない（using は System だけ）",
                Regex.Matches(Code("src/Game/DummyPlayerCore.cs"), @"^\s*using\s+([\w.]+);", RegexOptions.Multiline).Count == 1);

            // ---- the files above hold no #if (a block skipped by the preprocessor would read as "present" here)
            Check("見たファイルに #if が無い（プリプロセッサで飛ばした行を数えないため）",
                !Regex.IsMatch(ra + lv + tm + gm + hw + dg + dp, @"(?m)^\s*#\s*if\b"));
        }

        Console.WriteLine();
        Console.WriteLine("結果: ok " + _ok + " / NG " + _ng);
        return _ng == 0 ? 0 : 1;
    }

    private static string Read(string rel) => File.ReadAllText(Path.Combine(_repo, rel.Replace('/', Path.DirectorySeparatorChar)), Encoding.UTF8);

    /// <summary>
    /// コメントを消したコード。/* … */ と、行の頭（空白だけの後）か ; { } の後の // … を消します
    /// （文字列の中の "https://…" のような // は ; { } の後ではないので残ります）。コメントに変えた判定を「ある」と数えないため。
    /// </summary>
    private static string Code(string rel)
    {
        string s = Read(rel).Replace("\r\n", "\n");
        s = Regex.Replace(s, @"/\*[\s\S]*?\*/", " ");
        s = Regex.Replace(s, @"(?m)(?<=^|[;{}])[ \t]*//.*$", "");
        return s;
    }

    /// <summary>The text from <paramref name="start"/> up to <paramref name="end"/> (null when either is missing or out of order).</summary>
    private static string Between(string text, string start, string end)
    {
        if (text == null) return null;
        int i = text.IndexOf(start, StringComparison.Ordinal);
        if (i < 0) return null;
        int j = text.IndexOf(end, i, StringComparison.Ordinal);
        return j < 0 ? null : text.Substring(i, j - i);
    }

    private static string FindRepo()
    {
        foreach (var start in new[] { Directory.GetCurrentDirectory(), AppContext.BaseDirectory })
        {
            for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
                if (File.Exists(Path.Combine(d.FullName, "PocketRoles.csproj"))) return d.FullName;
        }
        return null;
    }
}

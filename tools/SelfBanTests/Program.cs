// B-91（共有 BAN の自己確認）の判定の試験。ゲームは要りません。
//   dotnet run --project tools\SelfBanTests
//
// 見ていること:
//   A. 理由の言葉 → ルールの条（正本: legal\rules 第9条5項）
//   B. 試合中に部屋を出るか（**オーナー決定 2026-09-25**。ここが一番大事です）
//   C. 文言のキーの決まり方
//   D. 期限（UTC の日付は「その日の終わりまで」）
//   E. 言語ファイル 3 つに、必要なキーが全部そろっているか
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text.Json;
using PocketRoles.Net;

internal static class Program
{
    private static int _ok, _ng;

    private static void Check(string name, bool pass, string detail = null)
    {
        if (pass) { _ok++; Console.WriteLine("  ok   " + name); }
        else { _ng++; Console.WriteLine("  NG   " + name + (detail == null ? "" : "  … " + detail)); }
    }

    private static void Equal(string name, string want, string got)
        => Check(name, string.Equals(want, got, StringComparison.Ordinal), "ほしい \"" + want + "\" / 出た \"" + got + "\"");

    private static int Main()
    {
        Console.OutputEncoding = System.Text.Encoding.UTF8;

        // ----------------------------------------------------------------- A
        Console.WriteLine("■ A. 理由の言葉 → ルールの条");

        foreach (var r in SelfBanCore.CertainDetections)
            Equal(r + " は第2条", "2", SelfBanCore.ArticleOf(r));
        Equal("cheat は第2条・第3条", "2・3", SelfBanCore.ArticleOf("cheat"));
        Equal("chat は第5条", "5", SelfBanCore.ArticleOf("chat"));
        Equal("harass は第6条", "6", SelfBanCore.ArticleOf("harass"));
        Equal("name は第6条", "6", SelfBanCore.ArticleOf("name"));

        // 条を出してはいけないもの。ここで「9」を出すと、共有 BAN の条を
        // 「その人がしたこと」の条として出してしまいます（まちがい）
        foreach (var r in new[] { "other", "manual", "speedhack", "test", "", "   ", "knightrider", "KILLROLE!" })
            Equal("条を出さない: \"" + r + "\"", "", SelfBanCore.ArticleOf(r));
        Equal("null でも落ちない", "", SelfBanCore.ArticleOf(null));

        Check("大文字・前後の空白は無視する", SelfBanCore.ArticleOf("  KillRole ") == "2",
              SelfBanCore.ArticleOf("  KillRole "));

        // ----------------------------------------------------------------- B
        Console.WriteLine();
        Console.WriteLine("■ B. 試合中に部屋を出るか（オーナー決定 2026-09-25）");

        foreach (var r in SelfBanCore.CertainDetections)
            Check("確実な検知は試合中でも出る: " + r, SelfBanCore.LeavesMidMatch(r));

        // ここが 2026-09-25 の決定です。cheat は「あとで出る」組です。
        Check("★ cheat は試合中には出ない（試合が終わってから）", !SelfBanCore.LeavesMidMatch("cheat"));
        foreach (var r in new[] { "chat", "harass", "name", "other", "manual", "speedhack", "test", "", "nonsense" })
            Check("試合中には出ない: \"" + r + "\"", !SelfBanCore.LeavesMidMatch(r));
        Check("null でも落ちない", !SelfBanCore.LeavesMidMatch(null));
        Check("確実な検知はちょうど 4 つ", SelfBanCore.CertainDetections.Length == 4,
              string.Join(",", SelfBanCore.CertainDetections));

        // ----------------------------------------------------------------- C
        Console.WriteLine();
        Console.WriteLine("■ C. 文言のキー");

        Equal("killrole の短い形", "selfban.cat.killrole", SelfBanCore.CategoryKey("killrole"));
        Equal("killrole の長い形", "selfban.cat.killrole.long", SelfBanCore.CategoryKey("killrole", true));
        Equal("test は test のまま", "selfban.cat.test", SelfBanCore.CategoryKey("test"));
        foreach (var r in new[] { "other", "manual", "speedhack", "", "nonsense" })
            Equal("知らない言葉は other に寄せる: \"" + r + "\"", "selfban.cat.other", SelfBanCore.CategoryKey(r));
        Equal("null も other", "selfban.cat.other", SelfBanCore.CategoryKey(null));

        var keys = new List<string>(SelfBanCore.AllCategoryKeys());
        // 確実な検知 4 つ ＋ cheat・chat・harass・name・other・test の 6 つ＝10 種。短い形と長い形で 2 倍。
        int names = SelfBanCore.CertainDetections.Length + 6;
        Check("キーの数は " + names + " 種 × 2 = " + (names * 2), keys.Count == names * 2, keys.Count.ToString());
        Check("キーに重複が無い", new HashSet<string>(keys).Count == keys.Count);

        // CategoryKey が返すキーは、全部 AllCategoryKeys に入っていること
        // （新しい理由を足したとき、言語ファイルの検査から漏れないように）
        var all = new HashSet<string>(keys);
        foreach (var r in new[] { "killrole", "ventrole", "abilityrole", "taskimpostor", "cheat", "chat",
                                  "harass", "name", "other", "test", "manual", "speedhack", "nonsense", "" })
        {
            Check("AllCategoryKeys に入っている（短い形）: \"" + r + "\"", all.Contains(SelfBanCore.CategoryKey(r)),
                  SelfBanCore.CategoryKey(r));
            Check("AllCategoryKeys に入っている（長い形）: \"" + r + "\"", all.Contains(SelfBanCore.CategoryKey(r, true)),
                  SelfBanCore.CategoryKey(r, true));
        }

        // ----------------------------------------------------------------- D
        Console.WriteLine();
        Console.WriteLine("■ D. 期限（UTC の日付は「その日の終わりまで」）");

        var day = new DateTime(2026, 10, 23, 0, 0, 0, DateTimeKind.Utc);
        var end = SelfBanCore.EndsAtUtc(day);
        Check("終わりは翌日の 0 時", end == new DateTime(2026, 10, 24, 0, 0, 0, DateTimeKind.Utc),
              end?.ToString("u"));
        Check("UTC の印が付いている", end?.Kind == DateTimeKind.Utc);
        Check("期限なしは null のまま", SelfBanCore.EndsAtUtc(null) == null);

        Check("その日の 23:59 はまだ効いている",
              SelfBanCore.AppliesAt(day, new DateTime(2026, 10, 23, 23, 59, 59, DateTimeKind.Utc)));
        Check("翌日 0 時ちょうどは、もう効かない",
              !SelfBanCore.AppliesAt(day, new DateTime(2026, 10, 24, 0, 0, 0, DateTimeKind.Utc)));
        Check("その 1 ミリ秒前はまだ効いている",
              SelfBanCore.AppliesAt(day, new DateTime(2026, 10, 24, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(-1)));
        Check("期限なしは、いつでも効いている",
              SelfBanCore.AppliesAt(null, new DateTime(2999, 1, 1, 0, 0, 0, DateTimeKind.Utc)));
        Check("時刻の付いた日付でも、日付だけを見る",
              SelfBanCore.EndsAtUtc(new DateTime(2026, 10, 23, 18, 30, 0, DateTimeKind.Utc))
                  == new DateTime(2026, 10, 24, 0, 0, 0, DateTimeKind.Utc));

        string until = SelfBanCore.UntilText(day);
        Check("画面に出す形（PC の時刻）", until != null && until.Length == 16 && until[4] == '/' && until[13] == ':', until);
        Check("期限なしのときは null（呼ぶ側が「期限なし」と書く）", SelfBanCore.UntilText(null) == null);
        var local = SelfBanCore.EndsAtLocal(day);
        Check("PC の時刻に直っている", local?.Kind == DateTimeKind.Local);
        Equal("その時刻の文と一致する", local.Value.ToString("yyyy/MM/dd HH:mm", CultureInfo.InvariantCulture), until);

        // ----------------------------------------------------------------- E
        Console.WriteLine();
        Console.WriteLine("■ E. 言語ファイル 3 つに、キーがそろっているか");

        string repo = FindRepo();
        if (repo == null)
        {
            Check("リポジトリのフォルダが見つかる", false, "lang フォルダを見つけられませんでした");
        }
        else
        {
            var langs = new[] { "ja", "en", "zh-CN" };
            var tables = new Dictionary<string, Dictionary<string, string>>();
            foreach (var l in langs)
            {
                string p = Path.Combine(repo, "lang", l + ".json");
                try
                {
                    using var doc = JsonDocument.Parse(File.ReadAllText(p));
                    var t = new Dictionary<string, string>(StringComparer.Ordinal);
                    foreach (var e in doc.RootElement.EnumerateObject()) t[e.Name] = e.Value.GetString() ?? "";
                    tables[l] = t;
                    Check(l + ".json を読めた（" + t.Count + " キー）", t.Count > 0);
                }
                catch (Exception ex) { Check(l + ".json を読めた", false, ex.Message); }
            }

            if (tables.Count == 3)
            {
                var need = new List<string>(keys)
                {
                    "aegis.selfban.noend", "aegis.selfban.until", "aegis.selfban.rules",
                    "aegis.selfban.rules.why", "aegis.selfban.rules.test",
                };
                foreach (var k in need)
                {
                    var missing = new List<string>();
                    foreach (var l in langs)
                        if (!tables[l].TryGetValue(k, out var v) || string.IsNullOrWhiteSpace(v)) missing.Add(l);
                    Check("3 言語そろっている: " + k, missing.Count == 0, "足りない: " + string.Join("・", missing));
                }

                // 3 言語が同じ文のままになっていないか（写し忘れ）。同じでよいものは除きます
                var sameOk = new HashSet<string>(StringComparer.Ordinal) { "selfban.cat.test", "selfban.cat.test.long" };
                foreach (var k in need)
                {
                    if (sameOk.Contains(k)) continue;
                    if (!tables["ja"].TryGetValue(k, out var ja)) continue;
                    tables["en"].TryGetValue(k, out var en);
                    tables["zh-CN"].TryGetValue(k, out var zh);
                    Check("3 言語が別の文: " + k, ja != en && en != zh && ja != zh);
                }

                // 差し込み口の数が 3 言語でそろっているか
                foreach (var k in new[] { "aegis.selfban.until", "aegis.selfban.rules", "aegis.selfban.rules.why" })
                {
                    var counts = new List<string>();
                    foreach (var l in langs)
                        counts.Add(tables[l].TryGetValue(k, out var v) ? Slots(v) : "?");
                    Check("差し込み口がそろっている: " + k, counts[0] == counts[1] && counts[1] == counts[2],
                          string.Join(" / ", counts));
                }
            }
        }

        Console.WriteLine();
        Console.WriteLine(new string('-', 50));
        Console.WriteLine("  ok " + _ok + " 件 / NG " + _ng + " 件");
        return _ng == 0 ? 0 : 1;
    }

    /// <summary>"{0}{1}" のような差し込み口を、並べ替えた文字にします。</summary>
    private static string Slots(string s)
    {
        var found = new SortedSet<char>();
        for (int i = 0; i + 2 < s.Length; i++)
            if (s[i] == '{' && s[i + 2] == '}' && s[i + 1] >= '0' && s[i + 1] <= '9') found.Add(s[i + 1]);
        return string.Join(",", found);
    }

    /// <summary>この exe の場所から上へたどって、lang フォルダのあるところを探します。</summary>
    private static string FindRepo()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        for (int i = 0; i < 8 && d != null; i++, d = d.Parent)
            if (Directory.Exists(Path.Combine(d.FullName, "lang"))
                && File.Exists(Path.Combine(d.FullName, "lang", "ja.json"))) return d.FullName;
        return null;
    }
}

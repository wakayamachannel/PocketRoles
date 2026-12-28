// v0.5.6: タイトル画面の「新しいランチャー StarPocket Client があります」を誰に出すか（src\Core\ClientHintCore.cs）の試験。
//   dotnet run --project tools\ClientHintTests
//
// 見ていること:
//   A. 判定の表（持ち主の決定 Q5: Client が入れた DLL の時だけ出さない。分からない時は出す）
//   B. 本物と同じ形のファイル（Client の ModOriginFile.Record の書き方）を一時フォルダに置いて、読み取りから判定まで
//   C. SHA-256 の書き方（小文字の 64 文字）
//   D. 言語ファイル 3 つ: 新しいキー menu.panel.client が 3 つにあり、MenuPanel.cs の Lang.T の文と同じ。
//      selfscan.fix.doorstop が win-x64 を指している（win-x86 に戻すと 64bit のゲームで MOD が動かなくなる）
// 本物の %LOCALAPPDATA% は読みも書きもしません（一時フォルダだけ）。
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using PocketRoles.Core;

internal static class Program
{
    private static int _ok, _ng;

    private static void Check(string name, bool pass, string detail = null)
    {
        if (pass) { _ok++; Console.WriteLine("  ok   " + name); }
        else { _ng++; Console.WriteLine("  NG   " + name + (detail == null ? "" : "  … " + detail)); }
    }

    private static void Is(string name, ClientHintCore.Why want, ClientHintCore.Why got)
        => Check(name, want == got, "ほしい " + want + " / 出た " + got);

    private static int Main()
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        const string H = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        const string H2 = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210";

        // ----------------------------------------------------------------- A
        Console.WriteLine("■ A. 判定の表");
        Is("記録が無い → 出す", ClientHintCore.Why.NoNote, ClientHintCore.Decide(null, false, H));
        Is("記録が読めない → 出す", ClientHintCore.Why.Unreadable, ClientHintCore.Decide(null, true, H));
        Is("記録が読めない（中身があっても） → 出す", ClientHintCore.Why.Unreadable, ClientHintCore.Decide(H + "|release|0.5.6|2026-10-01 12:00:00", true, H));
        Is("Client が入れた配布用（同じ指紋） → 出さない", ClientHintCore.Why.ClientInstalled, ClientHintCore.Decide(H + "|release|0.5.6|2026-10-01 12:00:00", false, H));
        Is("Client が作った開発用（同じ指紋） → 出さない", ClientHintCore.Why.ClientInstalled, ClientHintCore.Decide(H + "|dev|0.5.6|2026-10-01 12:00:00", false, H));
        Is("大文字の指紋でも同じ扱い", ClientHintCore.Why.ClientInstalled, ClientHintCore.Decide(H.ToUpperInvariant() + "|release|0.5.6|x", false, H));
        Is("自分の指紋が大文字でも同じ扱い", ClientHintCore.Why.ClientInstalled, ClientHintCore.Decide(H + "|release|0.5.6|x", false, H.ToUpperInvariant()));
        Is("末尾の改行・空白は気にしない", ClientHintCore.Why.ClientInstalled, ClientHintCore.Decide("  " + H + "|release|0.5.6|x\r\n", false, H));
        Is("別のファイル（今までのランチャーが入れ直した） → 出す", ClientHintCore.Why.OtherFile, ClientHintCore.Decide(H2 + "|release|0.5.6|x", false, H));
        Is("項目が 3 つしかない → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide(H + "|release|0.5.6", false, H));
        Is("知らない種類 → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide(H + "|unknown|0.5.6|x", false, H));
        Is("種類の大文字は別物（Client も書かない） → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide(H + "|Release|0.5.6|x", false, H));
        Is("指紋が 63 文字 → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide(H.Substring(1) + "|release|0.5.6|x", false, H));
        Is("指紋に 16 進でない字 → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide("g" + H.Substring(1) + "|release|0.5.6|x", false, H));
        Is("空のファイル → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Decide("", false, H));
        Is("自分の DLL の指紋が取れない → 出す", ClientHintCore.Why.NoOwnHash, ClientHintCore.Decide(H + "|release|0.5.6|x", false, null));
        Is("自分の DLL の指紋がおかしい → 出す", ClientHintCore.Why.NoOwnHash, ClientHintCore.Decide(H + "|release|0.5.6|x", false, "abc"));
        foreach (ClientHintCore.Why w in Enum.GetValues(typeof(ClientHintCore.Why)))
            Check("Shows(" + w + ") = " + (w != ClientHintCore.Why.ClientInstalled), ClientHintCore.Shows(w) == (w != ClientHintCore.Why.ClientInstalled));

        // ----------------------------------------------------------------- C
        Console.WriteLine("■ C. SHA-256 の書き方");
        string tmp = Path.Combine(Path.GetTempPath(), "pr-clienthint-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(tmp);
        try
        {
            string abc = Path.Combine(tmp, "abc.bin");
            File.WriteAllBytes(abc, Encoding.ASCII.GetBytes("abc"));
            Check("SHA-256(\"abc\") は既知の値（小文字 64 文字）", ClientHintCore.Sha256Hex(abc) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", ClientHintCore.Sha256Hex(abc));
            Check("無いファイルは null", ClientHintCore.Sha256Hex(Path.Combine(tmp, "none.bin")) == null);
            Check("空の道は null", ClientHintCore.Sha256Hex("") == null && ClientHintCore.Sha256Hex(null) == null);

            // ------------------------------------------------------------- B
            Console.WriteLine("■ B. 読み取りから判定まで（一時フォルダ）");
            string local = Path.Combine(tmp, "LocalAppData");
            string dll = Path.Combine(tmp, "PocketRoles.dll");
            File.WriteAllBytes(dll, Encoding.ASCII.GetBytes("a PocketRoles.dll stand-in, 2026-10-01"));
            string dllSha = ClientHintCore.Sha256Hex(dll);
            Is("フォルダごと無い → 出す", ClientHintCore.Why.NoNote, ClientHintCore.Evaluate(local, dll));
            Is("LOCALAPPDATA が分からない → 出す", ClientHintCore.Why.NoNote, ClientHintCore.Evaluate(null, dll));
            string notePath = Path.Combine(local, ClientHintCore.OriginRelative);
            Directory.CreateDirectory(Path.GetDirectoryName(notePath));
            Check("記録の場所は %LOCALAPPDATA%\\StarPocket\\Client\\mod-origin.txt", notePath.EndsWith(Path.Combine("StarPocket", "Client", "mod-origin.txt"), StringComparison.OrdinalIgnoreCase), notePath);
            // StarPocket Client の ModOriginFile.Record と同じ書き方: "<sha256>|<kind>|<version>|<yyyy-MM-dd HH:mm:ss>"、BOM なしの UTF-8、改行なし
            File.WriteAllText(notePath, dllSha + "|release|0.5.6|2026-10-01 12:00:00", new UTF8Encoding(false));
            Is("Client が入れた DLL → 出さない", ClientHintCore.Why.ClientInstalled, ClientHintCore.Evaluate(local, dll));
            File.WriteAllText(notePath, dllSha + "|dev|0.5.6|2026-10-01 12:00:00", new UTF8Encoding(false));
            Is("Client が作った開発用 → 出さない", ClientHintCore.Why.ClientInstalled, ClientHintCore.Evaluate(local, dll));
            File.WriteAllText(notePath, dllSha + "|release|0.5.6|2026-10-01 12:00:00", new UTF8Encoding(true));
            Is("BOM 付きで書かれていても読める", ClientHintCore.Why.ClientInstalled, ClientHintCore.Evaluate(local, dll));
            File.WriteAllBytes(dll, Encoding.ASCII.GetBytes("the old launcher put another DLL here"));
            Is("DLL が別物に変わった → 出す", ClientHintCore.Why.OtherFile, ClientHintCore.Evaluate(local, dll));
            Is("自分の DLL が見つからない → 出す", ClientHintCore.Why.NoOwnHash, ClientHintCore.Evaluate(local, Path.Combine(tmp, "missing.dll")));
            Is("自分の DLL の場所が空（Assembly.Location が空） → 出す", ClientHintCore.Why.NoOwnHash, ClientHintCore.Evaluate(local, ""));
            using (new FileStream(notePath, FileMode.Open, FileAccess.ReadWrite, FileShare.None))
                Is("記録をほかのアプリが掴んでいる → 出す（読めない）", ClientHintCore.Why.Unreadable, ClientHintCore.Evaluate(local, dll));
            File.WriteAllText(notePath, "garbage", new UTF8Encoding(false));
            Is("壊れた記録 → 出す", ClientHintCore.Why.BrokenNote, ClientHintCore.Evaluate(local, dll));
            File.Delete(notePath);
            Is("記録を消した → 出す", ClientHintCore.Why.NoNote, ClientHintCore.Evaluate(local, dll));
        }
        finally
        {
            try { Directory.Delete(tmp, true); } catch (Exception) { }
        }

        // ----------------------------------------------------------------- D
        Console.WriteLine("■ D. 言語ファイル");
        string repo = FindRepo();
        if (repo == null) Check("リポジトリが見つかる（PocketRoles.csproj）", false, Directory.GetCurrentDirectory());
        else
        {
            string menu = File.ReadAllText(Path.Combine(repo, "src", "UI", "MenuPanel.cs"), Encoding.UTF8);
            var m = Regex.Match(menu, "Lang\\.T\\(\"menu\\.panel\\.client\",\\s*\"([^\"]*)\",\\s*\"([^\"]*)\",\\s*\"([^\"]*)\"\\)");
            Check("MenuPanel.cs に Lang.T(\"menu.panel.client\", ja, en, zh) がある", m.Success);
            var inline = new Dictionary<string, string>
            {
                ["ja.json"] = m.Success ? m.Groups[1].Value : null,
                ["en.json"] = m.Success ? m.Groups[2].Value : null,
                ["zh-CN.json"] = m.Success ? m.Groups[3].Value : null,
            };
            foreach (var file in new[] { "ja.json", "en.json", "zh-CN.json" })
            {
                var table = ReadTable(Path.Combine(repo, "lang", file));
                table.TryGetValue("menu.panel.client", out string text);
                Check(file + ": menu.panel.client がある", !string.IsNullOrWhiteSpace(text));
                Check(file + ": menu.panel.client が MenuPanel.cs の文と同じ", text != null && text == inline[file], "表 \"" + text + "\" / ソース \"" + inline[file] + "\"");
                Check(file + ": menu.panel.client に StarPocket Client の名前", text != null && text.Contains("StarPocket Client", StringComparison.Ordinal));
                table.TryGetValue("selfscan.fix.doorstop", out string fix);
                Check(file + ": selfscan.fix.doorstop は win-x64", fix != null && fix.Contains("win-x64", StringComparison.Ordinal) && !fix.Contains("win-x86", StringComparison.Ordinal), fix);
            }
            string scan = File.ReadAllText(Path.Combine(repo, "src", "Net", "SelfScan.cs"), Encoding.UTF8);
            var fx = Regex.Match(scan, "Lang\\.T\\(\"selfscan\\.fix\\.doorstop\",(?<body>[^;]*);");
            Check("SelfScan.cs の selfscan.fix.doorstop も win-x64", fx.Success && fx.Groups["body"].Value.Contains("win-x64") && !fx.Groups["body"].Value.Contains("win-x86"));
        }

        Console.WriteLine("■ E. タイトル画面の版と警告");
        foreach (bool panel in new[] { false, true })
        foreach (bool mismatch in new[] { false, true })
        foreach (bool update in new[] { false, true })
        {
            string scenario = "panel=" + panel + ", mismatch=" + mismatch + ", update=" + update;
            Check(scenario + ": 警告", MenuStatusCore.HasWarning(mismatch, update) == (mismatch || update));
            Check(scenario + ": 右下の表示", MenuStatusCore.ShowLine(panel, mismatch, update) == (!panel || mismatch || update));
            Check(scenario + ": 代わりの版", MenuStatusCore.ShowVersion(panel) == !panel);
            foreach (bool refusing in new[] { false, true })
            {
                bool shown = MenuStatusCore.ShowLine(panel, mismatch, update, refusing);
                bool hidden = MenuStatusCore.HidesLine(panel, mismatch, update, refusing);
                Check(scenario + ", refusing=" + refusing + ": 表示と非表示が矛盾しない", shown == !hidden);
                Check(scenario + ", refusing=" + refusing + ": 警告", MenuStatusCore.HasWarning(mismatch, update, refusing) == (mismatch || update || refusing));
            }
        }
        foreach (bool panel in new[] { false, true })
        foreach (bool showCredits in new[] { false, true })
        foreach (bool mismatch in new[] { false, true })
        foreach (bool update in new[] { false, true })
        foreach (bool refusing in new[] { false, true })
        {
            string expected = panel ? "" : "PocketRoles v0.5.7" + (showCredits ? "  © 2026 Author\nhttps://example.org" : "");
            foreach (var item in new[] { (mismatch, "mismatch"), (update, "update"), (refusing, "refusing") })
                if (item.Item1) expected += (expected.Length == 0 ? "" : "\n") + "<color=#ff4040>" + item.Item2 + "</color>";
            string actual = MenuStatusCore.BuildText(panel, showCredits, "0.5.7", 2026, " Author ", "https://example.org", mismatch, "mismatch", update, "update", refusing, "refusing");
            Check($"表示本文 panel={panel}, credits={showCredits}, mismatch={mismatch}, update={update}, refusing={refusing}", actual == expected);
        }
        if (repo != null)
        {
            string credits = File.ReadAllText(Path.Combine(repo, "src", "UI", "Credits.cs"), Encoding.UTF8);
            string menu = File.ReadAllText(Path.Combine(repo, "src", "UI", "MenuPanel.cs"), Encoding.UTF8);
            string plugin = File.ReadAllText(Path.Combine(repo, "src", "PocketRolesPlugin.cs"), Encoding.UTF8);
            string project = File.ReadAllText(Path.Combine(repo, "PocketRoles.csproj"), Encoding.UTF8);
            Check("版の行が新しい名前付きの鍵と実際の版を使う", menu.Contains("menu.panel.version.named") && menu.Contains("PocketRolesPlugin.Version, PocketRolesPlugin.SupportedGameVersion"));
            Check("パネルの版行に失敗したら代わりの表示へ", menu.Contains("version line could not be created"));
            Check("Refresh と重なり回避で共通の非表示判定を使う", Regex.Matches(menu, @"MenuStatusCore\.HidesLine\(Visible, Core\.Game\.VersionMismatch, Net\.UpdateFloor\.Blocking, Net\.SelfScan\.Refusing, Lang\.HasLoadWarning\)").Count == 2);
            Check("LateTick が共通の表示判定を使う", credits.Contains("MenuStatusCore.ShowLine(MenuPanel.Visible, Core.Game.VersionMismatch, Net.UpdateFloor.Blocking, Net.SelfScan.Refusing, Lang.HasLoadWarning)"));
            Check("警告に SelfScan と言語ファイルを含める", credits.Contains("MenuStatusCore.HasWarning(Core.Game.VersionMismatch, Net.UpdateFloor.Blocking, Net.SelfScan.Refusing, Lang.HasLoadWarning)") && credits.Contains("Net.SelfScan.Refusing, refusing, Lang.LoadNotice"));
            Check("パネル表示中も言語の案内を隠さない", MenuStatusCore.ShowLine(true, false, false, false, true) && !MenuStatusCore.HidesLine(true, false, false, false, true));
            Check("署名が無効でも言語の案内を表示", MenuStatusCore.BuildText(true, false, "", 0, "", "", false, "", false, "", false, "", "ja.json") == "<color=#ffc04a>ja.json</color>");
            Check("再読み込み時の案内", File.ReadAllText(Path.Combine(repo, "src", "Chat", "Commands.cs")).Contains("Reply(sender, Lang.HasLoadWarning ? Lang.LoadNotice"));
            int startPatch = credits.IndexOf("class UI_CreditsMainMenuStartPatch", StringComparison.Ordinal);
            int latePatch = credits.IndexOf("class UI_CreditsMainMenuLateUpdatePatch", StringComparison.Ordinal);
            string startBody = startPatch >= 0 && latePatch > startPatch ? credits.Substring(startPatch, latePatch - startPatch) : "";
            Check("Start は ShowCredits で早期 return しない", startBody.Contains("Credits.Create(__instance)") && !startBody.Contains("return;") && !startBody.Contains("ShowCredits"));
            Check("不一致と更新の両方を別々に表示", credits.Contains("Core.Game.VersionMismatch, mismatch, Net.UpdateFloor.Blocking, update"));
            Check("不一致の無視を区別し赤色で表示", credits.Contains("Options.IgnoreVersionMismatch") && credits.Contains("MenuStatusCore.BuildText("));
            string modVersion = Regex.Match(plugin, @"public const string Version\s*=\s*""([^""]+)"";").Groups[1].Value;
            string projectVersion = Regex.Match(project, @"<Version>([^<]+)</Version>").Groups[1].Value;
            Check("MOD とプロジェクトの版は同じ 0.5.8", modVersion == "0.5.8" && projectVersion == modVersion);

            string game = Regex.Match(plugin, @"public const string SupportedGameVersion\s*=\s*""([^""]+)"";").Groups[1].Value;
            string aegis = File.ReadAllText(Path.Combine(repo, "aegis", "Aegis.ps1"), Encoding.UTF8);
            var onlyGame = Regex.Match(aegis, @"SupportedGames\s*=\s*Array\.AsReadOnly\(new\[\]\s*\{\s*""([^""]+)""\s*\}\);");
            Check("Aegis のトレイの対応版は MOD の対応版 1 つだけ", game.Length > 0 && onlyGame.Groups[1].Value == game);
            string rules = File.ReadAllText(Path.Combine(repo, "src", "Net", "AegisRules.cs"), Encoding.UTF8);
            var floor = Regex.Match(rules, @"const int MinDefinitionsVersion\s*=\s*(\d+);");
            Check("定義ファイルの下限は 7 以上", int.TryParse(floor.Groups[1].Value, out int minimum) && minimum >= 7);

            // 3 言語が同じ所を同じように直し忘れても落ちるように、対応版の数と、昔の版の説明の数を決めておく。
            // 対応版を上げた時: 対応版の数はそのまま。昔の版の説明（64bit になった版など）を増やしたり減らしたりした時だけ、ここを直す。
            foreach (var (name, supported, others) in new[]
            {
                ("README", 10, "2026.8.18×2 2026.9.1×1 2026.9.29×5"),
                (Path.Combine("docs", "BUILDING"), 2, "2026.9.29×2"),
            })
            foreach (string suffix in new[] { ".md", ".en.md", ".zh-CN.md" })
            {
                string text = File.ReadAllText(Path.Combine(repo, name + suffix), Encoding.UTF8);
                var found = Regex.Matches(text, @"(?<![\d.])20\d\d\.\d{1,2}\.\d{1,2}(?!\d)").Select(m => m.Value).ToArray();
                int now = found.Count(v => v == game);
                Check(name + suffix + " の対応版の数", game.Length > 0 && now == supported, $"{game} 期待 {supported} 件、実際 {now} 件");
                string old = string.Join(" ", found.Where(v => v != game).GroupBy(v => v).OrderBy(g => g.Key, StringComparer.Ordinal).Select(g => g.Key + "×" + g.Count()));
                Check(name + suffix + " の昔の版の説明の数", old == others, $"期待 {others}、実際 {old}");
            }
            string[] log = File.ReadAllLines(Path.Combine(repo, "CHANGELOG.md"), Encoding.UTF8);
            string intro = log.TakeWhile(line => !line.StartsWith("## ", StringComparison.Ordinal)).FirstOrDefault(line => line.StartsWith("Among Us", StringComparison.Ordinal)) ?? "";
            string newest = log.FirstOrDefault(line => line.StartsWith("## ", StringComparison.Ordinal)) ?? "";
            Check("CHANGELOG の頭の対応版", game.Length > 0 && intro.StartsWith("Among Us **" + game + "**", StringComparison.Ordinal), intro);
            Check("CHANGELOG の一番新しい節は今の版と対応版", newest.StartsWith("## v" + modVersion + " ", StringComparison.Ordinal) && newest.EndsWith("Among Us " + game, StringComparison.Ordinal), newest);

            // StarPocket Client は 1.2.0 から会社の署名付きで、配る所も変わった。前の案内（署名なし・古い置き場）が戻ったら落とす。
            foreach (string suffix in new[] { ".md", ".en.md", ".zh-CN.md" })
            {
                string text = File.ReadAllText(Path.Combine(repo, "README" + suffix), Encoding.UTF8);
                Check("README" + suffix + " は Client の古い置き場へ案内しない", !text.Contains("github.com/wakayamachannel/StarPocketClient", StringComparison.OrdinalIgnoreCase));
                int page = Regex.Matches(text, @"https://github\.com/StarPocketGames/starpocket-client-releases/releases").Count;
                int site = Regex.Matches(text, @"https://starpocketgames\.com/client\.").Count;
                int publisher = Regex.Matches(text, "StarPocket Games LLC").Count;
                Check("README" + suffix + " の Client の配布ページと発行元", page == 2 && site == 3 && publisher == 5, $"配布ページ {page}（期待 2）・公式サイト {site}（期待 3）・発行元 {publisher}（期待 5）");
            }

            // 版の表示例を形ごとに数える。過去の (host) の例は同じ行にタイトルの版がない。
            const string versionPattern = @"(?<version>\d+\.\d+\.\d+)";
            const string stamp = "PocketRoles v" + versionPattern;
            var examples = new[]
            {
                ("冒頭の版", @"\*\*v" + versionPattern + @"\*\*", 1),
                ("導入後の左上", @"[「“""]" + stamp + @"[」”""]", 1),
                ("ホストの左上", stamp + @" \(host\)(?=.* / Among Us )", 1),
                ("導入手順の印", "`" + stamp + "`", 2),
                ("タイトルの版", stamp + " / Among Us ", 3),
                ("右下の署名", stamp + @" +©", 1),
                ("読み込み記録", stamp + " loaded`", 2),
            };
            foreach (string suffix in new[] { ".md", ".en.md", ".zh-CN.md" })
            {
                string readme = "README" + suffix;
                string text = File.ReadAllText(Path.Combine(repo, readme), Encoding.UTF8);
                foreach (var (label, pattern, expected) in examples)
                {
                    var versions = Regex.Matches(text, pattern).Select(m => m.Groups["version"].Value).ToArray();
                    Check(readme + " の" + label, versions.Length == expected && versions.All(v => v == modVersion),
                        $"期待 {modVersion} × {expected} 件、実際 {string.Join(", ", versions)}");
                }

                string building = Path.Combine("docs", "BUILDING" + suffix);
                Check(building + " に対応版の更新と試験の注がある",
                    File.ReadLines(Path.Combine(repo, building), Encoding.UTF8).Any(line =>
                        line.Contains(@"aegis\Aegis.ps1") && line.Contains("SupportedGameVersion")
                        && line.Contains("test-aegis-game-version.ps1")));
            }

            foreach (string file in new[] { "ja.json", "en.json", "zh-CN.json" })
            {
                var table = ReadTable(Path.Combine(repo, "lang", file));
                foreach (string key in new[] { "menu.panel.version.named", "menu.status.mismatch", "menu.status.mismatch.ignored", "menu.status.update" })
                    Check(file + ": " + key, table.TryGetValue(key, out string value) && !string.IsNullOrWhiteSpace(value));
                foreach (string key in new[] { "menu.status.mismatch", "menu.status.mismatch.ignored", "menu.status.update", "menu.status.refusing" })
                {
                    var match = Regex.Match(credits, "Lang\\.T\\(\"" + Regex.Escape(key) + "\",\\s*\"([^\"]*)\",\\s*\"([^\"]*)\",\\s*\"([^\"]*)\"\\)");
                    int group = file == "ja.json" ? 1 : file == "en.json" ? 2 : 3;
                    Check(file + ": " + key + " とソースが一致", match.Success && table.TryGetValue(key, out string text) && text == match.Groups[group].Value);
                }
                string version = table["menu.panel.version.named"];
                Check(file + ": 版は名前と変数を含む", version.Contains("PocketRoles v{0}") && version.Contains("{1}"));
            }
        }

        if (repo != null)
        {
            try { SelfScanPrivacyTests.Run(repo, Check); }
            catch (Exception e) { Check("SelfScan の試験を実行", false, e.Message); }
        }

        Console.WriteLine();
        Console.WriteLine("結果: ok " + _ok + " / NG " + _ng);
        return _ng == 0 ? 0 : 1;
    }

    private static Dictionary<string, string> ReadTable(string path)
    {
        var d = new Dictionary<string, string>(StringComparer.Ordinal);
        using (var doc = JsonDocument.Parse(File.ReadAllText(path, Encoding.UTF8)))
            foreach (var p in doc.RootElement.EnumerateObject())
                d[p.Name] = p.Value.GetString();
        return d;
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

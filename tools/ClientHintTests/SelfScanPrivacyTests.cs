using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.Json;
using PocketRoles.Core;

// Compile the actual SelfScan text and logging methods with inert substitutes for game APIs.
// No scan, game, window, or real log is started. Missing source boundaries fail the test.
internal static class SelfScanPrivacyTests
{
    internal static void Run(string repo, Action<string, bool, string> check)
    {
        string source = File.ReadAllText(Path.Combine(repo, "src", "Net", "SelfScan.cs"), Encoding.UTF8);
        string Slice(string start, string end)
        {
            int a = source.IndexOf(start, StringComparison.Ordinal);
            int b = a < 0 ? -1 : source.IndexOf(end, a + start.Length, StringComparison.Ordinal);
            if (a < 0 || b < 0) throw new InvalidOperationException("SelfScan の試験対象が見つかりません: " + start);
            return source.Substring(a, b - a);
        }
        string actual = Slice("public enum Kind", "        /// <summary>Seconds between two scans")
            + Slice("internal static bool IsHardKind(", "        // ---------------------------------------------------------------------------------------------- shared state")
            + Slice("internal static bool Refuses(", "        /// <summary>Hosting is refused now")
            + Slice("private static bool Add(Finding f)", "        private static void Publish(")
            + Slice("internal static string RedactProfile(", "        /// <summary>\r\n        /// Scanner thread: one step")
            + Slice("private static void TellHostInRoom(", "        /// <summary>\r\n        /// Every BLOCK finding")
            + Slice("private static bool OnlyCode(", "        /// <summary>An empty coroutine");
        // Keep both names independent of the machine running the tests.
        check("アカウント名の取得を試験用に固定できる", actual.Contains("account = Environment.UserName;", StringComparison.Ordinal), null);
        actual = actual.Replace("account = Environment.UserName;", "account = \"FixtureAccount246\";");
        string harness = @"
using System; using System.Collections.Generic; using System.Collections.Concurrent; using System.Text; using System.Threading;
public static class Lang {
  public static Dictionary<string,string> Table;
  public static string T(string key,string ja,string en,string zh) => Table.TryGetValue(key, out var value) ? value : throw new Exception(""Missing translation: "" + key);
}
namespace Chat { public static class Chat { public static readonly List<string> Lines = new List<string>(); public static void LocalWhenReady(Func<string> text) => Lines.Add(text()); } }
public class AmongUsClient { public int GameId; }
public class Notifier { public void AddDisconnectMessage(string text) { Chat.Chat.Lines.Add(text); } }
public class HudManager { public static bool InstanceExists = true; public static HudManager Instance = new HudManager(); public Notifier Notifier = new Notifier(); }
public static class PocketRolesPlugin { public static Logger Logger = new Logger(); }
public class Logger { public void LogWarning(string s) {} }
public class Strong { public bool Any; public int ShaCount, ViCount, SignerCount; }
public class Rules { public Strong HiddenStrong = new Strong(); }
public static class AegisRules { public static Rules Current = new Rules(); }
public static class TestScan {
  private static Finding[] _findings = Array.Empty<Finding>();
  private static bool Strict = true, Refusing, _noticeWanted, _softTold, MainPending, _doorstop;
  private static int _toldGameId, _started = 1, _scans, _modulesSeen, _sigChecked, _strongFilesThisScan;
  private static long _lastScanTicks, _lastScanMs, _strongMs;
  private static string _userProfile, _doorstopWhy = """", _codeState = ""-"", _driverState = ""-"";
  private const string DoorstopName = ""winhttp.dll"";
  private static readonly HashSet<string> FoundKeys = new HashSet<string>(), AnnouncedNotices = new HashSet<string>();
  private static readonly List<Finding> Found = new List<Finding>();
  private static readonly ConcurrentQueue<KeyValuePair<bool,string>> PendingLogs = new ConcurrentQueue<KeyValuePair<bool,string>>();
  private static readonly Dictionary<string,string> StrongCache = new Dictionary<string,string>();
  private static string Dir(string s) => s;
" + actual + @"
  public static void SetTranslations(Dictionary<string,string> table) { Lang.Table = table; }
  public static void Setup(int kind, bool block, bool strict, string name, string path, string folder, string profile, int language) {
    Strict = strict; _userProfile = profile; _started = 1;
    _doorstop = true; _doorstopWhy = ""RuleSecret_Doorstop_FixturePerson837_C:\\FixturePath"";
    _codeState = ""RuleSecret_Code_FixturePerson837""; _driverState = ""RuleSecret_Driver_RTCore64.sys"";
    _scans = 71; _modulesSeen = 72; _sigChecked = 73; _strongFilesThisScan = 74;
    _lastScanTicks = DateTime.Now.Ticks; _lastScanMs = 75; _strongMs = 76;
    AegisRules.Current.HiddenStrong.Any = true;
    AegisRules.Current.HiddenStrong.ShaCount = 77; AegisRules.Current.HiddenStrong.ViCount = 78; AegisRules.Current.HiddenStrong.SignerCount = 79;
    StrongCache[""RuleSecret_Cache""] = ""RuleSecret_Value"";
    _findings = new[] { new Finding((Kind)kind, block, name, path, false, folder) };
    Refusing = Refuses(_findings[0], strict); AnnouncedNotices.Clear(); Chat.Chat.Lines.Clear();
    FoundKeys.Clear(); Found.Clear(); while (PendingLogs.TryDequeue(out _)) {} Add(_findings[0]);
  }
  public static string Redact(string text) => RedactProfile(text);
  public static string RedactNames(string text, string profile, string account) => RedactProfile(text, profile, account);
  public static string Popup() => RefusalText();
  public static string Notice() { AnnounceNotices(); return string.Join(""\n"", Chat.Chat.Lines); }
  public static string Room() { Chat.Chat.Lines.Clear(); TellHostInRoom(new AmongUsClient()); return string.Join(""\n"", Chat.Chat.Lines); }
  public static string Diagnostic() => DiagText();
  public static void Empty(int started) { _findings = Array.Empty<Finding>(); _started = started; }
  public static string LogLine() { PendingLogs.TryDequeue(out var item); return item.Value; }
}";
        string compiler = FindCompiler();
        check("実行中の dotnet の SDK コンパイラーが見つかる", compiler != null, compiler == null ? "見られない: SDK コンパイラーがありません" : null);
        if (compiler == null) return;
        string temp = Path.Combine(Path.GetTempPath(), "selfscan-privacy-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        Type harnessType;
        try
        {
            string cs = Path.Combine(temp, "Harness.cs"), dll = Path.Combine(temp, "Harness.dll");
            File.WriteAllText(cs, harness, new UTF8Encoding(false));
            var start = new ProcessStartInfo("dotnet") { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
            foreach (string arg in new[] { "exec", compiler, "/nologo", "/noconfig", "/nostdlib+", "/target:library", "/out:" + dll, cs }) start.ArgumentList.Add(arg);
            foreach (string reference in ((string)AppContext.GetData("TRUSTED_PLATFORM_ASSEMBLIES")).Split(Path.PathSeparator)) start.ArgumentList.Add("/reference:" + reference);
            using var process = Process.Start(start);
            string output = process.StandardOutput.ReadToEnd() + process.StandardError.ReadToEnd();
            process.WaitForExit();
            check("SelfScan の実際の文の組み立てを試験用に組み立てる", process.ExitCode == 0, output);
            if (process.ExitCode != 0) return;
            harnessType = Assembly.Load(File.ReadAllBytes(dll)).GetType("TestScan", true);
        }
        finally { Directory.Delete(temp, true); }
        object Call(string method, params object[] args) => harnessType.GetMethod(method).Invoke(null, args);

        string Redact(string text) => (string)Call("Redact", text);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\user", 0);
        check("道と大小文字の異なる利用者名を伏せて他の字を残す", Redact(@"C:\Users\USER\Evil_user_USER.dll") == @"%USERPROFILE%\Evil_<USER>_<USER>.dll", null);
        check("道以外の利用者名を繰り返し伏せる", Redact("user-USER-other") == "<USER>-<USER>-other", null);
        check("プロフィールを先に置換し置換後の印は再び伏せない", Redact(@"userC:\Users\USER\userfile C:\Users\user") == @"<USER>%USERPROFILE%\<USER>file %USERPROFILE%", null);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\ab", 0);
        check("2 文字の名前はプロフィールと区切りの間の道だけ伏せる", Redact(@"C:\Users\ab\abc_AB.dll D:\AB\file /ab/AB/end ab xab ab7") == @"%USERPROFILE%\abc_AB.dll D:\<USER>\file /<USER>/<USER>/end ab xab ab7", null);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\q", 0);
        check("1 文字の名前も道の一部分だけ伏せる", Redact(@"C:\Users\Q\file D:/q/file q Q.dll") == @"%USERPROFILE%\file D:/<USER>/file q Q.dll", null);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\xyz", 0);
        check("3 文字の利用者名も単語の途中まで伏せる", Redact("preXyZpost XyZ_xyz.dll") == "pre<USER>post <USER>_<USER>.dll", null);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\alpha\", 0);
        check("末尾に区切りのある道から利用者名を取る", Redact("alpha-ALPHA") == "<USER>-<USER>", null);
        Call("Setup", 0, true, true, "", "", "", @"C:\Users\admin", 0);
        check("英字や数字の前後と両側に隣接しても伏せる", Redact("administrator xadmin admin7 1admin adminZ xAdMiNy 9ADMIN8 EvilMenu_AdMiN.dll (admin) admin-admin") == "<USER>istrator x<USER> <USER>7 1<USER> <USER>Z x<USER>y 9<USER>8 EvilMenu_<USER>.dll (<USER>) <USER>-<USER>", null);
        check("プロフィール直前の名前も伏せる", Redact(@"adminC:\Users\admin\x") == @"<USER>%USERPROFILE%\x", null);
        check("例外とスタックの文字列の途中も伏せる", Redact(@"Exception: xADMINy at adminMethod() in D:\code\admin2.cs:line 7") == @"Exception: x<USER>y at <USER>Method() in D:\code\<USER>2.cs:line 7", null);

        string RedactNames(string text, string profileName, string accountName) => (string)Call("RedactNames", text, profileName, accountName);
        check("数字だけの3文字以上の名前も文章中で伏せる", RedactNames(@"C:\Users\1234\file 01234.dll", @"C:\Users\1234", "1234") == @"%USERPROFILE%\file 0<USER>.dll", null);
        check("数字だけの短い名前は道の中だけ伏せる", RedactNames(@"D:\12\file 12 x12 /12/end", @"C:\Users\12", "12") == @"D:\<USER>\file 12 x12 /<USER>/end", null);
        check("フォルダーとアカウントの異なる名前を両方伏せる", RedactNames(@"C:\Users\FolderName\file AccountName_foldername.dll", @"C:\Users\FolderName", "AccountName") == @"%USERPROFILE%\file <USER>_<USER>.dll", null);
        check("数字だけのアカウント名と異なるフォルダー名を両方伏せる", RedactNames(@"C:\Users\FolderName\file x1234 FolderName", @"C:\Users\FolderName", "1234") == @"%USERPROFILE%\file x<USER> <USER>", null);
        check("プロフィールが取れなくても数字だけのアカウント名を伏せる", RedactNames("x1234.dll", null, "1234") == "x<USER>.dll", null);
        check("プロフィールを取れなくてもアカウント名を伏せる", RedactNames("AccountName.dll", null, "AccountName") == "<USER>.dll", null);
        check("アカウントを取れなくてもフォルダー名を伏せる", RedactNames("FolderName.dll", @"C:\Users\FolderName", null) == "<USER>.dll", null);
        check("名前の片方がもう片方の先頭でも長い方を伏せる", RedactNames("accountname account", @"C:\Users\account", "accountname") == "<USER> <USER>", null);
        check("短いアカウント名と長いフォルダー名をそれぞれの規則で伏せる", RedactNames(@"C:\Users\folder\file /xy/end xy folderxy", @"C:\Users\folder", "xy") == @"%USERPROFILE%\file /<USER>/end xy <USER>xy", null);

        check("短い両名を道の末尾で伏せ、通常の文や名前の一部は残す", RedactNames("D:\\ab /xy \"C:\\AB\" (/XY) /ab. /xy, /ab_suffix /xy-more ab xy", @"C:\Users\ab", "xy") == "D:\\<USER> /<USER> \"C:\\<USER>\" (/<USER>) /<USER>. /<USER>, /ab_suffix /xy-more ab xy", null);
        check("短い両名を文字列末尾でも伏せる", RedactNames(@"D:\ab", @"C:\Users\ab", "xy") == @"D:\<USER>" && RedactNames("/xy", @"C:\Users\ab", "xy") == "/<USER>", null);
        foreach (var names in new[] { (Folder: "ab", Account: "xy"), (Folder: "a", Account: "z") })
        foreach (string name in new[] { names.Folder, names.Account })
        {
            foreach (string ending in new[] { ">", "|", ")", "]", "}", ").", ")]", "\"", "'", " ", "\n", ".", ",", "!", "。", "" })
                check("短い両名の道の末尾と囲み " + name + " " + ending, RedactNames("<D:\\" + name + ending, @"C:\Users\" + names.Folder, names.Account) == "<D:\\<USER>" + ending, null);
            foreach (string suffix in new[] { ".txt", ".tar.gz", ",file", ")file", ").txt", "]file", "}file", "_suffix", "-more", "7" })
                check("短い両名をファイル名の一部では伏せない " + name + suffix, RedactNames("D:\\" + name + suffix, @"C:\Users\" + names.Folder, names.Account) == "D:\\" + name + suffix, null);
            check("短い両名を道の区切りの間で伏せる " + name, RedactNames("D:\\" + name + "\\file", @"C:\Users\" + names.Folder, names.Account) == @"D:\<USER>\file", null);
        }
        foreach (var names in new[] { (Folder: "ab", Account: "xy"), (Folder: "a", Account: "z") })
        foreach (string name in new[] { names.Folder, names.Account })
        foreach (string quote in new[] { "\"", "'" })
        {
            string shortPath = "D:\\" + name;
            check("引用された道の空白を含むファイル名は伏せない " + name + quote,
                RedactNames(quote + shortPath + " notes.txt" + quote, @"C:\Users\" + names.Folder, names.Account) == quote + shortPath + " notes.txt" + quote, null);
            check("引用された道の終わりの名前は伏せる " + name + quote,
                RedactNames(quote + shortPath + quote, @"C:\Users\" + names.Folder, names.Account) == quote + @"D:\<USER>" + quote, null);
            check("引用された道の途中の名前は伏せる " + name + quote,
                RedactNames(quote + shortPath + @"\file name.txt" + quote, @"C:\Users\" + names.Folder, names.Account) == quote + @"D:\<USER>\file name.txt" + quote, null);
        }
        check("引用された道でも3文字の名前は伏せる", RedactNames("\"D:\\abc notes.txt\"", @"C:\Users\abc", "abc") == "\"D:\\<USER> notes.txt\"", null);
        const string user = "FixturePerson837";
        const string profile = @"C:\Users\FixturePerson837";
        const string path = @"C:\Users\FixturePerson837\AppData\Roaming\x\EvilMenu.dll";
        const string folder = @"C:\Users\FixturePerson837\AppData\Roaming\x";
        string[] forbidden = { user, profile, path, folder, "EvilMenu", "RTCore64.sys", "%USERPROFILE%", "RuleSecret", @"C:\FixturePath" };
        string[] diagRules = { "doorstop", "winhttp", "sigChecked", "sha=", "vi=", "signer=", "modules=", "strong:", "cached=", "lastScanRead=", "code:", "drivers:", "scans=", "last=" };
        var kinds = Enum.GetNames(harnessType.GetNestedType("Kind"));
        var fixes = new Dictionary<string, string> {
            ["Doorstop"] = "selfscan.fix.doorstop", ["Duplicate"] = "selfscan.fix.duplicate.anonymous",
            ["Plugin"] = "selfscan.fix.plugins.anonymous", ["Patcher"] = "selfscan.fix.plugins.anonymous",
            ["ProxyDll"] = "selfscan.fix.proxy.anonymous", ["CodePatch"] = "selfscan.fix.code"
        };
        string[] languages = { "ja.json", "en.json", "zh-CN.json" };
        for (int language = 0; language < languages.Length; language++)
        {
            using var translations = JsonDocument.Parse(File.ReadAllText(Path.Combine(repo, "lang", languages[language]), Encoding.UTF8));
            var table = translations.RootElement.EnumerateObject().ToDictionary(p => p.Name, p => p.Value.GetString(), StringComparer.Ordinal);
            Call("SetTranslations", table);
            for (int kind = 0; kind < kinds.Length; kind++)
            foreach (bool block in new[] { true, false })
            foreach (bool strict in new[] { true, false })
            {
                string label = languages[language] + " " + kinds[kind] + " block=" + block + " strict=" + strict;
                string name = kinds[kind] == "Driver" ? "RTCore64.sys" : "EvilMenu_" + user + ".dll";
                Call("Setup", kind, block, strict, name, path, folder, profile, language);
                string popup = (string)Call("Popup"), notice = (string)Call("Notice"), room = (string)Call("Room"), diag = (string)Call("Diagnostic");
                foreach (var output in new[] { ("窓", popup), ("知らせ", notice), ("部屋内", room), ("diag", diag) })
                {
                    string withoutFixedLog = output.Item2.Replace(@"BepInEx\LogOutput.log", "", StringComparison.Ordinal);
                    check(label + " " + output.Item1 + " に検出物の名と道がない", !forbidden.Any(x => output.Item2.Contains(x, StringComparison.OrdinalIgnoreCase)) && !withoutFixedLog.Contains('\\'), output.Item2);
                }
                if (block && strict)
                {
                    string key = fixes.TryGetValue(kinds[kind], out var fix) ? fix : "selfscan.refuse.generic";
                    string expected = translations.RootElement.GetProperty(key).GetString();
                    check(label + " 種類の直し方", popup.Contains(expected, StringComparison.Ordinal), popup);
                }
                if (!block)
                {
                    string noticeKey = kinds[kind] == "Driver" ? "selfscan.notice.driver.anonymous" : "selfscan.notice.dll.anonymous";
                    check(label + " 種類に対応する止めない知らせ", notice == translations.RootElement.GetProperty(noticeKey).GetString(), notice);
                }
                check(label + " 部屋内の通知が出る", room.Length > 0, room);
                check(label + " diag が状態を表示", diag.StartsWith("selfscan: ", StringComparison.Ordinal), diag);
                string state = block ? (strict || kinds[kind] == "Plugin" || kinds[kind] == "Patcher" || kinds[kind] == "CheatDll" || kinds[kind] == "HiddenCheat" ? "BLOCK (hosting refused)" : "WARN (hosting allowed)") : "ok";
                check(label + " diag は状態と検出件数だけ", diag == "selfscan: " + state + " blocking=" + (block ? 1 : 0) + " notices=" + (block ? 0 : 1), diag);
                check(label + " diag に見分け方の決まりがない", !diagRules.Any(x => diag.Contains(x, StringComparison.OrdinalIgnoreCase)), diag);
                string log = (string)Call("LogLine");
                check(label + " 記録に利用者名がない", !log.Contains(user, StringComparison.OrdinalIgnoreCase), log.Contains(user, StringComparison.OrdinalIgnoreCase) ? "試験用の利用者名が残った" : null);
                check(label + " 記録の道を置換", log.Contains("%USERPROFILE%", StringComparison.Ordinal) && !log.Contains(profile, StringComparison.OrdinalIgnoreCase), null);
                Call("Setup", kind, block, strict, "EvilMenu.dll", path.ToUpperInvariant(), folder, profile, language);
                log = (string)Call("LogLine");
                check(label + " 記録の大文字の道を置換", log.Contains("%USERPROFILE%", StringComparison.Ordinal) && !log.Contains(user, StringComparison.OrdinalIgnoreCase), null);
                Call("Setup", kind, block, strict, "EvilMenu.dll", "", folder, profile, language);
                log = (string)Call("LogLine");
                check(label + " 記録のフォルダーを置換", log.Contains("%USERPROFILE%", StringComparison.Ordinal) && !log.Contains(user, StringComparison.OrdinalIgnoreCase), null);
            }
            foreach (int started in new[] { 0, 1 })
            {
                Call("Empty", started);
                string diag = (string)Call("Diagnostic");
                check(languages[language] + " 値入りの未開始・正常状態も状態と件数だけ", diag == "selfscan: " + (started == 0 ? "not started" : "ok") + " blocking=0 notices=0", diag);
            }
            string red = translations.RootElement.GetProperty("menu.status.refusing").GetString();
            string display = MenuStatusCore.BuildText(true, false, "0.5.7", 2026, "", "", false, "", false, "", true, red);
            check(languages[language] + " 右下の赤字に検出物の名と道がない", display.Contains("<color=#ff4040>") && !forbidden.Any(x => display.Contains(x, StringComparison.OrdinalIgnoreCase)), display);
        }
    }
    private static string FindCompiler()
    {
        try
        {
            var start = new ProcessStartInfo("dotnet") { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
            start.ArgumentList.Add("--list-sdks");
            using var process = Process.Start(start);
            string output = process.StandardOutput.ReadToEnd();
            string error = process.StandardError.ReadToEnd();
            process.WaitForExit();
            if (process.ExitCode != 0) return null;
            foreach (string line in Enumerable.Reverse(output.Split('\n')))
            {
                int space = line.IndexOf(' '), open = line.LastIndexOf('['), close = line.LastIndexOf(']');
                if (space <= 0 || open < space || close <= open) continue;
                string candidate = Path.Combine(line.Substring(open + 1, close - open - 1), line.Substring(0, space), "Roslyn", "bincore", "csc.dll");
                if (File.Exists(candidate)) return candidate;
            }
        }
        catch (Exception) { }
        return null;
    }
}

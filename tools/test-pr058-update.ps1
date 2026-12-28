# 0.5.8 の配布・展開・初回起動を仮のフォルダーだけで試す。通信、署名、ゲーム本体は不要。
param([switch]$SimulateReplace)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)
$ok = 0
$ng = 0
$files = @('ja.json', 'zh-CN.json', 'en.json')

function Test-Result([bool]$condition, [string]$label) {
    if ($condition) { $script:ok++ }
    else { $script:ng++; Write-Host "NG $label" }
}

# ランチャーの画面や配布台本の本体は動かさず、指定した処理だけを読み込む。
function Get-Functions([string]$source, [string[]]$names) {
    $ast = [Management.Automation.Language.Parser]::ParseInput($source, [ref]$null, [ref]$null)
    foreach ($name in $names) {
        $item = $ast.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
        }
        if (!$item) { throw "関数がありません $name" }
        $item.Extent.Text
    }
}
function Get-Block([string]$source, [string]$start, [string]$end) {
    $from = $source.IndexOf($start, [StringComparison]::Ordinal)
    if ($from -lt 0) { throw "開始位置がありません $start" }
    $to = $source.IndexOf($end, $from, [StringComparison]::Ordinal)
    if ($to -lt 0) { throw "終了位置がありません $end" }
    return [scriptblock]::Create($source.Substring($from, $to - $from))
}

# 実際の Lang.Load、LangCore、埋め込みの辞書と履歴を使う。ゲーム側の接点だけを置き換える。
function Import-TestLang {
    $stub = Join-Path $work 'Game.cs'
    [IO.File]::WriteAllText($stub, @'
namespace BepInEx { public static class Paths { public static string BepInExRootPath; } }
namespace PocketRoles.Core {
    static class Options { public static string Language => "ja"; }
    static class GameLanguage { public static string Code => "ja"; }
    class Game {
        public static Game Info(byte id) => null;
        public string Puid => null;
        public string FriendCode => null;
    }
    public class PocketRolesPlugin {
        public static PocketRolesPlugin Logger { get; } = new PocketRolesPlugin();
        public static int Warnings { get; set; }
        public static string Notice => Lang.LoadNotice;
        public static bool RejectsEmbedded(string json) {
            try { Lang.ParseEmbeddedJson(json); return false; }
            catch (System.FormatException) { return true; }
        }
        public void LogInfo(string message) {}
        public void LogWarning(string message) { Warnings++; }
        public void LogError(string message) { Warnings++; }
    }
    public static class TestSwap {
        public static bool StopHistory { get; set; }
        public static void Replace(string tmp, string path, string backup) {
            if (StopHistory && path.EndsWith("defaults-applied.txt")) throw new System.IO.IOException();
            System.IO.File.Copy(tmp, path, true);
            System.IO.File.Delete(tmp);
        }
    }
}
'@, $utf8)
    $env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
    $env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'
    $env:DOTNET_NOLOGO = '1'
    $env:DOTNET_GENERATE_ASPNET_CERTIFICATE = 'false'
    $env:DOTNET_CLI_HOME = $work
    $env:DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE = '1'
    $env:TEMP = $work
    $env:TMP = $work
    $sdk = dotnet --list-sdks | Select-Object -Last 1
    if ($sdk -notmatch '^(\S+) \[(.+)\]$') { throw 'SDK が見つかりません' }
    $compiler = Join-Path $Matches[2] "$($Matches[1])\Roslyn\bincore\csc.dll"
    $refs = @([object].Assembly, [Uri].Assembly, [Linq.Enumerable].Assembly) | ForEach-Object { '/r:' + $_.Location }
    $resources = ($files + 'defaults-history.tsv') | ForEach-Object { "/resource:$root\lang\$_,PocketRoles.lang.$_" }
    $lang = "$root\src\Core\Lang.cs"
    if ($SimulateReplace) {
        # 囲いの中では File.Replace の権限で止まる。試験用の写しで最後の差し替えだけ代用する。
        $source = [IO.File]::ReadAllText($lang)
        if (!$source.Contains('File.Replace(tmp, path, null)')) { throw '差し替え箇所が見つかりません' }
        $lang = Join-Path $work 'Lang.cs'
        [IO.File]::WriteAllText($lang, $source.Replace('File.Replace(tmp, path, null)', 'TestSwap.Replace(tmp, path, null)'), $utf8)
    }
    dotnet exec $compiler /nologo /noconfig /nostdlib+ /target:library /warnaserror+ "/out:$dll" @refs @resources $stub $lang "$root\src\Core\LangCore.cs"
    if ($LASTEXITCODE) { throw '言語処理の組み立てに失敗しました' }
    [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($dll))
}

function Test-LangProtection {
    $base = Join-Path $work '辞書'
    [BepInEx.Paths]::BepInExRootPath = $base
    $dir = Join-Path $base 'PocketRoles\lang'
    $ja = Join-Path $dir 'ja.json'
    $zh = Join-Path $dir 'zh-CN.json'
    $history = Join-Path $dir 'defaults-applied.txt'
    [PocketRoles.Core.Lang]::Load()
    $default = [PocketRoles.Core.Lang]::Lookup('ja', 'win.crew')
    $current = [PocketRoles.Core.Lang]::Lookup('zh', 'role.madmate.name')
    $complete = [IO.File]::ReadAllText($history)
    Test-Result ($default -and $current -and $complete.Contains('zh-CN.json')) '初回作成'
    $prior = $complete -replace '\t[0-9]+', "`t1"
    $edit = '{"win.crew":"自分の文"}'
    $bad = @(
        '', ($edit + '}'), ($edit + '余分'), '{"win.crew":null}', '{"x":{}}', '{"x":[]}', '{"x":false}',
        '{"x":"a" "y":"b"}', '{,"x":"a"}', '{"x":"a",}', '{"x":"\q"}',
        '{"x":"\uD800"}', '{"x":"\u+123"}', "{`"x`":`"\u123`0`"}", "{`"x`":`"a`nb`"}"
    )
    $cases = @(foreach ($s in $bad) { ,$utf8.GetBytes($s) })
    $cases += ,([Text.Encoding]::GetEncoding(932).GetBytes($edit))
    $cases += ,([byte[]]([Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($edit)))
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $bytes = $cases[$i]
        [IO.File]::WriteAllText($history, $prior, $utf8)
        [IO.File]::WriteAllBytes($ja, $bytes)
        [PocketRoles.Core.PocketRolesPlugin]::Warnings = 0
        [PocketRoles.Core.Lang]::Load()
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([Convert]::ToBase64String([IO.File]::ReadAllBytes($ja)) -ceq [Convert]::ToBase64String($bytes) -and
            [IO.File]::ReadAllText($history) -ceq $prior) "1・2 原本と履歴を維持 $i"
        Test-Result ([PocketRoles.Core.Lang]::Lookup('ja', 'win.crew') -ceq $default -and
            [PocketRoles.Core.PocketRolesPlugin]::Warnings -eq 2 -and [PocketRoles.Core.PocketRolesPlugin]::Notice.Contains('ja.json')) "1・2 内蔵文、毎回警告1行と案内 $i"
    }
    [IO.File]::WriteAllText($history, $prior, $utf8)
    [IO.File]::WriteAllText($ja, $edit, [Text.UTF8Encoding]::new($true))
    $lock = [IO.File]::Open($ja, 'Open', 'Read', 'None')
    try {
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([PocketRoles.Core.Lang]::Lookup('ja','win.crew') -ceq $default -and
            [PocketRoles.Core.PocketRolesPlugin]::Notice.Contains('ja.json') -and [IO.File]::ReadAllText($history) -ceq $prior) '2 読取不可'
    } finally { $lock.Dispose() }
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([PocketRoles.Core.Lang]::Lookup('ja','win.crew') -ceq '自分の文' -and ![PocketRoles.Core.PocketRolesPlugin]::Notice -and
        [IO.File]::ReadAllBytes($ja)[0] -eq 0xef) '2 読取復帰と UTF-8 BOM 維持'

    $old = '内鬼狂粉'
    $restored = '{"role.madmate.name":"' + $old + '"}'
    [IO.File]::WriteAllText($zh, $restored, $utf8)
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $old) '3 適用後に手で戻した文を維持'
    $valid = [IO.File]::ReadAllText($zh)
    $prefix = "en.json`t1`nja.json`t1`n"
    foreach ($broken in '', '#', "zh-CN.json`t", "zh-CN.json`t1", "zh-CN.json`t1`0`n", "zh-CN.json`t0`n", "bad.json`t1`n") {
        [IO.File]::WriteAllText($zh, $valid, $utf8)
        [IO.File]::WriteAllText($history, $broken, $utf8)
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([IO.File]::ReadAllText($zh) -ceq $valid -and [IO.File]::ReadAllText($history) -ceq $broken -and
            [PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $old) '3 有効行のない履歴では旧文置換と記録を保留'
    }
    [IO.File]::WriteAllText($zh, $valid, $utf8)
    [IO.File]::WriteAllBytes($history, [byte[]](0xff,0x0a))
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([IO.File]::ReadAllText($zh) -ceq $valid -and [IO.File]::ReadAllBytes($history).Length -eq 2) '3 履歴の文字コード不良'
    [IO.File]::WriteAllText($zh, $valid, $utf8)
    [IO.File]::WriteAllText($history, $complete, $utf8)
    $lock = [IO.File]::Open($history, 'Open', 'Read', 'None')
    try {
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([IO.File]::ReadAllText($zh) -ceq $valid -and [PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $old) '3 履歴の排他使用中'
    } finally { $lock.Dispose() }
    if ($SimulateReplace) {
        [IO.File]::WriteAllText($history, $prior, $utf8)
        [PocketRoles.Core.TestSwap]::StopHistory = $true
        try { [PocketRoles.Core.Lang]::Load() } finally { [PocketRoles.Core.TestSwap]::StopHistory = $false }
        Test-Result ([IO.File]::ReadAllText($history) -ceq $prior -and ![IO.Directory]::GetFiles($dir, '*.tmp').Length) '3 履歴の差し替え失敗時も元の履歴を維持'
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([IO.File]::ReadAllText($history) -ceq $complete) '3 次の読込で履歴の保存を再試行'
    }
    [IO.File]::Delete($history)
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $current -and [IO.File]::ReadAllText($history) -ceq $complete) '3 初回は旧文を更新し履歴を作る'

    # v0.5.5・v0.5.6 は読めた言語だけを記録した。途中で切れた行は世代の数字も信用しない。
    foreach ($partial in "ja.json`t1`n", $prefix, ($prefix + "zh-CN.json`t"), ($prefix + "zh-CN.json`t1"),
        ($prefix + "zh-CN.json`t1`0`n"), ($prefix + "zh-CN.json`t0`n"), ("bad.json`t1`n" + $prefix)) {
        [IO.File]::WriteAllText($zh, $valid, $utf8)
        [IO.File]::WriteAllText($history, $partial, $utf8)
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $current -and
            [IO.File]::ReadAllText($history) -ceq $complete) '4 履歴のない言語の旧文を更新し3言語分を記録'
    }
    foreach ($partial in "zh-CN.json`t1`n", "破損`nzh-CN.json`t1`n破損`n") {
        [IO.File]::WriteAllText($zh, $valid, $utf8)
        [IO.File]::WriteAllText($history, $partial, $utf8)
        [PocketRoles.Core.Lang]::Load()
        Test-Result ([IO.File]::ReadAllText($zh) -ceq $valid -and
            [IO.File]::ReadAllText($history) -ceq $complete) '4 正しい行の世代を守り、適用後に手で戻した文を維持'
    }
    [IO.File]::WriteAllText($history, "zh-CN.json`t1`nzh-CN.json`t99`nzh-CN.json`t2`n", $utf8)
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([IO.File]::ReadAllText($history) -ceq ($complete -replace 'zh-CN\.json\t[0-9]+', "zh-CN.json`t99")) '4 重複した履歴は最大の世代を維持'

    # v0.4.6 と同じ順で help.host.8 が重なる3辞書。旧文を更新した後の再読込も通す。
    $samples = @{ 'ja.json' = @('観戦','自分の案内'); 'zh-CN.json' = @('观战','我的引导'); 'en.json' = @('Spectating','My guide') }
    foreach ($file in $files) {
        $pair = $samples[$file]
        $json = '{"help.host.8":"' + $pair[0] + '", "help.host.8":"' + $pair[1] + '", "role.madmate.name":"' + $old + '"}'
        Test-Result ([PocketRoles.Core.PocketRolesPlugin]::RejectsEmbedded($json)) "3 内蔵の重複鍵は拒否 $file"
        [IO.File]::WriteAllText((Join-Path $dir $file), $json, $utf8)
    }
    [IO.File]::WriteAllText($history, $prefix, $utf8)
    [PocketRoles.Core.PocketRolesPlugin]::Warnings = 0
    foreach ($pass in 1, 2) {
        [PocketRoles.Core.Lang]::Load()
        foreach ($file in $files) {
            $code = [IO.Path]::GetFileNameWithoutExtension($file)
            $pair = $samples[$file]
            Test-Result ([PocketRoles.Core.Lang]::Lookup($code,'help.host.8') -ceq $pair[1] -and
                [IO.File]::ReadAllText((Join-Path $dir $file)).Contains('"help.host.8":"' + $pair[0] + '", "help.host.8":"' + $pair[1] + '"')) "3・4 後の編集文を使い、両方とも保持 $file $pass"
        }
        Test-Result (![PocketRoles.Core.PocketRolesPlugin]::Warnings -and ![PocketRoles.Core.PocketRolesPlugin]::Notice -and
            [PocketRoles.Core.Lang]::Lookup('zh','role.madmate.name') -ceq $current) "3・4 履歴のない言語も旧文だけを更新し警告なし $pass"
    }

    $base = Join-Path $work '移行'
    [BepInEx.Paths]::BepInExRootPath = $base
    $legacy = Join-Path $base 'HostRoles\lang'
    $dir = Join-Path $base 'PocketRoles\lang'
    Ensure-Dir $legacy
    Ensure-Dir $dir
    foreach ($file in $files) { [IO.File]::WriteAllText((Join-Path $legacy $file), ('{"win.crew":"旧-' + $file + '"}'), $utf8) }
    [IO.File]::WriteAllText((Join-Path $dir 'ja.json'), $edit, $utf8)
    $lock = [IO.File]::Open((Join-Path $legacy 'en.json'), 'Open', 'Read', 'None')
    try {
        [PocketRoles.Core.Lang]::Load()
        Test-Result (!(Test-Path (Join-Path $dir 'en.json')) -and !(Test-Path (Join-Path $dir 'hostroles-migrated.txt'))) '推奨1 移行失敗中は既定文と完了印を作らない'
    } finally { $lock.Dispose() }
    [PocketRoles.Core.Lang]::Load()
    Test-Result ([PocketRoles.Core.Lang]::Lookup('ja','win.crew') -ceq '自分の文') '推奨1 移行先の編集を維持'
    Test-Result ([PocketRoles.Core.Lang]::Lookup('en','win.crew') -ceq '旧-en.json' -and
        [PocketRoles.Core.Lang]::Lookup('zh','win.crew') -ceq '旧-zh-CN.json') '推奨1 中断後に残りの言語を移行'
    [IO.File]::Delete((Join-Path $dir 'en.json'))
    [PocketRoles.Core.Lang]::Load()
    Test-Result ((Test-Path (Join-Path $dir 'hostroles-migrated.txt')) -and [PocketRoles.Core.Lang]::Lookup('en','win.crew') -cne '旧-en.json') '推奨1 完了後は再移行しない'
}

Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$release = [IO.File]::ReadAllText((Join-Path $root 'build-release.ps1'))
$launcher = [IO.File]::ReadAllText((Join-Path $root 'PocketRolesLauncher.ps1'))
. ([scriptblock]::Create((Get-Functions $release @('Copy-Into','Copy-IntoNew','Get-RelFiles','Get-ModZipRank','New-ModZip')) -join "`n"))
. ([scriptblock]::Create((Get-Functions $launcher @('Ensure-Dir','Expand-ZipOver','Test-ZipHas','Test-ModZipContents',
    'Get-ModExtractionMarkerPath','Test-ModExtractionPending','Install-ModZip','Install-ModDir')) -join "`n"))
# 画面、設定保存、BepInEx 本体の検査は対象外。MOD の展開と DLL の一致検査は本物を通す。
function Log {}
function T {}
function Pump {}
function Get-DllVersionString { '0.5.8' }
function Clear-BepMarker {}
function Complete-BepExtraction { $true }
function Finish-ModInstall { $true }

$work = Join-Path $PSScriptRoot ('pr058-test-' + [guid]::NewGuid().ToString('N'))
$created = New-Item -Path $work -ItemType Directory
try {
    $dll = Join-Path $work 'PocketRoles.dll'
    Import-TestLang
    Test-LangProtection
    $rules = [IO.File]::ReadAllText((Join-Path $root 'src\Net\AegisRules.cs'))
    Test-Result ($rules -cmatch 'const int MinDefinitionsVersion\s*=\s*7\s*;') '定義の下限は 7'
    $modStage = Join-Path $work 'stage'
    $zip = Join-Path $work 'PocketRoles-0.5.8.zip'
    $stageFiles = Get-Block $release 'Copy-IntoNew $dll ' 'foreach ($n in @(''README.md'''
    & $stageFiles
    [IO.File]::WriteAllText((Join-Path $modStage 'winhttp.dll'), 'fixture')
    New-ModZip $modStage $zip
    $za = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $names = @($za.Entries | ForEach-Object { $_.FullName })
        Test-Result (!($names -like 'BepInEx/PocketRoles/lang/*')) '旧ランチャーで編集用の場所を上書きしない'
        foreach ($file in $files) {
            Test-Result ($names -ccontains "BepInEx/PocketRoles/lang-defaults/$file") "配布用の既定文 $file"
        }
        Test-Result ($names[-2] -ceq 'winhttp.dll' -and $names[-1] -ceq 'BepInEx/plugins/PocketRoles.dll') '末尾の順序'
        $checkZip = Get-Block $release '$iWin = [Array]::IndexOf($names' '# (B4)'
        & $checkZip
        $refused = $false
        try { & { $names = @('BepInEx/PocketRoles/lang/ja.json') + $names; & $checkZip } }
        catch { $refused = $_.Exception.Message.Contains('利用者の言語ファイル') }
        Test-Result $refused '誤って編集用の場所に配布した場合は同梱検査で止まる'
    } finally { $za.Dispose() }

    foreach ($mode in '0.5.7 から更新','0.5.8 新規','0.5.8 再導入') {
        $script:Modded = Join-Path $work $mode
        $script:DllPath = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
        [BepInEx.Paths]::BepInExRootPath = Join-Path $script:Modded 'BepInEx'
        $target = Join-Path $script:Modded 'BepInEx\PocketRoles\lang'
        $fresh = $mode -eq '0.5.8 新規'
        if ($mode -eq '0.5.8 再導入') {
            Test-Result (Install-ModZip $zip) '再導入前の初回展開'
            [PocketRoles.Core.Lang]::Load()
        }
        if (!$fresh) {
            Ensure-Dir $target
            foreach ($file in $files) {
                [IO.File]::WriteAllText((Join-Path $target $file), ('{"win.crew":"編集済み-' + $file + '","custom":"保持"}'), $utf8)
            }
        }
        if ($mode -eq '0.5.7 から更新') {
            # 旧ランチャーの除外対象は設定と完了印だけ。
            [void](Expand-ZipOver $zip $script:Modded @('BepInEx\config\', 'BepInEx\pocketroles-bep-complete.txt'))
        } else {
            Test-Result (Install-ModZip $zip) "$mode 展開"
        }
        Test-Result (Test-ModZipContents $zip $script:DllPath) "$mode DLL の更新"
        Test-Result ((Test-Path $target) -ne $fresh) "$mode 起動前の編集用フォルダー"
        [PocketRoles.Core.Lang]::Load()
        foreach ($file in $files) {
            $path = Join-Path $target $file
            $default = [IO.File]::ReadAllText((Join-Path $root "lang\$file")) | ConvertFrom-Json
            $actual = [IO.File]::ReadAllText($path) | ConvertFrom-Json
            $want = if ($fresh) { $default.'win.crew' } else { "編集済み-$file" }
            $code = [IO.Path]::GetFileNameWithoutExtension($file)
            Test-Result ($actual.'win.crew' -ceq $want -and [PocketRoles.Core.Lang]::Lookup($code, 'win.crew') -ceq $want) "$mode 本文 $file"
            Test-Result ($actual.'menu.panel.client' -ceq $default.'menu.panel.client') "$mode 不足分 $file"
            if (!$fresh) { Test-Result ($actual.custom -ceq '保持') "$mode 独自項目 $file" }
        }
    }

    # 旧形式の zip と展開済みフォルダーを新ランチャーに渡す。
    $script:Here = $modStage
    $legacy = Join-Path $modStage 'BepInEx\PocketRoles\lang'
    Ensure-Dir $legacy
    foreach ($file in $files) { [IO.File]::WriteAllText((Join-Path $legacy $file), '{}') }
    $oldZip = Join-Path $work 'legacy.zip'
    New-ModZip $modStage $oldZip
    foreach ($form in 'zip','フォルダー') {
        $done = if ($form -eq 'zip') { Install-ModZip $oldZip } else { Install-ModDir (Join-Path $modStage 'BepInEx\plugins\PocketRoles.dll') }
        Test-Result $done "旧形式 $form の展開"
        foreach ($file in $files) {
            Test-Result ([IO.File]::ReadAllText((Join-Path $target $file)).Contains("編集済み-$file")) "旧形式 $form の保持 $file"
        }
    }
} finally {
    $dir = (Resolve-Path -LiteralPath $created.FullName).ProviderPath
    if ($dir -ne [IO.Path]::GetFullPath($work) -or $created.Name -notmatch '^pr058-test-[0-9a-f]{32}$') { throw '一時フォルダーの場所が違います' }
    [IO.Directory]::Delete($dir, $true)
}
Write-Output "ok $ok  NG $ng"
if ($ng) { exit 1 }

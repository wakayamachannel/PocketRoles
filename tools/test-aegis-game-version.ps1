# Aegis のトレイ (aegis\Aegis.ps1) の、ゲームの版の判定だけを点検する。Aegis.ps1 は実行しない。
# build-release.ps1 も、公開用の zip を作る前にこれを回す。git の履歴も、この PC のゲームも使わない (どこでも同じ結果になる)。
param(
    # 崩した写しを渡して、試験が落ちるかを見る時に使う。省くと aegis\Aegis.ps1。
    [string]$Aegis
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
if (!$Aegis) { $Aegis = Join-Path $root 'aegis\Aegis.ps1' }
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$ok = 0
$ng = 0

function Test-Result([bool]$Passed, [string]$Name, [string]$Reason) {
    if ($Passed) {
        $script:ok++
    } else {
        $script:ng++
        Write-Output "NG $Name  $Reason"
    }
}

function Import-AegisSource([string]$Path) {
    $lines = [IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Path).Path, $utf8)
    $start = [Array]::IndexOf($lines, '$source = @''')
    $end = [Array]::IndexOf($lines, "'@", $start + 1)
    if ($start -lt 0 -or $end -le $start + 1) { throw 'Aegis.ps1 の C# の範囲を特定できません。' }
    $source = $lines[($start + 1)..($end - 1)] -join "`r`n"
    Add-Type -TypeDefinition $source -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing', 'System.Core') -Language CSharp -ErrorAction Stop
}

# 版の抽出結果と、ゲームの行が返す表示の両方を決めておく。
$cases = @(
    @{ Name = '2026.9.29';  Version = '2026.9.29'; Key = 'game.other' }
    @{ Name = '2026.12.1';  Version = '2026.12.1'; Key = 'game.ok' }
    foreach ($v in '2026.12.2', '2026.12.10', '2026.12.01', '2026.1.21', '2026.8.18', '2026.9.28', '2027.12.1') {
        @{ Name = $v; Version = $v; Key = 'game.other' }
    }
    @{ Name = 'Among Us.exe なし'; Version = '2026.12.1'; Key = 'game.none' }
    @{ Name = 'globalgamemanagers なし'; Key = 'game.nover'; Missing = $true }
    @{ Name = '空ファイル'; Key = 'game.nover'; Empty = $true }
    @{ Name = '版の字なし'; Key = 'game.nover'; Text = 'no version' }
    @{ Name = '2022. のみ'; Key = 'game.nover'; Text = '2022.3.44' }
    @{ Name = '2026.12.1.0'; Text = '2026.12.1.0'; Version = '2026.12.1'; Key = 'game.ok' }
    @{ Name = '2026.12.1S'; Text = '2026.12.1S'; Version = '2026.12.1'; Key = 'game.ok' }
    @{ Name = '2026.12.100'; Text = '2026.12.100'; Key = 'game.nover' }
    @{ Name = '旧→新'; Text = '2022.3.44 2026.9.29 2026.12.1'; Version = '2026.9.29'; Key = 'game.other' }
    @{ Name = '新→旧'; Text = '2022.3.44 2026.12.1 2026.9.29'; Version = '2026.12.1'; Key = 'game.ok' }
    @{ Name = '2026.12.1s'; Key = 'game.nover'; Text = '2026.12.1s' }
    @{ Name = '2026.12.1a'; Key = 'game.nover'; Text = '2026.12.1a' }
)

function New-GameFiles([string]$Dir, [hashtable]$Case) {
    $data = Join-Path $Dir 'Among Us_Data'
    $null = [IO.Directory]::CreateDirectory($data)
    if ($Case.Key -ne 'game.none') {
        [IO.File]::WriteAllBytes((Join-Path $Dir 'Among Us.exe'), [byte[]]@())
    }
    if ($Case['Missing']) { return }
    $text = if ($Case.ContainsKey('Text')) { $Case.Text } else { $Case['Version'] }
    $contents = if ($Case['Empty']) { '' } else { "2022.3.44f1`0$text`02022.3.44f1" }
    [IO.File]::WriteAllText((Join-Path $data 'globalgamemanagers'), $contents, [Text.Encoding]::ASCII)
}

function Test-GameRows([string]$Games) {
    for ($i = 0; $i -lt $cases.Count; $i++) {
        New-GameFiles (Join-Path $Games "$i") $cases[$i]
    }
    $supported = [AegisApp.Scanner]::SupportedGames
    $display = '2026.12.1'
    Test-Result ($supported.Count -eq 1 -and $supported[0] -ceq $display) '対応版の一覧' "期待 $display 結果 $supported"
    $plugin = [IO.File]::ReadAllText((Join-Path $root 'src\PocketRolesPlugin.cs'), $utf8)
    $mod = [regex]::Match($plugin, 'const string SupportedGameVersion\s*=\s*"([^"]+)"').Groups[1].Value
    Test-Result ($supported -ccontains $mod) 'MOD の対応版が一覧にある' "MOD [$mod] 一覧 $supported"
    Write-Output '場  判定（ja / zh-CN / en）'
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $case = $cases[$i]
        $dir = Join-Path $Games "$i"
        $name = $case.Name
        $v = [AegisApp.Scanner]::GameVersion($dir)
        Test-Result ([object]::Equals($v, $case['Version'])) "GameVersion $name" "期待 [$($case['Version'])] 結果 [$v]"

        # 版が読めない時は止めない (game.nover)。実行ファイルが無い時と、対応版でない時は「合わない」にする。
        $want = $case.Key -in 'game.ok', 'game.nover'
        $results = @()
        foreach ($lang in 'ja', 'zh-CN', 'en') {
            [AegisApp.S]::Lang = $lang
            $detail = switch ($case.Key) {
                'game.ok'    { [AegisApp.S]::Get($case.Key, $case.Version) }
                'game.other' { [AegisApp.S]::Get($case.Key, $case.Version, $display) }
                default      { [AegisApp.S]::Get($case.Key) }
            }
            $row = [AegisApp.Check]::new()
            $pass = [AegisApp.Scanner]::GameRow($row, $dir)
            $same = [string]::Equals($row.Detail, $detail, [StringComparison]::Ordinal)
            $valid = $pass -eq $want -and $same
            Test-Result $valid "$name $lang $($case.Key)" "期待 $want [$detail] 結果 $pass [$($row.Detail)]"
            $results += $pass
        }
        Write-Output "$name  $($results -join ' / ')"
    }
}

function Test-Scope {
    $mod = [AegisApp.Scope]::OfMod('0.5.7')
    $proposed = [AegisApp.Scope]::ParseMinMod('minmod = 0.5.8')
    $lines = [System.Collections.Generic.List[AegisApp.Scope+MinMod]]::new()
    $lines.Add($proposed)
    $both = [System.Collections.Generic.List[AegisApp.Scope+MinMod]]::new()
    $both.Add([AegisApp.Scope]::ParseMinMod('minmod = 0.5.6'))
    $both.Add($proposed)
    foreach ($version in '2026.12.1', '2026.9.29', '?') {
        $game = [AegisApp.Scope]::OfGame($version)
        # PowerShell は string 引数の $null を空文字に変える。条件なしは C# の Evaluate と同じ null を渡す。
        $cond = if ($null -eq $proposed.Cond) { [NullString]::Value } else { $proposed.Cond }
        $applies = [AegisApp.Scope]::Eval($cond, $mod, $game)
        $single = [AegisApp.Scope]::Evaluate($lines, $mod, $game, $null)
        $combined = [AegisApp.Scope]::Evaluate($both, $mod, $game, $null)
        $valid = $null -eq $proposed.Cond -and $applies -eq 1 -and $single.State -ceq 'below' -and [string]$single.Floor -ceq '0.5.8' -and
            $combined.State -ceq 'below' -and [string]$combined.Floor -ceq '0.5.8'
        $message = "条件 $applies 提案のみ $($single.State) 既存行と合わせた下限 $($combined.Floor)"
        Test-Result $valid "minmod $version" $message
        Write-Output "minmod $version  $message"
    }

    $vectors = Join-Path $root 'tests\aegis-scope-vectors.txt'
    $count = 0
    $codes = @{ T = 1; F = 0; U = 2 }
    foreach ($line in [IO.File]::ReadAllLines($vectors, $utf8)) {
        if (!$line.StartsWith("cond`t")) { continue }
        $f = $line.Split("`t")
        if ($f.Length -ne 5 -or !$codes.ContainsKey($f[4])) { throw "cond の形が違います。 $line" }
        $cond = if ($f[1] -ceq '-') { '' } else { $f[1] }
        $actual = [AegisApp.Scope]::Eval($cond, [AegisApp.Scope]::OfMod($f[2]), [AegisApp.Scope]::OfGame($f[3]))
        Test-Result ($actual -eq $codes[$f[4]]) $line "結果 $actual"
        $count++
    }
    if ($count -lt 36) { throw "cond が 36 件より少なくなっています。 $count 件" }
    Write-Output "cond $count 件"
}

Import-AegisSource $Aegis

$tempDir = Join-Path ([IO.Path]::GetTempPath()) ('aegis-gv-' + [guid]::NewGuid().ToString('N'))
$created = New-Item -ItemType Directory -Path $tempDir
try {
    Test-GameRows $created.FullName
} finally {
    $target = (Resolve-Path -LiteralPath $created.FullName).ProviderPath
    if ($target -ne [IO.Path]::GetFullPath($tempDir) -or $created.Name -notmatch '^aegis-gv-[0-9a-f]{32}$') {
        throw '仮の置き場の道が違うため、削除を止めました。'
    }
    [IO.Directory]::Delete($target, $true)
}

Test-Scope
Write-Output "ok $ok  NG $ng"
if ($ng -gt 0) { exit 1 }
exit 0

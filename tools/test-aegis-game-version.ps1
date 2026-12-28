# 星盾のゲームの版だけを点検する。Aegis.ps1 は実行しない。
param(
    [string]$Aegis,
    [string]$GameDir,
    [string]$ExpectedVersion = '2026.12.1',
    # 土台の C# を別の PowerShell で読むときだけ、親が用意した仮の置き場を渡す。
    [Parameter(DontShow = $true)]
    [string]$BaseGames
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
    if ($start -lt 0 -or $end -le $start + 1) { throw '星盾の C# の範囲を特定できません。' }
    $source = $lines[($start + 1)..($end - 1)] -join "`r`n"
    Add-Type -TypeDefinition $source -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing', 'System.Core') -Language CSharp -ErrorAction Stop
}

# 土台を文字コードの変換なしで取り出す。作業中の Aegis.ps1 は上書きしない。
function Read-Baseline([string]$Games) {
    $work = Join-Path $root '.aegisver'
    $base = Join-Path $work 'base'
    $copy = Join-Path $base ([guid]::NewGuid().ToString('N') + '.ps1')
    $madeWork = $false
    $madeBase = $false
    $madeCopy = $false
    $git = [Diagnostics.Process]::new()
    try {
        if (!(Test-Path -LiteralPath $work)) {
            $null = New-Item -ItemType Directory -Path $work
            $madeWork = $true
        }
        if (!(Test-Path -LiteralPath $base)) {
            $null = New-Item -ItemType Directory -Path $base
            $madeBase = $true
        }
        $git.StartInfo.FileName = 'git.exe'
        $git.StartInfo.Arguments = '--no-optional-locks show 5dbd72ea:aegis/Aegis.ps1'
        $git.StartInfo.WorkingDirectory = $root
        $git.StartInfo.UseShellExecute = $false
        $git.StartInfo.CreateNoWindow = $true
        $git.StartInfo.RedirectStandardOutput = $true
        $stream = [IO.File]::Open($copy, [IO.FileMode]::CreateNew)
        $madeCopy = $true
        try {
            $null = $git.Start()
            $git.StandardOutput.BaseStream.CopyTo($stream)
            $git.WaitForExit()
            if ($git.ExitCode -ne 0) { throw '土台の取得に失敗しました。' }
        } finally {
            $stream.Dispose()
        }

        $result = powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $PSCommandPath -Aegis $copy -BaseGames $Games
        if ($LASTEXITCODE -ne 0) { throw "土台の読み込みに失敗しました。 $result" }
        return ($result | ConvertFrom-Json)
    } finally {
        $git.Dispose()
        if ($madeCopy) { [IO.File]::Delete($copy) }
        if ($madeBase) { [IO.Directory]::Delete($base) }
        if ($madeWork) { [IO.Directory]::Delete($work) }
    }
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
    @{ Name = '2026.12.1s'; Text = '2026.12.1s'; Version = '2026.12.1'; Old = $null; Key = 'game.ok' }
    @{ Name = '2026.12.1a'; Text = '2026.12.1a'; Version = '2026.12.1'; Old = $null; Key = 'game.ok' }
    @{ Name = '2026.12.10S'; Text = '2026.12.10S'; Version = '2026.12.10'; Key = 'game.other' }
    @{ Name = '2026.9.29s'; Text = '2026.9.29s'; Version = '2026.9.29'; Old = $null; Key = 'game.other' }
    @{ Name = 'Unity の末尾'; Text = '2026.12.1f1'; Key = 'game.nover' }
    @{ Name = '英字が複数'; Text = '2026.12.1SS'; Old = '2026.12.1'; Key = 'game.nover' }
    @{ Name = '末尾が .1'; Text = '2026.12.1.1'; Old = '2026.12.1'; Key = 'game.nover' }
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
    $before = Read-Baseline $Games
    $supported = [AegisApp.Scanner]::SupportedGames
    $display = '2026.12.1'
    Test-Result ($before.Supported -ceq '2026.9.29' -and $supported.Count -eq 1 -and
        $supported[0] -ceq $display) '対応版の一覧' "土台 $($before.Supported) / 変更後 $supported"
    $unknown = @{ ja = '確認できませんでした'; 'zh-CN' = '无法确认'; en = 'Could not verify' }
    foreach ($lang in $unknown.Keys) {
        [AegisApp.S]::Lang = $lang
        Test-Result ([AegisApp.S]::Get('game.nover').Contains($unknown[$lang])) "版不明 $lang" '確認済みと区別できません。'
    }
    Write-Output '場  土台の判定  変更後の判定（ja / zh-CN / en）'
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $case = $cases[$i]
        $dir = Join-Path $Games "$i"
        $name = $case.Name
        $v = [AegisApp.Scanner]::GameVersion($dir)
        $old = $before.Versions[$i]
        $oldExpected = if ($case.ContainsKey('Old')) { $case.Old } else { $case['Version'] }
        Test-Result ([object]::Equals($old, $oldExpected) -and [object]::Equals($v, $case['Version'])) "GameVersion $name" "土台 [$old] 変更後 [$v] 期待 [$($case['Version'])]"

        # 土台では Build がほかの点検も起動するため、旧定数と実測した版で旧判定を求める。
        $hasExe = [IO.File]::Exists((Join-Path $dir 'Among Us.exe'))
        $wasOK = $hasExe -and ($null -eq $old -or $old -ceq $before.Supported)
        # 読めなかった場合は対応版確認済みにせず、別の警告を表示する。
        $want = $case.Key -eq 'game.ok'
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
            $valid = $pass -eq $want -and $same -and ($want -eq ($hasExe -and $v -ceq $display))
            Test-Result $valid "$name $lang $($case.Key)" "期待 $want [$detail] 結果 $pass [$($row.Detail)]"
            $results += $pass
        }
        Write-Output "$name  $wasOK  $($results -join ' / ')"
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
    if ($count -lt 36) { throw "cond が土台の 36 件より少なくなっています。 $count 件" }
    Write-Output "cond $count 件"
}

Import-AegisSource $Aegis
if ($BaseGames) {
    $versions = [object[]]::new($cases.Count)
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $versions[$i] = [AegisApp.Scanner]::GameVersion((Join-Path $BaseGames "$i"))
    }
    @{ Supported = [AegisApp.Scanner]::SupportedGame; Versions = $versions } | ConvertTo-Json -Compress
    exit 0
}

$tempDir = Join-Path $root ('aegis-gv-' + [guid]::NewGuid().ToString('N'))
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

# 明示されたときだけ実物の版を照合し、置き場は出力しない。
if ($GameDir) {
    $v = [AegisApp.Scanner]::GameVersion($GameDir)
    $matched = $null -ne $v -and $v -ceq $ExpectedVersion
    Test-Result $matched '実物の版' '指定した版と照合できませんでした。'
    if ($matched) { Write-Output '実物の版が一致しました。' }
}
Test-Scope
Write-Output "ok $ok  NG $ng"
if ($ng -gt 0) { exit 1 }
exit 0

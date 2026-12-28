# PocketRoles: リリース用 zip を作ります (GitHub Releases に添付するもの)
#   dist\PocketRoles-<ver>.zip        … mod 本体 (BepInEx\plugins\PocketRoles.dll, BepInEx\PocketRoles\lang-defaults\*.json, README*, LICENSE, NOTICE)
#                                       v0.5.6 から: BepInEx 6.0.0-be.735 (win-x64) の一式・licenses\・!README-64bit.txt も入れます (下の「案 B」)
#   dist\PocketRoles-Setup-<ver>.zip  … 友達用ランチャー (PocketRolesLauncher.ps1, PocketRoles Launcher.cmd, assets\PocketRoles.ico, はじめに.txt)
#   dist\Source-*.zip                 … (-SourceZipDir の時だけ) LGPL の部品のソースの zip 3 つ。渡したフォルダから写します
#   dist\SHA256SUMS.txt               … 上の 2 つの zip (-SourceZipDir の時はソースの zip 3 つも) の SHA-256 (リリースに一緒に添付します)
#   dist\SHA256SUMS.txt.sig           … その一覧へのオーナーの署名 (v0.5.5。リリースに一緒に添付します)
# 使い方: powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 [-SkipBuild] [-OutDir <dir>] [-NoSign] [-GameDir <dir>] [-BepZip <zip>] [-SourceZipDir <dir>]
#   バージョンは PocketRoles.csproj の <Version> から。ビルドは %USERPROFILE%\.dotnet の dotnet を使い、
#   ゲームフォルダには何もコピーしません (-p:NoCopy=true)。
#   最後に SHA256SUMS.txt への署名で、鍵のパスワードを 1 回聞きます (-NoSign で省けますが、その dist は公開できません)。
#   -GameDir (v0.5.6): ビルドと 64bit の検査 (tools\PatchAbiCheck) が読むゲームのフォルダ (BepInEx\core と BepInEx\interop)。
#       既定はリポジトリの隣の「Among Us PocketRoles」。読むだけで、何も書きません。
#       v0.5.8 から: ゲームの版が SupportedGameVersion と違う時と、interop がゲーム本体より古い時は止まります。
#   -BepZip (v0.5.6): 同梱する BepInEx の zip (BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip)。
#       省くと <OutDir>\_cache・%TEMP%\PocketRolesLauncher の順に探し、無ければ配布元から落とします。
#       どれでも、大きさと SHA-256 が下の固定値と合わなければ止まります。
#   -SourceZipDir (2026-10-01、持ち主の決定 P9): BepInEx・Il2CppInterop・Unity Doorstop のソースの zip 3 つ「だけ」が入ったフォルダ。
#       3 つを dist\ に写して SHA256SUMS.txt に入れます (署名の一覧に入るので、リリースのソースを差し替えられても分かります)。
#       Source- で始まる下の 3 つの名前のほかに何か (PocketRoles- で始まる zip、ほかのファイル、フォルダ) があるか、
#       大きさか SHA-256 が下の固定値と違えば止まります。署名するビルド (-NoSign なし) では必ず要ります (無いと何も作らずに止まります)。
#       省けるのは -NoSign の試しのビルドだけで、その時の一覧は 2 行です (その dist には後からも署名しないでください)。
param(
    [switch]$SkipBuild,
    [string]$OutDir = '',
    [switch]$NoSign,
    [string]$GameDir = '',
    [string]$BepZip = '',
    [string]$SourceZipDir = ''
)
$ErrorActionPreference = 'Stop'
#   2026-10-02 (owner decision P9, review 1): a signed build always carries the three source zips in its list, so without
#   -SourceZipDir it stops here, before anything is built. Once a 2-line list for a version is signed, the signing tool's
#   ledger ("one release = one content", tools\sign-definitions.ps1 -SignRelease) refuses the 5-line list for that version.
if (-not $NoSign -and -not $SourceZipDir) {
    throw '署名するビルドには -SourceZipDir <ソースの zip 3 つだけが入ったフォルダ> が要ります (2026-10-01 の持ち主の決定 P9: ソースの zip 3 つも署名の一覧に入れる)。付け忘れたまま署名すると、同じ版ではもう署名し直せません (署名の道具の台帳は「1 つの版に 1 つの中身」)。何も作っていません。試しに作るだけなら -NoSign を付けてください'
}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = Split-Path -Parent $MyInvocation.MyCommand.Path

# ---- 2026-10-03 (release review 5): a signed build comes from a clean, recorded working tree ----
#   公開する zip が「どの記録 (コミット) から作られたか」を言えるように、署名するビルドでは、記録していない変更が残っていたら
#   何も作らずに止めます。例外は鍵の道具 2 つ (set-mail-password.cmd・tools\set-mail-password.ps1。追跡していない物として置いてある)
#   だけです。HEAD の番号は -NoSign でも出します (止めるのは署名するビルドだけ。-NoSign の動きは今までと同じ)。
$KeyToolFiles = @('set-mail-password.cmd', 'tools/set-mail-password.ps1')
$gitExe = Get-Command git -ErrorAction SilentlyContinue
$gitQ = @('-C', $root, '-c', 'core.quotepath=false')
#   Windows PowerShell 5.1 の落とし穴 (2026-10-03、崩す係の指摘 5): $ErrorActionPreference = 'Stop' のまま外のコマンドの標準エラーを
#   2>$null で受けると、git がエラーの文を 1 行出した所で NativeCommandError になって止まり、下の日本語の案内が出ません
#   (git の無いフォルダ・記録が 1 つも無いリポジトリで「fatal: not a git repository」のまま止まっていた)。tools\check-secrets.ps1 と
#   同じく、git を呼ぶ間だけ 'Continue' にします。終わりの番号は $script:gitExit に入れます。
$gitExit = 0
function Invoke-GitQuiet([string[]]$gitArgs) {
    $eap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $o = @(& git @gitQ @gitArgs 2>$null); $script:gitExit = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    return $o
}
$head = $null; $branch = '?'; $dirtyNote = ''; $statusFailed = $false
$bad = New-Object 'System.Collections.Generic.List[string]'
if ($gitExe) {
    $head = [string](Invoke-GitQuiet @('rev-parse', 'HEAD'))
    if ($gitExit -ne 0 -or -not $head) { $head = $null }
    else {
        $b = [string](Invoke-GitQuiet @('rev-parse', '--abbrev-ref', 'HEAD'))
        if ($gitExit -eq 0 -and $b) { $branch = $b }
        #   作業ツリーの状態は -NoSign でも読みます (止めるのは署名するビルドだけ。-NoSign では HEAD の行に添えるだけ。崩す係の指摘 8:
        #   記録していない変更が残ったまま作った試しの zip が、その記録から作られたように見えないように)
        $dirty = @(Invoke-GitQuiet @('status', '--porcelain=v1', '--untracked-files=all'))
        if ($gitExit -ne 0) { $statusFailed = $true; $dirtyNote = ' (作業ツリーの状態は読めませんでした)' }
        else {
            foreach ($line in $dirty) {
                if (-not $line -or $line.Length -lt 4) { continue }
                $code = $line.Substring(0, 2); $path = $line.Substring(3)
                if ($path.Contains(' -> ')) { $path = $path.Substring($path.IndexOf(' -> ') + 4) }   # 名前の変更: 新しい名前
                if ($code -ceq '??' -and ($KeyToolFiles -ccontains $path)) { continue }   # 鍵の道具 2 つ: 追跡していない物として置いてある分だけ許す
                $bad.Add($line)
            }
            if ($bad.Count -gt 0) { $dirtyNote = ' (記録していない変更あり: ' + $bad.Count + ' 件)' }
        }
        Write-Host ('記録 (HEAD): ' + $head + ' (' + $branch + ')' + $dirtyNote)
    }
}
if (-not $NoSign) {
    if (-not $gitExe) { throw '署名するビルドには git が要ります (作業ツリーに記録していない変更が無いことを確かめるため)。git を入れるか PATH に足してください' }
    if (-not $head) { throw ('git の記録 (HEAD) が読めません: ' + $root + ' (git のリポジトリの中で実行してください)') }
    if ($statusFailed) { throw 'git status が失敗しました。作業ツリーの状態を確かめられないので止めます' }
    if ($bad.Count -gt 0) {
        throw ('作業ツリーに記録していない変更があります (署名するビルドは、記録した中身からだけ作ります。' + $bad.Count + ' 件):' + "`n  " + (($bad.ToArray()) -join "`n  ") + "`n" + '記録するか元に戻してから、もう一度実行してください。何も作っていません。試しに作るだけなら -NoSign を付けてください')
    }
    Write-Host '作業ツリー: 記録していない変更なし (鍵の道具 2 つを除く)'
}
$csproj = Join-Path $root 'PocketRoles.csproj'
if (-not (Test-Path $csproj)) { throw "PocketRoles.csproj が見つかりません: $csproj" }
[xml]$proj = Get-Content $csproj -Raw
$ver = ($proj.Project.PropertyGroup | ForEach-Object { $_.Version } | Where-Object { $_ } | Select-Object -First 1)
if (-not $ver) { throw 'PocketRoles.csproj に <Version> がありません' }
$ver = [string]$ver
$dist = if ($OutDir) { $OutDir } else { Join-Path $root 'dist' }
if (-not (Test-Path $dist)) { [void][IO.Directory]::CreateDirectory($dist) }
Write-Host "PocketRoles $ver -> $dist"
# v0.5.6: the game folder the build and the 64-bit check read (BepInEx\core + BepInEx\interop); read only
if (-not $GameDir) { $GameDir = Join-Path (Split-Path -Parent $root) 'Among Us PocketRoles' }
$GameDir = [IO.Path]::GetFullPath($GameDir)
foreach ($need in @('BepInEx\core', 'BepInEx\interop')) {
    if (-not (Test-Path (Join-Path $GameDir $need))) { throw ('見つかりません: ' + (Join-Path $GameDir $need) + '（-GameDir に、BepInEx を 1 回起動したゲームのフォルダを渡してください）') }
}

# ---- v0.5.8: the game folder must be the version this mod supports ----
#   前の版のゲームの写しを -GameDir に渡しても、ビルドと 64bit の検査 (tools\PatchAbiCheck) は通ってしまいます (比べる相手も古いため)。
#   公開する DLL を古い版の interop から作らないように、ここで止めます (-NoSign の試しのビルドでも同じ)。見るのは 2 つ:
#   (1) Among Us_Data\globalgamemanagers の版が、src\PocketRolesPlugin.cs の SupportedGameVersion と同じか (読めない時も止める)
#   (2) BepInEx\interop が、ゲーム本体 (GameAssembly.dll) より後に作られた物か (本体だけ新しくして、起動せずに渡した時のため)
#   版の読み方は aegis\Aegis.ps1 の Scanner.GameVersion と同じです (2022. で始まる Unity の版は飛ばす)。
function Get-GameDirVersion([string]$dir) {
    $f = Join-Path $dir 'Among Us_Data\globalgamemanagers'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    $text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($f))
    foreach ($m in [regex]::Matches($text, '20\d\d\.\d{1,2}\.\d{1,2}(?![\dfa-z])')) { if (-not $m.Value.StartsWith('2022.')) { return $m.Value } }
    return $null
}
$supMatch = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\PocketRolesPlugin.cs'), [Text.Encoding]::UTF8), 'const string SupportedGameVersion\s*=\s*"([^"]+)"')
if (-not $supMatch.Success) { throw 'src\PocketRolesPlugin.cs に SupportedGameVersion がありません' }
$supGame = $supMatch.Groups[1].Value
$dirGame = Get-GameDirVersion $GameDir
if (-not $dirGame) { throw ('ゲームの版が読めません: ' + $GameDir + '（Among Us_Data\globalgamemanagers があるか見てください）。何も作っていません') }
if ($dirGame -cne $supGame) { throw ('ゲームのコピーの版が違います: ' + $dirGame + '（この MOD の対応版は ' + $supGame + '）: ' + $GameDir + '。' + $supGame + ' のコピーで BepInEx を 1 回起動してから、-GameDir に渡してください。何も作っていません') }
$interopDll = Join-Path $GameDir 'BepInEx\interop\Assembly-CSharp.dll'
$gameDll = Join-Path $GameDir 'GameAssembly.dll'
foreach ($need in @($interopDll, $gameDll)) { if (-not (Test-Path -LiteralPath $need)) { throw ('見つかりません: ' + $need + '（BepInEx を 1 回起動したゲームのフォルダを渡してください）') } }
if ((Get-Item -LiteralPath $interopDll).LastWriteTimeUtc -lt (Get-Item -LiteralPath $gameDll).LastWriteTimeUtc) {
    throw ('BepInEx\interop がゲーム本体 (GameAssembly.dll) より古いです。前の版のゲームから作った物かもしれません: ' + $GameDir + '。BepInEx\interop と BepInEx\cache を消して、ゲームを 1 回起動してから、もう一度実行してください。何も作っていません')
}
Write-Host ('ゲームのコピー: ' + $GameDir + '（版 ' + $dirGame + ' = 対応版・interop はゲーム本体より新しい）')
#   Aegis のトレイの、ゲームの版の判定の試験 (Setup の zip に入る aegis\Aegis.ps1 が、この版を対応版と言うか)
$gameVerTest = Join-Path $root 'tools\test-aegis-game-version.ps1'
if (-not (Test-Path -LiteralPath $gameVerTest)) { throw "見つかりません: $gameVerTest" }
& (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $gameVerTest | Where-Object { $_ -match '^(NG|ok) ' } | ForEach-Object { Write-Host ('Aegis の版の判定: ' + $_) }
if ($LASTEXITCODE -ne 0) { throw 'tools\test-aegis-game-version.ps1 に失敗しました（上の NG の行）' }

# ---- v0.5.6 (owner decision Q1 / Q2, 2026-10-01 「案 B」): the win-x64 BepInEx goes INSIDE PocketRoles-<ver>.zip ----
#   Among Us は 2026.9.29 から 64bit。今までのランチャー（PocketRolesLauncher.ps1）は MOD の zip を丸ごと上書き展開するので、
#   zip に 64bit 用の BepInEx を入れておけば「更新を確認」だけで入れ替わります。古いランチャーの面倒を見る間はずっと続けます（Q2）。
#   入れるのは、配布元の zip の大きさと SHA-256 が下の固定値と合った時だけ（確かめていない BepInEx は入れない）。
#   固定値はランチャーの $script:BepZipName・StarPocket Client の AppInfo.BepZipName / BepZipSha256・README の表と同じものです。
$BepZipFile   = 'BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip'
$BepZipUrls   = @(
    'https://builds.bepinex.dev/projects/bepinex_be/735/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735%2B5fef357.zip',
    'https://builds.bepinex.dev/projects/bepinex_be/735/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip'
)
$BepZipBytes  = 34202062
$BepZipSha256 = 'badef8112853a00939a0df6ca143bc0a4e3dc02bd4d21b873302731bfa0e4df4'
#   その zip の winhttp.dll（Doorstop 4.3.0 x64）。MOD 自身の検査 src\Net\SelfScan.cs の DoorstopSha256 にも同じ値が必要です
#   （無いと MOD が、自分と一緒に入った winhttp.dll を「BepInEx の物ではない」として部屋作成を断ります）。
$DoorstopX64Sha256 = 'd3b62f4c9c3e2196ef82603c52d6b98c043a0d6c125c081fd33d7ca3798b41b8'
function Test-BepZip([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $false }
    if ((Get-Item -LiteralPath $path).Length -ne $BepZipBytes) { return $false }
    return ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -eq $BepZipSha256)
}
if ($BepZip) {
    $BepZip = [IO.Path]::GetFullPath($BepZip)
    if (-not (Test-BepZip $BepZip)) { throw ('-BepZip の zip が違います（' + $BepZipBytes + ' バイト・SHA-256 ' + $BepZipSha256 + ' であること）: ' + $BepZip) }
} else {
    $bepCache = Join-Path $dist '_cache'
    foreach ($c in @((Join-Path $bepCache $BepZipFile), (Join-Path $env:TEMP ('PocketRolesLauncher\' + $BepZipFile)),
                     (Join-Path $env:TEMP 'PocketRolesLauncher\BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735.zip'))) {
        if (Test-BepZip $c) { $BepZip = $c; break }
    }
    if (-not $BepZip) {
        if (-not (Test-Path $bepCache)) { [void][IO.Directory]::CreateDirectory($bepCache) }
        $dst = Join-Path $bepCache $BepZipFile
        foreach ($u in $BepZipUrls) {
            Write-Host ('BepInEx (win-x64) をダウンロード: ' + $u)
            try {
                $part = $dst + '.part'
                if (Test-Path $part) { [IO.File]::Delete($part) }
                Invoke-WebRequest -Uri $u -OutFile $part -UseBasicParsing -UserAgent 'PocketRoles build-release.ps1'
                if (Test-Path $dst) { [IO.File]::Delete($dst) }
                [IO.File]::Move($part, $dst)
            } catch { Write-Host ('  失敗: ' + $_.Exception.Message) -ForegroundColor Yellow; continue }
            if (Test-BepZip $dst) { $BepZip = $dst; break }
            Write-Host '  大きさか SHA-256 が合いません。使いません。' -ForegroundColor Yellow
            [IO.File]::Delete($dst)
        }
    }
    if (-not $BepZip) { throw ('BepInEx (win-x64) の zip が手に入りません。' + $BepZipFile + ' を -BepZip で渡してください（' + $BepZipBytes + ' バイト・SHA-256 ' + $BepZipSha256 + '）') }
}
Write-Host ('BepInEx (win-x64): ' + $BepZip + '（大きさ・SHA-256 OK）')
#   the MOD's own self-scan must accept the doorstop it ships with, and the Setup's launcher must fetch the same kind
$selfScanText = [IO.File]::ReadAllText((Join-Path $root 'src\Net\SelfScan.cs'), [Text.Encoding]::UTF8)
if ($selfScanText.IndexOf('"' + $DoorstopX64Sha256 + '"', [StringComparison]::Ordinal) -lt 0) {
    throw ('src\Net\SelfScan.cs の DoorstopSha256 に x64 の winhttp.dll の指紋 (' + $DoorstopX64Sha256 + ') がありません。入れないと MOD が自分の BepInEx を拒みます')
}
$launcherText = [IO.File]::ReadAllText((Join-Path $root 'PocketRolesLauncher.ps1'), [Text.Encoding]::UTF8)
$bepLines = @(($launcherText -split "`n") | Where-Object { $_ -match '^\s*(\$script:BepZipName|\$script:BepPattern|''https://builds\.bepinex\.dev/projects/bepinex_be/735/)' })
if ($bepLines.Count -lt 4 -or @($bepLines | Where-Object { $_ -notmatch 'win-x64' }).Count -gt 0) {
    throw 'PocketRolesLauncher.ps1 の BepInEx の値（$script:BepUrls・$script:BepPattern・$script:BepZipName）が win-x64 になっていません（Setup zip のランチャーが 32bit を入れてしまいます）'
}
#   v0.5.6: licence lines still marked [UNVERIFIED] (licenses\THIRD-PARTY.txt and the others) stop a signed build: a public
#   release must not go out with them. A -NoSign build (a test, never published) only warns.
$unverified = @(Get-ChildItem (Join-Path $root 'licenses') -File | Where-Object { ([IO.File]::ReadAllText($_.FullName)).Contains('[UNVERIFIED]') } | ForEach-Object { $_.Name })
if ($unverified.Count -gt 0) {
    $msg = 'licenses\ に [UNVERIFIED]（許諾を原典で確かめていない行）が残っています: ' + ($unverified -join ', ')
    if ($NoSign) { Write-Host ($msg + '（-NoSign なので続けます。公開前に持ち主が原典で確かめて、印を消してください）') -ForegroundColor Yellow }
    else { throw ($msg + '。原典で確かめて印を消してから、もう一度実行してください') }
}

# ---- 2026-10-01 (owner decision P9): the LGPL source zips go into the signed list too (-SourceZipDir) ----
#   BepInEx (LGPL-2.1)・Il2CppInterop (LGPL-3.0)・Unity Doorstop (LGPL-2.1) のソース。GitHub がそれぞれのコミットから作った zip を、
#   名前だけ変えてそのまま付けます (licenses\THIRD-PARTY.txt の 1〜3 番のコミット)。2026-10-01 に、中のファイルを
#   そのコミットのファイルと 1 つずつ照らして同じ中身と確かめた物の、大きさと SHA-256 が下の固定値です。
#   値をここに書く理由: 同梱する BepInEx の zip ($BepZipSha256) と同じく、確かめた物だけを署名の一覧に入れるため
#   (メモの紙や一時フォルダは公開の日まで残る保証がなく、一覧に署名する前に、この PC だけで照らせる必要があります)。
#   GitHub は同じ URL でも zip を作り直すことがあり、その時は SHA-256 が変わってここで止まります。中身をもう一度
#   コミットと照らしてから、ここの値を直してください。同梱する BepInEx の版を変える時は、ここも同じ版に直します。
$SourceZips = @(
    @{ Name = 'Source-BepInEx-6.0.0-be.735-5fef357.zip';       Bytes = 257323; Sha256 = '866490345e92ab92ae8107b8632766584d79548e7170854599601c9eaea1c256' },
    @{ Name = 'Source-Il2CppInterop-1.4.6-ci.426-56bf1da.zip'; Bytes = 934799; Sha256 = 'c54614d3e0200ecf977645b4f4420ca5be1d1640a7750a9ef4643f4cbe2654f8' },
    @{ Name = 'Source-UnityDoorstop-4.3.0.zip';                Bytes = 105043; Sha256 = '63a7364d13b82c18e646efb5504f0b9bda64650450632f85ac43622f981334ac' }
)
function Test-SourceZip([string]$path, $s) {
    if ((New-Object IO.FileInfo($path)).Length -ne $s.Bytes) { return $false }
    return ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $s.Sha256)
}
$sourceFound = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
if ($SourceZipDir) {
    $SourceZipDir = [IO.Path]::GetFullPath($SourceZipDir).TrimEnd('\')
    if (-not [IO.Directory]::Exists($SourceZipDir)) { throw ('-SourceZipDir のフォルダがありません: ' + $SourceZipDir) }
    if ([string]::Equals($SourceZipDir, [IO.Path]::GetFullPath($dist).TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw ('-SourceZipDir に、できあがりの置き場所 (' + $dist + ') と同じフォルダは渡せません。ソースの zip 3 つだけが入った別のフォルダを渡してください')
    }
    $known = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($s in $SourceZips) { $known[$s.Name] = $s }
    #   every entry, hidden ones and folders too: only the three names below may be there
    foreach ($entry in [IO.Directory]::GetFileSystemEntries($SourceZipDir)) {
        $leaf = [IO.Path]::GetFileName($entry)
        if ([IO.Directory]::Exists($entry)) { throw ('-SourceZipDir にフォルダがあります (ソースの zip 3 つだけを入れてください): ' + $leaf) }
        if ($leaf.StartsWith('PocketRoles-', [StringComparison]::OrdinalIgnoreCase)) { throw ('-SourceZipDir に PocketRoles- で始まる物があります (MOD やランチャーの zip は入れないでください。古い試しの zip かもしれません): ' + $leaf) }
        if (-not ($leaf.StartsWith('Source-', [StringComparison]::Ordinal) -and $leaf.EndsWith('.zip', [StringComparison]::Ordinal))) { throw ('-SourceZipDir に、Source- で始まる zip ではない物があります: ' + $leaf) }
        if (-not $known.ContainsKey($leaf)) { throw ('-SourceZipDir に、知らないソースの zip があります (この下の 3 つの名前のどれでもない): ' + $leaf) }
        $sourceFound[$leaf] = $entry
    }
    foreach ($s in $SourceZips) {
        if (-not $sourceFound.ContainsKey($s.Name)) { throw ('-SourceZipDir にソースの zip がありません: ' + $s.Name) }
        if (-not (Test-SourceZip $sourceFound[$s.Name] $s)) { throw ('ソースの zip が、確かめた物と違います (' + $s.Bytes + ' バイト・SHA-256 ' + $s.Sha256 + ' であること): ' + $sourceFound[$s.Name]) }
    }
    Write-Host ('ソースの zip: ' + $SourceZips.Count + ' つ (名前・大きさ・SHA-256 OK): ' + $SourceZipDir)
}

# ---- v0.5.5: the rollback floor of the mod = the definitions version released with it ----
#   src\Net\AegisRules.cs の MinDefinitionsVersion（MOD が受け付ける最低の定義ファイルの版）は、一緒に出す
#   aegis\definitions.txt の version= と同じにします（古い署名済みファイルを配り直されても MOD が使わないように）。
$defsFile = Join-Path $root 'aegis\definitions.txt'
$defsVer = 0
foreach ($line in ([IO.File]::ReadAllText($defsFile, [Text.Encoding]::UTF8) -split "`n")) {
    if ($line.Trim() -cmatch '^version=([0-9]{1,9})$') { $defsVer = [int]$Matches[1]; break }
}
if ($defsVer -le 0) { throw 'aegis\definitions.txt に version=N の行がありません' }
$floorMatch = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\Net\AegisRules.cs'), [Text.Encoding]::UTF8), 'const int MinDefinitionsVersion\s*=\s*(\d+)\s*;')
if (-not $floorMatch.Success) { throw 'src\Net\AegisRules.cs に MinDefinitionsVersion がありません' }
if ([int]$floorMatch.Groups[1].Value -ne $defsVer) {
    throw ('src\Net\AegisRules.cs の MinDefinitionsVersion (' + $floorMatch.Groups[1].Value + ') を aegis\definitions.txt の version= (' + $defsVer + ') と同じにしてからリリースしてください（古い署名済み定義ファイルの使い回しを防ぐ下限）')
}

# ---- v0.5.5: no secret material in what git would publish (tracked, staged, or new and not ignored) ----
#   秘密鍵だけでなく Webhook のアドレスと API キーの「形」も探します。中身は tools\check-secrets.ps1 にまとめてあり、
#   同じものが .githooks\pre-commit からコミットの前にも動きます（入れ方はそのファイルの先頭に書いてあります）。
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$secretsTool = Join-Path $root 'tools\check-secrets.ps1'
if (-not (Test-Path $secretsTool)) { throw "見つかりません: $secretsTool" }
& $ps51 -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $secretsTool -Root $root
if ($LASTEXITCODE -ne 0) { throw '公開してはいけないもの（秘密鍵・Webhook のアドレス・API キー）が混ざっている可能性があります。上に出たファイルを直してから、もう一度実行してください' }

# ---- build ----
$dll = Join-Path $root 'bin\PocketRoles.dll'
$dotnet = Join-Path $env:USERPROFILE '.dotnet\dotnet.exe'
if (-not (Test-Path $dotnet)) { $dotnet = 'dotnet' }
else { $env:DOTNET_ROOT = Split-Path -Parent $dotnet; $env:PATH = (Split-Path -Parent $dotnet) + ';' + $env:PATH }
# ---- 2026-10-03 (release review 7): no MSBuild node / VBCSCompiler left running after the build ----
#   `dotnet build` と `dotnet run` は、次のビルドを速くするために MSBuild のノードと C# コンパイラのサーバーを残します。公開の日に
#   組み立てた後も残っていたので、ノードの再利用を切り (環境変数は dotnet run にも効く)、dotnet を最後に使った所で build-server shutdown
#   をします (失敗して止まる時も)。
$env:MSBUILDDISABLENODEREUSE = '1'
function Stop-BuildServers {
    try { & $dotnet build-server shutdown | Out-Null } catch { Write-Host ('  (dotnet build-server shutdown: ' + $_.Exception.Message + ')') -ForegroundColor DarkGray }
}
#   2026-10-03 (崩す係の指摘 6): ビルドから 64bit の検査 (dotnet を最後に使う所) までを try / finally で囲みます。どの throw で止まっても
#   (ビルド失敗・DLL 無し・Version の定数が無い・版が合わない・DLL の版が合わない・検査のフォルダ無し・検査 NG)、finally の
#   Stop-BuildServers が MSBuild のノードと VBCSCompiler を止めます。
try {
    if (-not $SkipBuild) {
        $buildLog = Join-Path $dist 'build.log'
        Write-Host "dotnet build -c Release -p:NoCopy=true -nodeReuse:false ..."
        & $dotnet build $csproj -c Release -p:NoCopy=true ('-p:GameDir=' + $GameDir) -nologo -nodeReuse:false 2>&1 | Tee-Object -FilePath $buildLog | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Get-Content $buildLog | Where-Object { $_ -match 'error|エラー' } | Select-Object -First 10 | ForEach-Object { Write-Host "  $_" }
            throw "ビルドに失敗しました (exit $LASTEXITCODE)。ログ: $buildLog"
        }
    }
    if (-not (Test-Path $dll)) { throw "PocketRoles.dll がありません: $dll" }
    $dllVer = [Diagnostics.FileVersionInfo]::GetVersionInfo($dll).ProductVersion
    # v0.5.5 required update: the launcher and the tray app compare the DLL's ProductVersion with the definitions' minmod, the mod
    # its own version: all three must be the same, or a host could be told "up to date" by one and "update needed" by the other
    $constMatch = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\PocketRolesPlugin.cs'), [Text.Encoding]::UTF8), 'const string Version\s*=\s*"([^"]+)"')
    if (-not $constMatch.Success) { throw 'src\PocketRolesPlugin.cs に const string Version がありません' }
    if ($constMatch.Groups[1].Value -ne $ver) { throw ('src\PocketRolesPlugin.cs の Version (' + $constMatch.Groups[1].Value + ') を PocketRoles.csproj の <Version> (' + $ver + ') と同じにしてからリリースしてください（必要な最低の版を MOD とランチャーが同じに比べるため）') }
    if (-not $dllVer -or (($dllVer -split '\+')[0] -ne $ver)) { throw ('DLL のバージョン (' + $dllVer + ') と csproj の <Version> (' + $ver + ') が違います。ビルドし直してからリリースしてください') }

    # ---- 2026-10-01: no Harmony patch on a method that takes a small IL2CPP struct by value (the game is 64-bit since 2026.9.29) ----
    #   Il2CppInterop がその引数をポインタとして読むので、ゲームの中でそのメソッドが呼ばれた瞬間にゲームごと落ちます
    #   （AssignRolesForTeam の Nullable<RoleTypes> で、試合を始めるたびに落ちていた）。読み込みの検査（パッチが全部命中）では見えません。
    $abiDir = Join-Path $root 'tools\PatchAbiCheck'
    if (-not (Test-Path $abiDir)) { throw "見つかりません: $abiDir" }
    #   v0.5.6: no -nologo here. `dotnet run` does not know it and hands it to the program as its first argument, so the check
    #   looked for the game in a folder named "-nologo" and stopped every release (exit 2, measured 2026-10-01).
    #   2026-10-03: -nodeReuse:false is an MSBuild switch `dotnet run` does not accept either; MSBUILDDISABLENODEREUSE=1 (set above) covers it.
    & $dotnet run --project $abiDir -c Release ('--property:GameDir=' + $GameDir) -- $GameDir $dll
    if ($LASTEXITCODE -ne 0) { throw '64bit のゲームで落ちるパッチがあります（上の NG の行）。そのパッチ先を付け替えてから、もう一度実行してください' }
    & $dotnet run --project (Join-Path $root 'tools\ClientHintTests') -c Release -p:UseSharedCompilation=false
    if ($LASTEXITCODE -ne 0) { throw 'ClientHintTests に失敗しました' }
}
finally {
    Stop-BuildServers   # the last use of dotnet in this script: MSBuild nodes and VBCSCompiler go now, whatever happened above
}

# ---- v0.5.5: Aegis の定義ファイルの署名 (tools\sign-definitions.ps1) ----
#   このスクリプトは署名しません (確かめるだけ。秘密鍵もパスワードも使いません)。署名はデスクトップの「PocketRoles 署名の鍵」の
#   定義ファイルに署名する.cmd で、本人がパスワードを入れて行います (決定事項「リリースの署名は本人が行う」)。
#   src\Net\AegisRules.cs・aegis\Aegis.ps1・aegis\AegisBan.ps1 の信頼する公開鍵の一覧で確かめ (3 つの一覧が同じかも確かめます)、
#   合わなければリリースしません (MOD もトレイアプリも署名の合わない定義ファイルは使わないため)。
#   パスワードなしの署名の鍵 (-Init のまま) がこの PC に残っている間は止めます: 鍵を守る前にこのスクリプトを動かすと、
#   本人の操作なしに署名できてしまう状態だからです。先に 鍵を守る.cmd で鍵をパスワードで守ってください。
#   署名が変わったら aegis\definitions.txt と definitions.txt.sig をコミットして main に push してください。
$signTool = Join-Path $root 'tools\sign-definitions.ps1'
if (Test-Path (Join-Path $env:APPDATA 'PocketRoles\signing\definitions-private.xml')) {
    throw 'パスワードなしの署名の鍵がこの PC に残っています (%APPDATA%\PocketRoles\signing\definitions-private.xml)。先にデスクトップの「PocketRoles 署名の鍵」の 鍵を守る.cmd で鍵をパスワードで守り、定義ファイルに署名する.cmd で署名してから、もう一度実行してください'
}
& $ps51 -NoProfile -ExecutionPolicy Bypass -File $signTool -Verify
if ($LASTEXITCODE -ne 0) { throw 'aegis\definitions.txt の署名が合いません。デスクトップの「PocketRoles 署名の鍵」の 定義ファイルに署名する.cmd で署名してから、もう一度実行してください' }

# ---- v0.5.5 hidden lists: the tray's embedded AegisHash must match src\Net\AegisHash.cs, and the shared hash vectors must hold ----
#   MOD・トレイ・署名の道具が同じハッシュを出すための確認。埋め込みコピーがずれていたり、ベクトルが合わなければリリースしません。
$hashSrc = Join-Path $root 'src\Net\AegisHash.cs'
$trayPs1 = Join-Path $root 'aegis\Aegis.ps1'
$conPs1 = Join-Path $root 'aegis\AegisBan.ps1'
function Get-SharedRegion([string]$path) {
    $t = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) -replace "`r`n", "`n"
    $m = [regex]::Match($t, '(?s)AEGISHASH-SHARED-BEGIN[^\n]*\n(.*?)\n[^\n]*AEGISHASH-SHARED-END')
    if (-not $m.Success) { return $null }
    return $m.Groups[1].Value.Trim()
}
if (Test-Path $hashSrc) {
    $rSrc = Get-SharedRegion $hashSrc
    $rTray = Get-SharedRegion $trayPs1
    $rCon = Get-SharedRegion $conPs1
    if (-not $rSrc) { throw 'src\Net\AegisHash.cs に AEGISHASH-SHARED マーカーがありません' }
    if (-not $rTray) { throw 'aegis\Aegis.ps1 に AegisHash の埋め込み（AEGISHASH-SHARED マーカー）がありません' }
    if (-not $rCon) { throw 'aegis\AegisBan.ps1 に AegisHash の埋め込み（AEGISHASH-SHARED マーカー）がありません' }
    # review 9/23: -cne (case sensitive). PowerShell's -ne ignores case, so a copy differing only in upper / lower case passed
    if ($rSrc -cne $rTray) { throw 'aegis\Aegis.ps1 に埋め込んだ AegisHash が src\Net\AegisHash.cs と違います。src の中身をそのまま埋め込み直してください' }
    if ($rSrc -cne $rCon) { throw 'aegis\AegisBan.ps1 に埋め込んだ AegisHash が src\Net\AegisHash.cs と違います。src の中身をそのまま埋め込み直してください' }
    Add-Type -TypeDefinition ([IO.File]::ReadAllText($hashSrc, [Text.Encoding]::UTF8)) -Language CSharp
    $H = [PocketRoles.Net.AegisHash]
    $vec = Join-Path $root 'tests\aegis-hash-vectors.txt'
    if (Test-Path $vec) {
        $u8v = New-Object Text.UTF8Encoding($false); $salt = $null; $bad = 0
        foreach ($raw in [IO.File]::ReadAllLines($vec, $u8v)) {
            if ($raw.Length -eq 0 -or $raw[0] -eq '#') { continue }
            $f = $raw.Split("`t")
            $v = if ($f.Length -gt 2) { $f[2] } else { '' }
            switch ($f[0]) {
                # review 9/23: -cne / -cor case sensitive (a hash or a normalized key differing only in case must fail)
                'salt' { $salt = $H::ParseSalt($f[1]); if ($null -eq $salt) { $bad++ } }
                'saltok' { if (([bool]$H::ParseSalt($f[1])) -ne ($f[2] -eq '1')) { $bad++ } }
                'hash' { if ($H::Hash($salt, $f[1], [int]$f[2]) -cne $f[3]) { $bad++ } }
                'tool' { $k = $H::NormalizeToolKey($f[1]); if ($k -cne $f[2] -or $H::Hash($salt, $k, 10) -cne $f[3]) { $bad++ } }
                'dll' { $k = $H::NormalizeDllName($f[1]); if ($k -cne $f[2] -or $H::Hash($salt, $k, 10) -cne $f[3]) { $bad++ } }
                'ngnorm' { if ($H::NgCompact($f[1]) -cne $v) { $bad++ } }
                'ngword' { if ($H::NgWordLine($salt, $f[1]) -cne $v) { $bad++ } }
                'ngallow' { if ($H::NgAllowLine($salt, $f[1]) -cne $v) { $bad++ } }
            }
        }
        if ($bad -gt 0) { throw ('tests\aegis-hash-vectors.txt が src\Net\AegisHash.cs と合いません (' + $bad + ' 件)。rc-hashvec で作り直してください') }
        Write-Host 'AegisHash: 埋め込みコピー一致（トレイ・コンソール）・共有ハッシュ/NG ベクトル OK'
    }
}
# review #13 / E: 上げるときは先にリリースを公開する、の注意
Write-Host ('メモ: [update] の minmod を上げるときは、先に PocketRoles-' + $ver + '.zip を GitHub のリリースに添付して公開してください（署名の道具が最新リリースを確かめます）') -ForegroundColor DarkGray

# ---- helpers ----
function Copy-Into([string]$src, [string]$dstDir) {
    if (-not (Test-Path $dstDir)) { [void][IO.Directory]::CreateDirectory($dstDir) }
    [IO.File]::Copy($src, (Join-Path $dstDir (Split-Path -Leaf $src)), $true)
}
# v0.5.6: the names inside a zip are cut from the SAME string the files were listed with. Resolve-Path and Get-ChildItem
# must not be mixed: with an 8.3 path (C:\Users\ABCDEF~1\...) one of them gives the long form, the lengths differ, and the
# names came out as "/winhttp.dll" (measured 2026-10-01 with -OutDir under %TEMP%).
function Get-RelFiles([string]$dir) {
    $d = $dir.TrimEnd('\')
    foreach ($f in [IO.Directory]::GetFiles($d, '*', [IO.SearchOption]::AllDirectories)) {
        [pscustomobject]@{ Full = $f; Rel = ($f.Substring($d.Length + 1) -replace '\\', '/') }
    }
}
function New-ZipFromDir([string]$dir, [string]$zip) {
    if (Test-Path $zip) { [IO.File]::Delete($zip) }
    $fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
    $za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        foreach ($f in (Get-RelFiles $dir | Sort-Object Rel)) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f.Full, $f.Rel, [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally { $za.Dispose(); $fs.Dispose() }
}
# v0.5.6 (design 2-4, review finding 2): the ORDER of PocketRoles-<ver>.zip. The old launcher's Expand-ZipOver writes the
# entries one by one in zip order and stops at the first failure (a virus scanner holding a file, a full disk). So:
#   1 everything else (BepInEx\core, BepInEx\patchers, dotnet\, doorstop_config.ini, .doorstop_version, README*, licenses ...)
#   2 BepInEx/PocketRoles/lang-defaults/*.json and !README-64bit.txt
#   3 winhttp.dll                       (always the SECOND-TO-LAST entry)
#   4 BepInEx/plugins/PocketRoles.dll  (always the LAST entry)
# A cut-off update then leaves the old DLL, which every check still calls out of date ("update needed", "Check for updates"
# installs again), instead of a new version number over a half-replaced BepInEx. winhttp.dll after dotnet\ and BepInEx\core:
# a cut-off state keeps the old 32-bit loader, which the 64-bit game does not load (plain Among Us), never a mixed runtime.
# The finisher's review, 2026-10-01: the lang files and the note came after winhttp.dll at first. A stop on one of them (a
# scanner holding ja.json was tried) left the 64-bit loader with the OLD DLL (0.5.5, whose patches fail the 64-bit check:
# a game start can crash) for four entries; and the note "already replaced" was the 2nd entry of all. Now only the DLL
# itself comes after the loader, and the note is written just before it.
function Get-ModZipRank([string]$rel) {
    if ($rel -ceq 'BepInEx/plugins/PocketRoles.dll') { return 4 }
    if ($rel -ceq 'winhttp.dll') { return 3 }
    if ($rel.StartsWith('BepInEx/PocketRoles/lang-defaults/', [StringComparison]::Ordinal) -or $rel -ceq '!README-64bit.txt') { return 2 }
    return 1
}
function New-ModZip([string]$dir, [string]$zip) {
    if (Test-Path $zip) { [IO.File]::Delete($zip) }
    $groups = @{}
    foreach ($g in 1..4) { $groups[$g] = New-Object 'System.Collections.Generic.List[string]' }
    $paths = @{}
    foreach ($f in (Get-RelFiles $dir)) {
        $paths[$f.Rel] = $f.Full
        $groups[(Get-ModZipRank $f.Rel)].Add($f.Rel)
    }
    # folders with no file anywhere under them (BepInEx\patchers\ of the BepInEx zip) go in as folder entries, first
    $empty = New-Object 'System.Collections.Generic.List[string]'
    $d0 = $dir.TrimEnd('\')
    foreach ($d in [IO.Directory]::GetDirectories($d0, '*', [IO.SearchOption]::AllDirectories)) {
        if (@([IO.Directory]::GetFiles($d, '*', [IO.SearchOption]::AllDirectories)).Count -eq 0) { $empty.Add(($d.Substring($d0.Length + 1) -replace '\\', '/') + '/') }
    }
    $empty.Sort([StringComparer]::Ordinal)
    $fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
    $za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create, $false)
    try {
        foreach ($d in $empty) { [void]$za.CreateEntry($d) }
        foreach ($g in 1..4) {
            $list = $groups[$g]
            $list.Sort([StringComparer]::Ordinal)
            foreach ($rel in $list) {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $paths[$rel], $rel, [IO.Compression.CompressionLevel]::Optimal)
            }
        }
    } finally { $za.Dispose(); $fs.Dispose() }
}
function Get-EntrySha256($entry) {
    $s = $entry.Open()
    try { $h = [Security.Cryptography.SHA256]::Create(); try { return [BitConverter]::ToString($h.ComputeHash($s)) } finally { $h.Dispose() } }
    finally { $s.Dispose() }
}
function Show-Zip([string]$zip) {
    $za = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        Write-Host ("  " + (Split-Path -Leaf $zip) + "  (" + [math]::Round((Get-Item $zip).Length / 1KB) + " KB)")
        foreach ($e in $za.Entries) { Write-Host ("    " + $e.FullName + "  " + $e.Length) }
    } finally { $za.Dispose() }
}

$stage = Join-Path $dist '_stage'
if (Test-Path $stage) { [IO.Directory]::Delete($stage, $true) }

# ---- mod zip ----
$modStage = Join-Path $stage 'mod'
[void][IO.Directory]::CreateDirectory($modStage)
# v0.5.6 案 B: every file of the verified BepInEx zip except changelog.txt (BepInEx\config\ never), byte for byte
$bepFiles = New-Object 'System.Collections.Generic.List[string]'
$bepDirs = New-Object 'System.Collections.Generic.List[string]'
$za = [IO.Compression.ZipFile]::OpenRead($BepZip)
try {
    foreach ($e in $za.Entries) {
        $rel = $e.FullName -replace '\\', '/'
        if ($rel -match '(^|/)\.\.(/|$)' -or $rel.StartsWith('/') -or $rel -match '^[A-Za-z]:') { throw ('BepInEx の zip に、外へ出る道があります: ' + $rel) }
        if ($rel.EndsWith('/')) { $bepDirs.Add($rel); continue }
        if ($rel -ceq 'changelog.txt') { continue }
        if ($rel.StartsWith('BepInEx/config/', [StringComparison]::OrdinalIgnoreCase)) { continue }
        $out = Join-Path $modStage ($rel -replace '/', '\')
        $outDir = Split-Path -Parent $out
        if (-not (Test-Path $outDir)) { [void][IO.Directory]::CreateDirectory($outDir) }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $false)
        $bepFiles.Add($rel)
    }
} finally { $za.Dispose() }
foreach ($d in $bepDirs) {
    if ($d.StartsWith('BepInEx/config/', [StringComparison]::OrdinalIgnoreCase)) { continue }
    $p = Join-Path $modStage ($d.TrimEnd('/') -replace '/', '\'); if (-not (Test-Path $p)) { [void][IO.Directory]::CreateDirectory($p) }
}
$wh = Join-Path $modStage 'winhttp.dll'
if (-not (Test-Path $wh)) { throw 'BepInEx の zip に winhttp.dll がありません' }
if ((Get-FileHash -LiteralPath $wh -Algorithm SHA256).Hash.ToLowerInvariant() -ne $DoorstopX64Sha256) { throw 'BepInEx の zip の winhttp.dll が、x64 の Doorstop 4.3.0 の指紋と違います' }
$peBytes = [IO.File]::ReadAllBytes($wh); $peMachine = [BitConverter]::ToUInt16($peBytes, [BitConverter]::ToInt32($peBytes, 0x3C) + 4)
if ($peMachine -ne 0x8664) { throw ('winhttp.dll が 64bit (0x8664) ではありません: 0x' + $peMachine.ToString('X4')) }
Write-Host ('BepInEx (win-x64) から ' + $bepFiles.Count + ' ファイルを入れます（changelog.txt を除く。winhttp.dll は x64）')
# the mod itself: none of these may land on a BepInEx file
function Copy-IntoNew([string]$src, [string]$dstDir) {
    $t = Join-Path $dstDir (Split-Path -Leaf $src)
    if (Test-Path $t) { throw ('MOD の zip で、同じ名前のファイルがぶつかります: ' + $t) }
    Copy-Into $src $dstDir
}
Copy-IntoNew $dll (Join-Path $modStage 'BepInEx\plugins')
# 旧ランチャーも ZIP の全項目を上書きする。編集用の lang は MOD が埋め込みから作成・補完する。
foreach ($name in @('ja.json', 'zh-CN.json', 'en.json')) {
    Copy-IntoNew (Join-Path $root "lang\$name") (Join-Path $modStage 'BepInEx\PocketRoles\lang-defaults')
}
foreach ($n in @('README.md', 'README.zh-CN.md', 'README.en.md', 'LICENSE', 'NOTICE')) {
    $p = Join-Path $root $n
    if (-not (Test-Path $p)) { throw "見つかりません: $p" }   # v0.5.6: LICENSE and NOTICE carry the licence notices of the bundled BepInEx
    Copy-IntoNew $p $modStage
}
foreach ($l in (Get-ChildItem (Join-Path $root 'licenses') -File)) { Copy-IntoNew $l.FullName (Join-Path $modStage 'licenses') }
# v0.5.6: a short note in three languages next to the game ("mod フォルダを開く" shows it). ASCII name (see below)
$readme64 = @'
【日本語】Among Us は 2026.9.29 から 64bit になりました。このフォルダの BepInEx は 64bit 用に入れ替え済みです。
左上に「PocketRoles v{VER}」が出れば OK です。これからは新しいランチャー「StarPocket Client」をおすすめします。
手順: https://github.com/wakayamachannel/PocketRoles#client
※ この zip を自分で展開してランチャー（PocketRoles Launcher.cmd）のフォルダに置いた人へ: 展開した物からは 64bit 用の BepInEx が入りません。
  PocketRoles-{VER}.zip を zip のまま同じフォルダに置き、「インストール」を押してください（展開した物は残っていてもかまいません）。
  ゲームのコピーの中の BepInEx フォルダは消さないでください（設定と入室制限の記録が入っています）。
この zip には BepInEx 6.0.0-be.735（win-x64）と .NET ランタイムが入っています（許諾は NOTICE と licenses フォルダ）。

【中文】Among Us 从 2026.9.29 起变为 64 位。此文件夹中的 BepInEx 已换成 64 位版本。
左上角显示“PocketRoles v{VER}”即可。今后推荐使用新的启动器“StarPocket Client”。
步骤: https://github.com/wakayamachannel/PocketRoles/blob/main/README.zh-CN.md#client
※ 如果你把此 zip 解压后放进了启动器（PocketRoles Launcher.cmd）的文件夹: 解压出来的文件不会安装 64 位的 BepInEx。
  请把 PocketRoles-{VER}.zip 以 zip 的形式直接放进同一个文件夹，然后点“安装”（解压出来的文件留着也没关系）。
  请不要删除游戏副本里的 BepInEx 文件夹（里面有设置和限制进入的记录）。
此 zip 包含 BepInEx 6.0.0-be.735（win-x64）和 .NET 运行库（许可见 NOTICE 和 licenses 文件夹）。

[English] Among Us is 64-bit since 2026.9.29. The BepInEx in this folder has been replaced with the 64-bit one.
If "PocketRoles v{VER}" shows at the top left, you are done. We now recommend the new launcher "StarPocket Client".
Steps: https://github.com/wakayamachannel/PocketRoles/blob/main/README.en.md#client
Note: if you extracted this zip into the folder of the launcher (PocketRoles Launcher.cmd), the extracted files do not install
  the 64-bit BepInEx. Put PocketRoles-{VER}.zip in the same folder as it is (not extracted) and press "Install" (the extracted
  files may stay). Never delete the BepInEx folder inside the game copy (it holds your settings and room-restriction records).
This zip contains BepInEx 6.0.0-be.735 (win-x64) and the .NET runtime (licences: NOTICE and the licenses folder).
'@
[IO.File]::WriteAllText((Join-Path $modStage '!README-64bit.txt'), (($readme64 -replace '\{VER\}', $ver) -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
# bundled names: ASCII only (whether the old launcher's Expand-ZipOver writes other names correctly has never been tried)
foreach ($f in (Get-ChildItem $modStage -Recurse -Force)) {
    if ($f.Name -match '[^\x20-\x7E]') { throw ('MOD の zip に ASCII でない名前があります: ' + $f.FullName) }
}
$modZip = Join-Path $dist ('PocketRoles-' + $ver + '.zip')
New-ModZip $modStage $modZip
# ---- v0.5.6: check the zip that was written ----
$za = [IO.Compression.ZipFile]::OpenRead($modZip)
try {
    $names = @($za.Entries | ForEach-Object { $_.FullName })
    # (design 2-4) the one-line check: the LAST entry is the DLL
    if ($names[$names.Count - 1] -cne 'BepInEx/plugins/PocketRoles.dll') { throw ('MOD の zip の最後の項目が BepInEx/plugins/PocketRoles.dll ではありません: ' + $names[$names.Count - 1]) }
    $iWin = [Array]::IndexOf($names, 'winhttp.dll')
    $iLastRuntime = -1; $iLastLang = -1
    for ($i = 0; $i -lt $names.Count; $i++) {
        if ($names[$i].StartsWith('dotnet/', [StringComparison]::Ordinal) -or $names[$i].StartsWith('BepInEx/core/', [StringComparison]::Ordinal)) { $iLastRuntime = $i }
        if ($names[$i].StartsWith('BepInEx/PocketRoles/lang-defaults/', [StringComparison]::Ordinal)) { $iLastLang = $i }
    }
    if ($iWin -lt 0 -or $iWin -lt $iLastRuntime) { throw 'MOD の zip で winhttp.dll が dotnet\ と BepInEx\core より前にあります' }
    # (finisher 2026-10-01) only the DLL after the 64-bit loader: a stop after winhttp.dll and before the DLL is one entry wide
    if ($iWin -ne $names.Count - 2) { throw ('MOD の zip で winhttp.dll が最後から 2 番目ではありません（' + ($iWin + 1) + ' / ' + $names.Count + '）') }
    if (@($names | Where-Object { $_ -like 'BepInEx/PocketRoles/lang/*' }).Count) { throw 'MOD の zip に利用者の言語ファイルの保存先が入っています' }
    foreach ($name in @('ja.json', 'zh-CN.json', 'en.json')) {
        if ($names -cnotcontains "BepInEx/PocketRoles/lang-defaults/$name") { throw "MOD の zip に既定の言語ファイルがありません ($name)" }
    }
    if ($iLastLang -gt $iWin) { throw 'MOD の zip で既定の言語ファイルが winhttp.dll より後にあります' }
    if ((@($names | Where-Object { $_ -ceq 'BepInEx/plugins/PocketRoles.dll' })).Count -ne 1) { throw 'MOD の zip に PocketRoles.dll が 1 つではありません' }
    if (@($names | Where-Object { $_ -like 'BepInEx/config/*' -or $_ -ceq 'changelog.txt' }).Count -gt 0) { throw 'MOD の zip に BepInEx/config か changelog.txt が入っています' }
    # (B4) every bundled BepInEx file is the same bytes as in the verified zip, one by one
    $src = [IO.Compression.ZipFile]::OpenRead($BepZip)
    try {
        $mine = @{}; foreach ($e in $za.Entries) { $mine[$e.FullName] = $e }
        $same = 0
        foreach ($e in $src.Entries) {
            if ($e.FullName.EndsWith('/') -or $e.FullName -ceq 'changelog.txt') { continue }
            $m = $mine[$e.FullName]
            if (-not $m) { throw ('MOD の zip に BepInEx のファイルが足りません: ' + $e.FullName) }
            if ($m.Length -ne $e.Length -or (Get-EntrySha256 $m) -ne (Get-EntrySha256 $e)) { throw ('MOD の zip の BepInEx のファイルが元と違います: ' + $e.FullName) }
            $same++
        }
    } finally { $src.Dispose() }
    Write-Host ('MOD の zip: ' + $names.Count + ' 項目。BepInEx の ' + $same + ' ファイルが元の zip と同じ中身。最後の項目は ' + $names[$names.Count - 1]) -ForegroundColor Green
} finally { $za.Dispose() }

# ---- setup zip ----
$setupStage = Join-Path $stage 'setup'
foreach ($n in @('PocketRolesLauncher.ps1', 'PocketRoles Launcher.cmd')) {
    $p = Join-Path $root $n
    if (-not (Test-Path $p)) { throw "見つかりません: $p" }
    Copy-Into $p $setupStage
}
Copy-Into (Join-Path $root 'assets\PocketRoles.ico') (Join-Path $setupStage 'assets')
# v0.5.4: Aegis Anti-Cheat (its own app; the launcher starts it). v0.5.5: with the definitions' signature (.sig)
foreach ($n in @('Aegis.ps1', 'Aegis.cmd', 'definitions.txt', 'definitions.txt.sig')) {
    $p = Join-Path $root ('aegis\' + $n)
    if (-not (Test-Path $p)) { throw "見つかりません: $p" }
    Copy-Into $p (Join-Path $setupStage 'aegis')
}
$readme = @'
PocketRoles Launcher — はじめに / 入门 / Getting started
=========================================================

【日本語】
★ これからは新しいランチャー「StarPocket Client」をおすすめします（64 ビット版の Among Us 2026.12.1 に対応）。
   入れ方: https://github.com/wakayamachannel/PocketRoles#client
   このランチャー（PocketRoles Launcher）は、Client が動かない PC のために残してあります。下はその使い方です。
1. この zip を、消さないフォルダ (例: ドキュメント\PocketRoles) に展開します。
   「PocketRoles-<版>.zip」（MOD 本体）は展開しないで、zip のまま同じフォルダに置きます
   （ネットにつながっていればこの zip だけでも OK。ランチャーが本体を取りに行きます）。
   ※ MOD の zip を展開してから置くと、その zip に入っている 64bit 用の BepInEx が使われません。
2. 「PocketRoles Launcher.cmd」をダブルクリックします。
3. 「インストール」を押します。Steam 版の Among Us をデスクトップにコピーして、
   BepInEx と PocketRoles を自動で入れます (数分かかります。Steam 版そのものは書き換えません)。
   「BepInEx をダウンロードできませんでした」「一部の手順が失敗しました」と出ても、もう一度「インストール」を押して
   「インストール完了」と出れば大丈夫です (64bit 用の BepInEx は PocketRoles の zip にも入っています)。
4. Steam を起動した状態で「起動」を押すと、mod 付きの Among Us が起動します。
   初回はタイトル画面まで 1〜2 分かかります (途中で黒い窓が出ても閉じないでください)。
   タイトル画面の右の窓に PocketRoles のパネルが出たら完了。「オンライン → 部屋を作る」で役職が有効になります。
・参加者は何も入れなくて OK。mod を入れるのは部屋を作るホストだけです。
・役職ありの部屋は公開一覧に出ません。ロビー画面の下に出る部屋コード (「/code on」で左上に大きく表示もできます) を
   Discord サーバー・LINE などのグループ・X・フレンドに伝えます (貼るだけで OK)。野良で集めたい人は、
   サブのスマホなどで名前を「役職→コード」にしたバニラの公開部屋 (案内部屋) を作って呼びます。
   チャットで「/announce」と打つとコードがコピーされ (Discord などにそのまま貼れます)、案内部屋の手順が出ます (説明書「人の集め方」)。
・画面右上の「言語」で 日本語 / 中文 / English を切り替えられます。
・不具合や要望は「報告 zip を作る」を押して、できた zip をメールに添付してください。
   不具合: pocketroles.report@gmail.com   要望: pocketroles.report+request@gmail.com
・初回に「WindowsによってPCが保護されました」(SmartScreen) が出たら、「詳細情報」を押し、発行元が
   「不明な発行元」なら「実行」を押してください。署名をしていないために出る画面です。偽物でも同じ画面が出るので、
   ファイルは GitHub の公式のページ (https://github.com/wakayamachannel/PocketRoles/releases) からだけ落としてください。
・部屋に入る人はゲーム内でチャットに「/cmd h」と打つと、自分の役職やコマンド一覧が自分だけに届きます。
・短い時間に何度も部屋を作り直したり、試合の途中で抜けたりすると、公式サーバーの制限 (ban points) で
   しばらく部屋が作れなくなることがあります。部屋の作り直しは必要な時だけに。
・この説明を見ても導入や遊び方がわからないときは、遠慮なくメールしてください。読んで返事をします。
   質問: pocketroles.report+help@gmail.com （日本語・中文・English どれでも OK）
・消し方 (アンインストール) は、ここに書いてあります (消すためのボタンはまだありません):
   https://github.com/wakayamachannel/PocketRoles/blob/main/docs/UNINSTALL.md

【中文 (简体)】
★ 今后推荐使用新的启动器“StarPocket Client”（支持 64 位版 Among Us 2026.12.1）。
   安装方法: https://github.com/wakayamachannel/PocketRoles/blob/main/README.zh-CN.md#client
   这个启动器（PocketRoles Launcher）保留给无法运行 Client 的电脑。下面是它的用法。
1. 把这个 zip 解压到不会删除的文件夹 (例如 文档\PocketRoles)。
   “PocketRoles-<版本>.zip”(模组本体) 不要解压，以 zip 的形式直接放进同一个文件夹
   (有网络的话只用这个 zip 也可以，启动器会自动下载本体)。
   ※ 如果把模组 zip 解压后再放进去，就不会用到 zip 里的 64 位 BepInEx。
2. 双击“PocketRoles Launcher.cmd”。
3. 点击“安装”。会把 Steam 版 Among Us 复制到桌面，并自动安装 BepInEx 和 PocketRoles (需要几分钟。Steam 版本身不会被修改)。
   即使显示“无法下载 BepInEx”“有 … 个步骤失败”，再点一次“安装”，显示“安装完成”就没问题
   (64 位的 BepInEx 也包含在 PocketRoles 的 zip 里)。
4. 先启动 Steam，再点击“启动”，即可运行带 mod 的 Among Us。
   首次启动到标题画面需要 1〜2 分钟 (中途出现黑色窗口也请不要关闭)。
   标题画面右侧窗口出现 PocketRoles 面板即安装完成。“在线 → 创建房间”后职业就会启用。
・其他玩家不需要安装任何东西，只有建房的房主需要 mod。
・有职业的房间不会出现在公开列表里。把房间画面下方显示的代码 (输入“/code on”可在左上角大字显示)
   贴到 Discord 服务器、微信・QQ 群，或直接告诉朋友即可。想招路人的话，
   用副手机等把名字改成“职业→代码”，开一个原版公开房 (引导房) 来招人。
   在聊天里输入“/announce”会复制代码 (可直接贴到 Discord 等) 并显示引导房的步骤 (见说明书“如何招人”)。
・右上角的“语言”可以切换 日本語 / 中文 / English。
・遇到问题或有建议: 点击“生成报告 zip”，把生成的 zip 作为邮件附件发送。
   问题: pocketroles.report@gmail.com   建议: pocketroles.report+request@gmail.com
・首次运行如果出现“Windows 已保护你的电脑”(SmartScreen)，请点“更多信息”，发布者是“未知发布者”的话，点“仍要运行”。
   这是因为没有签名才出现的画面。假冒的文件也会出现同样的画面，所以请只从 GitHub 的官方页面
   (https://github.com/wakayamachannel/PocketRoles/releases) 下载文件。
・进入房间的玩家在游戏内聊天输入“/cmd h”，就会只对自己显示职业和指令列表。
・短时间内反复重建房间或在对局中途退出，可能触发官方服务器的限制 (ban points)，一段时间内无法建房。
   只在必要时重建房间。
・看了说明还是不会安装或不会玩的话，请直接发邮件，我们会阅读并回复。
   提问: pocketroles.report+help@gmail.com （日本語・中文・English 均可）
・删除方法 (卸载) 写在这里 (目前还没有用来删除的按钮):
   https://github.com/wakayamachannel/PocketRoles/blob/main/docs/UNINSTALL.zh-CN.md

[English]
* We now recommend the new launcher "StarPocket Client" (it supports the 64-bit version of Among Us 2026.12.1).
   How to install it: https://github.com/wakayamachannel/PocketRoles/blob/main/README.en.md#client
   This launcher (PocketRoles Launcher) stays for PCs where the Client does not run. How to use it:
1. Extract this zip into a folder you will keep (e.g. Documents\PocketRoles).
   Do NOT extract "PocketRoles-<version>.zip" (the mod): put the zip itself into the same folder
   (with an internet connection this zip alone is enough; the launcher fetches the mod).
   Note: if you extract the mod zip first, the 64-bit BepInEx inside it is not used.
2. Double-click "PocketRoles Launcher.cmd".
3. Press "Install". It copies your Steam Among Us to the Desktop and installs
   BepInEx + PocketRoles automatically (a few minutes; your Steam copy is not modified).
   If it says "Could not download BepInEx" or "... step(s) failed", press "Install" once more: "Install complete"
   means you are fine (the 64-bit BepInEx is also inside the PocketRoles zip).
4. Start Steam, then press "Launch" to play with the mod.
   The first launch takes 1-2 minutes to reach the title screen (if a black window appears in between, do not close it).
   When the PocketRoles panel shows in the right-hand window of the title screen you are done. "Online -> Create game" and the roles are active.
- Other players install nothing; only the host who creates the room needs the mod.
- A lobby with roles never appears in the public list. Share the code shown at the bottom of the lobby screen ("/code on" also shows it big at the top-left)
   on your Discord server, in a group chat, or with friends directly. To pick up random players,
   host a vanilla PUBLIC lobby on a spare phone or any second device with the name "Roles->CODE" (a guide room).
   Type "/announce" in chat to copy the code (paste it into Discord etc.) and see the guide-room steps (README, "Getting players in").
- "Language" at the top-right switches between 日本語 / 中文 / English.
- Bugs / requests: press "Create report zip" and e-mail the zip as an attachment.
   Bugs: pocketroles.report@gmail.com   Requests: pocketroles.report+request@gmail.com
- If Windows shows "Windows protected your PC" (SmartScreen) on the first run, click "More info"; if the publisher
   is "Unknown publisher", click "Run anyway". It appears because the file is not signed. A fake file shows the same
   screen, so download the files only from the official GitHub page (https://github.com/wakayamachannel/PocketRoles/releases).
- Players in the room can type "/cmd h" in the in-game chat to get their role and the command list privately.
- Re-creating lobbies again and again in a short time, or leaving games half-way, can trigger the official servers'
   ban points and block lobby creation for a while. Re-create a lobby only when you must.
- Still lost after reading this? Just e-mail us; we read every mail and reply.
   Questions: pocketroles.report+help@gmail.com (Japanese, Chinese or English)
- How to uninstall (there is no uninstall button yet):
   https://github.com/wakayamachannel/PocketRoles/blob/main/docs/UNINSTALL.en.md
'@
[IO.File]::WriteAllText((Join-Path $setupStage 'はじめに.txt'), ($readme -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
$setupZip = Join-Path $dist ('PocketRoles-Setup-' + $ver + '.zip')
New-ZipFromDir $setupStage $setupZip

[IO.Directory]::Delete($stage, $true)

# ---- checksums ----
#   v0.5.5: この一覧にオーナーが署名します。GitHub が出す digest も、この SHA256SUMS.txt も、zip と同じリリースの中に
#   あります。つまり zip を差し替えられる相手には、その 2 つも一緒に直せます。署名の鍵だけはこの PC から出ないので、
#   Client は「鍵で署名された一覧」と照らして zip を確かめます (support\CLIENT-SUMS-VERIFY-SPEC.md)。
#   先頭の # の行は、ふつうのチェックサムの道具では読み飛ばされます (中身は署名の対象に入っています)。
$sumsPath = Join-Path $dist 'SHA256SUMS.txt'
$sumsSig = $sumsPath + '.sig'
if (Test-Path $sumsSig) { [IO.File]::Delete($sumsSig) }   # 前に作った署名は必ず合わなくなるので、先に消します
#   2026-10-01 (P9): the source zips are copied next to the list BEFORE it is written: the signing tool checks that every
#   file the list names is next to it with the same SHA-256 (adding lines by hand later would break the signature)
$listed = New-Object 'System.Collections.Generic.List[string]'
$listed.Add($modZip); $listed.Add($setupZip)
if ($SourceZipDir) {
    foreach ($s in $SourceZips) {
        $t = Join-Path $dist $s.Name
        [IO.File]::Copy($sourceFound[$s.Name], $t, $true)
        #   the copy is what gets listed and attached: check it once more
        if (-not (Test-SourceZip $t $s)) { throw ('dist に写したソースの zip が、確かめた物と違います: ' + $t) }
        $listed.Add($t)
    }
}
#   a Source-*.zip left in dist by an earlier build is not in this list: say so (never deleted here; -OutDir may be any folder)
$listedNames = @($listed | ForEach-Object { Split-Path -Leaf $_ })
foreach ($old in [IO.Directory]::GetFiles($dist, 'Source-*.zip')) {
    if ($listedNames -notcontains (Split-Path -Leaf $old)) { Write-Host ('メモ: ' + $old + ' は前のビルドの残りで、この SHA256SUMS.txt に入っていません。リリースに付けないでください') -ForegroundColor Yellow }
}
$sums = @()
foreach ($z in $listed) { $sums += ((Get-FileHash $z -Algorithm SHA256).Hash.ToLower() + '  ' + (Split-Path -Leaf $z)) }
#   （PowerShell では「,」が「+」より強く結びつくので、行ごとに ( ) で囲みます）
#   (2026-10-03: この変数は $sumsHead。$head は上で読んだ git の HEAD の番号です)
$sumsHead = @('# PocketRoles のリリースに添付するファイルの SHA-256',
          '# format=PocketRoles.Release.Sums.v1',
          ('# release=' + $ver),
          ('# built=' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)))
[IO.File]::WriteAllText($sumsPath, (((@($sumsHead) + @($sums)) -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))

# ---- v0.5.5: SHA256SUMS.txt への署名 (この画面でオーナーがパスワードを入れます) ----
#   このスクリプトは鍵もパスワードも持ちません。tools\sign-definitions.ps1 が本人に聞きます。
if ($NoSign) {
    Write-Host ''
    Write-Host '署名していません (-NoSign)。この dist は公開しないでください。' -ForegroundColor Yellow
    # finisher 2026-10-01 (review MOD 3): with [UNVERIFIED] left this build must never be signed later either; the signing
    # tool refuses it too (tools\sign-definitions.ps1 -SignRelease reads licenses\ before any key is looked for)
    if ($unverified.Count -gt 0) { Write-Host ('  licenses\ に [UNVERIFIED] が残っているので、この dist は後からも署名できません（' + ($unverified -join ', ') + '）。印を消してから -NoSign なしで作り直してください') -ForegroundColor Yellow }
    #   2026-10-02 (P9, review 1): a list without the source zips is never to be signed, not even later with -SignRelease
    elseif (-not $SourceZipDir) { Write-Host '  ソースの zip 3 つ (-SourceZipDir) がこの一覧に入っていないので、この dist には後からも署名しないでください。公開するビルドは -SourceZipDir を付けて、-NoSign なしで作り直してください' -ForegroundColor Yellow }
    else { Write-Host ('  あとで署名する: powershell -NoProfile -ExecutionPolicy Bypass -File tools\sign-definitions.ps1 -SignRelease "' + $sumsPath + '"') -ForegroundColor Yellow }
} else {
    Write-Host ''
    Write-Host 'リリースのファイルの一覧に署名します (鍵のパスワードを聞きます)' -ForegroundColor Cyan
    & $ps51 -NoProfile -ExecutionPolicy Bypass -File $signTool -SignRelease $sumsPath
    if ($LASTEXITCODE -ne 0) {
        throw ('dist\SHA256SUMS.txt に署名できませんでした。署名のないまま公開しないでください（あとで署名する: powershell -NoProfile -ExecutionPolicy Bypass -File tools\sign-definitions.ps1 -SignRelease "' + $sumsPath + '"）')
    }
}

# ---- listing ----
Write-Host 'done:'
Show-Zip $modZip
Show-Zip $setupZip
if ($SourceZipDir) { foreach ($s in $SourceZips) { Write-Host ('  ' + $s.Name + '  (' + [math]::Round($s.Bytes / 1KB) + ' KB、ソースの zip。中身は GitHub の zip のまま)') } }
Write-Host ('  SHA256SUMS.txt'); (@($sumsHead) + @($sums)) | ForEach-Object { Write-Host ('    ' + $_) }
if (Test-Path $sumsSig) { Write-Host '  SHA256SUMS.txt.sig  (署名済み)' } else { Write-Host '  SHA256SUMS.txt.sig  … ありません (このまま公開しないでください)' -ForegroundColor Yellow }
if ($head) { Write-Host ('  作った記録 (HEAD): ' + $head + ' (' + $branch + ')' + $dirtyNote) }   # -NoSign で変更が残っていれば「記録していない変更あり」が付く
Write-Host ''
if ($SourceZipDir) {
    Write-Host ('GitHub のリリースに添付するのは 7 つです (どれも ' + $dist + ' から): PocketRoles-<版>.zip・PocketRoles-Setup-<版>.zip・' + (($SourceZips | ForEach-Object { $_.Name }) -join '・') + '・SHA256SUMS.txt・SHA256SUMS.txt.sig')
} else {
    #   only a -NoSign build gets here (a signed one needs -SourceZipDir, see the top)
    Write-Host 'これは -SourceZipDir なしの試しのビルドです (公開しないでください)。公開するビルドは -SourceZipDir を付けて -NoSign なしで作り、添付は 7 つになります' -ForegroundColor Yellow
}
Write-Host '手順は support\RELEASE-SIGNING.md にあります。'

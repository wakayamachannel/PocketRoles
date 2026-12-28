# 旧版の上書き警告が、現行の再インストール手順に戻っていないかを確認する。
$ErrorActionPreference = 'Stop'
$ok = 0
$ng = 0
function Test-Text([bool]$Pass, [string]$Label) {
    if ($Pass) { $script:ok++ }
    else { $script:ng++; Write-Output "NG $Label" }
}

$root = Split-Path -Parent $PSScriptRoot
$scriptText = [IO.File]::ReadAllText((Join-Path $root 'PocketRolesLauncher.ps1'))
Test-Text ($scriptText.Contains("`$script:LauncherVersion = '0.4.2'")) 'ランチャーの実物は 0.4.2'
$changelog = [IO.File]::ReadAllText((Join-Path $root 'CHANGELOG.md'))
Test-Text ($changelog.Contains('## v0.5.8 — 2026-12-29') -and !$changelog.Contains('??')) '公開日と未確定日の残り'
function Test-Readme($File, $Old, $Keep, $Launcher, $Rollback, $Backup, $Name) {
    $text = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) $File))
    Test-Text ($text.Contains("$Name v0.4.2") -and !$text.Contains("$Name v0.4.0")) "$File ランチャーの版"
    Test-Text (!$text.Contains($Old)) "$File 旧説明の削除"
    Test-Text ($text.Contains($Keep)) "$File 編集の保持"
    Test-Text ($text.Contains($Launcher)) "$File 新ランチャーで旧版を導入"
    Test-Text ($text.Contains($Rollback) -and $text.Contains($Backup)) "$File 旧版へ戻す前の退避"
}

Test-Readme 'README.md' 'json ごと上書きされます' 'v0.5.8 の配布 ZIP で更新や再インストールをしても、`lang` の編集内容は残ります' 'v0.5.8 のランチャーは旧版の ZIP を使う場合も `lang` を上書きしません' '旧版の ZIP を手動で上書き展開する場合や、旧ランチャーで旧版の ZIP を使う場合' '先に `lang` フォルダを別の場所にコピー' 'ランチャー'
Test-Readme 'README.en.md' 'still overwrites the lang json files' 'Updates and reinstalls with the v0.5.8 release ZIP preserve your edits in `lang`' 'v0.5.8 launcher also protects `lang` when installing an older ZIP' 'extract an older ZIP manually over your installation or use an older launcher with an older ZIP' 'copy the `lang` folder to a separate location first' 'launcher'
Test-Readme 'README.zh-CN.md' 'json 仍会像以前一样整个被覆盖' '用 v0.5.8 的发布包（ZIP）更新或重新安装时，`lang` 中的修改会保留' '用旧版 ZIP 安装，v0.5.8 的启动器也不会覆盖 `lang`' '手动解压旧版 ZIP 覆盖现有文件，或用旧版启动器安装旧版 ZIP' '请先把 `lang` 文件夹复制到其他位置' '启动器'

Write-Output "ok $ok / NG $ng"
if ($ng) { exit 1 }

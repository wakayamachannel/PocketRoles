@echo off
rem ============================================================
rem  PocketRoles: Among Us アップデート後に mod 用コピーを更新する
rem   1) Steam 版のゲームファイルを mod 用フォルダへコピー (BepInEx/設定/plugins はそのまま)
rem   2) BepInEx がゲームと同じ種類 (32bit / 64bit) かを確かめる  ★2026-10-01 追加
rem   3) 古い BepInEx\interop を削除 → 次回起動時に BepInEx が新バージョン用に再生成
rem   4) ゲームを一度起動して interop を生成 (Steam を起動しておくこと)
rem   5) PocketRoles を再ビルド (build.cmd)。API が変わっていてビルドに失敗したらコード修正が必要
rem
rem  ★ 2026-10-01: Among Us 2026.9.29 (v19.0.0) から本体が 32bit → 64bit になりました。
rem     BepInEx は winhttp.dll という名前でゲームに割り込みますが、Windows は
rem     ゲームと種類の違う dll を読み込みません。つまり 32bit の BepInEx が残っていると、
rem     エラーが出るのではなく「何も起きない」状態、つまり MOD が無いのと同じになります。
rem     [1/5] は BepInEx を除外してコピーするので、それだけでは古いままです。だから [2/5] で必ず確かめます。
rem ============================================================
setlocal
set "STEAM=C:\Program Files (x86)\Steam\steamapps\common\Among Us"
set "MODDED=%~dp0..\Among Us PocketRoles"

if not exist "%STEAM%\Among Us.exe" (
  echo Steam 版が見つかりません: %STEAM%
  pause
  exit /b 1
)
if not exist "%MODDED%\BepInEx" (
  echo mod 用フォルダが見つかりません: %MODDED%
  pause
  exit /b 1
)

echo === [1/5] Steam 版のゲームファイルをコピーします ===
robocopy "%STEAM%" "%MODDED%" /E /XD BepInEx dotnet /XF winhttp.dll doorstop_config.ini steam_appid.txt /NFL /NDL /NJH /NP /R:2 /W:2
if errorlevel 8 (
  echo コピーに失敗しました。ゲームを閉じてからもう一度実行してください。
  pause
  exit /b 1
)

echo === [2/5] BepInEx がゲームと同じ種類かを確かめます ===
powershell -NoProfile -ExecutionPolicy Bypass -Command "$g={param($p)try{$s=[IO.File]::OpenRead($p);$r=New-Object IO.BinaryReader($s);$s.Position=60;$o=$r.ReadInt32();$s.Position=$o+4;$v=$r.ReadUInt16();$s.Close();$v}catch{0}};$n={param($v)switch($v){332{'32bit'}34404{'64bit'}0{'unreadable'}default{'0x'+$v.ToString('X')}}};$a=&$g ($env:MODDED+'\Among Us.exe');$b=&$g ($env:MODDED+'\winhttp.dll');Write-Host ('      game     : ' + (&$n $a));Write-Host ('      winhttp  : ' + (&$n $b));if($a -eq 0 -or $b -eq 0){exit 2};if($a -ne $b){exit 1};exit 0"
if errorlevel 2 (
  echo.
  echo     winhttp.dll か Among Us.exe を読めませんでした。BepInEx が入っていない可能性があります。
  echo     StarPocket Client を起動して「修復」を押してください。
  pause
  exit /b 1
)
if errorlevel 1 (
  echo.
  echo     ★ BepInEx がゲームと種類が違います。このままでは MOD は読み込まれません。
  echo     ★ エラーは出ません。ただ何も起きないだけなので、必ずここで直してください。
  echo.
  echo     直し方: StarPocket Client を起動してください。種類の違いに気づいて、
  echo             正しい BepInEx を入れ直します ^(src\Core\Installer.cs の StepBepInEx^)。
  echo.
  echo     手で直す場合は、builds.bepinex.dev から BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735 を取って、
  echo     BepInEx\core と dotnet と winhttp.dll と doorstop_config.ini を入れ替えてください。
  echo     ^(BepInEx\config と BepInEx\plugins と BepInEx\PocketRoles は消さないこと^)
  pause
  exit /b 1
)

echo === [3/5] 古い interop を削除します ===
if exist "%MODDED%\BepInEx\interop" rmdir /s /q "%MODDED%\BepInEx\interop"
if exist "%MODDED%\BepInEx\cache" rmdir /s /q "%MODDED%\BepInEx\cache"

echo === [4/5] ゲームを起動して interop を生成します (Steam を起動しておいてください) ===
echo     初回起動は 1～3 分かかります。タイトル画面まで出たらゲームを閉じてください。
start "" /wait "%MODDED%\Among Us.exe"

if not exist "%MODDED%\BepInEx\interop\Assembly-CSharp.dll" (
  echo interop が生成されていません。BepInEx\LogOutput.log を確認してください。
  pause
  exit /b 1
)

echo === [5/5] PocketRoles を再ビルドします ===
call "%~dp0build.cmd"
if errorlevel 1 (
  echo.
  echo ビルドに失敗しました。ゲームの API が変わった可能性があります。
  echo エラー内容を添えて「PocketRoles をアップデート対応して」と依頼してください。
  pause
  exit /b 1
)

echo.
echo 完了しました。BepInEx\LogOutput.log に "PocketRoles ... loaded" が出ていれば OK です。
echo そこに書かれている対応版と、実際に動いている版が同じかも見てください。
echo   例: PocketRoles v0.5.6 loaded (for Among Us 2026.9.29, running 2026.9.29)
pause
endlocal

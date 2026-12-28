# ビルドのしかた

[日本語](BUILDING.md) | [English](BUILDING.en.md) | [简体中文](BUILDING.zh-CN.md)

このページは、PocketRoles を自分でビルド（ソースからプログラムを作ること）したい人のためのものです。
遊ぶだけなら、ビルドはいりません。GitHub Releases の zip とランチャーを使ってください（[README](../README.md)）。

## 1. MOD 本体（`PocketRoles.dll`）

### いるもの

| もの | くわしく |
|---|---|
| Windows 10 / 11（64bit） | 2026.9.29 からゲーム本体が 64bit になりました。32bit の Windows では Among Us じたいが動きません。 |
| .NET SDK 8.0 | `build.cmd` は `%USERPROFILE%\.dotnet\dotnet.exe` があればそれを使い、なければ PATH の `dotnet` を使います。作者は 8.0.424 を使っています。 |
| Among Us のコピー（Steam 版 2026.12.1） | MOD はこの版に合わせて作っています（`src/PocketRolesPlugin.cs` の `SupportedGameVersion`）。 |
| そのコピーに入れた BepInEx 6.0.0-be.735（Unity.IL2CPP・**win-x64**） | ゲームを **1 回起動** すると、BepInEx が `BepInEx\interop` に DLL を作ります。ビルドにはこれがいります。このとき BepInEx は、`unity.bepinex.dev` から Unity の部品をダウンロードします（BepInEx の動きです）。**BepInEx はゲームと同じ種類（64bit）でないといけません。**くわしくは下の [ゲームが新しい版になったら](#ゲームが新しい版になったら) を読んでください。 |
| インターネット（はじめてのビルドと、interop を作るゲームの起動の時） | interop を作る時は、上のとおり BepInEx がダウンロードします。MOD は `net6.0` 向けです。.NET 8 SDK には .NET 6 の参照パック（`Microsoft.NETCore.App.Ref` 6.0.x など）が入っていないので、はじめてのビルドで nuget.org から取ります。ほかの NuGet パッケージは使いません。 |

いちばんかんたんな準備: GitHub Releases の `PocketRoles-Setup-<版>.zip` を、ソースのフォルダとは別の場所に展開して、そのランチャーの「インストール」を押します。
デスクトップに `Among Us PocketRoles`（BepInEx 入りのゲームのコピー）ができます。
そのあと Steam を起動して、ランチャーの「起動」を押し、ゲームを 1 回開いてください（はじめはタイトル画面まで 1〜2 分かかります）。
ソースのフォルダの中でランチャーを開くと開発モードになり、「インストール」のボタンはありません。
> Among Us の対応版を変える時は、Aegis のトレイ（`aegis\Aegis.ps1` の対応版の一覧）と MOD（`src\PocketRolesPlugin.cs` の `SupportedGameVersion`）の両方を直し、`ClientHintTests` と `tools\test-aegis-game-version.ps1` を実行してください。

デスクトップが OneDrive でバックアップされている PC では、コピーは `%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles` にできます。
このときは、ビルドに `-p:GameDir="%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles"` を付けてください。

### ビルドが使うゲームのファイル

`PocketRoles.csproj` は、ゲームのコピーのフォルダ（`GameDir`）にある次のファイルを使います。
どれも Innersloth・Unity・BepInEx のファイルなので、このリポジトリには入っていません。

- `BepInEx\core\BepInEx.Core.dll`
- `BepInEx\core\BepInEx.Unity.IL2CPP.dll`
- `BepInEx\core\BepInEx.Unity.Common.dll`
- `BepInEx\core\0Harmony.dll`
- `BepInEx\core\Il2CppInterop.Runtime.dll`
- `BepInEx\core\Il2CppInterop.Common.dll`
- `BepInEx\interop\*.dll`（ゲームを BepInEx 付きで起動すると作られます）

このため、いまのビルドのしかたでは MOD 本体を公開の GitHub Actions でビルドできず、署名もしません（[コード署名のポリシー](CODE-SIGNING.md)）。

### フォルダの置き方

`GameDir` を指定しないと、ソースのフォルダの**となり**にある `Among Us PocketRoles` を使います。

```
デスクトップ\
  PocketRoles\             ← このリポジトリ（ソース）
  Among Us PocketRoles\    ← BepInEx 入りのゲームのコピー
```

ほかの場所にあるときは、`-p:GameDir="<ゲームのコピーのフォルダ>"` を付けます。

### ビルドする

ソースのフォルダで `build.cmd` を実行します。中身は `dotnet build -c Release` です（付けた引数はそのまま渡します）。

```
build.cmd
build.cmd -p:NoCopy=true
build.cmd -p:GameDir="D:\Games\Among Us PocketRoles"
```

- できるもの: `bin\PocketRoles.dll`
- `GameDir` に `BepInEx\plugins` があれば、そこにもコピーします。`-p:NoCopy=true` を付けるとコピーしません。
- `lang\*.json`（言語ファイル）と `assets\PocketRoles-256.png`（メニューのアイコン）は、DLL の中に入ります。
- 版の番号は `PocketRoles.csproj` の `<Version>`（DLL のファイルの版）と、`src/PocketRolesPlugin.cs` の `Version`（BepInEx に見せる版）の 2 か所にあります。いまはどちらも 0.5.8 です。版を上げる時は両方を直します。

`build.cmd` を使わないときは、たとえば次のようにします。

```
dotnet build PocketRoles.csproj -c Release -p:NoCopy=true
```

`stubs\` にあるのは、1 つの部分だけを分けてビルドするための代わりの部品（スタブ）です。ふつうのビルドでは使いません（`PocketRoles.csproj` が外します）。
いまの `src` には同じ名前の部品がそろっているので、`-p:UseStubs=true` を付けると同じ名前のクラスが 2 つになり、ビルドがエラーで止まります。

### ランチャーの開発モードでビルドする

`PocketRoles.csproj` と同じフォルダで `PocketRoles Launcher.cmd` を開くと、ランチャーは開発モードになります。
開発モードは `%USERPROFILE%\.dotnet\dotnet.exe` を使います。

- 「再ビルドのみ」: `dotnet build -c Release` を実行して、できた DLL を `BepInEx\plugins` に置きます。
- 「更新チェック / 更新」: Steam 版をコピーし直す → **BepInEx がゲームと同じ種類（32bit / 64bit）か確かめる** →
  古い `BepInEx\interop` と `BepInEx\cache` を消す → ゲームを起動して interop を作り直す → 再ビルド。Steam を起動しておいてください。

### ゲームが新しい版になったら

`BepInEx\interop` を作り直してからビルドします（上の「更新チェック / 更新」、またはコマンド版の `update-game.cmd` がやってくれます）。
`SupportedGameVersion` とちがう版のゲームでは、MOD は動きません（`[General] IgnoreVersionMismatch = true` にしたときだけ動きます）。

`update-game.cmd` は次の 5 つの段でできています。

| 段 | やること |
|---|---|
| [1/5] | Steam 版のゲームファイルを MOD 用のコピーに上書きします（`BepInEx`・`dotnet`・`winhttp.dll`・`doorstop_config.ini`・`steam_appid.txt` はそのまま残します） |
| [2/5] | **BepInEx がゲームと同じ種類（32bit / 64bit）かを確かめます**（下を読んでください） |
| [3/5] | 古い `BepInEx\interop` と `BepInEx\cache` を消します |
| [4/5] | ゲームを 1 回起動して interop を作り直します（Steam を起動しておいてください。タイトル画面が出たらゲームを閉じます） |
| [5/5] | `build.cmd` で MOD を再ビルドします |

#### いちばん気をつけること: BepInEx の種類（32bit / 64bit）

ゲームの更新で、**ゲーム本体の種類が変わることがあります。**
2026.9.29（v19.0.0）で実際に起きました。Among Us は **32bit から 64bit になりました。**

BepInEx は `winhttp.dll` という名前でゲームに入り込みます。
Windows は、**ゲームと種類のちがう `winhttp.dll` を読み込みません。**
このとき **エラーは何も出ません。ただ何も起きません。** MOD が入っていないのと同じ状態になり、
「ゲームは動くのに MOD だけ出てこない」という、いちばん気づきにくい形になります。

[1/5] は `BepInEx` フォルダと `winhttp.dll` をコピーの対象から外します。
そのためゲームだけが新しくなり、BepInEx は古い種類のまま残ります。だから [2/5] で必ず確かめます。

**確かめ方**

- ふつうは `update-game.cmd` の [2/5] が自動で見ます。`game` と `winhttp` の種類を両方出して、ちがったらそこで止まります。
- 手で見るときは、PE ヘッダの `Machine` を読みます。ファイルの 0x3C の位置にある数が PE ヘッダの場所で、その 4 バイト先の 2 バイトが `Machine` です。
  `0x014C`（10 進 332）が 32bit、`0x8664`（10 進 34404）が 64bit です。
  `Among Us.exe` と `winhttp.dll` の両方を読んで、同じなら大丈夫です。

**直し方**

1. いちばんかんたんなのは、StarPocket Client（ランチャー）の「修復」です。種類のちがいに気づいて、合う BepInEx を入れ直します。
2. 手で直すときは、builds.bepinex.dev からゲームと同じ種類の zip を取って、次の 4 つを入れ替えます。
   - `BepInEx\core`
   - `dotnet`
   - `winhttp.dll`
   - `doorstop_config.ini`

   **`BepInEx\config` と `BepInEx\plugins` と `BepInEx\PocketRoles` は消さないでください。** 設定・MOD・言語ファイルがここに入っています。
3. 入れ替えたら `BepInEx\interop` と `BepInEx\cache` を消して、もう一度ゲームを 1 回起動し、再ビルドします（[3/5] からやり直しです）。

いまの版（2026.12.1）で使う BepInEx は次のものです。

| もの | 中身 |
|---|---|
| ファイル名 | `BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip` |
| 大きさ | 34,202,062 バイト（約 34 MB） |
| SHA-256 | `badef8112853a00939a0df6ca143bc0a4e3dc02bd4d21b873302731bfa0e4df4` |
| 取得元 | https://builds.bepinex.dev/projects/bepinex_be/735/ |
| `winhttp.dll` | 26,112 バイト（doorstop 4.3.0、64bit） |

BepInEx の版じたいは be.735 のままで、変わっていません。変わったのは種類だけです。
`winhttp.dll` が 22,016 バイトなら、それは古い 32bit のものです。入れ替えてください。

## 2. リリースの zip（`build-release.ps1`、作者用）

```
powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 -SourceZipDir <フォルダ> [-GameDir <フォルダ>] [-BepZip <zip>] [-SkipBuild] [-OutDir <フォルダ>] [-NoSign]
```

`-SourceZipDir` には、LGPL の部品（BepInEx・Il2CppInterop・Unity Doorstop）のソースの zip 3 つ「だけ」が入ったフォルダを渡します。
署名するビルド（`-NoSign` なし）では必ず要ります。無いと、何も作らずに最初に止まります。省けるのは `-NoSign` の試しのビルドだけです。

`-GameDir`（v0.5.6 から）は、ビルドと 64bit の検査が読むゲームのフォルダです。BepInEx を 1 回起動して、`BepInEx\core` と `BepInEx\interop` ができたフォルダを渡します。省くと、リポジトリの隣の `Among Us PocketRoles` を使います。読むだけで、何も書きません。
`-BepZip`（v0.5.6 から）は、MOD の zip に入れる BepInEx（win-x64）の zip です。省くと `<OutDir>\_cache`・`%TEMP%\PocketRolesLauncher` の順に探し、無ければ配布元から落とします。どの場合も、大きさか SHA-256 が上の表と違えば止まります。

順番にこうします。どこかで合わないと、そこで止まります。

1. `PocketRoles.csproj` の `<Version>` を読みます。
2. `-GameDir` のフォルダに `BepInEx\core` と `BepInEx\interop` があるか、ゲームの版（`Among Us_Data\globalgamemanagers`）が `SupportedGameVersion` と同じか、`BepInEx\interop` がゲーム本体（`GameAssembly.dll`）より後に作られた物かを確かめ、`tools\test-aegis-game-version.ps1` を回します（古い版の写しを渡しても、ビルドと 64bit の検査は通ってしまうため）。
3. BepInEx（win-x64）の zip を用意して、大きさと SHA-256 が上の表と同じか確かめます。
4. `src\Net\SelfScan.cs` の `DoorstopSha256` に、x64 の `winhttp.dll`（Doorstop 4.3.0）の指紋があるか確かめます（無いと、MOD が自分と一緒に入った `winhttp.dll` を断ります）。
5. `PocketRolesLauncher.ps1` の BepInEx の値が、どれも win-x64 か確かめます（Setup の zip のランチャーが 32bit の物を入れないため）。
6. `licenses\` のファイルに `[UNVERIFIED]`（許諾を元の文でまだ確かめていない印）が残っていないか確かめます。`-NoSign` の試しのビルドでは、注意を出して続けます（その `dist\` には後からも署名しないでください）。
7. `-SourceZipDir` を付けた時は、そのフォルダに決めた名前の 3 つのほかに何もないか、3 つの大きさと SHA-256 がスクリプトに書いた値と同じかを確かめます。
8. `src\Net\AegisRules.cs` の `MinDefinitionsVersion` と、`aegis\definitions.txt` の `version=` が同じか確かめます。
9. git で公開されるファイルに、秘密鍵らしい中身がないか確かめます（git が入っている時だけ。git がない時は、何も言わずに飛ばします）。
10. `dotnet build -c Release -p:NoCopy=true` でビルドします（`-GameDir` のフォルダの BepInEx を参照します。`-SkipBuild` なら飛ばします。ログは `dist\build.log`）。
11. `src\PocketRolesPlugin.cs` の `Version` と、できた DLL の版が、`<Version>` と同じか確かめます。
12. `tools\PatchAbiCheck` で、64bit のゲームで落ちるパッチがないか確かめます（小さい構造体を値で受け取るゲームのメソッドへのパッチ。読み込みの検査では見つかりません）。NG の行が出たら止まります。
13. パスワードのない署名の鍵がこの PC に残っていたら止めます（ファイルがあるかを見るだけです）。
14. `tools\sign-definitions.ps1 -Verify` で、定義ファイルの署名を確かめます（秘密鍵は使いません）。
15. トレイ（`aegis\Aegis.ps1`）と BAN 管理（`aegis\AegisBan.ps1`）に埋め込んだ AegisHash が `src\Net\AegisHash.cs` と同じか、`tests\aegis-hash-vectors.txt` と合うか確かめます。
16. `dist\` に次を作ります。MOD の zip を作る時は、`winhttp.dll` が x64 の Doorstop 4.3.0 の指紋と同じで 64bit の物か、BepInEx のファイルが元の zip と同じか、zip の中の順番（`winhttp.dll` が最後から 2 番目、`PocketRoles.dll` が最後。入れる途中で止まっても半端にならないため）も確かめます。
    - `PocketRoles-<版>.zip`: `BepInEx\plugins\PocketRoles.dll`、`BepInEx\PocketRoles\lang-defaults\*.json`、README（3 つの言葉）、`LICENSE`、`NOTICE`（v0.5.6 からは、確かめた BepInEx 6.0.0-be.735 win-x64 の中身・`licenses\`・`!README-64bit.txt` も）
    - `PocketRoles-Setup-<版>.zip`: `PocketRolesLauncher.ps1`、`PocketRoles Launcher.cmd`、`assets\PocketRoles.ico`、
      `aegis\Aegis.ps1`・`Aegis.cmd`・`definitions.txt`・`definitions.txt.sig`、`はじめに.txt`
    - `Source-BepInEx-6.0.0-be.735-5fef357.zip`・`Source-Il2CppInterop-1.4.6-ci.426-56bf1da.zip`・`Source-UnityDoorstop-4.3.0.zip`: `-SourceZipDir` から写したソースの zip（中身は GitHub の zip のまま）
    - `SHA256SUMS.txt`: 上の 5 つの zip のハッシュ（5 行。`-SourceZipDir` なしの試しのビルドでは、zip 2 つの 2 行）
17. `SHA256SUMS.txt` に署名して `SHA256SUMS.txt.sig` を作ります。ここで鍵のパスワードを 1 回聞きます（`tools\sign-definitions.ps1 -SignRelease` を呼びます。`-NoSign` なら飛ばします）。

GitHub のリリースには、`dist\` の 7 つ（zip 2 つ・ソースの zip 3 つ・`SHA256SUMS.txt`・`SHA256SUMS.txt.sig`）を添付します。手順は `support\RELEASE-SIGNING.md`。

定義ファイル（`aegis\definitions.txt`）には、このスクリプトは署名しません（確かめるだけです）。定義ファイルへの署名は、作者が `tools\sign-definitions.ps1` でパスワードを入れて行います。

## 3. スクリプト（ランチャー・トレイ・BAN 管理）

ビルドはいりません。Windows に最初から入っている PowerShell 5.1 と .NET Framework で動きます。
トレイ（`aegis\Aegis.ps1`）と BAN 管理（`aegis\AegisBan.ps1`）は、起動するたびに中の C# をメモリの上でコンパイルします（`.exe` は作りません）。

| 開くもの | 中身 |
|---|---|
| `PocketRoles Launcher.cmd` | ランチャー（`PocketRolesLauncher.ps1`） |
| `aegis\Aegis.cmd` | トレイ（ふだんはランチャーが起動します） |
| `aegis\AegisBan.cmd` | BAN 管理（引数はそのまま渡します。例: `-Admin`） |

試すときに使えるもの:

- `PocketRolesLauncher.ps1 -Action Install|Check|Report|Status`: 画面を出さずに動かします。`-GameDir`・`-SteamDir`・`-DesktopDir`・`-CacheDir` で本物のフォルダをさけられます。
- `aegis\Aegis.ps1 -ScanOnly`: スキャンの画面だけ出して終わります。
- `aegis\AegisBan.ps1 -SelfTest`: 画面を出さずに、C# のコンパイルと仕組みのテストだけをします（PASS / FAIL、終了コード 0 / 1）。
- `tools\sign-definitions.ps1 -Verify`: 定義ファイルの署名を確かめます（秘密鍵は使いません）。
- `tools\make-admin-kit.ps1`: 管理人に渡す `Aegis-管理人キット-<版>.zip` を `dist\` に作ります。

PowerShell のスクリプトは、`.exe` にしないで、そのままの形で配っています。ランチャーとトレイアプリ（Aegis）を 1 つにした `.exe` は StarPocket Client で、1.2.0 からは会社の署名を付けて、[配布用のページ](https://github.com/StarPocketGames/starpocket-client-releases/releases)と公式サイトで配っています（このリポジトリには入っていません）。Aegis BAN 管理は PowerShell のままです。

## 4. ReportFetcher（作者だけが使う道具）

サポートのメールを読む道具です。配っていません。

```
dotnet build tools\ReportFetcher\ReportFetcher.csproj -c Release
```

- `net8.0` 向けです。NuGet から MailKit 4.x を取ります。
- できたもの（`tools\ReportFetcher\bin\Release\net8.0\ReportFetcher.dll`）を `fetch-reports.cmd`・`reply-mail.cmd` が使います。
- メールの設定 `report-mail.json` にはパスワードが入るので、コミットしません（`.gitignore` に入っています）。

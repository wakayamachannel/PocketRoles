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
| Among Us のコピー（Steam 版 2026.9.29） | MOD はこの版に合わせて作っています（`src/PocketRolesPlugin.cs` の `SupportedGameVersion`）。 |
| そのコピーに入れた BepInEx 6.0.0-be.735（Unity.IL2CPP・**win-x64**） | ゲームを **1 回起動** すると、BepInEx が `BepInEx\interop` に DLL を作ります。ビルドにはこれがいります。このとき BepInEx は、`unity.bepinex.dev` から Unity の部品をダウンロードします（BepInEx の動きです）。**BepInEx はゲームと同じ種類（64bit）でないといけません。**くわしくは下の [ゲームが新しい版になったら](#ゲームが新しい版になったら) を読んでください。 |
| インターネット（はじめてのビルドと、interop を作るゲームの起動の時） | interop を作る時は、上のとおり BepInEx がダウンロードします。MOD は `net6.0` 向けです。.NET 8 SDK には .NET 6 の参照パック（`Microsoft.NETCore.App.Ref` 6.0.x など）が入っていないので、はじめてのビルドで nuget.org から取ります。ほかの NuGet パッケージは使いません。 |

いちばんかんたんな準備: GitHub Releases の `PocketRoles-Setup-<版>.zip` を、ソースのフォルダとは別の場所に展開して、そのランチャーの「インストール」を押します。
デスクトップに `Among Us PocketRoles`（BepInEx 入りのゲームのコピー）ができます。
そのあと Steam を起動して、ランチャーの「起動」を押し、ゲームを 1 回開いてください（はじめはタイトル画面まで 1〜2 分かかります）。
ソースのフォルダの中でランチャーを開くと開発モードになり、「インストール」のボタンはありません。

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
- 版の番号は `PocketRoles.csproj` の `<Version>`（DLL のファイルの版）と、`src/PocketRolesPlugin.cs` の `Version`（BepInEx に見せる版）の 2 か所にあります。いまはどちらも 0.5.5 です。版を上げる時は両方を直します。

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

いまの版（2026.9.29）で使う BepInEx は次のものです。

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
powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 [-SkipBuild] [-OutDir <フォルダ>]
```

順番にこうします。どこかで合わないと、そこで止まります。

1. `PocketRoles.csproj` の `<Version>` を読みます。
2. `src\Net\AegisRules.cs` の `MinDefinitionsVersion` と、`aegis\definitions.txt` の `version=` が同じか確かめます。
3. git で公開されるファイルに、秘密鍵らしい中身がないか確かめます（git が入っている時だけ。git がない時は、何も言わずに飛ばします）。
4. `dotnet build -c Release -p:NoCopy=true` でビルドします（`-SkipBuild` なら飛ばします。ログは `dist\build.log`）。
5. パスワードのない署名の鍵がこの PC に残っていたら止めます（ファイルがあるかを見るだけです）。
6. `tools\sign-definitions.ps1 -Verify` で、定義ファイルの署名を確かめます（秘密鍵は使いません）。
7. `dist\` に次を作ります。
   - `PocketRoles-<版>.zip`: `BepInEx\plugins\PocketRoles.dll`、`BepInEx\PocketRoles\lang\*.json`、README（3 つの言葉）、`LICENSE`、`NOTICE`
   - `PocketRoles-Setup-<版>.zip`: `PocketRolesLauncher.ps1`、`PocketRoles Launcher.cmd`、`assets\PocketRoles.ico`、
     `aegis\Aegis.ps1`・`Aegis.cmd`・`definitions.txt`・`definitions.txt.sig`、`はじめに.txt`
   - `SHA256SUMS.txt`: 2 つの zip のハッシュ

このスクリプトは署名しません。定義ファイルへの署名は、作者が `tools\sign-definitions.ps1` でパスワードを入れて行います。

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

PowerShell のスクリプトは、`.exe` にしないで、そのままの形で配っています。Starpocket Client とそのトレイアプリ（Aegis）・Aegis BAN 管理を GitHub Actions で `.exe` にするのは、これからの予定です（[コード署名のポリシー](CODE-SIGNING.md)）。

## 4. ReportFetcher（作者だけが使う道具）

サポートのメールを読む道具です。配っていません。

```
dotnet build tools\ReportFetcher\ReportFetcher.csproj -c Release
```

- `net8.0` 向けです。NuGet から MailKit 4.x を取ります。
- できたもの（`tools\ReportFetcher\bin\Release\net8.0\ReportFetcher.dll`）を `fetch-reports.cmd`・`reply-mail.cmd` が使います。
- メールの設定 `report-mail.json` にはパスワードが入るので、コミットしません（`.gitignore` に入っています）。

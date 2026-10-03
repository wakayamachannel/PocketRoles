# GitHub Release 本文（v0.5.6）

`https://github.com/wakayamachannel/PocketRoles/releases/new` の本文にそのまま貼る文面（設計 2-4 の案。2026-10-01）。

- **タグ: `v0.5.6` そのもの**（`v0.5.6-xxx` などは不可。古いランチャーが別の版と読みます）。
- タイトル: `PocketRoles v0.5.6（Among Us 2026.9.29・64bit 対応）`（ランチャーはタイトルを読まないので自由）。
- **下書き・プレリリースにしない**（`/releases/latest` に出ず、古いランチャーにも Client にも見えません）。
- 添付は 7 つ: `PocketRoles-0.5.6.zip`（この名前ちょうど）・`PocketRoles-Setup-0.5.6.zip`・ソースの zip 3 つ（`Source-BepInEx-6.0.0-be.735-5fef357.zip`・`Source-Il2CppInterop-1.4.6-ci.426-56bf1da.zip`・`Source-UnityDoorstop-4.3.0.zip`）・`SHA256SUMS.txt`・`SHA256SUMS.txt.sig`（7 つとも `build-release.ps1 -SourceZipDir` が `dist\` に作ります。手順は `support\RELEASE-SIGNING.md`）。Client の zip はここに付けません（リンクだけ）。
- **一度上げた `PocketRoles-0.5.6.zip` は上げ直さない**（古いランチャーは `%TEMP%\PocketRolesLauncher\PocketRoles-0.5.6.zip` が残っていると落とし直しません）。直す時は v0.5.7 を出します。
- 公開の順番（持ち主の決定 Q7: MOD v0.5.6 と StarPocket Client v1.1.2 は同じ日に一緒に。2026-10-01 の見直しで **MOD が先**）:
  1. ブランチ `amongus-2026.9.29` を **main に 1 つのコミットとして入れる**（main にだけある 2b28815・18e7339 は残す。README 3 言語の先頭の「まだ対応していません」の行は消し、このブランチの「v0.5.6 で対応しています」の行にする）。
  2. その main で `build-release.ps1 -SourceZipDir "<デスクトップの PocketRoles-source-0.5.6>"`（署名あり。`-SourceZipDir` を付け忘れると、何も作らずに最初に止まります）→ main を push → tag `v0.5.6` を **main のそのコミット**に付けて push → リリースを公開。
  3. 古いランチャーで「更新を確認」して確かめる（T5）→ 定義ファイルの `minmod = 0.5.6` に署名して main に push（持ち主。署名の道具は csproj が 0.5.6 の作業ツリーでないと断る）。
  4. StarPocket Client v1.1.2（お知らせに v0.5.6 の公開時刻を入れてから）→ 告知（Discord・bilibili・YouTube・サイト）。
  - **Client を先に出さない**: Client v1.1.2 は 64bit の BepInEx を入れるので、その時の最新が MOD 0.5.5（64bit の検査で NG 2 個）だと、試合の開始で落ちるおそれがあります。
- LGPL の部品（BepInEx・Il2CppInterop・Doorstop）のソースはリリースに添付すると決めました（2026-10-01）。名前は `Source-` で始まり、`PocketRoles-` では始めません。古いランチャーは `PocketRoles-` で始まり `Setup` を含まない最初の zip を MOD として取ります（`PocketRolesLauncher.ps1:865`）。
- 「はい」のボタンの字は Windows の言語で変わります（中国語の Windows では「是」）。画面の実物で最後に確かめてください。

---

【日本語】
Among Us 2026.9.29（64bit）に対応しました。
■ 今までのランチャー（PocketRoles Launcher）の人
  「更新を確認」→「はい」を押してください。64bit 用の BepInEx も一緒に入ります（この zip に入っています）。
  Steam 版が更新されていると聞かれたら「はい」（コピーを作り直します）。左上に「PocketRoles v0.5.6」が出れば OK です。
  入室制限（Aegis）のトレイに「対応版は 2026.8.18」と出ることがありますが、そのまま遊べます（「更新を確認」で入れ替わるのは MOD だけで、トレイは古い版のままだからです。StarPocket Client v1.1.1 でも同じ文が出ます。v1.1.2 で消えます）。消すには、StarPocket Client v1.1.2 以降に乗り換えるか、ランチャーとトレイを閉じてから PocketRoles-Setup-0.5.6.zip を【展開して】今のランチャーのフォルダに上書きします。
  これからは新しいランチャー「StarPocket Client」をおすすめします → https://github.com/wakayamachannel/StarPocketClient/releases/latest
  （乗り換えの手順: https://github.com/wakayamachannel/PocketRoles#client ）
■ zip を自分で落とす人（「更新を確認」が失敗する人）
  PocketRoles-0.5.6.zip は【展開しないで】、ランチャー（PocketRoles Launcher.cmd）と同じフォルダにそのまま置き、「インストール」を押してください。
  展開してから置くと、64bit 用の BepInEx が入りません。
■ StarPocket Client の人
  「更新を確認」を押し、プレイボタンが「アップデート」になったら押してください。v0.5.6 と一緒に 64bit 用の BepInEx に入れ替わります（v1.1.1 でも同じです）。
  新しい StarPocket Client v1.1.2 では、状態の欄に「修復が必要です」と出たら「修復」でも直ります。v1.1.2 をおすすめします → https://github.com/wakayamachannel/StarPocketClient/releases/latest
■ Steam から起動するふつうの Among Us は、いつもどおり遊べます。
■ 分かっている不具合: ローカル（LAN）の部屋で、2 試合目が始まらないことがあります（開始のカウントの後、ロビーのまま止まります）。ゲームを起動し直すと、また遊べます。ネットの部屋では起きません。次の版で直します。
この zip には BepInEx 6.0.0-be.735（win-x64）と .NET ランタイムが入っています（許諾は licenses フォルダと NOTICE）。
Source- で始まる 3 つの zip は、BepInEx などの部品のソースです（部品の許諾に合わせて付けています。遊ぶのには要りません）。

【中文 (简体)】
已支持 Among Us 2026.9.29（64 位）。
■ 使用原来的启动器（PocketRoles Launcher）的人
  请按“检查更新”→“是”。64 位的 BepInEx 会一起装好（已包含在此 zip 中）。
  如果提示 Steam 版已更新，请选“是”（重新制作副本）。左上角显示“PocketRoles v0.5.6”即可。
  限制进入（Aegis）的托盘可能会显示“支持的版本为 2026.8.18”，但可以照常游玩（“检查更新”只会替换 MOD，托盘仍是旧版本。StarPocket Client v1.1.1 也会显示同一句话，v1.1.2 起不再显示）。想让它消失: 换到 StarPocket Client v1.1.2 或更新的版本，或者先关闭启动器和托盘，再把 PocketRoles-Setup-0.5.6.zip【解压后】覆盖到你现在启动器所在的文件夹。
  今后推荐使用新的启动器“StarPocket Client” → https://github.com/wakayamachannel/StarPocketClient/releases/latest
  （更换步骤: https://github.com/wakayamachannel/PocketRoles/blob/main/README.zh-CN.md#client ）
■ 自己下载 zip 的人（“检查更新”失败的人）
  PocketRoles-0.5.6.zip【不要解压】，直接放到启动器（PocketRoles Launcher.cmd）所在的文件夹，然后点“安装”。
  解压后再放进去的话，64 位的 BepInEx 不会被安装。
■ 使用 StarPocket Client 的人
  请按“检查更新”，“开始游戏”按钮变成“更新”后点它。会和 v0.5.6 一起换成 64 位的 BepInEx（v1.1.1 也一样）。
  新的 StarPocket Client v1.1.2 在状态栏显示“需要修复”时，按“修复”也可以。推荐使用 v1.1.2 → https://github.com/wakayamachannel/StarPocketClient/releases/latest
■ 从 Steam 启动的普通 Among Us 照常可以玩。
■ 已知问题：在本地（LAN）房间中，第 2 局有时无法开始（倒计时结束后停在大厅）。重新启动游戏即可继续玩。在线房间不会出现此问题。将在下个版本修复。
此 zip 包含 BepInEx 6.0.0-be.735（win-x64）和 .NET 运行库（许可见 licenses 文件夹和 NOTICE）。
以 Source- 开头的 3 个 zip 是 BepInEx 等组件的源代码（按其许可附上，玩游戏不需要下载）。

[English]
Supports Among Us 2026.9.29 (64-bit).
■ If you use the old launcher (PocketRoles Launcher)
  Press "Check for updates" -> "Yes". The 64-bit BepInEx comes with it (it is in this zip).
  If it says the Steam version was updated, answer "Yes" (it rebuilds the copy). "PocketRoles v0.5.6" at the top left means it worked.
  The room-restriction (Aegis) tray may say "supported: 2026.8.18"; you can still play ("Check for updates" replaces only the mod, the tray stays the old version. StarPocket Client v1.1.1 shows the same line; v1.1.2 no longer does). To make it go away, switch to StarPocket Client v1.1.2 or later, or close the launcher and the tray, then EXTRACT PocketRoles-Setup-0.5.6.zip and let it overwrite the folder of your current launcher.
  We now recommend the new launcher, "StarPocket Client" -> https://github.com/wakayamachannel/StarPocketClient/releases/latest
  (How to switch: https://github.com/wakayamachannel/PocketRoles/blob/main/README.en.md#client )
■ If you download the zip yourself ("Check for updates" fails)
  Do NOT extract PocketRoles-0.5.6.zip. Put it as it is in the folder of the launcher (PocketRoles Launcher.cmd) and press "Install".
  If you extract it first, the 64-bit BepInEx is not installed.
■ If you use StarPocket Client
  Press "Check for updates", then press "Update" when the play button shows it. The 64-bit BepInEx comes with v0.5.6 (v1.1.1 too).
  In the new StarPocket Client v1.1.2, "Repair" also fixes it when the status line says "Needs a repair". We recommend v1.1.2 -> https://github.com/wakayamachannel/StarPocketClient/releases/latest
■ Plain Among Us started from Steam works as always.
■ Known issue: in a local (LAN) lobby, the second game may not start (it stays in the lobby after the countdown). Restart the game to play again. Online lobbies are not affected. It will be fixed in the next version.
This zip contains BepInEx 6.0.0-be.735 (win-x64) and the .NET runtime (licences: the licenses folder and NOTICE).
The 3 zips starting with Source- are the source code of BepInEx and other parts (attached as their licences require; you do not need them to play).

---

### SHA-256（公開の日に `dist\SHA256SUMS.txt` から書き写す）

```
（ここに SHA256SUMS.txt の指紋の 5 行）
```

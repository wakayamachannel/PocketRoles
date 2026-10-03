# コード署名のポリシー（Code signing policy）

[日本語](CODE-SIGNING.md) | [English](CODE-SIGNING.en.md) | [简体中文](CODE-SIGNING.zh-CN.md)

> **いまの状態: 署名はしていません（無料の署名の申し込みは、今回は通りませんでした）。**
>
> PocketRoles は、[SignPath Foundation](https://signpath.org) の無料のコード署名（オープンソースのためのもの）に 2026-09-26 に申し込みました。
> 2026-10-02 に「まだ広く知られていないので、今回は承認できない」という返事が来ました。広く使われるようになったら、申し込み直します。
>
> いま配っているファイル（ランチャーの `.cmd`・`.ps1`、MOD の DLL）には署名がありません。はじめて開いたときに Windows の青い画面
> （SmartScreen「Windows によって PC が保護されました」）が出るのは、このためです。
> 承認されたら、署名するのは StarPocket Client（公開済み）の `.exe` からです。いまのファイルには、承認されたあとも署名しません。
> 署名したあとも、はじめのうちは青い画面が出ることがあります。

## コード署名ってなに？

アプリに付ける「だれが作ったか」と「あとから書き換えられていないか」の証明です。
署名があると、Windows がアプリを確かめられます。署名がなくても中身は同じですが、Windows は発行元を「不明な発行元」と表示します。

## 署名するもの（承認されたら）

- **StarPocket Client**（PocketRoles の新しいランチャー）の `StarPocket Client.exe` の 1 つだけです。
  Client は公開済みです（v1.0.0 は 2026-09-25。いまの最新は v1.1.1）。ソースは別の公開リポジトリ <https://github.com/wakayamachannel/StarPocketClient> にあります。
  - トレイアプリ（Aegis アンチチート）は、Client では同じ `.exe` の中に入っています（今までのランチャーでは `aegis/Aegis.ps1`）。
  - Aegis BAN 管理（`aegis/AegisBan.ps1`）は、いまは PowerShell のままで、署名しません。

署名するのは、Client の公開リポジトリのソースから、公開の **GitHub Actions**（Client の `.github/workflows/build.yml`）がビルドしたファイルだけです。作者の PC で作ったファイルには署名しません。
この GitHub Actions は秘密の値を 1 つも使わず、できたもの（`StarPocketClient-unsigned`）をそのまま配っています。だれでも、同じソースから同じものを作って確かめられます。
MOD のこのリポジトリには、GitHub Actions のビルドはありません（下の「署名しないもの」）。

## 署名しないもの

- **MOD 本体 `PocketRoles.dll`**: ビルドに Among Us のファイル（BepInEx がゲームから作る `BepInEx\interop` の DLL）がいります。
  これは Innersloth のもので、公開の GitHub Actions には置けません。だから、いまのビルドのしかたでは作者の PC でビルドしていて、署名はしません（[ビルドのしかた](BUILDING.md)）。
- **BepInEx**: ほかのプロジェクトのものです。v0.5.6 からは MOD の zip に入っています（配布元の zip の大きさと SHA-256 を確かめた中身だけ）。今までのランチャーは builds.bepinex.dev からも取ってきます。
- **今までのランチャーとスクリプト**（`.ps1`・`.cmd`）: 署名しません。置きかえ先は StarPocket Client です（README の[乗り換え](../README.md#client)）。
- **Among Us 本体**: Innersloth のものです。

署名するファイルには、Innersloth のもの（ゲームのプログラムやファイル）は入れません。
`NOTICE` にある Innersloth の一文（「一部は Innersloth のもの」）は、Among Us の名前や絵を使う MOD に、Innersloth の MOD のルール（Among Us Mod Policy）が求めている断り書きです。

GitHub Releases からダウンロードした 2 つの zip（`PocketRoles-<版>.zip` と `PocketRoles-Setup-<版>.zip`）は、同じリリースの `SHA256SUMS.txt` にあるハッシュ（ファイルの指紋）と比べて、書き換えられていないかを確かめられます（`SHA256SUMS.txt.sig` は、その一覧への作者の署名です）。
たとえば PowerShell で `Get-FileHash .\PocketRoles-Setup-0.5.6.zip` と打つと `Hash` が出ます。それが `SHA256SUMS.txt` の同じ名前の行と同じなら、書き換えられていません（大文字と小文字のちがいは気にしなくて大丈夫です）。くわしくは README の[本物の見分け方](../README.md#safety-real)にあります。
ランチャーはダウンロードの時に `SHA256SUMS.txt` を確かめません。また、ランチャーが入れたあとのファイルや BepInEx は、この方法では確かめられません。

## 役割（Team roles）

いまは作者ひとりで作っています。

- **Committers and reviewers**（ほかの人の確認なしでソースを変えてよい人・ほかの人の変更を確かめる人）:
  [@wakayamachannel](https://github.com/wakayamachannel)（リポジトリの持ち主。このページの「作者」と同じ人です）
- **Approvers**（その版に署名してよいかを決める人）:
  [@wakayamachannel](https://github.com/wakayamachannel)（リポジトリの持ち主）

約束すること:

- ほかの人からの Pull Request は、持ち主が全部読んで確かめてから取り込みます。
- 署名のお願い（signing request）は、**毎回**持ち主が SignPath で自分で承認します。自動では署名されません。
- 持ち主は GitHub で 2 段階認証（2FA。GitHub の画面では Two-factor authentication）を使っています。SignPath のアカウントでも 2 段階認証を使います。

## 署名の流れ（承認されたら）

1. 版の番号を決めて、Client の公開リポジトリにタグを付けます。
2. GitHub Actions がソースからビルドします（タグでも、ふだんと同じビルドが走ります）。
3. SignPath に署名のお願いが届きます。
4. 持ち主が 2 段階認証で SignPath にログインして、中身を確かめてから承認します。
5. 署名されたファイルを GitHub Releases に載せます。

## 署名の条件と、StarPocket Client でできていること

[SignPath Foundation の条件](https://signpath.org/terms.html)を守ります。署名する StarPocket Client が、それぞれの条件をどうしているかは、Client のリポジトリの `docs/CODE-SIGNING.md`（4. と 9.）に、コードの場所といっしょに書いてあります。ここには要点だけを書きます。

- **オープンソース（GPL-3.0-or-later）のままにする** → Client は GPL-3.0-or-later です（`LICENSE`・`NOTICE`）。
- **ウイルスや、望まれない動きをするプログラムにしない** → Client がほかのプログラムを起動するのはソースの 1 か所だけで、起動してよいものは決め打ちの一覧だけです。シェル（`powershell.exe`・`cmd.exe` など）は起動しません。GitHub Actions が毎回これを確かめます。自分を更新するしくみはありません。
- **署名するファイルには、ソースから作ったものだけを入れる** → 署名するのは `StarPocket Client.exe` の 1 つだけで、公開の GitHub Actions がソースからビルドしたものです。隣にある WebView2 の DLL は Microsoft が署名済みのもので、触りません。
- **PC の設定を変える時（Windows といっしょに起動する、ショートカットを作る など）は、先に知らせる** → ショートカットは、設定のボタンを押した時だけ作ります。「Windows の起動時に開く」は設定のスイッチを入れた時だけで、既定はオフです。ファイルの関連付けは作りません。管理者権限は使いません。
- **入れる方法といっしょに、消す方法（アンインストール）も用意する** → 設定の「アンインストール」と、コマンドの `--uninstall` があります。**まだのこと**: セットアップのプログラムが無く（zip を展開して使う形）、Windows の「アプリと機能」には項目が出ません。
- **データを外に送る機能は、使う人がはっきり頼んだ時だけ動かす** → Client はネットに何も送りません（通信は受け取るだけ）。MOD のチャット翻訳と、ゲームの公式の通報の自動送信は、既定でオフです（v0.5.5 から）。ホストが自分でオンにした時だけ動きます（下のプライバシーポリシー）。
- **署名する `.exe` の製品名（Product name）を SignPath に登録するプロジェクトの名前に、版（Product version）は同じビルドの中でそろえる** → 版は、プロジェクトファイル・マニフェスト・できた `.exe`・アプリの中の版の 4 つが同じかを、GitHub Actions と自己テストが毎回確かめます。製品名は、SignPath に登録するプロジェクトの名前に合わせます。
- **署名する形で先に公開して、ダウンロードのページで何をするアプリかを説明する** → 公開済みです。配っているのは、公開の GitHub Actions が作った `StarPocketClient-unsigned` そのもので、README に何をするアプリかを書いています。

いまのランチャー（`PocketRolesLauncher.ps1`。署名しません）では、次の 2 つができていません。置きかえ先の StarPocket Client ではできています。

- 「インストール」の 4 番目の手順で、先に聞かずにデスクトップに「PocketRoles Launcher」のショートカットを作ります（README のインストールの説明には書いてあります）。
  開発モードで、署名の鍵がある PC（作者の PC）では、開いた時に「Aegis BAN 管理」のショートカットも作ります。
- 消すためのボタンやプログラム（アンインストーラー）がありません。消す時は、[消し方（アンインストール）](UNINSTALL.md)の手順で、フォルダとファイルを自分で消します。

## 承認されたら載せる一文

承認されたら、このページのいちばん上・README・リリースのページに、SignPath の決まった一文（英語）を載せます。
意味は「無料のコード署名は SignPath.io が行い、証明書は SignPath Foundation のもの」です。
**まだ承認されていないので、いまはどこにも載せていません**（署名を受けていると読まれないように、文はこのファイルの見えない注釈に控えてあります）。

<!-- 承認されたら載せる一文（承認の前に、見える所へ出さない）:
Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org)
-->

## プライバシーポリシー（Privacy policy）

PocketRoles のプログラムは、下に書いた場合をのぞいて、使う人・入れる人・動かす人がはっきり頼んだ時にしか、ほかのネットワークのシステムに情報を送りません。

作者は、データを集めるサーバーを持っていません。
PocketRoles の MOD・ランチャー・トレイアプリ・Aegis BAN 管理がインターネットにつなぐのは、下に書いた時だけです。ほかにはつなぎません。
つなぐ時は、ふつうのインターネットと同じように、相手に **IP アドレス** と **プログラムの名前（User-Agent）** が届きます。
この一覧は、いまの版（v0.5.6）の動きです。StarPocket Client がつなぐ先は、Client のリポジトリ <https://github.com/wakayamachannel/StarPocketClient> の `docs/CODE-SIGNING.md`（「5. アプリがつなぐ先」）に書いてあります。

### MOD（`PocketRoles.dll`。MOD を入れたホストの PC だけで動きます。部屋に入るだけの人には何も入りません）

MOD の部屋も、ふつうの Among Us と同じ通信（Innersloth のサーバー）を使います。チャット・キック・BAN もこの通信で送ります。
このほかに知っておいてほしい通信は、次の 6 つです（4 はゲームの通信で送り、6 はブラウザが開きます）。

1. **Aegis の定義ファイルを受け取る**
   - 行き先: GitHub（`raw.githubusercontent.com` の `wakayamachannel/PocketRoles/main/aegis/definitions.txt` と `.sig`）
   - いつ: ゲームを起動した時、`/ac rules reload` を打った時、`[AntiCheat] RemoteRules` をオンにした時。ゲームを開いている間は、1 日 1 回も受け取ります（記録の消去の頼みの一覧と、必要な版のため）
   - 送るもの: 「ファイルをください」というお願いだけ（名前 `PocketRoles-Aegis/<版>`）。プレイヤーの情報は送りません。
   - 既定: **オン**
   - 止め方: ありません。`[AntiCheat] RemoteRules = false` にしても、ファイルは受け取ります（その時に使うのは、ルールをゆるめる変更・必要な版・記録の消去の頼みの一覧だけで、数値は MOD に入っている値を使います）
2. **チャット翻訳**
   - 行き先: Google 翻訳（`translate.googleapis.com`）。ホストが DeepL のキー（`deepl-key.txt`）を置いた時は DeepL
     （`api-free.deepl.com` か `api.deepl.com`）
     - DeepL がエラーの時（使える量を超えた・キーがまちがっている・つながらない など）は、その行を Google に送り直します。
     - `[Translate] Provider = google` の時は、キーがあっても Google です。
   - いつ: 翻訳をオンにしたホストの部屋で、翻訳が必要なチャットが来た時。コマンド・短すぎる行・もう読む人の言葉で書かれている行は送りません。
   - 送るもの: 部屋のみんなのチャットの文（300 文字まで）と、訳す先の言葉。**名前と部屋コードは送りません。** DeepL の時は、ホストのキーを DeepL にだけ送ります。
   - 既定: **オフ**（v0.5.5 から。オンにするのはホストだけで、`/opt translate.enabled on` か、設定タブ「会話」の「チャット翻訳」）
   - 止め方: `/opt translate.enabled off`（`/opt translate off` でも同じ）、または設定タブ「会話」の「チャット翻訳」
   - v0.5.4 までの版から使っているホストは、設定ファイルに残った値でオンのままのことがあります。その時は、更新のあと最初に開いた部屋で、ホストの画面にだけ 1 回知らせが出ます。`/opt upgrade off` で止められます。
3. **Discord に部屋コードを出す**
   - 行き先: ホストが設定した Discord のウェブフック（`discord.com` など、Discord のアドレス）
   - いつ: 部屋を作った時、人が出入りした時、試合の始まりと終わり、部屋を閉じた時
   - 送るもの: 部屋コード、人数と最大人数、「募集中・満員・ゲーム中」、部屋の種類（ホストが文を変えていればその文）、
     アイコンの URL。**プレイヤーの名前は送りません。**
   - 既定: **オフ**（`[Discord] WebhookUrl` が空）
4. **ゲームの公式の通報**
   - 行き先: Innersloth（ゲームの通報ボタンと同じしくみ）
   - いつ: Aegis が「確実なチート」（ふつうのゲームではできない操作）で人を退出させる時と、ホストが `/aegis report` を打った時
     （自動の通報は同じ人へ 30 日に 1 回まで。通報はぜんぶ合わせて 1 時間に 5 回まで）
   - 送るもの: ゲームの通報と同じもの（だれを・どの理由で）
   - 既定: **オフ**（v0.5.5 から。自動の通報をオンにするのはホストだけで、`/opt anticheat.autoreport on` か設定タブ）
   - 止め方: `[AntiCheat] AutoReport = false`、または `/opt anticheat.autoreport off`（`/aegis report` は、ホストが打った時だけ送ります）
5. **いちばん近いサーバーを選ぶ（地域の自動選択）**
   - 行き先: Among Us の公式サーバー（Innersloth）
   - いつ: 「部屋を作る」の画面を開いた時（前に測った結果が 10 分より新しければ、測り直しません）
   - 送るもの: 返事の速さを測るお願いだけ
   - 既定: **オフ**（`[Lobby] AutoRegion`）
6. **クレジットのリンク**: メニューの PocketRoles のクレジットの行を**押した時だけ**、ブラウザで
   `[Credits] RepoUrl`（既定は <https://github.com/wakayamachannel/PocketRoles>）を開きます。

### ランチャー（`PocketRolesLauncher.ps1`）

ランチャーそのものは、開いただけではインターネットにつなぎません。ボタンを押した時だけです。
（ただし、ランチャーを開くとトレイアプリが起動します。トレイアプリがつなぐものは次の節に書きました。）

1. **最新版を調べる**
   - 行き先: GitHub（`api.github.com` の `repos/wakayamachannel/PocketRoles/releases/latest`）
   - いつ: 「インストール」「更新を確認」を押した時。もう 1 つは、「起動」を押した時に、入っている MOD が必要な版より古くて窓が出て、そこで「アップデート」を押した時
   - 送るもの: お願いだけ（名前 `PocketRolesLauncher/<版>`）
   - この「アップデート」の時だけは、GitHub の API の回数制限にかかったら、代わりに `github.com` の `releases/latest` に、転送先を聞くだけのお願いを送ります。
2. **MOD をダウンロードする**
   - 行き先: GitHub Releases（`github.com`）
   - いつ: インストールの途中、新しい版があって「はい」を押した時、または 1. の「アップデート」を押した時
3. **BepInEx をダウンロードする**
   - 行き先: `builds.bepinex.dev`
   - いつ: インストールの途中で、BepInEx 6.0.0-be.735 がまだ入っていない時だけ
   - v0.5.6 からは MOD の zip にも BepInEx（64bit 用）が入っているので、このダウンロードが失敗しても、BepInEx は MOD の zip から入ります。
   - 入れた BepInEx は、ゲームの起動の時に自分でも通信します（下の「ほかのサービス」を見てください）。
4. **報告 zip**: **何も送りません。** デスクトップに zip を作るだけです。ボタンを押すとメールソフトが開きますが、送るのはあなたです。
   設定ファイル（Discord の URL が入っています）と DeepL のキーは、zip に入れません。
5. **開発モードだけ**（ソースのフォルダで開いた時。作者用）: 「再ビルドのみ」などで .NET の `dotnet build` を動かします
   （はじめてのビルドでは nuget.org から部品を取ります）。「GitHub の更新を確認」は 1. と同じです。

### トレイアプリ（Aegis アンチチート、`aegis/Aegis.ps1`）

1. **Aegis の定義ファイルを受け取る**
   - 行き先: GitHub（MOD と同じファイル）
   - いつ: トレイアプリが起動した時に 1 回（ランチャーを開くと起動します）
   - 送るもの: お願いだけ（名前 `Aegis/1.0`）
   - 設定で止める場所はありません。

PC のスキャンの結果は、どこにも送りません。

### Aegis BAN 管理（`aegis/AegisBan.ps1`。作者と管理人だけが使います）

- **作者モード**（署名の鍵がある PC）だけ: 全体の BAN を公開する時、2 回の確認のあとで、`git fetch` と `git push` を使って
  GitHub（このリポジトリの `main`）に `aegis/definitions.txt` と `.sig` を載せます。
  一覧（`aegis/definitions.txt`）の 1 行に載るのは、PUID のハッシュ・違反の段階・期限・理由の短い記号だけです。
  コミットのメッセージには、変更の中身（足す・消す・変える）と PUID のハッシュの頭が入ります。どちらにも、名前とフレンドコードは出しません。
- **管理人モード**: インターネットにつなぎません。提案の文をコピーするだけです。Discord に貼るのは管理人です。

### 作者だけが使う道具

- `tools/ReportFetcher`（配っていません）: 作者の Gmail（`imap.gmail.com`・`smtp.gmail.com`）から、サポートに届いたメールを読み、
  作者が確かめた返事を送ります。サポートに送ったメールは Gmail（Google）に届きます。

### 記録はどこに残るか

Aegis の記録やゲームのログは、ホストの PC に保存されます。外に出るのは、ホストが自分で報告 zip を送った時と、作者が共有 BAN の一覧（PUID のハッシュ・段階・期限・理由の記号だけ。名前とフレンドコードはなし）を公開した時だけです。くわしくは README の
[「Aegis と個人情報（よくある質問）」](../README.md#aegis-と個人情報よくある質問)を見てください。
PocketRoles を PC から消す方法（記録とログがある場所も）は、[消し方（アンインストール）](UNINSTALL.md)にあります。

### ほかのサービスのプライバシーポリシー

- GitHub: <https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement>
- Google: <https://policies.google.com/privacy>
- DeepL: <https://www.deepl.com/privacy>
- Discord: <https://discord.com/privacy>
- Innersloth（Among Us）: <https://www.innersloth.com/privacy-policy/>
- BepInEx のダウンロード元 `builds.bepinex.dev` は、BepInEx のプロジェクトのサイトです。
  BepInEx は、interop を作る時（はじめてゲームを起動した時や、ゲームが新しい版になった時など）に、`unity.bepinex.dev` から Unity の部品をダウンロードします。
  これは BepInEx の動きで、PocketRoles はこの設定を変えていません。

この一覧が変わる時は、このページも直します。

## 連絡先

- 質問: `pocketroles.report+help@gmail.com`
- セキュリティの問題: [SECURITY.md](../SECURITY.md)

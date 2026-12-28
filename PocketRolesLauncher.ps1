# PocketRoles Launcher v0.4 — PowerShell 5.1 / WinForms (管理者権限は不要)
#  開発モード : PocketRoles.csproj がこのファイルの隣にあるとき。状態表示 / 更新 (コピー → interop → 再ビルド) / 起動 / -AutoLaunch
#  友達モード : それ以外 (PocketRoles-Setup-<ver>.zip で配布)。インストール / 更新を確認 / 起動 / ふつうの Among Us (Steam) / 報告 zip
#  必要なアップデート (v0.5.5): 署名付き定義ファイルの [update] minmod より古い MOD のとき、「起動」は「アップデート」だけ (と Steam のふつうの Among Us)
#  起動は "PocketRoles Launcher.cmd" から (powershell -STA -ExecutionPolicy Bypass -WindowStyle Hidden)
#  ヘッドレス : -Action Install|Check|Report|Status (テスト・自動化用)。-SteamDir/-GameDir/-DesktopDir/-CacheDir で実フォルダを避けられる
#               v0.5.5: -Action ExportOne -Who <コード|フレンドコード|証拠 ID> (ひとり分の証拠の zip)、-Action SelfTest [-Fixture <file>] (画面なし。一時フォルダだけを使う)
#  環境変数   : POCKETROLES_GAMEDIR / POCKETROLES_STEAMDIR でも上書き可
#  ログ保存   : 開いた時と起動の直前に BepInEx\LogOutput.log を BepInEx\PocketRoles\logs\LogOutput-<日時>.log へ保存。7 日より前は日ごとの zip (logs-<年月日>.zip、2 回目から logs-<年月日>-2.zip …) へ。30 日たったログ・報告 zip は開いた時に自動で消す (v0.5.5)。v0.5.5: 証拠の記録は 90 日なので、ログを消す前に、残る証拠の記録を裏づける 2 行だけを evidence\<id>.log へ残す

param(
    [switch]$AutoLaunch,
    [switch]$Windowed,          # ウィンドウモード (1600x900) で起動。テスト・録画用
    [string]$Action = '',
    [string]$SteamDir = '',
    [string]$GameDir = '',
    [string]$SourceDir = '',
    [string]$DesktopDir = '',
    [string]$CacheDir = '',
    [string]$Language = '',
    [switch]$Friend,
    [string]$Who = '',          # -Action ExportOne: the player's erase code, friend code or evidence id (v0.5.5)
    [string]$Fixture = ''       # -Action SelfTest: the backing-lines fixture written by the mod's headless test (optional)
)

$script:Headless = ($Action -ne '')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
# タスクバーのアイコン (v0.5.1): PowerShell の枠に混ざるとタスクバーが powershell.exe のアイコンを出すので、独自の AppUserModelID を付けて
# フォームのアイコン (assets\PocketRoles.ico) がそのまま出るようにする。失敗しても起動は続ける
try {
    Add-Type -Namespace PocketRoles -Name Taskbar -MemberDefinition '[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string AppID);' -ErrorAction Stop
    [void][PocketRoles.Taskbar]::SetCurrentProcessExplicitAppUserModelID('wakayamachannel.PocketRoles.Launcher')
} catch { }
if (-not $script:Headless) { [System.Windows.Forms.Application]::EnableVisualStyles() }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

# ---------- constants ----------
$script:LauncherVersion = '0.4.2'
$script:Repo        = 'wakayamachannel/PocketRoles'
$script:ApiLatest   = 'https://api.github.com/repos/' + $script:Repo + '/releases/latest'
$script:UserAgent   = 'PocketRolesLauncher/' + $script:LauncherVersion + ' (+https://github.com/' + $script:Repo + ')'
$script:BepVer      = '6.0.0-be.735'
# 確認済み (2026-10-01, v0.5.6): builds.bepinex.dev の be.735 / Unity.IL2CPP / win-x64 (34,202,062 バイト, dotnet ランタイム同梱。Among Us は 2026.9.29 から 64bit で、x86 は読み込まれない。キャッシュの名前も x86 と別)
$script:BepUrls     = @(
    'https://builds.bepinex.dev/projects/bepinex_be/735/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735%2B5fef357.zip',
    'https://builds.bepinex.dev/projects/bepinex_be/735/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip'
)
$script:BepIndex    = 'https://builds.bepinex.dev/projects/bepinex_be'   # 予備: この一覧から href を探す
$script:BepPattern  = 'BepInEx-Unity\.IL2CPP-win-x64-6\.0\.0-be\.735[^"''\s]*\.zip'
$script:BepZipName  = 'BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735.zip'
$script:BepZipBytes = 34202062
$script:BepZipSha256 = 'badef8112853a00939a0df6ca143bc0a4e3dc02bd4d21b873302731bfa0e4df4'
$script:DoorstopBytes = 26112
$script:DoorstopSha256 = 'd3b62f4c9c3e2196ef82603c52d6b98c043a0d6c125c081fd33d7ca3798b41b8'
$script:SteamAppId  = '945360'
$script:MailBug     = 'pocketroles.report@gmail.com'
$script:MailReq     = 'pocketroles.report+request@gmail.com'
$script:MailHost    = 'pocketroles.report+host@gmail.com'   # v0.5.5: hosts and admins (the one-player evidence zip)

# ---------- paths / mode ----------
$script:Here     = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:Desktop  = if ($DesktopDir) { $DesktopDir } else { [Environment]::GetFolderPath('Desktop') }
$script:Src      = if ($SourceDir) { $SourceDir } else { $script:Here }
$script:DevMode  = ($Action -ne 'SelfTest') -and (-not $Friend) -and (Test-Path (Join-Path $script:Src 'PocketRoles.csproj'))
if ($Action -eq 'SelfTest') { $script:Modded = Join-Path $env:TEMP 'PocketRolesLauncherSelfTest-placeholder' }
elseif ($GameDir) { $script:Modded = $GameDir }
elseif ($env:POCKETROLES_GAMEDIR) { $script:Modded = $env:POCKETROLES_GAMEDIR }
elseif ($script:DevMode) {
    $script:Modded = Join-Path (Split-Path -Parent $script:Src) 'Among Us PocketRoles'
    if (-not (Test-Path (Join-Path $script:Modded 'Among Us.exe'))) { $script:Modded = Join-Path $script:Desktop 'Among Us PocketRoles' }
} else {
    $script:Modded = Join-Path $script:Desktop 'Among Us PocketRoles'
    # OneDrive folder backup redirects the Desktop into the cloud: keep the ~1 GB game copy out of it (shortcut / report zip stay on the Desktop).
    # Only for the default path (no -GameDir / POCKETROLES_GAMEDIR / -DesktopDir) and only if nothing was installed there already.
    if (-not $DesktopDir -and $env:OneDrive) {
        $od = $env:OneDrive.TrimEnd('\') + '\'
        if ($script:Desktop.StartsWith($od, [StringComparison]::OrdinalIgnoreCase) -and -not (Test-Path (Join-Path $script:Modded 'Among Us.exe'))) {
            $script:Modded = Join-Path $env:LOCALAPPDATA 'PocketRoles\Among Us PocketRoles'
        }
    }
}
$script:SteamOverride = if ($SteamDir) { $SteamDir } elseif ($env:POCKETROLES_STEAMDIR) { $env:POCKETROLES_STEAMDIR } else { '' }
$script:Cache    = if ($CacheDir) { $CacheDir } else { Join-Path $env:TEMP 'PocketRolesLauncher' }
$script:Dotnet   = Join-Path $env:USERPROFILE '.dotnet\dotnet.exe'
$script:StateFile = Join-Path $script:Src 'launcher-state.json'
$script:LauncherLog = Join-Path $script:Src 'launcher.log'
$script:DllPath  = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
$script:CfgPath  = Join-Path $script:Modded 'BepInEx\config\jp.pocketroles.mod.cfg'
$script:LogPath  = Join-Path $script:Modded 'BepInEx\LogOutput.log'
$script:LogArchiveDir = Join-Path $script:Modded 'BepInEx\PocketRoles\logs'   # v0.5.5: past sessions (LogOutput-<time>.log, logs-<yyyy-MM>[-n].zip)
$script:IconPath = Join-Path $script:Src 'assets\PocketRoles.ico'
$script:Busy     = $false
$script:Buttons  = @()
$script:LogBox   = $null
$script:StatusLabel = $null
$script:AlertLabel  = $null
$script:LogSizeLabel = $null
$script:LogTip      = $null
$script:LogDirButton = $null
$script:LogZipDone  = $false

# ---------- strings (ja / zh-CN / en) ----------
$script:Strings = @{
'ja' = @{
    title_dev = 'PocketRoles Launcher — ホスト専用役職 mod'
    title_friend = 'PocketRoles Launcher'
    lang = '言語'
    btn_install = 'インストール'
    btn_check = '更新を確認'
    btn_launch = '起動'
    btn_report = '報告 zip を作る'
    btn_cfg = '設定ファイルを開く'
    btn_log = 'ログを開く'
    btn_folder = 'mod フォルダを開く'
    btn_readme = '説明書 (README)'
    btn_launch_dev = 'mod 付きで起動'
    btn_update_dev = '更新チェック / 更新'
    btn_rebuild = '再ビルドのみ'
    btn_vanilla = 'バニラ (Steam 版) を起動'
    btn_ghcheck = 'GitHub の更新を確認'
    btn_logdir = 'ログのフォルダを開く'
    st_steam = 'Steam 版 Among Us'
    st_mod = 'mod 用コピー'
    st_bep = 'BepInEx'
    st_dll = 'PocketRoles.dll'
    st_interop = 'interop (初回起動で生成)'
    st_sdk = '.NET SDK (再ビルド用)'
    st_client = 'Steam クライアント'
    v_unknown = '不明'
    v_none = 'なし'
    v_notfound = '見つかりません'
    v_ok = 'OK'
    v_pending = '未生成'
    v_running = '起動中'
    v_stopped = '停止中 (起動してから遊んでください)'
    v_for = '(対応 {0})'
    v_needs = '(要更新)'
    al_update = 'アップデートを検知しました: {0} → {1}  「更新チェック / 更新」を押してください'
    al_rebuild = 'PocketRoles.dll の再ビルドが必要です (「再ビルド」を押してください)'
    al_ok_dev = '最新です。「mod 付きで起動」で遊べます'
    al_notinstalled = '未インストールです。「インストール」を押してください'
    al_gameupdated = 'Steam 版が更新されています ({0} → {1})。「起動」を押すとコピーを更新します'
    al_gameunknown = 'ゲームの版を確認できません。「インストール」を押すとコピーを作り直します'
    al_gameunknown_dev = 'ゲームのバージョンを確認できません。Steam 版と mod 用コピーを確認してください'
    al_copypending = 'コピーが途中で止まりました。「インストール」を押すと、もう一度コピーします'
    sync_retry_q = 'コピーが途中で止まりました。もう一度コピーしますか？'
    al_ok = '準備 OK。Steam を起動してから「起動」を押してください'
    log_mode = 'モード: {0}'
    mode_dev = '開発 (ソース: {0})'
    mode_friend = '友達用 (インストーラー)'
    log_modded = 'mod 用コピー: {0}'
    log_steam = 'Steam 版: {0}'
    game_running = 'Among Us が起動中です。閉じてから実行してください。'
    err = 'エラー: {0}'
    hint_continue = '  → 続行できます。原因を直してからもう一度押すと、この手順だけやり直します。'
    in_start = '=== インストール開始 ==='
    in_step1 = '[1/5] Steam 版の Among Us をコピー...'
    in_steam_found = 'Steam 版: {0}'
    in_steam_notfound = 'Steam 版の Among Us が見つかりません。Among Us.exe があるフォルダを選んでください。'
    in_pick = 'Among Us.exe があるフォルダ (Steam 版) を選んでください'
    in_copy_skip = 'コピー済み (同じバージョン {0}) — スキップ'
    in_copying = '{0} → {1} (1 GB 前後、数分かかります)'
    in_copy_done = 'コピー完了 (robocopy {0})'
    in_copy_fail = 'コピーに失敗しました (robocopy {0})。ゲームや Steam を閉じてからもう一度お試しください。'
    in_step2 = '[2/5] BepInEx {0} をダウンロード...'
    in_bep_skip = 'BepInEx {0} は導入済み — スキップ'
    in_bep_other = '別のバージョンの BepInEx があります ({0})。{1} で上書きします。'
    in_dl = 'ダウンロード中: {0}'
    in_dl_progress = '  {0} {1}% ({2} / {3} MB)'
    in_cached = 'ダウンロード済みのファイルを使います: {0}'
    in_zip_bad = 'zip の内容が想定と違います ({1} がありません): {0}'
    in_bep_fail = 'BepInEx をダウンロードできませんでした。ネット接続を確認してもう一度お試しください。'
    in_extract = '展開中: {0}'
    in_extract_done = '展開完了 ({0} ファイル)'
    in_step3 = '[3/5] PocketRoles の最新版を取得...'
    in_mod_skip = 'PocketRoles {0} は導入済み — スキップ'
    in_ini_kept = '既存の doorstop_config.ini を保持しました。'
    in_ini_backup = '読み込めない doorstop_config.ini を {0} に退避しました。'
    in_ini_read_error = 'doorstop_config.ini を読めません。ゲームなどを閉じてからもう一度お試しください。'
    in_repair_old = '手元の zip v{0} は入っていた版または保存済みの版 v{1} より古いです。この版をインストールしますか？'
    in_local_mismatch = 'zip の名前と DLL の版が一致しないため、使いません: {0}'
    in_local_old = '手元の zip は v{0} で、最新版 v{1} より古いです。この版をインストールしますか？'
    in_local_unknown = '手元の zip の版を確認できないため、インストールしません: {0}'
    in_mod_local = 'ランチャーと同じフォルダの zip を使います: {0}'
    in_mod_localdir = 'ランチャーと同じフォルダに展開済みの PocketRoles を使います: {0}'
    in_mod_norelease = 'GitHub にまだリリースが公開されていません。公開されたら「更新を確認」を押してください。'
    in_mod_fail = 'PocketRoles を取得できませんでした。後で「更新を確認」を押すと続きから入れられます。'
    la_mod_repair_friend = 'MOD の展開が途中で止まりました。手元の PocketRoles-<版>.zip をランチャーと同じフォルダに置き、「インストール」を押して入れ直してください。オフラインでもできます。通信できる時は「更新を確認」でも直せます。'
    la_mod_repair_dev = 'MOD の展開が途中で止まりました。手元の PocketRoles-<版>.zip をランチャーと同じフォルダに置き、「GitHub の更新を確認」を押して入れ直してください。オフラインでもできます。'
    v_mod_repair = 'MOD の入れ直しが必要'
    in_mod_invalid = 'PocketRoles.dll が壊れているか版が違います。「{0}」で入れ直してください。'
    in_mod_done = 'PocketRoles {0} を配置しました'
    in_cfg_lang = 'PocketRoles の言語をランチャーと同じ {0} にしました（ゲーム内の /lang で変更できます）'
    in_step4 = '[4/5] ショートカットと起動用ファイルを作成...'
    in_shortcut = 'ショートカット: {0}'
    in_keep_folder = 'このランチャーのフォルダ ({0}) は削除・移動しないでください (ショートカットが指しています)。'
    in_step5 = '[5/5] 状態を保存...'
    in_done = '=== インストール完了。Steam を起動してから「起動」を押してください ==='
    in_firstrun = '初回起動は BepInEx が interop を生成するため 1〜2 分かかります (黒いコンソール画面が出ますが閉じないでください)。'
    in_partial = '=== 一部の手順が失敗しました ({0} 件)。原因を直してからもう一度「インストール」を押すと続きから再開します ==='
    up_checking = 'GitHub で PocketRoles の最新版を確認中...'
    up_latest = '最新版: {0} / 導入済み: {1}'
    up_uptodate = 'PocketRoles は最新です ({0})'
    up_available = '新しい PocketRoles {0} があります (導入済み: {1})。今すぐ更新しますか？'
    up_available_dev = '新しい PocketRoles {0} があります (導入済み: {1})。今すぐ更新しますか？ (ローカルビルドの DLL は上書きされます)'
    up_skipped = '更新をスキップしました'
    up_done = '=== 更新完了: PocketRoles {0} (設定と見た目ファイルはそのままです) ==='
    up_norelease = 'GitHub にリリースがまだありません (404)。後でもう一度お試しください。'
    up_ratelimit = 'GitHub の API 制限に達しました (403)。1 時間ほど待ってからもう一度お試しください。'
    up_api_fail = 'GitHub に接続できませんでした: {0}  (オフラインでも遊べます)'
    up_asset_missing = 'リリースに PocketRoles-<ver>.zip が見つかりません: {0}'
    sync_q = 'Steam 版が更新されています ({0} → {1})。mod 用コピーを更新しますか？ (更新しないとオンラインに入れません)'
    sync_start = 'Steam 版のゲームファイルを mod 用コピーへコピーします...'
    sync_done = 'コピー完了。古い interop を削除しました。次回起動時に再生成されます (1〜2 分)。PocketRoles が新バージョンに対応していない場合は「更新を確認」を押してください。'
    la_running = '今動いている Among Us は、MOD の無いゲームかもしれません。全部閉じてから、もう一度「{0}」を押してください。'
    la_steam = 'Steam を先に起動してください。'
    la_notinstalled = 'まだインストールされていません。「インストール」を押してください。'
    la_start = 'mod 付きの Among Us を起動します...'
    la_started = '起動しました。タイトル画面の右の PocketRoles パネルを確認してください（左上の版表示は部屋に入った後です）。'
    la_aegis_block = 'Aegis が次の問題を見つけたので、起動を止めました。直してからもう一度起動してください。'
    la_update_q = 'アップデートを検知しました。先に更新しますか？ (更新しないとオンラインに入れません)'
    la_rebuild_q = 'PocketRoles.dll の再ビルドが必要です。今ビルドしますか？'
    la_vanilla = 'Steam 版 (mod なし) を起動しました。'
    rp_creating = '報告 zip を作成中...'
    rp_done = '作成しました: {0}'
    rp_title = '報告 zip ができました'
    rp_msg = 'デスクトップに次のファイルを作成しました:{0}{1}{0}{0}このファイルをメールに添付して送ってください。{0}  不具合: {2}{0}  要望:   {3}{0}{0}下のボタンでメールソフトが開きます (件名は入力済み)。'
    rp_mail_bug = 'メールを開く (不具合)'
    rp_mail_req = 'メールを開く (要望)'
    rp_open = 'zip の場所を開く'
    rp_close = '閉じる'
    rp_subject_bug = '[PocketRoles] 不具合報告 v{0}'
    rp_subject_req = '[PocketRoles] 要望 v{0}'
    rp_body = 'デスクトップの {0} を添付してください。{1}{1}■ 何が起きたか / 要望の内容:{1}{1}■ いつ (日時) / 部屋コード / 人数:{1}{1}■ 参加者からどう見えたか:{1}'
    rp_ev = 'Aegis の証拠の記録 (直近 90 日の BAN・退出。MOD は証拠の記録を 90 日で消し、今も続いている BAN のものは、BAN が終わってから 30 日までは残します。ログは 30 日で消えるので、それより前の記録には、その記録を裏づけるログの 2 行を付けます) も {0} 件入れました。名前・部屋コード・検知の内容と、その人についての直近のログ (言い当て通知ならその人の発言の最初の 40 文字) が入ります。人を見分けるのは PUID から作ったハッシュと、記録を消すためのコードだけです (フレンドコードのハッシュ、フレンドコード・PUID そのもの、IP アドレス、ほかの人のチャットは入りません。ログの中の PUID とフレンドコードの形の文字も伏せます)。'
    rp_ev_none = 'Aegis の証拠の記録はありませんでした (入れていません)。ログの中の PUID とフレンドコードの形の文字は伏せます。'
    rp_autodelete = 'この zip は 30 日たつと自動で消えます (送ったあとは、すぐ消してかまいません)'
    lg_size = 'ログ: {0}'
    lg_tip = '過去のゲームのログ (BepInEx\PocketRoles\logs)。7 日より前のものは日ごとの zip にまとめ、30 日たったら自動で消します'
    lg_big = 'ログのフォルダが {0} になりました (2 GB 超)。30 日たったものは自動で消えます。急ぐときは「ログのフォルダを開く」から古い zip を消してください'
    lg_saved = '前回のゲームのログを保存しました: {0}'
    lg_zipped = '7 日より前のログ {0} 件を日ごとの zip にまとめました'
    lg_expired = '30 日たった過去のログ・報告 zip を {0} 件消しました'
    op_notfound = '{0} が見つかりません: {1}'
    f_cfg = '設定ファイル'
    f_log = 'ログ'
    f_readme = '説明書'
    auto_launch = 'テスト起動: 自動で「起動」を実行します'
    sdk_missing = '.NET SDK が見つかりません: {0}'
    # v0.5.5 required update (the signed definitions file's [update] minmod; 「起動」 offers only 「アップデート」)
    rq_title = 'アップデートが必要です'
    rq_msg = 'PocketRoles v{1} 以上が必要です（いまは v{0}）。古い版で見つかった問題を直した新しい版が出たので、作者が v{1} より古い版では部屋を作れないようにしました。アップデートしてから遊んでください。{2}{2}Steam から起動するふつうの Among Us は、いつもどおり遊べます（PocketRoles は別のコピーにだけ入っています）。'
    rq_update = 'アップデート'
    rq_vanilla = 'ふつうの Among Us (Steam)'
    rq_cancel = 'やめる'
    rq_alert = 'アップデートが必要です（v{1} 以上）。「起動」でアップデート。Steam のふつうの Among Us はそのまま'
    rq_updating = 'PocketRoles をアップデートしています（v{0} 以上が必要です）...'
    rq_done = 'アップデートしました（v{0}）。このまま起動します'
    rq_fail = 'アップデートできませんでした。インターネットにつながっているか確かめて、もう一度「起動」を押してください（Steam のふつうの Among Us はそのまま遊べます）。'
    rq_norelease = 'v{0} 以上の PocketRoles はまだ公開されていません（作者の設定のまちがいかもしれません）。作者が直すまで、PocketRoles では部屋を作れません（このまま起動はします。人の部屋に入る・フリープレイはできます）。Steam のふつうの Among Us は、いつもどおり遊べます。'
    rq_status_label = '必要な版'
    rq_status_below = 'v{0} 以上（アップデートが必要）'
    rq_status_ok = 'v{0} 以上（OK）'
    rq_test = '（テスト）'
    rq_testnote = '（テスト用の設定 [Diagnostics] SimulateMinMod で試しています）'
    rq_dev = '定義ファイルの必要な版は v{0} 以上です（この DLL は v{1}）。開発モードなので起動は止めません'
    rq_redirect = 'GitHub の API が使えないので、リリースのページから最新版を探します...'
    btn_vanilla_friend = 'ふつうの Among Us (Steam)'
    btn_export = 'ひとり分の証拠'
    ex_title = 'ひとり分の証拠の zip'
    ex_prompt = '異議申し立ての確認のために、1 人のプレイヤーの証拠の記録だけを入れた小さな zip を作ります (ほかのプレイヤーの記録は入りません。その人の記録の検知の文に、同じ試合のほかの人の名前が入っていることはあります)。{0}{0}その人の次のどれかを入れてください:{0}・記録を消すためのコード (/cmd id の英字 16 文字){0}・フレンドコード (名前#1234){0}・証拠 ID (AEG-XXXXX)'
    ex_make = '作る'
    ex_cancel = 'やめる'
    ex_bad = '入れたものが分かりません。記録を消すためのコード (英字 16 文字)、フレンドコード (名前#1234)、証拠 ID (AEG-XXXXX) のどれかを入れてください'
    ex_none = 'この PC には、その人の証拠の記録がありません (証拠の記録は 90 日で消えます。今も続いている BAN の分は、BAN が終わってから 30 日まで残ります)'
    ex_creating = 'その人の証拠の zip を作っています...'
    ex_done = '{0} 件の証拠の記録を入れた zip を作りました: {1}'
    ex_nolog = '{0} 件には、裏づけるログの行が見つかりませんでした (その試合のログがもうない時など。作者の照合では「ログと合わない」になります)'
    ex_msg = 'デスクトップに {1} を作りました。{0}{0}入っているのは、その人の証拠の記録 {2} 件 (この PC に残っている分) と、それを裏づけるログの行、この PC の情報 (system.txt・launcher-state.json) だけです。ほかのプレイヤーの記録とログは入りません (その人の記録の検知の文に、同じ試合のほかの人の名前 — キルされた人・通報された人・投票された人など — や、BAN したモデレーターの名前が入っていることはあります)。名前・部屋コード・検知の内容は入ります。人を見分けるのは PUID のハッシュと記録を消すためのコードだけで、フレンドコードもそのハッシュも入りません (コードは、申し立てと記録を結び付けるためのもので、本人の証明にはなりません)。{0}{0}作者のメール {3} にだけ添付して送ってください。ほかの人に渡したり、公開したりしないでください (遊び方のルール 第7条)。この zip は 30 日たつと自動で消えます (送ったあとは、すぐ消してかまいません)。'
    ex_warn = 'この zip は作者 ({0}) にだけ送ってください。ほかの人に渡したり、公開したりしないでください (遊び方のルール 第7条1項)。中には、その人の記録を消すためのコードと、入室制限の一覧で使う PUID のハッシュが入っています。'
    ex_mail = 'メールを開く'
    ex_subject = '[PocketRoles] ひとり分の証拠 v{0}'
    ex_body = 'デスクトップの {0} を添付してください。{1}{1}■ 異議申し立てをした人の名前・チケットの番号 (分かれば):{1}'
    ex_backing = '30 日たったログを消す前に、{0} 件の証拠の記録を裏づけるログの行を、その記録の隣に残しました'
    al_arch = 'BepInEx が 32 ビットのまま（ゲームは 64 ビット）。「インストール」をもう一度押してください。'
    al_exe32 = 'mod 用コピーが 32 ビットです。先に Steam で Among Us を更新してから「インストール」でコピーを更新してください。'
    la_bep_repair = 'BepInEx の修復が必要です。「インストール」をもう一度押してください。'
    la_doorstop_diff = 'BepInEx または winhttp.dll が確認済みの版と異なります。'
    la_bep_continue = 'BepInEx または winhttp.dll が確認済みの版と異なります。起動しますか？'
    warn_latest = '最新版か確かめられませんでした。時間をおいて「{1}」を押すか、MOD の zip を展開せずに {0} に置いて「インストール」を押してください。'
    warn_dir = '展開したフォルダーから入れたので、BepInEx は入れ替わっていません。zip を展開せずに {0} に置いて、もう一度「インストール」を押してください。'
    in_howto = 'Steam のライブラリや、このランチャーの「{1}」から開くと MOD は入っていません。タイトル画面の右に PocketRoles のパネル、または右下に PocketRoles v… が出れば読み込まれています（部屋に入ると左上にも PocketRoles v… が出ます）。mod 用コピーの場所: {0}'
    la_missing_winhttp = 'winhttp.dll がありません。ウイルス対策ソフトに消された可能性があります。隔離された物は戻さずに「インストール」をもう一度押してください（ランチャーが入れ直します）。自分で用意する MOD のファイルは公式の GitHub（https://github.com/wakayamachannel/PocketRoles/releases）から取った物だけを使ってください。'
    la_missing_mod = 'ウイルス対策ソフトに消された可能性もあります。'
    folder_missing = 'mod 用コピーのフォルダーがありません。「インストール」を押してください。'
}
'zh-CN' = @{
    title_dev = 'PocketRoles Launcher — 仅房主安装的职业 mod'
    title_friend = 'PocketRoles Launcher'
    lang = '语言'
    btn_install = '安装'
    btn_check = '检查更新'
    btn_launch = '启动'
    btn_report = '生成报告 zip'
    btn_cfg = '打开设置文件'
    btn_log = '打开日志'
    btn_folder = '打开 mod 文件夹'
    btn_readme = '说明书 (README)'
    btn_launch_dev = '带 mod 启动'
    btn_update_dev = '检查 / 更新游戏'
    btn_rebuild = '仅重新编译'
    btn_vanilla = '启动原版 (Steam)'
    btn_ghcheck = '检查 GitHub 更新'
    btn_logdir = '打开日志文件夹'
    st_steam = 'Steam 版 Among Us'
    st_mod = 'mod 副本'
    st_bep = 'BepInEx'
    st_dll = 'PocketRoles.dll'
    st_interop = 'interop (首次启动时生成)'
    st_sdk = '.NET SDK (重新编译用)'
    st_client = 'Steam 客户端'
    v_unknown = '未知'
    v_none = '无'
    v_notfound = '未找到'
    v_ok = 'OK'
    v_pending = '未生成'
    v_running = '运行中'
    v_stopped = '未运行 (请先启动 Steam)'
    v_for = '(对应 {0})'
    v_needs = '(需更新)'
    al_update = '检测到游戏更新: {0} → {1}  请点击“检查 / 更新游戏”'
    al_rebuild = '需要重新编译 PocketRoles.dll (请点击“仅重新编译”)'
    al_ok_dev = '已是最新。点击“带 mod 启动”开始游戏'
    al_notinstalled = '尚未安装。请点击“安装”'
    al_gameupdated = 'Steam 版已更新 ({0} → {1})。点击“启动”时会更新副本'
    al_gameunknown = '无法确认游戏版本。点击“安装”可重新创建游戏副本'
    al_gameunknown_dev = '无法确认游戏版本。请检查 Steam 版和 mod 副本'
    al_copypending = '上次复制中断了。点击“安装”会重新复制游戏'
    sync_retry_q = '上次复制中断了。要重新复制游戏吗？'
    al_ok = '准备就绪。请先启动 Steam，再点击“启动”'
    log_mode = '模式: {0}'
    mode_dev = '开发 (源码: {0})'
    mode_friend = '好友版 (安装器)'
    log_modded = 'mod 副本: {0}'
    log_steam = 'Steam 版: {0}'
    game_running = 'Among Us 正在运行。请关闭后再试。'
    err = '错误: {0}'
    hint_continue = '  → 可以继续。解决原因后再点一次，只会重做这一步。'
    in_start = '=== 开始安装 ==='
    in_step1 = '[1/5] 复制 Steam 版 Among Us...'
    in_steam_found = 'Steam 版: {0}'
    in_steam_notfound = '未找到 Steam 版 Among Us。请选择包含 Among Us.exe 的文件夹。'
    in_pick = '请选择包含 Among Us.exe 的文件夹 (Steam 版)'
    in_copy_skip = '已复制 (版本相同 {0}) — 跳过'
    in_copying = '{0} → {1} (约 1 GB，需要几分钟)'
    in_copy_done = '复制完成 (robocopy {0})'
    in_copy_fail = '复制失败 (robocopy {0})。请关闭游戏和 Steam 后重试。'
    in_step2 = '[2/5] 下载 BepInEx {0}...'
    in_bep_skip = 'BepInEx {0} 已安装 — 跳过'
    in_bep_other = '存在其他版本的 BepInEx ({0})。将用 {1} 覆盖。'
    in_dl = '正在下载: {0}'
    in_dl_progress = '  {0} {1}% ({2} / {3} MB)'
    in_cached = '使用已下载的文件: {0}'
    in_zip_bad = 'zip 内容不符 (缺少 {1}): {0}'
    in_bep_fail = '无法下载 BepInEx。请检查网络后重试。'
    in_extract = '正在解压: {0}'
    in_extract_done = '解压完成 ({0} 个文件)'
    in_step3 = '[3/5] 获取最新的 PocketRoles...'
    in_mod_skip = 'PocketRoles {0} 已安装 — 跳过'
    in_ini_kept = '已保留现有的 doorstop_config.ini。'
    in_ini_backup = '无法加载的 doorstop_config.ini 已备份为 {0}。'
    in_ini_read_error = '无法读取 doorstop_config.ini。请关闭游戏等程序后重试。'
    in_repair_old = '本地 zip v{0} 比已安装或保存的版本 v{1} 旧。要安装此版本吗？'
    in_local_mismatch = 'zip 文件名与 DLL 的版本不一致，不会使用: {0}'
    in_local_old = '本地 zip 为 v{0}，比最新版 v{1} 旧。要安装此版本吗？'
    in_local_unknown = '无法确认本地 zip 的版本，因此不会安装: {0}'
    in_mod_local = '使用启动器同目录下的 zip: {0}'
    in_mod_localdir = '使用启动器同目录下已解压的 PocketRoles: {0}'
    in_mod_norelease = 'GitHub 上尚未发布版本。发布后请点击“检查更新”。'
    in_mod_fail = '无法获取 PocketRoles。稍后点击“检查更新”即可继续安装。'
    la_mod_repair_friend = 'MOD 解压未完成。请将本地 PocketRoles-<版本>.zip 放在启动器同一文件夹，点击“安装”重新安装；离线也可以。联网时也可以点击“检查更新”修复。'
    la_mod_repair_dev = 'MOD 解压未完成。请将本地 PocketRoles-<版本>.zip 放在启动器同一文件夹，点击“检查 GitHub 更新”重新安装；离线也可以。'
    v_mod_repair = '需要重新安装 MOD'
    in_mod_invalid = 'PocketRoles.dll 已损坏或版本不符。请点击“{0}”重新安装。'
    in_mod_done = '已安装 PocketRoles {0}'
    in_cfg_lang = '已将 PocketRoles 的语言设为与启动器相同的 {0}（可在游戏中用 /lang 更改）'
    in_step4 = '[4/5] 创建快捷方式和启动文件...'
    in_shortcut = '快捷方式: {0}'
    in_keep_folder = '请不要删除或移动启动器所在的文件夹 ({0})，快捷方式指向这里。'
    in_step5 = '[5/5] 保存状态...'
    in_done = '=== 安装完成。请先启动 Steam，再点击“启动” ==='
    in_firstrun = '首次启动时 BepInEx 需要生成 interop，约 1〜2 分钟 (会出现黑色控制台窗口，请不要关闭)。'
    in_partial = '=== 有 {0} 个步骤失败。解决原因后再次点击“安装”即可从中断处继续 ==='
    up_checking = '正在从 GitHub 检查 PocketRoles 的最新版本...'
    up_latest = '最新: {0} / 已安装: {1}'
    up_uptodate = 'PocketRoles 已是最新 ({0})'
    up_available = '有新版本 PocketRoles {0} (已安装: {1})。现在更新吗？'
    up_available_dev = '有新版本 PocketRoles {0} (已安装: {1})。现在更新吗？(本地编译的 DLL 会被覆盖)'
    up_skipped = '已跳过更新'
    up_done = '=== 更新完成: PocketRoles {0} (设置和外观文件保持不变) ==='
    up_norelease = 'GitHub 上还没有发布版本 (404)。请稍后再试。'
    up_ratelimit = '达到 GitHub API 限制 (403)。请等待约 1 小时后重试。'
    up_api_fail = '无法连接 GitHub: {0}  (离线也可以游戏)'
    up_asset_missing = '发布中未找到 PocketRoles-<ver>.zip: {0}'
    sync_q = 'Steam 版已更新 ({0} → {1})。要更新 mod 副本吗？(不更新将无法进入在线游戏)'
    sync_start = '正在把 Steam 版的游戏文件复制到 mod 副本...'
    sync_done = '复制完成，已删除旧的 interop。下次启动时会重新生成 (1〜2 分钟)。如果 PocketRoles 不支持新版本，请点击“检查更新”。'
    la_running = '当前运行的 Among Us 可能是不带 MOD 的游戏。请全部关闭后再次点击“{0}”。'
    la_steam = '请先启动 Steam。'
    la_notinstalled = '尚未安装。请点击“安装”。'
    la_start = '正在启动带 mod 的 Among Us...'
    la_started = '已启动。请查看标题画面右侧的 PocketRoles 面板（左上角的版本在进入房间后显示）。'
    la_aegis_block = 'Aegis 发现了以下问题，已阻止启动。请处理后再启动。'
    la_update_q = '检测到游戏更新。要先更新吗？(不更新将无法进入在线游戏)'
    la_rebuild_q = '需要重新编译 PocketRoles.dll。现在编译吗？'
    la_vanilla = '已启动 Steam 原版 (无 mod)。'
    rp_creating = '正在生成报告 zip...'
    rp_done = '已生成: {0}'
    rp_title = '报告 zip 已生成'
    rp_msg = '已在桌面生成以下文件:{0}{1}{0}{0}请把该文件作为附件用邮件发送。{0}  问题: {2}{0}  建议: {3}{0}{0}点击下方按钮会打开邮件软件 (主题已填好)。'
    rp_mail_bug = '打开邮件 (问题)'
    rp_mail_req = '打开邮件 (建议)'
    rp_open = '打开 zip 所在位置'
    rp_close = '关闭'
    rp_subject_bug = '[PocketRoles] 问题报告 v{0}'
    rp_subject_req = '[PocketRoles] 功能建议 v{0}'
    rp_body = '请附上桌面上的 {0}。{1}{1}■ 发生了什么 / 建议内容:{1}{1}■ 时间 / 房间代码 / 人数:{1}{1}■ 其他玩家看到了什么:{1}'
    rp_ev = '也放入了 {0} 条 Aegis 证据记录 (最近 90 天的封禁・移出。模组的证据记录 90 天后删除，仍在生效的封禁的记录至少保留到封禁结束后 30 天。日志 30 天后删除，所以更早的记录会附上证明该记录的 2 行日志)。包含名字・房间代码・检测内容，以及有关此人的最近日志 (点中提示时为此人发言的前 40 个字)。识别玩家只用由 PUID 生成的哈希和删除记录用的代码 (不包含好友编号的哈希、好友编号・PUID 本身、IP 地址和其他人的聊天；日志中的 PUID 和好友编号形式的文字也会隐去)。'
    rp_ev_none = '没有 Aegis 证据记录 (未放入)。日志中的 PUID 和好友编号形式的文字会隐去。'
    rp_autodelete = '此 zip 在 30 天后会自动删除 (发送后可以立即删除)'
    lg_size = '日志: {0}'
    lg_tip = '以往游戏的日志 (BepInEx\PocketRoles\logs)。超过 7 天的会按天归入 zip，30 天后自动删除'
    lg_big = '日志文件夹已达 {0} (超过 2 GB)。超过 30 天的会自动删除；着急时请通过“打开日志文件夹”删除旧的 zip'
    lg_saved = '已保存上次游戏的日志: {0}'
    lg_zipped = '已将 {0} 个超过 7 天的日志按天归入 zip'
    lg_expired = '已删除 {0} 个超过 30 天的旧日志・报告 zip'
    op_notfound = '未找到{0}: {1}'
    f_cfg = '设置文件'
    f_log = '日志'
    f_readme = '说明书'
    auto_launch = '测试启动: 自动执行“启动”'
    sdk_missing = '未找到 .NET SDK: {0}'
    # v0.5.5 required update
    rq_title = '需要更新'
    rq_msg = '需要 PocketRoles v{1} 及以上（当前 v{0}）。新版本修复了旧版本中发现的问题，所以作者让比 v{1} 旧的版本无法创建房间。请更新后再玩。{2}{2}从 Steam 启动的原版 Among Us 可以照常游玩（PocketRoles 只装在另一份副本里）。'
    rq_update = '更新'
    rq_vanilla = '原版 Among Us (Steam)'
    rq_cancel = '取消'
    rq_alert = '需要更新（v{1} 及以上），点击“启动”即可更新。Steam 的原版 Among Us 不受影响'
    rq_updating = '正在更新 PocketRoles（需要 v{0} 及以上）...'
    rq_done = '已更新（v{0}），继续启动'
    rq_fail = '无法更新。请确认已连接互联网，然后再次点击“启动”（从 Steam 启动的原版 Among Us 仍可照常游玩）。'
    rq_norelease = 'v{0} 及以上的 PocketRoles 尚未发布（可能是作者的设置有误）。在作者修正之前，PocketRoles 无法创建房间（游戏仍会启动，可以加入别人的房间和自由模式）。从 Steam 启动的原版 Among Us 可以照常游玩。'
    rq_status_label = '所需版本'
    rq_status_below = 'v{0} 及以上（需要更新）'
    rq_status_ok = 'v{0} 及以上（OK）'
    rq_test = '（测试）'
    rq_testnote = '（正在用测试设置 [Diagnostics] SimulateMinMod 测试）'
    rq_dev = '定义文件的所需版本为 v{0} 及以上（此 DLL 为 v{1}）。开发模式，不阻止启动'
    rq_redirect = 'GitHub API 无法使用，改从发布页面查找最新版...'
    btn_vanilla_friend = '原版 Among Us (Steam)'
    btn_export = '单人证据'
    ex_title = '单人证据 zip'
    ex_prompt = '为了核对申诉，生成一个只包含一名玩家的证据记录的小 zip (不包含其他玩家的记录；此人记录的检测内容中可能出现同一局其他玩家的名字)。{0}{0}请输入此人的以下任意一项:{0}・删除记录用的代码 (/cmd id 显示的 16 个英文字母){0}・好友编号 (名字#1234){0}・证据 ID (AEG-XXXXX)'
    ex_make = '生成'
    ex_cancel = '取消'
    ex_bad = '无法识别输入的内容。请输入删除记录用的代码 (16 个英文字母)、好友编号 (名字#1234) 或证据 ID (AEG-XXXXX) 中的一项'
    ex_none = '这台电脑上没有此人的证据记录 (证据记录 90 天后删除；仍在生效的封禁的记录保留到封禁结束后 30 天)'
    ex_creating = '正在生成此人的证据 zip...'
    ex_done = '已生成包含 {0} 条证据记录的 zip: {1}'
    ex_nolog = '其中 {0} 条没有找到证明该记录的日志行 (例如该局的日志已不存在。作者核对时会显示“与日志不符”)'
    ex_msg = '已在桌面生成 {1}。{0}{0}其中只有此人的 {2} 条证据记录 (这台电脑上保留的)、证明这些记录的日志行，以及这台电脑的信息 (system.txt・launcher-state.json)。不包含其他玩家的记录和日志 (此人记录的检测内容中，可能出现同一局其他玩家的名字 — 被击杀的人、被报告的人、被投票的人等 — 或执行封禁的管理员的名字)。包含名字・房间代码・检测内容。识别玩家只用 PUID 的哈希和删除记录用的代码，不包含好友编号及其哈希 (该代码用于把申诉与记录对应起来，并不能证明是本人)。{0}{0}请只作为附件发到作者的邮箱 {3}，不要转给他人或公开 (游玩规则 第7条)。此 zip 在 30 天后会自动删除 (发送后可以立即删除)。'
    ex_warn = '此 zip 请只发给作者 ({0})，不要转给他人或公开 (游玩规则 第7条第1项)。其中包含此人删除记录用的代码，以及限制进入名单使用的 PUID 哈希。'
    ex_mail = '打开邮件'
    ex_subject = '[PocketRoles] 单人证据 v{0}'
    ex_body = '请附上桌面上的 {0}。{1}{1}■ 提出申诉的人的名字・工单编号 (如果知道):{1}'
    ex_backing = '在删除超过 30 天的日志之前，已把证明 {0} 条证据记录的日志行保存在该记录旁边'
    al_arch = 'BepInEx 仍为 32 位（游戏为 64 位）。请再次点击“安装”。'
    al_exe32 = '游戏副本是 32 位。请先在 Steam 更新 Among Us，再通过“安装”更新副本。'
    la_bep_repair = '需要修复 BepInEx。请再次点击“安装”。'
    la_doorstop_diff = 'BepInEx 或 winhttp.dll 与已确认的版本不同。'
    la_bep_continue = 'BepInEx 或 winhttp.dll 与已确认的版本不同。仍要启动吗？'
    warn_latest = '无法确认是否为最新版。请稍后点击“{1}”，或将未解压的 MOD zip 放到 {0} 后点击“安装”。'
    warn_dir = '由于从已解压的文件夹安装，BepInEx 没有被替换。请将未解压的 zip 放到 {0} 后再次点击“安装”。'
    in_howto = '从 Steam 库或此启动器的“{1}”打开的是不带 MOD 的游戏。标题画面右侧出现 PocketRoles 面板或右下角显示 PocketRoles v… 即表示已加载（进入房间后左上角也会显示 PocketRoles v…）。副本位置：{0}'
    la_missing_winhttp = '缺少 winhttp.dll，可能被杀毒软件删除。请不要恢复隔离的文件，重新点击“安装”（启动器会重新安装）。自行准备的模组文件只使用从官方 GitHub（https://github.com/wakayamachannel/PocketRoles/releases）下载的文件。'
    la_missing_mod = '也可能被杀毒软件删除。'
    folder_missing = '副本文件夹不存在。请点击“安装”。'
}
'en' = @{
    title_dev = 'PocketRoles Launcher — host-only role mod'
    title_friend = 'PocketRoles Launcher'
    lang = 'Language'
    btn_install = 'Install'
    btn_check = 'Check for updates'
    btn_launch = 'Launch'
    btn_report = 'Create report zip'
    btn_cfg = 'Open config'
    btn_log = 'Open log'
    btn_folder = 'Open mod folder'
    btn_readme = 'Manual (README)'
    btn_launch_dev = 'Launch with mod'
    btn_update_dev = 'Check / update game'
    btn_rebuild = 'Rebuild only'
    btn_vanilla = 'Launch vanilla (Steam)'
    btn_ghcheck = 'Check GitHub release'
    btn_logdir = 'Open logs folder'
    st_steam = 'Steam Among Us'
    st_mod = 'Modded copy'
    st_bep = 'BepInEx'
    st_dll = 'PocketRoles.dll'
    st_interop = 'interop (1st launch)'
    st_sdk = '.NET SDK (for rebuild)'
    st_client = 'Steam client'
    v_unknown = 'unknown'
    v_none = 'none'
    v_notfound = 'not found'
    v_ok = 'OK'
    v_pending = 'not yet'
    v_running = 'running'
    v_stopped = 'not running (start Steam first)'
    v_for = '(built for {0})'
    v_needs = '(needs update)'
    al_update = 'Game update detected: {0} → {1}  Press "Check / update game"'
    al_rebuild = 'PocketRoles.dll needs a rebuild (press "Rebuild only")'
    al_ok_dev = 'Up to date. Press "Launch with mod" to play'
    al_notinstalled = 'Not installed yet. Press "Install"'
    al_gameupdated = 'Steam version updated ({0} → {1}). "Launch" will refresh the copy'
    al_gameunknown = 'Game version unknown. Press “Install” to recreate the game copy.'
    al_gameunknown_dev = 'Could not verify the game version. Check the Steam installation and the modded copy.'
    al_copypending = 'The game copy was interrupted. Press "Install" to copy it again.'
    sync_retry_q = 'The game copy was interrupted. Copy the game again?'
    al_ok = 'Ready. Start Steam, then press "Launch"'
    log_mode = 'Mode: {0}'
    mode_dev = 'developer (source: {0})'
    mode_friend = 'friend (installer)'
    log_modded = 'Modded copy: {0}'
    log_steam = 'Steam copy: {0}'
    game_running = 'Among Us is running. Close it first.'
    err = 'Error: {0}'
    hint_continue = '  → You can continue. Fix the cause and press again; only this step is redone.'
    in_start = '=== Install started ==='
    in_step1 = '[1/5] Copying the Steam Among Us...'
    in_steam_found = 'Steam copy: {0}'
    in_steam_notfound = 'Steam Among Us not found. Please pick the folder that contains Among Us.exe.'
    in_pick = 'Select the folder that contains Among Us.exe (Steam version)'
    in_copy_skip = 'Already copied (same version {0}) — skipped'
    in_copying = '{0} → {1} (about 1 GB, a few minutes)'
    in_copy_done = 'Copy finished (robocopy {0})'
    in_copy_fail = 'Copy failed (robocopy {0}). Close the game and Steam and try again.'
    in_step2 = '[2/5] Downloading BepInEx {0}...'
    in_bep_skip = 'BepInEx {0} already installed — skipped'
    in_bep_other = 'A different BepInEx is installed ({0}). It will be overwritten with {1}.'
    in_dl = 'Downloading: {0}'
    in_dl_progress = '  {0} {1}% ({2} / {3} MB)'
    in_cached = 'Using the already downloaded file: {0}'
    in_zip_bad = 'Unexpected zip content ({1} missing): {0}'
    in_bep_fail = 'Could not download BepInEx. Check your connection and try again.'
    in_extract = 'Extracting: {0}'
    in_extract_done = 'Extracted ({0} files)'
    in_step3 = '[3/5] Fetching the latest PocketRoles...'
    in_mod_skip = 'PocketRoles {0} already installed — skipped'
    in_ini_kept = 'Kept the existing doorstop_config.ini.'
    in_ini_backup = 'Backed up the unusable doorstop_config.ini as {0}.'
    in_ini_read_error = 'Could not read doorstop_config.ini. Close the game and other programs, then try again.'
    in_repair_old = 'The local zip v{0} is older than the installed or saved version v{1}. Install this version?'
    in_local_mismatch = 'The zip filename and DLL versions do not match, so it will not be used: {0}'
    in_local_old = 'The local zip is v{0}, older than the latest v{1}. Install this version?'
    in_local_unknown = 'The local zip version could not be verified, so it will not be installed: {0}'
    in_mod_local = 'Using the zip next to the launcher: {0}'
    in_mod_localdir = 'Using the PocketRoles files extracted next to the launcher: {0}'
    in_mod_norelease = 'No release published on GitHub yet. Press "Check for updates" once it is out.'
    in_mod_fail = 'Could not fetch PocketRoles. Press "Check for updates" later to finish the install.'
    la_mod_repair_friend = 'MOD extraction was interrupted. Put a local PocketRoles-<version>.zip next to the launcher and press “Install” to reinstall, even offline. If you are online, “Check for updates” can also repair it.'
    la_mod_repair_dev = 'MOD extraction was interrupted. Put a local PocketRoles-<version>.zip next to the launcher and press “Check GitHub release” to reinstall, even offline.'
    v_mod_repair = 'MOD needs reinstalling'
    in_mod_invalid = 'PocketRoles.dll is damaged or has the wrong version. Press “{0}” to reinstall it.'
    in_mod_done = 'PocketRoles {0} installed'
    in_cfg_lang = 'PocketRoles will use the launcher''s language, {0} (change it in the game with /lang)'
    in_step4 = '[4/5] Creating the shortcut and launch files...'
    in_shortcut = 'Shortcut: {0}'
    in_keep_folder = 'Do not delete or move the launcher folder ({0}); the shortcut points there.'
    in_step5 = '[5/5] Saving state...'
    in_done = '=== Install complete. Start Steam, then press "Launch" ==='
    in_firstrun = 'The first launch takes 1-2 minutes while BepInEx generates interop assemblies (a black console window appears — do not close it).'
    in_partial = '=== {0} step(s) failed. Fix the cause and press "Install" again to resume ==='
    up_checking = 'Checking GitHub for the latest PocketRoles...'
    up_latest = 'Latest: {0} / installed: {1}'
    up_uptodate = 'PocketRoles is up to date ({0})'
    up_available = 'PocketRoles {0} is available (installed: {1}). Update now?'
    up_available_dev = 'PocketRoles {0} is available (installed: {1}). Update now? (the locally built DLL will be overwritten)'
    up_skipped = 'Update skipped'
    up_done = '=== Updated to PocketRoles {0} (config and cosmetics kept) ==='
    up_norelease = 'No release on GitHub yet (404). Try again later.'
    up_ratelimit = 'GitHub API rate limit reached (403). Wait about an hour and try again.'
    up_api_fail = 'Could not reach GitHub: {0}  (you can still play offline)'
    up_asset_missing = 'PocketRoles-<ver>.zip not found in the release: {0}'
    sync_q = 'The Steam version was updated ({0} → {1}). Refresh the modded copy? (required to play online)'
    sync_start = 'Copying the Steam game files into the modded copy...'
    sync_done = 'Copy finished; old interop removed. It is regenerated on the next launch (1-2 min). If PocketRoles does not support the new game version yet, press "Check for updates".'
    la_running = 'The running Among Us may be the game without the MOD. Close all instances and press “{0}” again.'
    la_steam = 'Please start Steam first.'
    la_notinstalled = 'Not installed yet. Press "Install".'
    la_start = 'Launching Among Us with the mod...'
    la_started = 'Launched. Look for the PocketRoles panel on the right of the title screen (the version at the top left appears after entering a room).'
    la_aegis_block = 'Aegis found the problems below and stopped the start. Fix them, then start again.'
    la_update_q = 'A game update was detected. Update first? (required to play online)'
    la_rebuild_q = 'PocketRoles.dll needs a rebuild. Build now?'
    la_vanilla = 'Launched the Steam version (no mod).'
    rp_creating = 'Creating the report zip...'
    rp_done = 'Created: {0}'
    rp_title = 'Report zip created'
    rp_msg = 'Created on your Desktop:{0}{1}{0}{0}Please e-mail this file as an attachment.{0}  Bugs:     {2}{0}  Requests: {3}{0}{0}The buttons below open your mail app with the subject filled in.'
    rp_mail_bug = 'Open mail (bug)'
    rp_mail_req = 'Open mail (request)'
    rp_open = 'Show zip location'
    rp_close = 'Close'
    rp_subject_bug = '[PocketRoles] bug report v{0}'
    rp_subject_req = '[PocketRoles] feature request v{0}'
    rp_body = 'Please attach {0} from your Desktop.{1}{1}* What happened / what you would like:{1}{1}* When (date, time) / room code / player count:{1}{1}* What the other players saw:{1}'
    rp_ev = 'It also holds {0} Aegis evidence record(s) (bans and removals of the last 90 days; the mod deletes evidence records after 90 days, and keeps those of a ban still in force at least until 30 days after it ends; logs go after 30 days, so an older record comes with the 2 log lines that back it): names, room codes, what was detected and the latest log lines about that player (for a callout notice, the first 40 characters of their line). Players are told apart only by a hash of the PUID and their erase code (no friend-code hash, no friend code or PUID itself, no IP address, no other player''s chat; PUIDs and friend codes in the logs are masked too).'
    rp_ev_none = 'There were no Aegis evidence records (none included). PUIDs and friend codes in the logs are masked.'
    rp_autodelete = 'This zip is deleted automatically after 30 days (you can delete it as soon as it is sent)'
    lg_size = 'Logs: {0}'
    lg_tip = 'Logs of past games (BepInEx\PocketRoles\logs). Logs older than 7 days go into daily zips; they are deleted after 30 days'
    lg_big = 'The logs folder has reached {0} (over 2 GB). Logs are deleted after 30 days; to free space now, delete old zips via "Open logs folder"'
    lg_saved = 'Saved the log of the previous game: {0}'
    lg_zipped = 'Moved {0} log(s) older than 7 days into daily zips'
    lg_expired = 'Deleted {0} past log(s) / report zip(s) older than 30 days'
    op_notfound = '{0} not found: {1}'
    f_cfg = 'config file'
    f_log = 'log'
    f_readme = 'manual'
    auto_launch = 'Test launch: running "Launch" automatically'
    sdk_missing = '.NET SDK not found: {0}'
    # v0.5.5 required update
    rq_title = 'Update needed'
    rq_msg = 'PocketRoles v{1} or newer is needed (this is v{0}). A newer version fixes a problem found in older ones, so the author made versions older than v{1} unable to create rooms. Please update before playing.{2}{2}Plain Among Us started from Steam works as usual (PocketRoles is only in a separate copy).'
    rq_update = 'Update'
    rq_vanilla = 'Plain Among Us (Steam)'
    rq_cancel = 'Cancel'
    rq_alert = 'Update needed (v{1} or newer): press "Launch". Plain Among Us from Steam is unaffected'
    rq_updating = 'Updating PocketRoles (v{0} or newer is needed)...'
    rq_done = 'Updated (v{0}). Launching now'
    rq_fail = 'Could not update. Check that you are online and press "Launch" again (plain Among Us from Steam still works as usual).'
    rq_norelease = 'PocketRoles v{0} or newer is not published yet (maybe a mistake in the author''s settings). Until the author fixes it, PocketRoles cannot create rooms (the game still starts; joining other rooms and Freeplay work). Plain Among Us from Steam works as usual.'
    rq_status_label = 'Required version'
    rq_status_below = 'v{0} or newer (update needed)'
    rq_status_ok = 'v{0} or newer (OK)'
    rq_test = ' (test)'
    rq_testnote = '(Testing with the test setting [Diagnostics] SimulateMinMod.)'
    rq_dev = 'The definitions require v{0} or newer (this DLL is v{1}). Developer mode: the launch is not stopped'
    rq_redirect = 'The GitHub API is not available: looking for the newest version on the releases page...'
    btn_vanilla_friend = 'Plain Among Us (Steam)'
    btn_export = 'One player''s evidence'
    ex_title = 'One player''s evidence zip'
    ex_prompt = 'To check an appeal, this makes a small zip with the evidence records of one player only (no other player''s records; a detection line of their record can name another player of that game).{0}{0}Enter one of these for that player:{0}- their erase code (the 16 letters of /cmd id){0}- their friend code (name#1234){0}- an evidence id (AEG-XXXXX)'
    ex_make = 'Create'
    ex_cancel = 'Cancel'
    ex_bad = 'Not recognized. Enter an erase code (16 letters), a friend code (name#1234) or an evidence id (AEG-XXXXX)'
    ex_none = 'This PC has no evidence record of that player (evidence records are deleted after 90 days; those of a ban still in force stay until 30 days after it ends)'
    ex_creating = 'Creating the zip of that player''s evidence...'
    ex_done = 'Created a zip with {0} evidence record(s): {1}'
    ex_nolog = 'No log lines backing {0} of them were found (for example when that game''s log is gone; the author''s check will show "does not match its log")'
    ex_msg = 'Created {1} on your Desktop.{0}{0}It holds only that player''s {2} evidence record(s) (those this PC still keeps), the log lines that back them and this PC''s own details (system.txt, launcher-state.json). No other player''s records or logs are in it (a detection line of their record can name another player of that game - the player who was killed, reported or voted - or the moderator who banned them). Names, room codes and what was detected are in it. The player is told apart only by a hash of the PUID and their erase code; neither the friend code nor its hash is in it (that code ties the appeal to the records; it does not prove who sent it).{0}{0}Please e-mail it to the author at {3} and to nobody else: do not pass it on or post it (play rules, article 7).{0}This zip is deleted automatically after 30 days (you can delete it as soon as it is sent).'
    ex_warn = 'Send this zip to the author ({0}) only: do not pass it on or post it (play rules 7(1)). It holds that player''s erase code and the hash of their PUID, which the restriction list uses.'
    ex_mail = 'Open mail'
    ex_subject = '[PocketRoles] one player''s evidence v{0}'
    ex_body = 'Please attach {0} from your Desktop.{1}{1}* Name of the player who appealed / ticket number (if known):{1}'
    ex_backing = 'Before deleting logs older than 30 days, kept the log lines that back {0} evidence record(s) next to those records'
    al_arch = 'BepInEx is still 32-bit (the game is 64-bit). Press “Install” again.'
    al_exe32 = 'The game copy is 32-bit. First update Among Us in Steam, then update the copy with “Install”.'
    la_bep_repair = 'BepInEx needs repair. Press “Install” again.'
    la_doorstop_diff = 'BepInEx or winhttp.dll differs from the verified version.'
    la_bep_continue = 'BepInEx or winhttp.dll differs from the verified version. Launch anyway?'
    warn_latest = 'Could not confirm the latest version. Try “{1}” later, or put the MOD zip without extracting it in {0} and press “Install”.'
    warn_dir = 'BepInEx was not replaced because the mod came from an extracted folder. Put the zip without extracting it in {0} and press “Install” again.'
    in_howto = 'Opening from the Steam library or the “{1}” button in this launcher opens the game without the MOD. The PocketRoles panel on the right of the title screen or PocketRoles v… at the bottom right means it loaded (PocketRoles v… also appears at the top left after entering a room). Copy location: {0}'
    la_missing_winhttp = 'winhttp.dll is missing. Antivirus software may have removed it. Do not restore quarantined files; press “Install” again (the launcher will reinstall it). For mod files you obtain yourself, use only those downloaded from the official GitHub (https://github.com/wakayamachannel/PocketRoles/releases).'
    la_missing_mod = 'Antivirus software may also have removed it.'
    folder_missing = 'The game copy folder is missing. Press “Install”.'
}
}

function T([string]$key) {
    $tbl = $script:Strings[$script:Lang]
    $s = $null
    if ($tbl) { $s = $tbl[$key] }
    if (-not $s) { $s = $script:Strings['ja'][$key] }
    if (-not $s) { return $key }
    if ($args.Count -gt 0) { try { return ($s -f $args) } catch { return $s } }
    return $s
}

# ---------- helpers ----------
function Pump { if (-not $script:Headless) { [System.Windows.Forms.Application]::DoEvents() } }

function Log([string]$msg) {
    $line = '[' + (Get-Date).ToString('HH:mm:ss') + '] ' + $msg
    try { [IO.File]::AppendAllText($script:LauncherLog, $line + "`r`n", [Text.Encoding]::UTF8) } catch { }
    if ($script:LogBox) {
        $script:LogBox.AppendText($line + [Environment]::NewLine)
        $script:LogBox.SelectionStart = $script:LogBox.TextLength
        $script:LogBox.ScrollToCaret()
        Pump
    } else { Write-Host $line }
}

function Ask-YesNo([string]$text) {
    if ($script:Headless) { Log ('[Y/N] ' + $text + ' -> No (headless)'); return $false }
    return ([System.Windows.Forms.MessageBox]::Show($text, 'PocketRoles Launcher', 'YesNo', 'Question') -eq 'Yes')
}

function Show-Info([string]$text) {
    if ($script:Headless) { Log $text; return }
    [void][System.Windows.Forms.MessageBox]::Show($text, 'PocketRoles Launcher')
}

function Pad([string]$s, [int]$w) {
    $n = 0
    foreach ($ch in $s.ToCharArray()) { if ([int]$ch -gt 0xFF) { $n += 2 } else { $n++ } }
    if ($n -lt $w) { $s += (' ' * ($w - $n)) }
    return $s
}

function Get-GameVersion([string]$dir) {
    if (-not $dir) { return $null }
    try {
        $f = Join-Path $dir 'Among Us_Data\globalgamemanagers'
        if (-not [IO.File]::Exists($f)) { return $null }
        $bytes = [IO.File]::ReadAllBytes($f)
        $text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
        # 星盾と同じく末尾の英字 1 文字と .0 は比較から外し、Unity の版は拾わない。
        $ms = [regex]::Matches($text, '(?<![0-9])(20[0-9]{2}\.[0-9]{1,2}\.[0-9]{1,2})(?:[A-Za-z]|\.0)?(?![A-Za-z0-9]|\.[0-9])')
        foreach ($m in $ms) { if ($m.Value -notmatch '^2022\.') { return $m.Groups[1].Value } }
    } catch { }
    return $null
}

function Get-FileVer([string]$path) {
    try { return [Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileVersion } catch { return $null }
}
function Get-ProductVer([string]$path) {
    try { return [Diagnostics.FileVersionInfo]::GetVersionInfo($path).ProductVersion } catch { return $null }
}
# DLL のバージョン表示用: ProductVersion (0.4.0) を優先し、なければ FileVersion (0.4.0.0)
function Get-DllVersionString([string]$path) {
    if (-not (Test-Path $path)) { return $null }
    $pv = Get-ProductVer $path
    if ($pv -and $pv -match '^\d+\.\d+') { return ($pv -split '\+')[0] }
    return (Get-FileVer $path)
}
function Test-ModDll([string]$path, [string]$expected = '') {
    try {
        if (-not [IO.File]::Exists($path) -or (Get-Item -LiteralPath $path -ErrorAction Stop).Length -eq 0) { return $false }
        if ((Get-PeArch $path) -notin @('32', '64')) { return $false }
        $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        try {
            $reader = New-Object IO.BinaryReader($fs)
            $fs.Position = 60; $offset = $reader.ReadUInt32()
            $fs.Position = $offset + 22; $flags = $reader.ReadUInt16()
            if (($flags -band 0x2000) -eq 0) { return $false }
        } finally { $fs.Dispose() }
        if ([Reflection.AssemblyName]::GetAssemblyName($path).Name -cne 'PocketRoles') { return $false }
        $actual = Get-DllVersionString $path
        if ($actual -notmatch '^\d+\.\d+\.\d+(\.0)?$') { return $false }
        if (-not $expected) { return $true }
        $wanted = Normalize-Version $expected
        return [bool]($wanted -and (Normalize-Version $actual) -eq $wanted)
    } catch { return $false }
}
# "v0.4.0", "0.4.0.0", "0.4.0-beta" → [Version] 0.4.0 (3 桁に正規化)
function Normalize-Version([string]$s) {
    if (-not $s) { return $null }
    $m = [regex]::Match($s, '\d+(\.\d+){1,3}')
    if (-not $m.Success) { return $null }
    $parts = @($m.Value -split '\.')
    while ($parts.Count -lt 3) { $parts += '0' }
    try { return [Version](($parts[0..2]) -join '.') } catch { return $null }
}

function Load-State {
    if (Test-Path $script:StateFile) {
        try { return (Get-Content $script:StateFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
    }
    return $null
}
function Get-ModExtractionMarkerPath { return (Join-Path $script:Modded 'pocketroles-mod-extracting.txt') }
function Test-ModExtractionPending { return (Test-Path -LiteralPath (Get-ModExtractionMarkerPath)) }
function Get-ModInvalidMessage { return (T 'in_mod_invalid' $(if ($script:DevMode) { T 'btn_ghcheck' } else { T 'btn_install' })) }
function Get-ModRepairMessage { if ($script:DevMode) { return (T 'la_mod_repair_dev') } else { return (T 'la_mod_repair_friend') } }
function Test-InstalledModDll {
    if (Test-ModExtractionPending) { return $false }
    $state = Load-State
    $expected = if (-not $script:DevMode -and $state -and $state.modVersion) { [string]$state.modVersion } else { '' }
    return (Test-ModDll $script:DllPath $expected)
}
function Update-State([hashtable]$changes) {
    $cur = @{}
    $old = Load-State
    if ($old) { foreach ($p in $old.PSObject.Properties) { $cur[$p.Name] = $p.Value } }
    foreach ($k in $changes.Keys) { $cur[$k] = $changes[$k] }
    try { ($cur | ConvertTo-Json) | Set-Content $script:StateFile -Encoding UTF8 } catch { Log (T 'err' $_.Exception.Message) }
}
function Save-State([string]$gameVersion) {
    Update-State @{ lastBuiltGameVersion = $gameVersion; lastBuiltAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
}

function Wait-Proc($p, [int]$timeoutSec = 0) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited) {
        Pump
        Start-Sleep -Milliseconds 150
        if ($timeoutSec -gt 0 -and $sw.Elapsed.TotalSeconds -gt $timeoutSec) { return $false }
    }
    return $true
}

function Set-Busy([bool]$b) {
    $script:Busy = $b
    foreach ($btn in $script:Buttons) { $btn.Enabled = -not $b }
    Pump
}

function Game-Running { return [bool](Get-Process -Name 'Among Us' -ErrorAction SilentlyContinue) }
function Steam-Running { return [bool](Get-Process -Name 'steam' -ErrorAction SilentlyContinue) }

# -LiteralPath: a path with [ ] (user name, -GameDir) is a file name here, never a wildcard (v0.5.5 review)
function Remove-Dir([string]$path) {
    if (Test-Path -LiteralPath $path) { try { [IO.Directory]::Delete($path, $true) } catch { Log (T 'err' $_.Exception.Message) } }
}
function Remove-FileQuiet([string]$path) {
    if (Test-Path -LiteralPath $path) { try { [IO.File]::Delete($path) } catch { } }
}
function Ensure-Dir([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { [void][IO.Directory]::CreateDirectory($path) }
}

# ---------- Steam detection ----------
function Find-SteamAmongUs {
    if ($script:SteamOverride) { return $script:SteamOverride }
    $st = Load-State
    if ($st -and $st.steamDir -and (Test-Path (Join-Path $st.steamDir 'Among Us.exe'))) { return $st.steamDir }
    $roots = @()
    foreach ($k in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        try {
            $p = Get-ItemProperty $k -ErrorAction Stop
            foreach ($n in @('SteamPath', 'InstallPath')) { $v = $p.$n; if ($v) { $roots += ($v -replace '/', '\') } }
        } catch { }
    }
    $roots += 'C:\Program Files (x86)\Steam'
    $libs = @()
    foreach ($r in ($roots | Select-Object -Unique)) {
        $libs += $r
        $vdf = Join-Path $r 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            try {
                # libraryfolders.vdf is BOM-less UTF-8; PS 5.1 Get-Content would decode it with the ANSI code page (non-ASCII library paths break)
                foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf, [Text.Encoding]::UTF8), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
            } catch { }
        }
    }
    foreach ($l in ($libs | Select-Object -Unique)) {
        $c = Join-Path $l 'steamapps\common\Among Us'
        if (Test-Path (Join-Path $c 'Among Us.exe')) { return $c }
    }
    return $null
}

function Pick-SteamFolder {
    if ($script:Headless) { return $null }
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = (T 'in_pick')
    $dlg.ShowNewFolderButton = $false
    if ($dlg.ShowDialog() -ne 'OK') { return $null }
    if (Test-Path (Join-Path $dlg.SelectedPath 'Among Us.exe')) { return $dlg.SelectedPath }
    return $null
}

# ---------- network / zip ----------
function Get-Text([string]$url) {
    $wc = New-Object Net.WebClient
    $wc.Headers['User-Agent'] = $script:UserAgent
    $wc.Headers['Accept'] = 'application/vnd.github+json, text/html, */*'
    $wc.Encoding = [Text.Encoding]::UTF8
    try { return $wc.DownloadString($url) } finally { $wc.Dispose() }
}

function Download-File([string]$url, [string]$dest, [string]$label) {
    Ensure-Dir (Split-Path -Parent $dest)
    $tmp = $dest + '.part'
    Remove-FileQuiet $tmp
    Log (T 'in_dl' $url)
    $req = [Net.WebRequest]::Create($url)
    $req.UserAgent = $script:UserAgent
    $req.Timeout = 30000
    $req.ReadWriteTimeout = 60000
    $resp = $req.GetResponse()
    $in = $null; $out = $null
    try {
        $total = [long]$resp.ContentLength
        $in = $resp.GetResponseStream()
        $out = [IO.File]::Create($tmp)
        $buf = New-Object byte[] 65536
        $done = [long]0; $next = 10
        $tick = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            $n = $in.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $out.Write($buf, 0, $n)
            $done += $n
            if ($total -gt 0) {
                $pct = [int][math]::Floor(100.0 * $done / $total)
                if ($pct -ge $next) {
                    Log (T 'in_dl_progress' $label $pct ([math]::Round($done / 1MB, 1)) ([math]::Round($total / 1MB, 1)))
                    $next = ([math]::Floor($pct / 10) + 1) * 10
                }
            } elseif ($tick.Elapsed.TotalSeconds -ge 3) { Log ('  ' + $label + ' ' + [math]::Round($done / 1MB, 1) + ' MB'); $tick.Restart() }
            Pump
        }
    } finally {
        if ($out) { $out.Dispose() }
        if ($in) { $in.Dispose() }
        $resp.Close()
    }
    Remove-FileQuiet $dest
    [IO.File]::Move($tmp, $dest)
}

function Test-FileFingerprint([string]$path, [long]$size, [string]$hash) {
    try {
        $file = Get-Item -LiteralPath $path -ErrorAction Stop
        if ($file.Length -ne $size) { return $false }
        return ((Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -ieq $hash)
    } catch { return $false }
}
function Test-BepIndexUrl([string]$text) {
    try { $u = [Uri]$text; return ($u.IsAbsoluteUri -and $u.Scheme -eq 'https' -and $u.Host -eq 'builds.bepinex.dev' -and -not $u.UserInfo) } catch { return $false }
}

function Test-ZipHas([string]$zip, [string]$entry) {
    if (-not (Test-Path -LiteralPath $zip)) { return $false }
    try {
        $za = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            foreach ($e in $za.Entries) { if (($e.FullName -replace '\\', '/') -ieq $entry) { return $true } }
            return $false
        } finally { $za.Dispose() }
    } catch { return $false }
}

# Check only the values required by UnityDoorstop; other user settings are preserved.
function Read-DoorstopIni([string]$path) {
    $utf8 = New-Object Text.UTF8Encoding($false, $true)
    try { return [IO.File]::ReadAllText($path, $utf8) } catch {
        $cause = $_.Exception
        while ($cause.InnerException) { $cause = $cause.InnerException }
        if ($cause -is [Text.DecoderFallbackException]) { return $null }
        throw
    }
}
function Test-DoorstopIni([string]$path, [string]$zip = '') {
    try { $text = Read-DoorstopIni $path } catch {
        $cause = $_.Exception
        while ($cause.InnerException) { $cause = $cause.InnerException }
        if ($cause -is [IO.FileNotFoundException] -or $cause -is [IO.DirectoryNotFoundException]) { return $null }
        $script:IniReadFailed = $true
        throw (T 'in_ini_read_error')
    }
    if ($null -eq $text) { return $false }
    try {
        $section = ''; $enabled = $null; $target = $null
        foreach ($line in ($text -split "`r?`n")) {
            $line = $line.Trim()
            if (-not $line -or $line.StartsWith(';') -or $line.StartsWith('#')) { continue }
            if ($line -match '^\[([^\]]+)\]\s*$') { $section = $Matches[1].Trim(); continue }
            if ($section -ieq 'General' -and $line -match '^([^=]+)=(.*)$') {
                $key = $Matches[1].Trim(); $value = $Matches[2].Trim()
                if ($key -ieq 'enabled') { $enabled = $value }
                elseif ($key -ieq 'target_assembly') { $target = $value }
            }
        }
        if ($enabled -ine 'true' -or [string]::IsNullOrWhiteSpace($target)) { return $false }
        $target = $target.Trim('"')
        if ([string]::IsNullOrWhiteSpace($target)) { return $false }
        $base = Split-Path -Parent $path
        $targetPath = if ([IO.Path]::IsPathRooted($target)) { [IO.Path]::GetFullPath($target) } else { [IO.Path]::GetFullPath((Join-Path $base $target)) }
        if ([IO.File]::Exists($targetPath)) { return $true }
        $prefix = [IO.Path]::GetFullPath($base).TrimEnd('\') + '\'
        if ($zip -and $targetPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            return (Test-ZipHas $zip ($targetPath.Substring($prefix.Length) -replace '\\', '/'))
        }
        return $false
    } catch { return $false }
}
function Backup-DoorstopIni([string]$path) {
    $base = $path + '.' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    for ($i = 0; ; $i++) {
        $candidate = $base + $(if ($i -eq 0) { '' } else { '-' + $i }) + '.bak'
        if ([IO.File]::Exists($candidate)) { continue }
        try { [IO.File]::Move($path, $candidate); return $candidate }
        catch { if ([IO.File]::Exists($candidate) -and [IO.File]::Exists($path)) { continue }; throw }
    }
}
function Test-ModZipContents([string]$zip, [string]$dll) {
    try {
        $za = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $entries = @($za.Entries | Where-Object { ($_.FullName -replace '\\', '/') -ieq 'BepInEx/plugins/PocketRoles.dll' })
            if ($entries.Count -ne 1) { return $false }
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $stream = $entries[0].Open()
                try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose() }
            } finally { $sha.Dispose() }
            return ((Get-FileHash -LiteralPath $dll -Algorithm SHA256 -ErrorAction Stop).Hash -eq $hash)
        } finally { $za.Dispose() }
    } catch { return $false }
}
# zip を $dest に上書き展開 ($skip で始まるエントリはスキップ。削除は一切しない)
function Expand-ZipOver([string]$zip, [string]$dest, [string[]]$skip, [string]$only = '', [string]$protectedPath = '') {
    Ensure-Dir $dest
    $destFull = [IO.Path]::GetFullPath($dest)
    if (-not $destFull.EndsWith('\')) { $destFull += '\' }
    $count = 0
    $za = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($e in $za.Entries) {
            $rel = $e.FullName -replace '/', '\'
            if ($rel.EndsWith('\') -or [string]::IsNullOrEmpty($e.Name)) { continue }
            if ($only -and $rel -ine $only) { continue }
            $full = [IO.Path]::GetFullPath((Join-Path $destFull $rel))
            if (-not $full.StartsWith($destFull, [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid zip entry path' }
            $relativePath = $full.Substring($destFull.Length)
            $isSkip = $false
            foreach ($s in $skip) { if ($s -and $relativePath.StartsWith($s, [StringComparison]::OrdinalIgnoreCase)) { $isSkip = $true; break } }
            if ($isSkip) { continue }
            if ($protectedPath -and $full -ieq $protectedPath) { throw 'ZIP contains the MOD extraction marker' }
            if ($full -ieq (Join-Path $destFull 'doorstop_config.ini')) {
                $iniState = Test-DoorstopIni $full $zip
                if ($iniState -eq $true) { Log (T 'in_ini_kept'); continue }
                if ($null -ne $iniState) {
                    $backup = Backup-DoorstopIni $full
                    Log (T 'in_ini_backup' (Split-Path -Leaf $backup))
                }
            }
            Ensure-Dir (Split-Path -Parent $full)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $full, $true)
            $count++
            if (($count % 40) -eq 0) { Pump }
        }
    } finally { $za.Dispose() }
    return $count
}

# ---------- GitHub release ----------
function Get-LatestRelease {
    $r = @{ ok = $false; error = ''; status = 0 }
    try {
        $o = (Get-Text $script:ApiLatest) | ConvertFrom-Json
        $r.tag = [string]$o.tag_name
        $r.version = Normalize-Version $r.tag
        $r.htmlUrl = [string]$o.html_url
        $asset = $null
        foreach ($a in @($o.assets)) { if ($a.name -match '^PocketRoles-[\w.\-]+\.zip$' -and $a.name -notmatch 'Setup') { $asset = $a; break } }
        if (-not $asset -or -not $r.version) { $r.error = 'asset'; return $r }
        $r.assetUrl = [string]$asset.browser_download_url
        $r.assetName = [string]$asset.name
        # identifies this exact build (a re-published zip with the same version number still gets installed)
        $r.assetKey = 'gh:' + [string]$asset.name + ':' + [string]$asset.size + ':' + [string]$asset.updated_at
        $r.ok = $true
    } catch [Net.WebException] {
        $resp = $_.Exception.Response
        if ($resp) { try { $r.status = [int]$resp.StatusCode } catch { } }
        $r.error = $_.Exception.Message
    } catch { $r.error = $_.Exception.Message }
    return $r
}

function Log-ReleaseError($rel) {
    if ($rel.error -eq 'asset') { Log (T 'up_asset_missing' $rel.tag); return }
    if ($rel.status -eq 404) { Log (T 'up_norelease'); return }
    if ($rel.status -eq 403 -or $rel.status -eq 429) { Log (T 'up_ratelimit'); return }
    Log (T 'up_api_fail' $rel.error)
}

# ランチャーと同じフォルダに PocketRoles-<ver>.zip があればそれを使う (オフライン配布用)
function Find-LocalModZip {
    $best = $null; $bestVer = $null
    foreach ($f in (Get-ChildItem $script:Here -Filter 'PocketRoles-*.zip' -File -ErrorAction SilentlyContinue)) {
        if ($f.Name -match 'Setup') { continue }
        $v = Normalize-Version $f.Name
        if ($v -and (-not $bestVer -or $v -gt $bestVer)) { $best = $f.FullName; $bestVer = $v }
    }
    return $best
}

# Only this launcher's version-reading folders are removed; never expose a user's path in the log.
function Remove-ZipVersionDirectory([string]$path) { [IO.Directory]::Delete($path, $true) }
function Clear-ZipVersionDirectory([string]$path) {
    try {
        if (-not [IO.Directory]::Exists($path)) { return }
        $dir = Get-Item -LiteralPath $path -Force -ErrorAction Stop
        if (($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return }
        $marker = Join-Path $path '.pocketroles-zip-version-owner'
        if (-not [IO.File]::Exists($marker)) { return }
        $file = Get-Item -LiteralPath $marker -Force -ErrorAction Stop
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or [IO.File]::ReadAllText($marker) -cne 'PocketRolesLauncher zip version temporary directory v1') { return }
        Remove-ZipVersionDirectory $path
    }
    catch { Log-Quiet 'local zip version: could not remove temporary folder in cache' }
}

# Serialize version reads so a later read can safely retry even a recently abandoned folder.
function Get-LocalModZipVersion([string]$zip) {
    $tempDir = Join-Path $script:Cache ('PocketRolesZipVersion-' + [Guid]::NewGuid().ToString('N'))
    $mutex = $null; $locked = $false; $owned = $false
    try {
        $mutex = New-Object Threading.Mutex($false, 'Local\PocketRolesLauncher.zipversion')
        try { $locked = $mutex.WaitOne([TimeSpan]::FromSeconds(10)) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { return $null }
        [void][IO.Directory]::CreateDirectory($script:Cache)
        foreach ($old in [IO.Directory]::GetDirectories($script:Cache, 'PocketRolesZipVersion-*')) {
            if ([IO.Path]::GetFileName($old) -match '^PocketRolesZipVersion-[0-9a-f]{32}$') { Clear-ZipVersionDirectory $old }
        }
        if ([IO.Directory]::Exists($tempDir)) { return $null }
        [void][IO.Directory]::CreateDirectory($tempDir)
        $owner = [IO.File]::Open((Join-Path $tempDir '.pocketroles-zip-version-owner'), [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $bytes = [Text.Encoding]::ASCII.GetBytes('PocketRolesLauncher zip version temporary directory v1'); $owner.Write($bytes, 0, $bytes.Length); $owned = $true } finally { $owner.Dispose() }
        $za = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $entries = @($za.Entries | Where-Object { ($_.FullName -replace '\\', '/') -ieq 'BepInEx/plugins/PocketRoles.dll' })
            if ($entries.Count -ne 1 -or $entries[0].Length -gt 100MB) { return $null }
            $dll = Join-Path $tempDir 'PocketRoles.dll'
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entries[0], $dll)
        } finally { $za.Dispose() }
        if (-not (Test-ModDll $dll)) { return $null }
        return (Normalize-Version (Get-DllVersionString $dll))
    } catch { return $null } finally {
        if ($locked) { if ($owned) { Clear-ZipVersionDirectory $tempDir }; $mutex.ReleaseMutex() }
        if ($mutex) { $mutex.Dispose() }
    }
}
# はじめに.txt の手順どおり PocketRoles-<ver>.zip を展開してある場合 (BepInEx\plugins\PocketRoles.dll がランチャーの隣にある)
function Find-LocalModDll {
    $dll = Join-Path $script:Here 'BepInEx\plugins\PocketRoles.dll'
    if (-not (Test-Path $dll)) { return $null }
    if ([IO.Path]::GetFullPath($dll) -eq [IO.Path]::GetFullPath($script:DllPath)) { return $null }   # launcher lives inside the modded copy
    return $dll
}

function Install-ModZip([string]$zip, [string]$expected = '') {
    if (-not (Test-ZipHas $zip 'BepInEx/plugins/PocketRoles.dll')) { Log (T 'in_zip_bad' $zip 'PocketRoles.dll'); return $false }
    Log (T 'in_extract' (Split-Path -Leaf $zip))
    $hasBep = Test-ZipHas $zip 'winhttp.dll'
    $marker = Get-ModExtractionMarkerPath
    try {
        Ensure-Dir $script:Modded
        [IO.File]::WriteAllText($marker, 'MOD extraction in progress', [Text.Encoding]::ASCII)
        if ($hasBep) { Clear-BepMarker }
        $n = Expand-ZipOver $zip $script:Modded @('BepInEx\config\', 'BepInEx\PocketRoles\lang\', 'BepInEx\pocketroles-bep-complete.txt') '' $marker
        if ($hasBep -and -not (Complete-BepExtraction 0)) { Log (T 'la_bep_repair'); return $false }
        if (-not (Test-ModZipContents $zip $script:DllPath)) { Log (Get-ModInvalidMessage); return $false }
        if (-not (Finish-ModInstall $expected)) { return $false }
        [IO.File]::Delete($marker)
        if (Test-ModExtractionPending) { throw 'MOD extraction marker could not be cleared' }
    } catch { Log (T 'err' $_.Exception.Message); return $false }
    Log (T 'in_mod_done' (Get-DllVersionString $script:DllPath))
    Log (T 'in_extract_done' $n)
    return $true
}

# 展開済みの旧版を使う場合も DLL だけを写す。編集用の lang は MOD が作成・補完する。
function Install-ModDir([string]$dll) {
    if (Test-ModExtractionPending) { Log (Get-ModRepairMessage); return $false }
    Log (T 'in_mod_localdir' $script:Here)
    try {
        Ensure-Dir (Join-Path $script:Modded 'BepInEx\plugins')
        Copy-Item $dll $script:DllPath -Force -ErrorAction Stop
    } catch { Log (T 'err' $_.Exception.Message); return $false }
    if (-not (Finish-ModInstall)) { return $false }
    Log (T 'in_mod_done' (Get-DllVersionString $script:DllPath))
    return $true
}

# common tail of a mod install: drop the old plugin, record the version
function Save-AegisFingerprint {
    # v0.5.4: the DLL this launcher just installed / built is the one Aegis expects (the tamper check compares against it)
    try {
        if (-not (Test-Path $script:DllPath)) { return }
        $dir = Join-Path $env:LOCALAPPDATA 'PocketRoles\Aegis'
        if (-not (Test-Path $dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        $sha = (Get-FileHash -LiteralPath $script:DllPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $ver = Get-DllVersionString $script:DllPath
        [IO.File]::WriteAllText((Join-Path $dir 'mod-fingerprint.txt'), ($sha + '|' + $ver))
    } catch { }
}

function Finish-ModInstall([string]$expected = '') {
    if (-not (Test-ModDll $script:DllPath $expected)) { Log (Get-ModInvalidMessage); return $false }
    $old = Join-Path $script:Modded 'BepInEx\plugins\HostRoles.dll'
    if (Test-Path $old) { Remove-FileQuiet $old; Log 'HostRoles.dll (old plugin) removed' }
    $v = Get-DllVersionString $script:DllPath
    Update-State @{ installedVersion = $v; modVersion = $v; installedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); gameVersion = (Get-GameVersion $script:Modded) }
    Write-InitialModConfig
    Save-AegisFingerprint
    return $true
}

# v0.5.5: a NEW host (no jp.pocketroles.mod.cfg yet) gets [General] Language = the launcher's language, so the in-game
# menus and texts start in the language they chose here (the mod's own default, auto, would follow the game's language).
# The mod adds every other setting at its first start. An existing config is never touched, and neither is a host with
# the pre-rename jp.hostroles.mod.cfg: the mod copies that file over only while jp.pocketroles.mod.cfg does not exist yet
# (Options.MigrateLegacyConfig), so writing one here would silently drop every HostRoles setting.
function Write-InitialModConfig {
    try {
        if (Test-Path -LiteralPath $script:CfgPath) { return }
        if (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $script:CfgPath) 'jp.hostroles.mod.cfg')) { return }
        $code = switch ($script:Lang) { 'zh-CN' { 'zh' } 'en' { 'en' } default { 'ja' } }
        Ensure-Dir (Split-Path -Parent $script:CfgPath)
        $text = "## Settings file was created by PocketRoles Launcher $($script:LauncherVersion); PocketRoles adds the other settings at its first start`r`n`r`n" +
                "[General]`r`n`r`n" +
                "## Default language for player-facing text: auto (follow the game's own language), ja, zh or en. Players can pick their own with /lang`r`n" +
                "# Setting type: String`r`n# Default value: auto`r`n# Acceptable values: auto, ja, zh, en`r`n" +
                "Language = $code`r`n"
        [IO.File]::WriteAllText($script:CfgPath, $text, (New-Object System.Text.UTF8Encoding $false))
        $i = [array]::IndexOf($script:LangCodes, $script:Lang)
        Log (T 'in_cfg_lang' $(if ($i -ge 0) { $script:LangNames[$i] } else { $code }))
    } catch { Log (T 'err' $_.Exception.Message) }
}

function Install-ModRelease($rel) {
    $script:ModDownloadFailed = $false
    $zip = Join-Path $script:Cache $rel.assetName
    if ((Test-Path $zip) -and (Test-ZipHas $zip 'BepInEx/plugins/PocketRoles.dll')) { Log (T 'in_cached' $zip) }
    else { try { Download-File $rel.assetUrl $zip 'PocketRoles' } catch { $script:ModDownloadFailed = $true; Log (T 'err' $_.Exception.Message); return $false } }
    return (Install-ModZip $zip ([string]$rel.version))
}

# ---------- game copy ----------
function Get-GameCopyMarkerPath { return (Join-Path (Split-Path -Parent $script:StateFile) 'pocketroles-game-copying.txt') }
function Test-GameCopyPending([string]$modVer, $state) {
    if (Test-Path -LiteralPath (Get-GameCopyMarkerPath)) { return $true }
    return [bool]($modVer -and $state -and $state.copiedGameVersion -and $state.copiedGameVersion -ne $modVer)
}

function Copy-GameFiles([string]$src, [string]$dst) {
    # 版のファイルだけ先に更新されても、照合が済むまで別の窓から起動させない。
    $marker = Get-GameCopyMarkerPath
    try {
        $lock = [IO.File]::Open($marker, 'OpenOrCreate', 'Write', 'None')
        try {
            if (-not (Invoke-GameCopyPasses $src $dst)) { return $false }
            Update-State @{ copiedGameVersion = (Get-GameVersion $dst) }
        } finally { $lock.Dispose() }
        [IO.File]::Delete($marker)
        return $true
    } catch {
        Log (T 'err' $_.Exception.Message)
        return $false
    }
}

function Invoke-GameCopyPasses([string]$src, [string]$dst) {
    Ensure-Dir $dst
    Log (T 'in_copying' $src $dst)
    # no /XO: a file left half-written by an interrupted copy has a NEWER timestamp than the source and would never be repaired
    $rcArgs = @(('"' + $src + '"'), ('"' + $dst + '"'), '/E', '/XD', 'BepInEx', 'dotnet', '/XF', 'winhttp.dll', 'doorstop_config.ini', 'steam_appid.txt', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:2', '/W:2')
    $p = Start-Process -FilePath 'robocopy.exe' -ArgumentList $rcArgs -WindowStyle Hidden -PassThru
    [void](Wait-Proc $p)
    if ($p.ExitCode -ge 8) { Log (T 'in_copy_fail' $p.ExitCode); return $false }
    # a killed robocopy also exits with a code < 8: verify with a list-only pass (bit 1 set = files still to copy) before recording completion
    $chk = Start-Process -FilePath 'robocopy.exe' -ArgumentList ($rcArgs + '/L') -WindowStyle Hidden -PassThru
    [void](Wait-Proc $chk)
    if ($chk.ExitCode -notin 0, 2, 4, 6) { Log (T 'in_copy_fail' ('incomplete ' + $chk.ExitCode)); return $false }
    Log (T 'in_copy_done' $p.ExitCode)
    return $true
}

function Clear-Interop {
    foreach ($d in @('BepInEx\interop', 'BepInEx\cache')) { Remove-Dir (Join-Path $script:Modded $d) }
}

function Get-InstallInfo {
    $i = @{}
    $i.exe = Test-Path (Join-Path $script:Modded 'Among Us.exe')
    $i.gameVer = if ($i.exe) { Get-GameVersion $script:Modded } else { $null }
    $core = Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'
    $i.bep = Test-Path $core
    $i.bepVer = if ($i.bep) { Get-ProductVer $core } else { $null }
    $i.bepOk = [bool]($i.bepVer -and ($i.bepVer -like ('*' + $script:BepVer + '*')))
    $i.dll = Test-Path $script:DllPath
    $i.dllVer = if ($i.dll) { Get-DllVersionString $script:DllPath } else { $null }
    $i.dllTime = if ($i.dll) { (Get-Item $script:DllPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm') } else { $null }
    $i.interop = Test-Path (Join-Path $script:Modded 'BepInEx\interop\Assembly-CSharp.dll')
    return $i
}

# PE inspection reads only the DOS and PE headers, and permits a running game to keep the file open.
function Get-PeArch([string]$path) {
    $fs = $null
    try {
        $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        if ($fs.Length -lt 64) { return 'invalid' }
        $b = New-Object byte[] 64
        if ($fs.Read($b, 0, 64) -ne 64 -or $b[0] -ne 0x4d -or $b[1] -ne 0x5a) { return 'invalid' }
        $offset = [BitConverter]::ToUInt32($b, 60)
        if ($offset -gt 4090 -or $offset -gt ($fs.Length - 6)) { return 'invalid' }
        [void]$fs.Seek($offset, [IO.SeekOrigin]::Begin)
        if ($fs.Read($b, 0, 6) -ne 6 -or $b[0] -ne 0x50 -or $b[1] -ne 0x45 -or $b[2] -ne 0 -or $b[3] -ne 0) { return 'invalid' }
        switch ([BitConverter]::ToUInt16($b, 4)) { 0x8664 { return '64' } 0x014c { return '32' } default { return 'unknown' } }
    } catch { return 'unknown' } finally { if ($fs) { $fs.Dispose() } }
}
function Get-BepDecision([string]$version, [bool]$hasDll, [string]$dllArch, [bool]$hasIni, [string]$exeArch) {
    if ($exeArch -eq '32') { return 'exe32' }
    if (-not $hasDll -or -not $hasIni -or $dllArch -eq 'invalid') { return 'repair' }
    if ($dllArch -eq 'unknown' -or $exeArch -eq 'unknown') { if ($version -like ('*' + $script:BepVer + '*')) { return 'skip' }; return 'repair' }
    if ($dllArch -eq '32' -and $exeArch -eq '64') { return 'repair' }
    if ($version -notlike ('*' + $script:BepVer + '*')) { return 'repair' }
    return 'skip'
}
function Get-LaunchBepDecision([bool]$hasDll, [string]$dllArch, [bool]$hasIni, [string]$exeArch) {
    if ($exeArch -eq '32') { return 'exe32' }
    if (-not $hasDll -or -not $hasIni -or $dllArch -eq 'invalid' -or ($dllArch -eq '32' -and $exeArch -eq '64')) { return 'repair' }
    return 'skip'
}
function Get-BepStatusKey([bool]$hasDll, [string]$dllArch, [bool]$hasIni, [string]$exeArch, [string]$version, [bool]$doorstopMatch) {
    if ($exeArch -eq '32') { return 'al_exe32' }
    if (-not $hasDll) { return 'la_missing_winhttp' }
    if ($dllArch -eq '32' -and $exeArch -eq '64') { return 'al_arch' }
    if ((Get-LaunchBepDecision $hasDll $dllArch $hasIni $exeArch) -ne 'skip') { return 'la_bep_repair' }
    if ($version -notlike ('*' + $script:BepVer + '*') -or -not $doorstopMatch) { return 'la_doorstop_diff' }
    return ''
}
function Get-StatusAlertKey([string]$bepKey, [bool]$needsModUpdate, [string]$installWarning, [bool]$needsUpdate, [bool]$versionsKnown) {
    if ($bepKey -and $bepKey -ne 'la_doorstop_diff') { return $bepKey }
    if ($needsModUpdate) { return 'rq_alert' }
    if ($bepKey) { return $bepKey }
    if ($installWarning) { return $installWarning }
    if ($needsUpdate) { return 'al_gameupdated' }
    if (-not $versionsKnown) { return 'al_gameunknown' }
    return 'al_ok'
}
function Test-BepExtractionComplete([bool]$marker, [int]$failures, [string]$decision) {
    return ($marker -and $failures -eq 0 -and $decision -eq 'skip')
}
function Get-BepMarkerPath { return (Join-Path $script:Modded 'BepInEx\pocketroles-bep-complete.txt') }
function Test-BepMarker {
    try { return ([IO.File]::ReadAllText((Get-BepMarkerPath), [Text.Encoding]::ASCII) -ceq $script:BepVer) } catch { return $false }
}
function Clear-BepMarker {
    $marker = Get-BepMarkerPath
    if ([IO.File]::Exists($marker)) { [IO.File]::Delete($marker) }
    if ([IO.File]::Exists($marker)) { throw 'BepInEx completion marker could not be cleared' }
}
function Get-BepFilesDecision {
    $dll = Join-Path $script:Modded 'winhttp.dll'
    $core = Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'
    return (Get-BepDecision (Get-ProductVer $core) ([IO.File]::Exists($dll)) (Get-PeArch $dll) ([bool](Test-DoorstopIni (Join-Path $script:Modded 'doorstop_config.ini'))) (Get-PeArch (Join-Path $script:Modded 'Among Us.exe')))
}
function Complete-BepExtraction([int]$failures) {
    if ((Get-PeArch (Join-Path $script:Modded 'winhttp.dll')) -ne '64') { return $false }
    if (-not (Test-BepExtractionComplete $true $failures (Get-BepFilesDecision))) { return $false }
    [IO.File]::WriteAllText((Get-BepMarkerPath), $script:BepVer, [Text.Encoding]::ASCII)
    return $true
}
function Get-CopyBepDecision {
    $decision = Get-BepFilesDecision
    if ($decision -eq 'exe32') { return $decision }
    if (-not (Test-BepExtractionComplete (Test-BepMarker) 0 $decision)) { return 'repair' }
    return 'skip'
}
function Get-InstallWarning([string]$source) {
    switch ($source) { 'existing' { return 'warn_latest' } 'directory' { return 'warn_dir' } default { return '' } }
}
function Set-InstallWarning([string]$key) { $script:InstallWarning = $key; Update-State @{ installWarning = $key } }
function Test-InstallSuccess([int]$failed) { return ($failed -eq 0) }

# ---------- install (friend mode; idempotent / resumable) ----------
function Step-CopyGame {
    if (-not $script:Steam -or -not (Test-Path (Join-Path $script:Steam 'Among Us.exe'))) {
        $script:Steam = Find-SteamAmongUs
        if (-not $script:Steam) { Log (T 'in_steam_notfound'); $script:Steam = Pick-SteamFolder }
        if (-not $script:Steam) { Log (T 'in_steam_notfound'); return $false }
        Update-State @{ steamDir = $script:Steam }
    }
    Log (T 'in_steam_found' $script:Steam)
    $sv = Get-GameVersion $script:Steam
    $mv = Get-GameVersion $script:Modded
    # globalgamemanagers is written early in the copy, so also require the completion marker recorded by Copy-GameFiles (interrupted copy = re-run; robocopy only copies what differs)
    $st = Load-State
    if ((Test-Path (Join-Path $script:Modded 'Among Us.exe')) -and $sv -and $mv -and ($sv -eq $mv) -and $st -and ($st.copiedGameVersion -eq $mv) -and -not (Test-GameCopyPending $mv $st)) { Log (T 'in_copy_skip' $mv); return $true }
    if (-not (Copy-GameFiles $script:Steam $script:Modded)) { return $false }
    if (-not (Test-Path (Join-Path $script:Modded 'Among Us.exe'))) { Log (T 'in_copy_fail' 'no exe'); return $false }
    return $true
}

function Step-BepInEx {
    $core = Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'
    try { $decision = Get-CopyBepDecision } catch { Log (T 'err' $_.Exception.Message); return $false }
    if ($decision -eq 'exe32') { Log (T 'al_exe32'); return $false }
    if ($decision -eq 'skip') { Log (T 'in_bep_skip' $script:BepVer); return $true }
    if (Test-Path $core) { Log (T 'in_bep_other' (Get-ProductVer $core) $script:BepVer) }
    $zip = Join-Path $script:Cache $script:BepZipName
    $want = 'BepInEx/core/BepInEx.Core.dll'
    if ((Test-FileFingerprint $zip $script:BepZipBytes $script:BepZipSha256) -and (Test-ZipHas $zip $want)) { Log (T 'in_cached' $zip) }
    else {
        Remove-FileQuiet $zip
        $got = $false
        $urls = @($script:BepUrls)
        try {
            $html = Get-Text $script:BepIndex
            foreach ($m in [regex]::Matches($html, 'href="([^"]*' + $script:BepPattern + ')"')) {
                $u = $m.Groups[1].Value
                if ((Test-BepIndexUrl $u) -and $urls -notcontains $u) { $urls += $u }
            }
        } catch { }
        foreach ($u in $urls) {
            try {
                Download-File $u $zip 'BepInEx'
                if ((Test-FileFingerprint $zip $script:BepZipBytes $script:BepZipSha256) -and (Test-ZipHas $zip $want)) { $got = $true; break }
                Log (T 'in_zip_bad' $u 'BepInEx.Core.dll')
            } catch { Log (T 'err' $_.Exception.Message) }
            Remove-FileQuiet $zip
        }
        if (-not $got) { Log (T 'in_bep_fail'); return $false }
    }
    Log (T 'in_extract' (Split-Path -Leaf $zip))
    Clear-BepMarker
    $script:BepExtractionFailed = $true
    $failures = 0; $n = 0
    try {
        $n = Expand-ZipOver $zip $script:Modded @('winhttp.dll', 'BepInEx\pocketroles-bep-complete.txt')
        $n += Expand-ZipOver $zip $script:Modded @() 'winhttp.dll'
    } catch { $failures++; Log (T 'err' $_.Exception.Message) }
    if ($script:IniReadFailed) { return $false }
    try { $complete = Complete-BepExtraction $failures } catch { Log (T 'err' $_.Exception.Message); return $false }
    if (-not $complete) { Log (T 'la_bep_repair'); return $false }
    $script:BepExtractionFailed = $false
    Log (T 'in_extract_done' $n)
    Update-State @{ bepinex = (Get-ProductVer $core) }
    return $true
}

# The installed build is current when its version is newer than the source, or equal AND it came from that very
# source (launcher-state.json modSource). A zip re-published under the same version number is therefore installed.
function Test-ModSourceEqual([string]$old, [string]$new) {
    if (-not $old -or -not $new) { return $false }
    if ($old -eq $new) { return $true }
    if (($old -match '^gh:[^:]+:tag:') -or ($new -match '^gh:[^:]+:tag:')) {
        $a = $old -split ':'; $b = $new -split ':'
        return ($a.Length -ge 3 -and $b.Length -ge 3 -and $a[0] -eq 'gh' -and $b[0] -eq 'gh' -and $a[1] -eq $b[1])
    }
    return $false
}
function Test-ModCurrent([System.Version]$installed, [System.Version]$available, [string]$sourceKey) {
    if (-not $installed -or -not $available) { return $false }
    if ($installed -gt $available) { return $true }
    if ($installed -lt $available) { return $false }
    $st = Load-State
    return [bool]($st -and (Test-ModSourceEqual $st.modSource $sourceKey))
}

function Get-FileSourceKey([string]$prefix, [string]$path) {
    try { $fi = Get-Item -LiteralPath $path; return $prefix + ':' + $fi.Name + ':' + [string]$fi.Length + ':' + $fi.LastWriteTimeUtc.ToString('yyyyMMddHHmmss') } catch { return $prefix + ':' + $path }
}

function Step-Mod {
    $installed = if (Test-InstalledModDll) { Normalize-Version (Get-DllVersionString $script:DllPath) } else { $null }
    $rel = Get-LatestRelease
    if (-not $rel.ok -and ($rel.status -eq 403 -or $rel.status -eq 429)) { Log-ReleaseError $rel; $rel = Get-LatestReleaseByRedirect }
    if ($rel.ok) {
        Set-InstallWarning ''
        if ((Get-CopyBepDecision) -eq 'skip' -and (Test-ModCurrent $installed $rel.version $rel.assetKey)) { Log (T 'in_mod_skip' $installed); return $true }
        $ok = Install-ModRelease $rel
        if ($ok) { Update-State @{ modSource = $rel.assetKey }; return $true }
        if (-not $script:ModDownloadFailed) { return $false }
        Log (T 'in_mod_fail')
    } else { Log-ReleaseError $rel }
    $local = Find-LocalModZip
    if ($local) {
        $lv = Get-LocalModZipVersion $local
        if (-not $lv) { Log (T 'in_local_unknown' $local); return $false }
        $key = Get-FileSourceKey 'zip' $local
        if (Test-ModCurrent $installed $lv $key) { Log (T 'in_mod_skip' $installed); return $true }
        if ($rel.ok -and $lv -lt $rel.version -and -not (Ask-YesNo (T 'in_local_old' $lv $rel.version))) { return $false }
        Log (T 'in_mod_local' $local)
        $ok = Install-ModZip $local ([string]$lv)
        if ($ok) { Update-State @{ modSource = $key } }
        return $ok
    }
    $localDll = Find-LocalModDll
    if ($localDll) {
        $lv = Normalize-Version (Get-DllVersionString $localDll)
        $key = Get-FileSourceKey 'dll' $localDll
        if (Test-ModCurrent $installed $lv $key) { Set-InstallWarning (Get-InstallWarning 'directory'); Log (T 'in_mod_skip' $installed); return $true }
        $ok = Install-ModDir $localDll
        if ($ok) { Set-InstallWarning (Get-InstallWarning 'directory') }
        if ($ok) { Update-State @{ modSource = $key } }
        return $ok
    }
    if ($installed) { Set-InstallWarning (Get-InstallWarning 'existing'); Log (T 'in_mod_skip' $installed); return $true }
    if ($rel.status -eq 404) { Log (T 'in_mod_norelease') } else { Log (T 'in_mod_fail') }
    return $false
}

function New-LauncherShortcut {
    $lnk = Join-Path $script:Desktop 'PocketRoles Launcher.lnk'
    $cmd = Join-Path $script:Here 'PocketRoles Launcher.cmd'
    if (-not (Test-Path $cmd)) { Log (T 'op_notfound' 'PocketRoles Launcher.cmd' $cmd); return $false }
    Ensure-Dir $script:Desktop
    $ws = New-Object -ComObject WScript.Shell
    $s = $ws.CreateShortcut($lnk)
    $s.TargetPath = $cmd
    $s.WorkingDirectory = $script:Here
    $s.Description = 'PocketRoles Launcher'
    if (Test-Path $script:IconPath) { $s.IconLocation = $script:IconPath + ',0' }
    $s.Save()
    Log (T 'in_shortcut' $lnk)
    return $true
}

function Step-Finish {
    Ensure-Dir $script:Modded
    $appid = Join-Path $script:Modded 'steam_appid.txt'
    if (-not (Test-Path $appid)) { [IO.File]::WriteAllText($appid, $script:SteamAppId, [Text.Encoding]::ASCII) }
    $ok = New-LauncherShortcut
    Log (T 'in_keep_folder' $script:Here)
    return $ok
}

# An interrupted MOD extraction can be repaired offline from a local release ZIP in either mode.
function Repair-PendingMod {
    if (Game-Running) { Log (T 'game_running'); return $false }
    $local = Find-LocalModZip
    if (-not $local) { Log (Get-ModRepairMessage); return $false }
    $version = Get-LocalModZipVersion $local
    if (-not $version) { Log (T 'in_local_unknown' $local); return $false }
    $name = [IO.Path]::GetFileName($local)
    $nameMatch = [regex]::Match($name, '\d+(\.\d+){1,3}')
    $nameParts = if ($nameMatch.Success) { @($nameMatch.Value -split '\.') } else { @() }
    $nameVersion = if ($nameParts.Count -eq 4 -and $nameParts[3] -notmatch '^0+$') { $null } else { Normalize-Version $name }
    if (-not $nameVersion -or $nameVersion -ne $version) { Log (T 'in_local_mismatch' (Split-Path -Leaf $local)); return $false }
    $installed = if (Test-ModDll $script:DllPath) { Normalize-Version (Get-DllVersionString $script:DllPath) } else { $null }
    $state = Load-State
    $saved = if ($state -and $state.modVersion) { Normalize-Version ([string]$state.modVersion) } else { $null }
    $newest = if ($installed -and $saved) { if ($installed -gt $saved) { $installed } else { $saved } } elseif ($installed) { $installed } else { $saved }
    if ($newest -and $version -lt $newest -and -not (Ask-YesNo (T 'in_repair_old' $version $newest))) { return $false }
    Log (T 'in_mod_local' $local)
    $ok = Install-ModZip $local ([string]$version)
    if ($ok) { Update-State @{ modSource = (Get-FileSourceKey 'zip' $local) } }
    return $ok
}

function Invoke-RepairButton([bool]$dev) {
    if (Test-ModExtractionPending) { return (Repair-PendingMod) }
    if ($dev) { return (Invoke-CheckUpdate) }
    return (Invoke-Install)
}

function Invoke-Install {
    if (Game-Running) { $msg = T 'game_running'; Log $msg; if (-not $script:Headless) { Show-Info $msg }; return $false }
    Log (T 'in_start')
    $failed = 0
    $script:BepExtractionFailed = $false
    $script:IniReadFailed = $false
    $steps = @(
        @{ msg = (T 'in_step1'); fn = { Step-CopyGame } },
        @{ msg = (T 'in_step2' $script:BepVer); fn = { Step-BepInEx } },
        @{ msg = (T 'in_step3'); fn = { Step-Mod } },
        @{ msg = (T 'in_step4'); fn = { Step-Finish } }
    )
    foreach ($st in $steps) {
        Log $st.msg
        $ok = $false
        try { $ok = [bool](& $st.fn) } catch { Log (T 'err' $_.Exception.Message) }
        if (-not $ok) { $failed++; Log (T 'hint_continue') }
        if ($script:BepExtractionFailed -or $script:IniReadFailed) { break }
        try { $decision = Get-CopyBepDecision } catch { Log (T 'err' $_.Exception.Message); $failed++; break }
        if ($decision -eq 'exe32') { $failed++; break }
    }
    if ($script:IniReadFailed) { Log (T 'in_partial' $failed); return $false }
    Log (T 'in_step5')
    $info = Get-InstallInfo
    Update-State @{ installedVersion = $info.dllVer; gameVersion = $info.gameVer; bepinex = $info.bepVer; lastCheck = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); launcher = $script:LauncherVersion; lang = $script:Lang }
    try { $decision = Get-CopyBepDecision } catch { Log (T 'err' $_.Exception.Message); return $false }
    if ($decision -ne 'skip' -and $decision -ne 'exe32') {
        $failed++
        if (-not [IO.File]::Exists((Join-Path $script:Modded 'winhttp.dll'))) { Log (T 'la_missing_winhttp') }
        elseif ((Get-PeArch (Join-Path $script:Modded 'winhttp.dll')) -eq '32') { Log (T 'al_arch') }
        else { Log (T 'la_bep_repair') }
    }
    if (-not (Test-InstalledModDll)) { $failed++; Log (Get-ModInvalidMessage) }
    if (Test-InstallSuccess $failed) { Log (T 'in_done'); Log (T 'in_firstrun'); Log (T 'in_howto' $script:Modded (T 'btn_vanilla_friend')) } else { Log (T 'in_partial' $failed) }
    Refresh-Status
    return (Test-InstallSuccess $failed)
}

# ---------- update check (both modes) ----------
function Invoke-CheckUpdate {
    Log (T 'up_checking')
    $rel = Get-LatestRelease
    if (-not $rel.ok -and ($rel.status -eq 403 -or $rel.status -eq 429)) { Log-ReleaseError $rel; $rel = Get-LatestReleaseByRedirect }
    if ($rel.ok) { Set-InstallWarning '' }
    Update-State @{ lastCheck = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
    if (-not $rel.ok) { Log-ReleaseError $rel; return $false }
    $instText = if (Test-ModExtractionPending) { T 'v_mod_repair' } else { Get-DllVersionString $script:DllPath }
    $inst = if (Test-InstalledModDll) { Normalize-Version $instText } else { $null }
    if (-not $instText) { $instText = (T 'v_none') }
    Log (T 'up_latest' $rel.version $instText)
    if (Test-ModCurrent $inst $rel.version $rel.assetKey) { Log (T 'up_uptodate' $instText); return $true }
    $q = if ($script:DevMode) { T 'up_available_dev' $rel.version $instText } else { T 'up_available' $rel.version $instText }
    if (-not (Ask-YesNo $q)) { Log (T 'up_skipped'); return $false }
    if (Game-Running) { Log (T 'game_running'); return $false }
    $ok = Install-ModRelease $rel
    if ($ok) { Update-State @{ modSource = $rel.assetKey }; Log (T 'up_done' (Get-DllVersionString $script:DllPath)) }
    Refresh-Status
    return $ok
}

# Steam 版が更新されたとき (友達モード): コピー + interop 削除
function Sync-GameCopy {
    if (Game-Running) { Log (T 'game_running'); return $false }
    if (-not $script:Steam) { $script:Steam = Find-SteamAmongUs }
    if (-not $script:Steam) { Log (T 'in_steam_notfound'); return $false }
    Log (T 'sync_start')
    if (-not (Copy-GameFiles $script:Steam $script:Modded)) { return $false }
    Clear-Interop
    Update-State @{ gameVersion = (Get-GameVersion $script:Modded) }
    Log (T 'sync_done')
    Refresh-Status
    return $true
}

# ---------- game log archive (v0.5.5, both modes) ----------
# BepInEx rewrites BepInEx\LogOutput.log at every game start. Each session is kept as
# BepInEx\PocketRoles\logs\LogOutput-<yyyy-MM-dd_HHmmss>.log (named by the log's LastWriteTime); copies older than 7 days
# are moved into day zips in the same folder: logs-<yyyyMMdd>.zip, then logs-<yyyyMMdd>-2.zip, -3 ... for later batches
# of the same day (v0.5.5 review: an existing zip is never rewritten). v0.5.5 privacy (the logs hold players' names): a
# log, a day zip or a Desktop report zip is deleted automatically 30 days later (Remove-ExpiredLocalData; zips are per
# day so none is ever rewritten for it; the month zips of earlier v0.5.5 builds go 30 days after their month). Errors go
# to launcher.log only. Two launcher windows never do this at the same time (Enter-LogLock; the mod takes the same lock
# when it deletes old logs at game start).

$script:LogZipBudget  = 256MB   # loose logs zipped per launcher start (UI thread); the rest waits for the next start
$script:LogZipMaxFile = 512MB   # a larger log stays loose: zipping it would freeze the window too long
$script:LogMutex      = $null

# launcher.log only (not the log box): details of the background log housekeeping
function Log-Quiet([string]$msg) {
    try { [IO.File]::AppendAllText($script:LauncherLog, '[' + (Get-Date).ToString('HH:mm:ss') + '] ' + $msg + "`r`n", [Text.Encoding]::UTF8) } catch { }
}

function Get-LogArchiveName([datetime]$t) {
    return 'LogOutput-' + $t.ToString('yyyy-MM-dd_HHmmss', [Globalization.CultureInfo]::InvariantCulture) + '.log'
}

# timestamp of an archived log from its name; $null for any other file
function Get-LogArchiveTime([string]$name) {
    $m = [regex]::Match($name, '^LogOutput-(\d{4}-\d{2}-\d{2}_\d{6})\.log$', 'IgnoreCase')
    if (-not $m.Success) { return $null }
    $t = [datetime]::MinValue
    if ([datetime]::TryParseExact($m.Groups[1].Value, 'yyyy-MM-dd_HHmmss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$t)) { return $t }
    return $null
}

# Among Us started from the modded copy (a process whose path cannot be read counts as ours)
function Test-ModdedGameRunning {
    $exe = Join-Path $script:Modded 'Among Us.exe'
    try { $exe = [IO.Path]::GetFullPath($exe) } catch { }
    foreach ($p in @(Get-Process -Name 'Among Us' -ErrorAction SilentlyContinue)) {
        $path = $null
        try { $path = $p.Path } catch { }
        if (-not $path -or [string]::Equals($path, $exe, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# v0.5.5 review: the log housekeeping of two launcher windows never overlaps (one named mutex per Windows session, owned by
# the UI thread). Waits up to $waitMs with the window pumped. $false = not acquired (the caller skips its work).
function Enter-LogLock([int]$waitMs) {
    try {
        if (-not $script:LogMutex) { $script:LogMutex = New-Object Threading.Mutex($false, 'Local\PocketRolesLauncher.logs') }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            try { if ($script:LogMutex.WaitOne(0)) { return $true } }
            catch { if ($_.Exception.GetBaseException() -is [Threading.AbandonedMutexException]) { return $true }; throw }   # its owner died: ours now
            if ($sw.ElapsedMilliseconds -ge $waitMs) { return $false }
            Pump
            Start-Sleep -Milliseconds 100
        }
    } catch { Log-Quiet ('log lock: ' + $_.Exception.GetBaseException().Message) }
    return $false
}
function Exit-LogLock { try { $script:LogMutex.ReleaseMutex() } catch { } }

# the entry is in one of the zips of its day (logs-<yyyyMMdd>.zip, logs-<yyyyMMdd>-2.zip ...) or, from earlier v0.5.5
# builds, of its month (logs-<yyyy-MM>.zip ...)
function Test-LogInZips([datetime]$t, [string]$name) {
    try {
        if (-not [IO.Directory]::Exists($script:LogArchiveDir)) { return $false }
        $ci = [Globalization.CultureInfo]::InvariantCulture
        foreach ($stem in @($t.ToString('yyyyMMdd', $ci), $t.ToString('yyyy-MM', $ci))) {
            foreach ($z in [IO.Directory]::GetFiles($script:LogArchiveDir, 'logs-' + $stem + '*.zip')) {
                if (Test-ZipHas $z $name) { return $true }
            }
        }
    } catch { }
    return $false
}

# v0.5.5 privacy: a file of the log archive that is due (names and times are local): LogOutput-<time>.log older than 30
# days, a day zip whose day ended 30 days ago, a month zip (earlier v0.5.5 builds) whose month ended 30 days ago, a .part
# copy older than a day. The same rules as the mod's AegisPrivacyCore.LogArchiveExpired.
function Test-LogArchiveExpired([string]$name, [datetime]$lastWrite, [datetime]$now) {
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $t = [datetime]::MinValue
    $lt = Get-LogArchiveTime $name
    if ($null -ne $lt) { return (($now - $lt).TotalDays -ge 30) }
    if ($name -like '*.part') { return (($now - $lastWrite).TotalDays -ge 1) }
    $m = [regex]::Match($name, '^logs-(\d{8})(-\d+)?\.zip$', 'IgnoreCase')
    # year 9999 (a hand-made name): the end of that day / month is past [datetime]::MaxValue, never due
    if ($m.Success -and [datetime]::TryParseExact($m.Groups[1].Value, 'yyyyMMdd', $ci, [Globalization.DateTimeStyles]::None, [ref]$t)) { return ($t.Year -lt 9999 -and ($now - $t.AddDays(1)).TotalDays -ge 30) }
    $m = [regex]::Match($name, '^logs-(\d{4}-\d{2})(-\d+)?\.zip$', 'IgnoreCase')
    if ($m.Success -and [datetime]::TryParseExact($m.Groups[1].Value, 'yyyy-MM', $ci, [Globalization.DateTimeStyles]::None, [ref]$t)) { return ($t.Year -lt 9999 -and ($now - $t.AddMonths(1)).TotalDays -ge 30) }
    return $false
}

# v0.5.5 privacy (2026-09-22 "こっちで一括管理してあげたい。余計な負担はかけたくない"): the launcher's own files that hold players'
# names are deleted 30 days later, with nothing for the host to do: BepInEx\LogOutput.log (when the game is not running;
# before Save-GameLog, so an old one is not archived first), logs moved aside (BepInEx\LogOutput-<time>.log), the log
# archive (Test-LogArchiveExpired), the Desktop report zips PocketRoles-report-<yyyyMMdd-HHmm>.zip and (v0.5.5) one-player
# evidence zips PocketRoles-evidence-<yyyyMMdd-HHmm>.zip (by the time in the name; other files never) and the report work
# folders in the cache (a day). v0.5.5 owner decision 2026-09-23 「A」: evidence records live 90 days, logs still 30: right
# before a log goes, the two lines of it that back each evidence record still kept are saved next to that record
# (Save-EvidenceBackingFrom; nothing else of the log). Under the log lock. Never throws.
#   the stamp in a zip's name: the report zip goes to the minute, the one-player zip to the second (v0.5.5 review)
$script:ZipStampFormats = [string[]]@('yyyyMMdd-HHmm', 'yyyyMMdd-HHmmss')

function Remove-ExpiredLocalData {
    $locked = $false
    $n = 0
    $job = $null
    try {
        $locked = Enter-LogLock 15000
        if (-not $locked) { Log-Quiet 'expiry: skipped (another launcher window is busy with the logs)'; return }
        $now = Get-Date
        $ci = [Globalization.CultureInfo]::InvariantCulture
        $job = New-BackingJob
        $src = New-Object IO.FileInfo($script:LogPath)
        if ($src.Exists -and ($now - $src.LastWriteTime).TotalDays -ge 30 -and -not (Test-ModdedGameRunning)) {
            Save-EvidenceBackingFrom $job $src.FullName
            try { [IO.File]::Delete($src.FullName); $n++ } catch { Log-Quiet ('expiry: ' + $src.Name + ': ' + $_.Exception.GetBaseException().Message) }
        }
        $bep = $src.DirectoryName
        if ($bep -and [IO.Directory]::Exists($bep)) {
            foreach ($f in [IO.Directory]::GetFiles($bep, 'LogOutput-*.log')) {
                $lt = Get-LogArchiveTime ([IO.Path]::GetFileName($f))
                if ($null -ne $lt -and ($now - $lt).TotalDays -ge 30) {
                    Save-EvidenceBackingFrom $job $f
                    try { [IO.File]::Delete($f); $n++ } catch { Log-Quiet ('expiry: ' + $f + ': ' + $_.Exception.GetBaseException().Message) }
                }
            }
        }
        if ([IO.Directory]::Exists($script:LogArchiveDir)) {
            foreach ($fi in (New-Object IO.DirectoryInfo($script:LogArchiveDir)).GetFiles()) {
                # per file: one odd name (a hand-made logs-99991231.zip) must not stop the rest of the expiry
                try {
                    if (Test-LogArchiveExpired $fi.Name $fi.LastWriteTime $now) {
                        if ($fi.Name -notlike '*.part' -and $fi.Name -notlike '*.tmp') { Save-EvidenceBackingFrom $job $fi.FullName }
                        $fi.Delete(); $n++
                    }
                } catch { Log-Quiet ('expiry: ' + $fi.Name + ': ' + $_.Exception.GetBaseException().Message) }
            }
        }
        if ([IO.Directory]::Exists($script:Desktop)) {
            foreach ($f in @([IO.Directory]::GetFiles($script:Desktop, 'PocketRoles-report-*.zip')) + @([IO.Directory]::GetFiles($script:Desktop, 'PocketRoles-evidence-*.zip'))) {
                # v0.5.5: PocketRoles-evidence-<yyyyMMdd-HHmmss>[-2].zip (one player) and PocketRoles-report-<yyyyMMdd-HHmm>.zip
                $m = [regex]::Match([IO.Path]::GetFileName($f), '^PocketRoles-(?:report|evidence)-(\d{8}-\d{4}(?:\d{2})?)(?:-\d{1,2})?\.zip$')
                $t = [datetime]::MinValue
                if ($m.Success -and [datetime]::TryParseExact($m.Groups[1].Value, $script:ZipStampFormats, $ci, [Globalization.DateTimeStyles]::None, [ref]$t) -and ($now - $t).TotalDays -ge 30) {
                    try { [IO.File]::Delete($f); $n++ } catch { Log-Quiet ('expiry: ' + $f + ': ' + $_.Exception.GetBaseException().Message) }
                }
            }
        }
        if ([IO.Directory]::Exists($script:Cache)) {
            foreach ($d in [IO.Directory]::GetDirectories($script:Cache, '*-*')) {
                $m = [regex]::Match([IO.Path]::GetFileName($d), '^(?:report|evidence)-(\d{8}-\d{4}(?:\d{2})?)$')
                $t = [datetime]::MinValue
                if ($m.Success -and [datetime]::TryParseExact($m.Groups[1].Value, $script:ZipStampFormats, $ci, [Globalization.DateTimeStyles]::None, [ref]$t) -and ($now - $t).TotalDays -ge 1) {
                    try { [IO.Directory]::Delete($d, $true) } catch { Log-Quiet ('expiry: ' + $d + ': ' + $_.Exception.GetBaseException().Message) }
                }
            }
        }
        if ($n -gt 0) { Log (T 'lg_expired' $n) }
        if ($job -and $job.saved -gt 0) { Log (T 'ex_backing' $job.saved) }
    } catch { Log-Quiet ('expiry: ' + $_.Exception.Message) }
    finally { if ($locked) { Exit-LogLock } }
}

# Copies LogOutput.log into the logs folder (at launcher start and right before the game starts). Never throws.
# $true when the log is safe: nothing to keep, already archived (loose or in a day zip) or copied now.
function Save-GameLog {
    $tmp = $null
    $locked = $false
    try {
        $src = New-Object IO.FileInfo($script:LogPath)
        if (-not $src.Exists -or $src.Length -le 0) { return $true }
        if (Test-ModdedGameRunning) { Log-Quiet 'log archive: skipped (Among Us is running)'; return $false }
        $locked = Enter-LogLock 15000
        if (-not $locked) { Log-Quiet 'log archive: skipped (another launcher window is busy with the logs)'; return $false }
        $t = $src.LastWriteTime
        $name = Get-LogArchiveName $t
        $dest = Join-Path $script:LogArchiveDir $name
        if ([IO.File]::Exists($dest)) { return $true }
        # already moved into a day zip (the launcher was opened again 7+ days later without playing)
        if (Test-LogInZips $t $name) { return $true }
        [void][IO.Directory]::CreateDirectory($script:LogArchiveDir)
        # FileShare.Read: fails while the game (BepInEx) still has the log open for writing
        $in = $null
        try { $in = [IO.File]::Open($src.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read) }
        catch { Log-Quiet ('log archive: skipped (LogOutput.log is locked: ' + $_.Exception.GetBaseException().Message + ')'); return $false }
        $tmp = $dest + '.' + $PID + '.part'   # this process's own copy (another window never touches it)
        $out = $null
        try {
            $out = [IO.File]::Open($tmp, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
            $in.CopyTo($out)
        } finally {
            if ($out) { $out.Dispose() }
            $in.Dispose()
        }
        [IO.File]::SetLastWriteTime($tmp, $t)
        [IO.File]::Move($tmp, $dest)
        $tmp = $null
        Log (T 'lg_saved' $name)
        return $true
    } catch {
        Log-Quiet ('log archive: ' + $_.Exception.Message)
        if ($tmp) { Remove-FileQuiet $tmp }
        return $false
    } finally {
        if ($locked) { Exit-LogLock }
    }
}

# Invoke-Update: a LogOutput.log that Save-GameLog could not archive is moved aside (never deleted) before the interop run:
# into the logs folder under its archive name, else renamed next to itself. Never throws.
function Move-GameLogAside {
    try {
        $src = New-Object IO.FileInfo($script:LogPath)
        if (-not $src.Exists) { return }
        $name = Get-LogArchiveName $src.LastWriteTime
        foreach ($dir in @($script:LogArchiveDir, $src.DirectoryName)) {
            try {
                [void][IO.Directory]::CreateDirectory($dir)
                $dest = Join-Path $dir $name
                if ([IO.File]::Exists($dest)) { continue }
                [IO.File]::Move($src.FullName, $dest)
                Log-Quiet ('log archive: LogOutput.log moved aside to ' + $dest)
                return
            } catch { Log-Quiet ('log archive: LogOutput.log not moved to ' + $dir + ': ' + $_.Exception.GetBaseException().Message) }
        }
        Log-Quiet 'log archive: LogOutput.log left in place (the game start overwrites it)'
    } catch { Log-Quiet ('log archive: ' + $_.Exception.Message) }
}

# Moves loose logs of one day into a NEW zip (v0.5.5 review: rewriting an existing zip in Update mode held the whole
# archive in memory, and a failed File.Replace could leave no zip at all). The zip is streamed to this process's own temp
# file (ZipArchiveMode.Create), re-read, then renamed to the first free name of logs-<yyyyMMdd>.zip, logs-<yyyyMMdd>-2.zip ...
# (File.Move never overwrites). An existing zip is never opened for writing; a loose file is removed only after that
# rename, and only when its entry length matched. Returns the number of logs moved.
function Add-LogsToDayZip([string]$day, $files) {
    $tmp = Join-Path $script:LogArchiveDir ('logs-' + $day + '.' + $PID + '.tmp')
    try {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }   # a dead process with the same id: never the only copy of a log
        $added = @()
        $za = [IO.Compression.ZipFile]::Open($tmp, [IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($f in $files) {
                try {
                    $len = (New-Object IO.FileInfo($f)).Length
                    $entry = [IO.Path]::GetFileName($f)   # all from one folder: the names are unique
                    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f, $entry, [IO.Compression.CompressionLevel]::Optimal)
                    $added += @{ file = $f; entry = $entry; length = $len }
                } catch { Log-Quiet ('log zip: ' + $f + ': ' + $_.Exception.GetBaseException().Message) }
                Pump
            }
        } finally { $za.Dispose() }
        $ok = @()
        $zr = [IO.Compression.ZipFile]::OpenRead($tmp)
        try {
            foreach ($a in $added) {
                $e = $zr.GetEntry($a.entry)
                if ($e -and $e.Length -eq $a.length) { $ok += $a } else { Log-Quiet ('log zip: entry check failed, kept ' + $a.file) }
            }
        } finally { $zr.Dispose() }
        if ($ok.Count -eq 0) { Remove-FileQuiet $tmp; return 0 }
        $zipPath = $null
        for ($n = 1; $n -le 999; $n++) {
            $cand = Join-Path $script:LogArchiveDir ('logs-' + $day + $(if ($n -gt 1) { '-' + $n } else { '' }) + '.zip')
            if ([IO.File]::Exists($cand)) { continue }
            try { [IO.File]::Move($tmp, $cand); $zipPath = $cand; break }
            catch { if (-not [IO.File]::Exists($cand)) { throw } }   # taken in the meantime: the next name
        }
        if (-not $zipPath) { Log-Quiet ('log zip ' + $day + ': no free zip name'); Remove-FileQuiet $tmp; return 0 }
        $moved = 0
        foreach ($a in $ok) {
            try { [IO.File]::Delete($a.file); $moved++ } catch { Log-Quiet ('log zip: could not remove ' + $a.file + ': ' + $_.Exception.Message) }
        }
        Log-Quiet ('log zip: ' + $moved + ' log(s) moved into ' + [IO.Path]::GetFileName($zipPath))
        return $moved
    } catch {
        Log-Quiet ('log zip ' + $day + ': ' + $_.Exception.GetBaseException().Message)
        Remove-FileQuiet $tmp   # only this process's new zip: the loose logs are all still there
        return 0
    }
}

# Loose archived logs older than 7 days → day zips (v0.5.5: per day, so a whole zip is deleted 30 days after its day),
# oldest first, up to $script:LogZipBudget per launcher start (a log
# above $script:LogZipMaxFile stays loose). At most once per launcher start; skipped while another launcher window holds
# the log lock. Never throws.
function Compress-OldGameLogs {
    if ($script:LogZipDone) { return }
    $script:LogZipDone = $true
    $locked = $false
    try {
        if (-not [IO.Directory]::Exists($script:LogArchiveDir)) { return }
        $locked = Enter-LogLock 0
        if (-not $locked) { Log-Quiet 'log zip: skipped (another launcher window is busy with the logs)'; return }
        # temp zips of a launcher that died half-way (none is being written while the lock is held); never the only copy of a log
        foreach ($f in [IO.Directory]::GetFiles($script:LogArchiveDir, 'logs-*.tmp')) {
            if ([regex]::IsMatch([IO.Path]::GetFileName($f), '^logs-(\d{8}|\d{4}-\d{2})\.\d+\.tmp$')) { Remove-FileQuiet $f }
        }
        $limit = (Get-Date).AddDays(-7)
        $old = New-Object Collections.Generic.List[string]
        foreach ($f in [IO.Directory]::GetFiles($script:LogArchiveDir, 'LogOutput-*.log')) {
            $t = Get-LogArchiveTime ([IO.Path]::GetFileName($f))
            if ($null -eq $t -or $t -ge $limit) { continue }
            $old.Add($f)
        }
        $byDay = @{}
        $used = [long]0
        $taken = 0
        $left = 0
        foreach ($f in @($old | Sort-Object { [IO.Path]::GetFileName($_) })) {
            $len = (New-Object IO.FileInfo($f)).Length
            if ($len -gt $script:LogZipMaxFile) { Log-Quiet ('log zip: left loose (over ' + (Format-Size $script:LogZipMaxFile) + '): ' + $f); continue }
            if ($taken -gt 0 -and $used + $len -gt $script:LogZipBudget) { $left++; continue }
            $used += $len
            $taken++
            $m = (Get-LogArchiveTime ([IO.Path]::GetFileName($f))).ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture)
            if (-not $byDay.ContainsKey($m)) { $byDay[$m] = New-Object Collections.ArrayList }
            [void]$byDay[$m].Add($f)
        }
        $moved = 0
        foreach ($m in @($byDay.Keys | Sort-Object)) { $moved += Add-LogsToDayZip $m $byDay[$m] }
        if ($moved -gt 0) { Log (T 'lg_zipped' $moved) }
        if ($left -gt 0) { Log-Quiet ('log zip: ' + $left + ' more log(s) wait for the next launcher start (' + (Format-Size $script:LogZipBudget) + ' per start)') }
    } catch { Log-Quiet ('log zip: ' + $_.Exception.Message) }
    finally { if ($locked) { Exit-LogLock } }
}

# the newest archived session logs (loose files only), without the copy of the current LogOutput.log
function Get-RecentArchivedLogs([int]$count) {
    $cur = ''
    try { $fi = New-Object IO.FileInfo($script:LogPath); if ($fi.Exists) { $cur = Get-LogArchiveName $fi.LastWriteTime } } catch { }
    $list = New-Object Collections.Generic.List[string]
    try {
        if (Test-Path -LiteralPath $script:LogArchiveDir) {
            foreach ($f in [IO.Directory]::GetFiles($script:LogArchiveDir, 'LogOutput-*.log')) {
                $n = [IO.Path]::GetFileName($f)
                if ($n -ieq $cur -or $null -eq (Get-LogArchiveTime $n)) { continue }
                $list.Add($f)
            }
        }
    } catch { }
    return @($list | Sort-Object { [IO.Path]::GetFileName($_) } -Descending | Select-Object -First $count)
}

function Get-LogArchiveInfo {
    $i = @{ bytes = [long]0; logs = 0; zips = 0 }
    try {
        if (Test-Path -LiteralPath $script:LogArchiveDir) {
            foreach ($fi in (New-Object IO.DirectoryInfo($script:LogArchiveDir)).GetFiles('*', [IO.SearchOption]::AllDirectories)) {
                $i.bytes += $fi.Length
                if ($fi.Name -like '*.zip') { $i.zips++ } elseif ($null -ne (Get-LogArchiveTime $fi.Name)) { $i.logs++ }
            }
        }
    } catch { }
    return $i
}

function Format-Size([long]$b) {
    if ($b -ge 1GB) { return ($b / 1GB).ToString('0.0') + ' GB' }
    if ($b -ge 10MB -or $b -eq 0) { return ($b / 1MB).ToString('0') + ' MB' }
    if ($b -lt 1MB) { return [math]::Ceiling($b / 1KB).ToString() + ' KB' }
    return ($b / 1MB).ToString('0.0') + ' MB'
}

# "ログ: 123 MB" next to the logs-folder button; over 2 GB only a notice (orange text, tooltip, one log line with -Announce)
function Update-LogSizeLabel([switch]$Announce) {
    if (-not $script:LogSizeLabel) { return }
    $bytes = (Get-LogArchiveInfo).bytes
    $size = Format-Size $bytes
    $big = ($bytes -gt 2GB)
    $script:LogSizeLabel.Text = (T 'lg_size' $size)
    $script:LogSizeLabel.ForeColor = if ($big) { [Drawing.Color]::DarkOrange } else { [Drawing.SystemColors]::ControlText }
    if ($script:LogTip) {
        # also on the button: the size stays reachable should a large system font push the label out of the panel
        $tip = (T 'lg_size' $size) + [Environment]::NewLine + $(if ($big) { T 'lg_big' $size } else { T 'lg_tip' })
        $script:LogTip.SetToolTip($script:LogSizeLabel, $tip)
        if ($script:LogDirButton) { $script:LogTip.SetToolTip($script:LogDirButton, $tip) }
    }
    if ($big -and $Announce) { Log (T 'lg_big' $size) }
    if ($panel) { Update-ButtonLayout }   # v0.5.5: a longer size text may need another row
}

function Open-LogArchiveDir {
    if (-not (Test-Path -LiteralPath $script:Modded)) { Log (T 'op_notfound' (T 'st_mod') $script:Modded); return }
    Ensure-Dir $script:LogArchiveDir
    Start-Process explorer.exe -ArgumentList ('"' + $script:LogArchiveDir + '"') | Out-Null
}

# ---------- report zip (both modes) ----------
function Mask-Text([string]$text) {
    if (-not $text) { return $text }
    try { return [regex]::Replace($text, [regex]::Escape($env:USERPROFILE), '%USERPROFILE%', 'IgnoreCase') } catch { return $text }
}

# API keys (UUID shape, with or without :fx), Discord webhook URLs and the user profile path
function Mask-Secrets([string]$text) {
    if (-not $text) { return $text }
    $text = [regex]::Replace($text, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}(:fx)?', '<api-key-masked>')
    $text = [regex]::Replace($text, 'https?://(?:[a-z0-9-]+\.)*discord(?:app)?\.com/api/(?:v\d+/)?webhooks/[^\s"''<>]+', '<discord-webhook-masked>', 'IgnoreCase')
    return (Mask-Text $text)
}

# the game may still be writing LogOutput.log: read it with ReadWrite sharing
function Read-TextShared([string]$path) {
    $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try {
        $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true)
        return $sr.ReadToEnd()
    } finally { $fs.Dispose() }
}

$script:ReportPastLogMax = 8MB   # per past log in the report zip (v0.5.5 review: a WireLog session can be hundreds of MB)

# a past log for the report zip: whole up to $max bytes, else its first 1 MB and its last ($max - 1 MB), each cut at a
# line break (the bytes are decoded first, so a character split at the cut only touches the line that is dropped)
function Read-TextCapped([string]$path, [long]$max) {
    $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    try {
        $len = $fs.Length
        if ($len -le $max) {
            $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8, $true)
            return $sr.ReadToEnd()
        }
        $headLen = [int][Math]::Min(1MB, [Math]::Floor($max / 4))
        $tailLen = [int]($max - $headLen)
        $buf = New-Object byte[] ($tailLen + 1)
        $got = 0
        while ($got -lt $headLen) { $r = $fs.Read($buf, $got, $headLen - $got); if ($r -le 0) { break }; $got += $r }
        $head = [Text.Encoding]::UTF8.GetString($buf, 0, $got).TrimStart([char]0xFEFF)
        $i = $head.LastIndexOf("`n"); if ($i -ge 0) { $head = $head.Substring(0, $i + 1) }
        # 切れ目が行頭かを判定するため直前の 1 バイトも読む。
        [void]$fs.Seek($len - $tailLen - 1, [IO.SeekOrigin]::Begin)
        $got = 0
        while ($got -lt $buf.Length) { $r = $fs.Read($buf, $got, $buf.Length - $got); if ($r -le 0) { break }; $got += $r }
        $tail = [Text.Encoding]::UTF8.GetString($buf, 0, $got)
        # 旧版の Wire: が切れても診断の続きが残らないよう、次のログ見出しから残す。
        $header = [regex]::Match($tail, '(?i)\n\[(?:Fatal|Error|Warning|Message|Info|Debug|All)[ \t]*:[^\]\r\n]+\]')
        $tail = if ($header.Success) { $tail.Substring($header.Index + 1) } else { '' }
        $omitted = $len - [Text.Encoding]::UTF8.GetByteCount($head) - [Text.Encoding]::UTF8.GetByteCount($tail)
        return $head + "`r`n[... launcher: " + (Format-Size $omitted) + ' of this ' + (Format-Size $len) + ' log left out of the report (' + (Format-Size $max) + " per past log) ...]`r`n`r`n" + $tail
    } finally { $fs.Dispose() }
}

function Get-Fix1Summary([string]$dir) {
    $dll = Join-Path $dir 'winhttp.dll'
    $log = Join-Path $dir 'BepInEx\LogOutput.log'
    $dllInfo = if ([IO.File]::Exists($dll)) { 'present / ' + (Get-PeArch $dll) } else { 'missing / unknown' }
    $logInfo = 'no log'
    if ([IO.File]::Exists($log)) {
        $logInfo = 'unknown / none'
        $fs = $null
        try {
            $time = [IO.File]::GetLastWriteTime($log).ToString('yyyy-MM-dd HH:mm:ss')
            $fs = [IO.File]::Open($log, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $buf = New-Object byte[] ([int][Math]::Min(262144, $fs.Length)); $n = $fs.Read($buf, 0, $buf.Length)
            $m = [regex]::Match([Text.Encoding]::UTF8.GetString($buf, 0, $n), 'PocketRoles v([0-9]+(?:\.[0-9]+)+(?:[-+][0-9A-Za-z.-]+)?) loaded')
            $logInfo = $time + ' / ' + $(if ($m.Success) { $m.Groups[1].Value } else { 'none' })
        } catch { } finally { if ($fs) { $fs.Dispose() } }
    }
    return @(('winhttp         : ' + $dllInfo), ('BepInEx log     : ' + $logInfo), ('non-ASCII path  : ' + $(if ($dir -match '[^\x00-\x7f]') { 'yes' } else { 'no' })))
}
function Get-SystemSummary {
    $os = $null
    try { $os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop } catch { }
    $exe = Join-Path $script:Modded 'Among Us.exe'
    $core = Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'
    $L = @()
    $L += 'PocketRoles report ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $L += 'launcher        : ' + $script:LauncherVersion + ' (' + $(if ($script:DevMode) { 'developer' } else { 'friend' }) + ', lang ' + $script:Lang + ')'
    $L += 'OS              : ' + $(if ($os) { $os.ProductName + ' ' + $os.DisplayVersion + ' build ' + $os.CurrentBuild + '.' + $os.UBR } else { '' }) + ' / ' + [Environment]::OSVersion.VersionString + ' / ' + $(if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' })
    $L += 'culture         : ' + (Get-Culture).Name + ' / UI ' + (Get-UICulture).Name
    $L += 'game dir        : ' + (Mask-Text $script:Modded)
    $L += 'game version    : ' + $(Get-GameVersion $script:Modded) + '  (exe FileVersion ' + $(Get-FileVer $exe) + ', Unity ' + $(Get-ProductVer $exe) + ')'
    $L += 'PocketRoles.dll : ' + $(if (Test-Path $script:DllPath) { (Get-DllVersionString $script:DllPath) + '  FileVersion ' + (Get-FileVer $script:DllPath) + '  ' + (Get-Item $script:DllPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + '  ' + (Get-Item $script:DllPath).Length + ' bytes' } else { 'missing' })
    $L += Get-Fix1Summary $script:Modded
    $L += 'BepInEx core    : ' + $(if (Test-Path $core) { Get-ProductVer $core } else { 'missing' })
    $L += 'interop         : ' + $(if (Test-Path (Join-Path $script:Modded 'BepInEx\interop\Assembly-CSharp.dll')) { 'present (' + @(Get-ChildItem (Join-Path $script:Modded 'BepInEx\interop') -Filter *.dll -ErrorAction SilentlyContinue).Count + ' dlls)' } else { 'missing' })
    $L += 'dotnet runtime  : ' + $(if (Test-Path (Join-Path $script:Modded 'dotnet')) { 'present' } else { 'missing' })
    $L += 'plugins         : ' + ((@(Get-ChildItem (Join-Path $script:Modded 'BepInEx\plugins') -Filter *.dll -ErrorAction SilentlyContinue) | ForEach-Object { $_.Name }) -join ', ')
    $L += 'steam dir       : ' + (Mask-Text $script:Steam) + '  version ' + $(Get-GameVersion $script:Steam)
    $L += 'steam running   : ' + (Steam-Running)
    $L += 'game running    : ' + (Game-Running)
    $L += 'state           : ' + (Mask-Text $script:StateFile)
    $la = Get-LogArchiveInfo
    $L += 'past logs       : ' + (Format-Size $la.bytes) + '  (' + $la.logs + ' logs, ' + $la.zips + ' zips)  ' + (Mask-Text $script:LogArchiveDir)
    return ($L -join "`r`n")
}

# v0.5.5: the Aegis evidence records for the report zip (the maintainer's ban console imports AEG-*.json from anywhere in
# the zip): BepInEx\PocketRoles\evidence\AEG-*.json written in the last 90 days (owner decision 2026-09-23 「A」: the mod
# keeps every record 90 days; it was 30. Older ones were in earlier zips; the evidence of a ban still in force can be years
# old and names other players), newest first, still at most 200 files and 5 MB (not raised with the 90 days: a report zip
# is for recent games and shared-ban proposals and names other players; an appeal about an older record gets that player's
# records of any age from the one-player zip instead, Invoke-ExportOne), each with its backing lines (<id>.log, when its
# log was deleted: Save-EvidenceBackingFrom). A record also holds the player's erase code (/id), so the console can apply the [erase]
# list to imports.
# A record (src\Net\AegisEvidence.cs) holds the player's name, identity HASHES (never the friend code or the PUID itself),
# the rule, the room code, the server region, the detection numbers and the last lines logged about that player (for a
# callout notice, the first 40 characters of that player's own line); no IP address and no other player's chat. Only
# files that are evidence records are taken; they are masked like the logs, and their identity is cut down to the PUID's
# hash (ConvertTo-ReportEvidence).
$script:ReportEvidenceDays  = 90
$script:ReportEvidenceMax   = 200
$script:ReportEvidenceBytes = 5MB
$script:ReportEvidenceCount = 0
$script:EvidenceKeepDays    = 90   # the mod's AegisPrivacyCore.EvidenceKeepDays (texts only: the mod deletes the records)

# v0.5.5 review (privacy): a friend code is a word + 4 digits and the hash salt is public, so the friend code's hash in an
# evidence record could be turned back into the friend code by trying them all. In the report zip, "player.hash" becomes
# the PUID's hash (32 random hex digits: cannot be turned back; the mod and the ban console match bans by it too), or ""
# when the record has none, and the short "hash 1a2b3c4d…" of its log lines is masked. A file not in the shape the mod
# writes (exactly one "hash" and one "puidHash") is left out ($null).
function ConvertTo-ReportEvidence([string]$text) {
    if (-not $text) { return $null }
    $hm = [regex]::Matches($text, '"hash"\s*:\s*"([0-9a-fA-F]{64})?"')
    $pm = [regex]::Matches($text, '"puidHash"\s*:\s*"([0-9a-fA-F]{64})?"')
    if ($hm.Count -ne 1 -or $pm.Count -ne 1) { return $null }
    $puid = $pm[0].Groups[1].Value.ToLowerInvariant()
    $text = $text.Substring(0, $hm[0].Index) + '"hash": "' + $puid + '"' + $text.Substring($hm[0].Index + $hm[0].Length)
    return (Mask-ShortHashes $text)
}

# the mod's short form of a hash in its lines ("hash 1a2b3c4d…": 8 digits of a friend code's hash are enough to find it)
function Mask-ShortHashes([string]$text) {
    if (-not $text) { return $text }
    return [regex]::Replace($text, ('(?<=\bhash )[0-9a-fA-F]{8}(?=' + [char]0x2026 + ')'), '********')
}

# v0.5.5 review (privacy): identities in the logs of the report zip. /ban without days and the permission lists
# (Banlist.txt / VIP.txt / Moderator.txt / Admin.txt) log a PUID (32 hex digits) or a friend code (name#1234) as it is;
# both are masked, and so are the short hashes. v0.5.5: an erase code (16 of the letters BDFGHJKMNPRSTVXZ, maybe in
# groups of 4; old WireLog sessions could include /id replies) is masked too.
# Not for the evidence records (their 64-digit hashes and erase code must stay whole).
function Mask-Identities([string]$text) {
    if (-not $text) { return $text }
    # 旧版は発言・名前・生データも記録した。改行を含む診断は次のログ見出しまで除く。
    if ($text -match '(?i)\bWire(?:Log)?[: ]') {
        $text = [regex]::Replace($text, '(?im)^[^\n]*?\bWire(?:Log(?:[ \t]+(?:send|recv|disconnect|join))?)?:[^\n]*(?:\n(?!\[(?:Fatal|Error|Warning|Message|Info|Debug|All)[ \t]*:)[^\n]*)*(?:\n|\z)', '')
    }
    $text = [regex]::Replace($text, '(?<![0-9A-Za-z])[0-9a-fA-F]{32}(?![0-9A-Za-z])', '<puid-masked>')
    $text = [regex]::Replace($text, '(?<![0-9A-Za-z_#])[A-Za-z][A-Za-z0-9]{1,24}[#' + [char]0xFF03 + '][0-9]{4}(?![0-9])', '<friend-code-masked>')
    $text = [regex]::Replace($text, '(?<![0-9A-Za-z])[BDFGHJKMNPRSTVXZ]{4}([ -]?[BDFGHJKMNPRSTVXZ]{4}){3}(?![0-9A-Za-z])', '<erase-code-masked>', [Text.RegularExpressions.RegexOptions]::None)
    return (Mask-ShortHashes $text)
}

function Get-EvidenceDir { return (Join-Path $script:Modded 'BepInEx\PocketRoles\evidence') }

# ---------- v0.5.5 evidence helpers (owner decisions 2026-09-23 「A」 90 days and 「B」 one player's evidence) ----------
# C# 5 (Add-Type compiles it with the .NET Framework compiler, only when needed). EvidenceBacking / Detection / Norm are the
# mod's AegisPrivacyCore.EvidenceBacking / BackingDetection / NormLogText (the ban console's LogCheck looks for exactly these
# lines); NormalizeEraseCode is AegisPrivacyCore.NormalizeEraseCode; FriendCodeHash is AegisBans.HashOf (salt
# "PocketRoles.Aegis.v1") of a typed friend code. -Action SelfTest checks them against the mod's test fixture.
$script:EvidenceHelperSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace PocketRolesLauncher
{
    public static class Evidence
    {
        static readonly Regex WrittenRe = new Regex("AegisEvidence:\\s+(AEG-[0-9A-Za-z]{5,6})\\s+written\\s+\\(", RegexOptions.CultureInvariant);
        static readonly Regex StampRe = new Regex("^\\d{2}:\\d{2}:\\d{2}Z (.+)$", RegexOptions.CultureInvariant);
        static readonly Regex NormRe = new Regex("<puid-masked>|<friend-code-masked>|(?<![0-9A-Za-z])[0-9a-fA-F]{32}(?![0-9A-Za-z])|(?<![0-9A-Za-z_#])[A-Za-z][A-Za-z0-9]{1,24}[#＃][0-9]{4}(?![0-9])|(?<=\\bhash )[0-9a-fA-F*]{8}(?=…)", RegexOptions.CultureInvariant);
        static readonly Regex IdRe = new Regex("^AEG-[0-9A-Z]{5,6}$", RegexOptions.CultureInvariant);
        static readonly Regex FriendRe = new Regex("^[A-Za-z][A-Za-z0-9]{1,24}#[0-9]{4}$", RegexOptions.CultureInvariant);
        const string Alphabet = "BDFGHJKMNPRSTVXZ";

        public static string Norm(string s) { return NormRe.Replace(s ?? "", "#"); }

        public static string Detection(IList<string> trail)
        {
            if (trail == null) return "";
            for (int i = trail.Count - 1; i >= 0; i--)
            {
                Match m = StampRe.Match(trail[i] ?? "");
                if (!m.Success || !m.Groups[1].Value.StartsWith("CheatDetector:", StringComparison.Ordinal)) continue;
                string t = m.Groups[1].Value;
                if (t.EndsWith("…", StringComparison.Ordinal)) t = t.Substring(0, t.Length - 1);
                t = Norm(t);
                return t.Length > 160 ? t.Substring(0, 160) : t;
            }
            return "";
        }

        public static Dictionary<string, List<string>> Backing(IEnumerable<string> lines, IDictionary<string, string> wanted)
        {
            var found = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
            if (lines == null || wanted == null || wanted.Count == 0) return found;
            var last = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string line in lines)
            {
                if (string.IsNullOrEmpty(line)) continue;
                if (line.IndexOf("CheatDetector:", StringComparison.Ordinal) >= 0)
                {
                    string n = null;
                    foreach (KeyValuePair<string, string> kv in wanted)
                    {
                        if (string.IsNullOrEmpty(kv.Value)) continue;
                        if (n == null) n = Norm(line);
                        if (n.IndexOf(kv.Value, StringComparison.Ordinal) >= 0) last[kv.Key] = line;
                    }
                }
                if (line.IndexOf("AegisEvidence:", StringComparison.Ordinal) < 0) continue;
                Match m = WrittenRe.Match(line);
                if (!m.Success) continue;
                string id = m.Groups[1].Value.ToUpperInvariant();
                string det;
                if (!wanted.TryGetValue(id, out det) || found.ContainsKey(id)) continue;
                var pair = new List<string>();
                string d;
                if (!string.IsNullOrEmpty(det) && last.TryGetValue(id, out d)) pair.Add(d);
                pair.Add(line);
                found[id] = pair;
            }
            return found;
        }

        public static IEnumerable<string> ReadLines(string path)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var sr = new StreamReader(fs, Encoding.UTF8, true))
            {
                string line;
                while ((line = sr.ReadLine()) != null) yield return line;
            }
        }

        public static IEnumerable<string> LinesOf(TextReader r)
        {
            string line;
            while ((line = r.ReadLine()) != null) yield return line;
        }

        static bool IsSeparator(char c)
        {
            switch (c)
            {
                case ' ': case '　': case '\t': case '-': case '_': case '・':
                case 'ー': case '‐': case '‑': case '‒': case '–': case '—': case '―': case '−':
                    return true;
            }
            return false;
        }

        static char CheckLetter(string data15)
        {
            using (var sha = SHA256.Create())
            {
                byte[] h = sha.ComputeHash(Encoding.UTF8.GetBytes("PocketRoles.EraseCheck.v1" + (data15 ?? "")));
                return Alphabet[h[0] >> 4];
            }
        }

        public static string NormalizeEraseCode(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string t;
            try { t = s.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { t = s; }
            var sb = new StringBuilder(16);
            foreach (char c0 in t)
            {
                if (IsSeparator(c0)) continue;
                char c = char.ToUpperInvariant(c0);
                if (Alphabet.IndexOf(c) < 0 || sb.Length >= 16) return "";
                sb.Append(c);
            }
            if (sb.Length != 16) return "";
            string code = sb.ToString();
            return CheckLetter(code.Substring(0, 15)) == code[15] ? code : "";
        }

        public static string EvidenceId(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string t;
            try { t = s.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { t = s; }
            t = t.Trim().ToUpperInvariant();
            return IdRe.IsMatch(t) ? t : "";
        }

        public static string FriendCodeHash(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string t;
            try { t = s.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { t = s; }
            t = t.Replace('　', ' ').Trim();
            if (!FriendRe.IsMatch(t)) return "";
            using (var sha = SHA256.Create())
            {
                byte[] h = sha.ComputeHash(Encoding.UTF8.GetBytes("PocketRoles.Aegis.v1" + t.ToLowerInvariant()));
                var sb = new StringBuilder(64);
                foreach (byte b in h) sb.Append(b.ToString("x2"));
                return sb.ToString();
            }
        }
    }
}
'@
$script:EvidenceHelperOk = $null

function Initialize-EvidenceHelper {
    if ($null -ne $script:EvidenceHelperOk) { return $script:EvidenceHelperOk }
    try {
        if (-not ('PocketRolesLauncher.Evidence' -as [type])) { Add-Type -TypeDefinition $script:EvidenceHelperSource -Language CSharp -ErrorAction Stop }
        $script:EvidenceHelperOk = $true
    } catch {
        Log-Quiet ('evidence helper: ' + $_.Exception.GetBaseException().Message)
        $script:EvidenceHelperOk = $false
    }
    return $script:EvidenceHelperOk
}

# the facts of one evidence record file ($null when it is not one): id, path, time (UTC: the record's own "time", else the
# file's), the player's hashes and erase code, the detection text of its backing lines ($null when an erase request blanked
# it: its log lines went at once), the text
function Read-EvidenceRecord([string]$path) {
    try {
        $fi = New-Object IO.FileInfo($path)
        if (-not $fi.Exists -or $fi.Length -gt 1MB -or $fi.Name -cnotmatch '^AEG-[0-9A-Z]{5,6}\.json$') { return $null }
        $text = Read-TextShared $path
        if ($text -notmatch '"format"\s*:\s*"PocketRoles\.AegisEvidence"') { return $null }
        $o = $text | ConvertFrom-Json
        if (-not $o -or [string]$o.format -ne 'PocketRoles.AegisEvidence') { return $null }
        $blanked = [bool]($o.PSObject.Properties['erased'] -and $o.erased -is [string])
        $trail = New-Object 'System.Collections.Generic.List[string]'
        foreach ($l in @($o.log)) { if ($l -is [string]) { $trail.Add($l) } }
        $p = $o.player
        $t = $fi.LastWriteTimeUtc
        if ($o.PSObject.Properties['time'] -and $o.time -is [string]) {
            $parsed = [datetime]::MinValue
            if ([datetime]::TryParse([string]$o.time, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { $t = $parsed }
        }
        return @{
            id = $fi.Name.Substring(0, $fi.Name.Length - 5); path = $fi.FullName; file = $fi; text = $text; blanked = $blanked; time = $t
            hash = $(if ($p) { ([string]$p.hash).ToLowerInvariant() } else { '' })
            puid = $(if ($p) { ([string]$p.puidHash).ToLowerInvariant() } else { '' })
            code = $(if ($p) { [PocketRolesLauncher.Evidence]::NormalizeEraseCode([string]$p.eraseCode) } else { '' })
            detection = $(if ($blanked) { $null } else { [PocketRolesLauncher.Evidence]::Detection($trail) })
        }
    } catch { Log-Quiet ('evidence ' + $path + ': ' + $_.Exception.GetBaseException().Message); return $null }
}

# the first line of a backing file: a comment (the ban console's import takes only lines with an Aegis word).
# -FromLiveLog: the lines were read from a log that is still on this PC (a one-player zip), not kept from a deleted one:
# the author must not be told the log was deleted when it was not (review 2026-09-23).
function Get-BackingHeader([string]$id, [string]$logName, [switch]$FromLiveLog) {
    if ($FromLiveLog) { return '# PocketRoles: the lines of ' + $logName + ' that back the evidence record ' + $id + ' (copied from that log for this export; the log is still on the host PC)' }
    return '# PocketRoles: the lines of ' + $logName + ' that back the evidence record ' + $id + ' (kept after that log was deleted at 30 days; deleted with the record)'
}

# the backing lines of the records in $wanted (id -> detection text) found in one log file or zip of logs:
# @{ id = @{ log = <log file name>; lines = [string[]] } }. Never throws.
function Find-EvidenceBacking([string]$path, $wanted) {
    $res = @{}
    if (-not $wanted -or $wanted.Count -eq 0) { return $res }
    try {
        $name = [IO.Path]::GetFileName($path)
        if ($name -like '*.log') {
            $found = [PocketRolesLauncher.Evidence]::Backing([PocketRolesLauncher.Evidence]::ReadLines($path), $wanted)
            foreach ($k in @($found.Keys)) { $res[$k] = @{ log = $name; lines = @($found[$k]) } }
        } elseif ($name -like '*.zip') {
            $za = [IO.Compression.ZipFile]::OpenRead($path)
            try {
                foreach ($e in $za.Entries) {
                    if ($e.Name -notlike '*.log') { continue }
                    $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8, $true)
                    try { $found = [PocketRolesLauncher.Evidence]::Backing([PocketRolesLauncher.Evidence]::LinesOf($sr), $wanted) } finally { $sr.Dispose() }
                    foreach ($k in @($found.Keys)) { if (-not $res.ContainsKey($k)) { $res[$k] = @{ log = $e.Name; lines = @($found[$k]) } } }
                }
            } finally { $za.Dispose() }
        }
    } catch { Log-Quiet ('evidence backing ' + $path + ': ' + $_.Exception.GetBaseException().Message) }
    return $res
}

# v0.5.5 「A」: what Remove-ExpiredLocalData needs to keep the backing lines of the records still kept (computed on the first
# log that is due: the records without an <id>.log, not blanked)
function New-BackingJob { return @{ wanted = $null; saved = 0 } }

function Get-BackingWanted($job) {
    if ($null -ne $job.wanted) { return $job.wanted }
    $w = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $job.wanted = $w
    try {
        $dir = Get-EvidenceDir
        if (-not [IO.Directory]::Exists($dir)) { return $w }
        $cand = @([IO.Directory]::GetFiles($dir, 'AEG-*.json') | Where-Object { [IO.Path]::GetFileName($_) -cmatch '^AEG-[0-9A-Z]{5,6}\.json$' -and -not [IO.File]::Exists($_.Substring(0, $_.Length - 5) + '.log') })
        if ($cand.Count -eq 0 -or -not (Initialize-EvidenceHelper)) { return $w }
        foreach ($f in $cand) {
            $r = Read-EvidenceRecord $f
            if ($r -and $null -ne $r.detection) { $w[$r.id] = [string]$r.detection }
        }
    } catch { Log-Quiet ('evidence backing: ' + $_.Exception.Message) }
    return $w
}

# writes evidence\<id>.log (header + the backing lines, UTF-8 without BOM) through a .tmp file
function Write-BackingFile([string]$id, [string]$logName, $lines) {
    $path = Join-Path (Get-EvidenceDir) ($id + '.log')
    $tmp = $path + '.tmp'
    $all = @(Get-BackingHeader $id $logName) + @($lines)
    [IO.File]::WriteAllText($tmp, (($all -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
    [IO.File]::Move($tmp, $path)
}

# a past log (or zip of logs) about to be deleted: the backing lines of the records written in it are saved first
function Save-EvidenceBackingFrom($job, [string]$path) {
    if (-not $job) { return }
    try {
        $w = Get-BackingWanted $job
        if ($w.Count -eq 0) { return }
        $found = Find-EvidenceBacking $path $w
        foreach ($id in @($found.Keys)) {
            # review 2026-09-23: read the record again right before writing (an erase request may have blanked or deleted it
            # since this job listed the folder: its log lines must go at once, not come back here)
            $now = Read-EvidenceRecord (Join-Path (Get-EvidenceDir) ($id + '.json'))
            if (-not $now -or $null -eq $now.detection) { [void]$w.Remove($id); continue }
            try { Write-BackingFile $id $found[$id].log $found[$id].lines; [void]$w.Remove($id); $job.saved++ }
            catch { Log-Quiet ('evidence backing ' + $id + ': ' + $_.Exception.GetBaseException().Message) }
        }
    } catch { Log-Quiet ('evidence backing: ' + $_.Exception.Message) }
}

# a record's backing file for a zip: masked like the logs ($null when there is none). Never for a blanked record (an erase
# request took its log lines at once; the mod deletes the file in its next pass, review 2026-09-23).
function Get-MaskedBacking([string]$id, [bool]$blanked = $false) {
    if ($blanked) { return $null }
    try {
        $p = Join-Path (Get-EvidenceDir) ($id + '.log')
        if ([IO.File]::Exists($p) -and (New-Object IO.FileInfo($p)).Length -le 64KB) { return (Mask-Identities (Mask-Secrets (Read-TextShared $p))) }
    } catch { Log-Quiet ('evidence backing ' + $id + ': ' + $_.Exception.Message) }
    return $null
}

function Get-ReportEvidence {
    $out = @()
    $dir = Get-EvidenceDir
    if (-not (Test-Path -LiteralPath $dir)) { return $out }
    $since = (Get-Date).AddDays(-$script:ReportEvidenceDays)
    $files = @(Get-ChildItem -LiteralPath $dir -Filter 'AEG-*.json' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -cmatch '^AEG-[0-9A-Z]{5,6}\.json$' -and $_.LastWriteTime -ge $since -and $_.Length -le 1MB } |
        Sort-Object LastWriteTime -Descending)
    [long]$bytes = 0
    foreach ($f in $files) {
        if ($out.Count -ge $script:ReportEvidenceMax -or ($bytes + $f.Length) -gt $script:ReportEvidenceBytes) { break }
        try {
            $text = Read-TextShared $f.FullName
            if ($text -notmatch '"format"\s*:\s*"PocketRoles\.AegisEvidence"') { continue }
            $blanked = [bool]($text -match '"erased"\s*:\s*"')   # an erase request emptied it: no log lines with it
            $text = ConvertTo-ReportEvidence (Mask-Secrets $text)   # the identity cut down to the PUID's hash
            if (-not $text) { Log-Quiet ('report evidence ' + $f.Name + ': left out (not in the expected shape)'); continue }
            $id = $f.Name.Substring(0, $f.Name.Length - 5)
            $out += @{ name = $f.Name; text = $text; backing = (Get-MaskedBacking $id $blanked) }   # v0.5.5 「A」: its log lines when its log is gone
            $bytes += $f.Length
        } catch { Log-Quiet ('report evidence ' + $f.Name + ': ' + $_.Exception.Message) }
    }
    return $out
}

# ---------- one player's evidence (v0.5.5 owner decision 2026-09-23 「B」, approved earlier: 「解除のことはいいよ」) ----------
# The host types a player's erase code (/cmd id), friend code or an evidence id; the launcher makes a small Desktop zip
# PocketRoles-evidence-<yyyyMMdd-HHmm>.zip with ONLY that player's evidence records (every one this PC still keeps: 90 days,
# a ban in force longer), each masked like the report zip (ConvertTo-ReportEvidence: "player.hash" becomes the PUID's hash;
# the erase code stays), the log lines that back each record (its <id>.log when its log was deleted, else found in the
# current log and the log archive: Find-EvidenceBacking; masked like the logs), export.txt, and system.txt +
# launcher-state.json (the ban console's PC mark: a host's export and report zips count as one host). Nothing about any
# other player. Identity for an appeal: the records' erase code, compared with the code the appellant's own /cmd id shows
# (only that account can see it); neither the friend code nor its hash goes in (a friend code's hash can be turned back into
# the friend code by trying them all: it would protect nothing). The zip is deleted after 30 days like the report zip.

# the key typed by the host: @{ kind = 'id' | 'code' | 'fc'; value } ($null when it is none of them)
function Resolve-ExportKey([string]$text) {
    if (-not $text -or -not (Initialize-EvidenceHelper)) { return $null }
    $v = [PocketRolesLauncher.Evidence]::EvidenceId($text)
    if ($v) { return @{ kind = 'id'; value = $v } }
    $v = [PocketRolesLauncher.Evidence]::NormalizeEraseCode($text)
    if ($v) { return @{ kind = 'code'; value = $v } }
    $v = [PocketRolesLauncher.Evidence]::FriendCodeHash($text)
    if ($v) { return @{ kind = 'fc'; value = $v } }
    return $null
}

# the records of the player the key names: the records it matches, then every record with one of their hashes or codes
function Select-PlayerEvidence($records, $key) {
    $seeds = @($records | Where-Object {
        ($key.kind -eq 'id' -and $_.id -eq $key.value) -or
        ($key.kind -eq 'code' -and $_.code -and $_.code -eq $key.value) -or
        ($key.kind -eq 'fc' -and (($_.hash -and $_.hash -eq $key.value) -or ($_.puid -and $_.puid -eq $key.value)))
    })
    if ($seeds.Count -eq 0) { return @() }
    $hashes = New-Object 'System.Collections.Generic.HashSet[string]'
    $codes = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($s in $seeds) {
        if ($s.hash) { [void]$hashes.Add($s.hash) }
        if ($s.puid) { [void]$hashes.Add($s.puid) }
        if ($s.code) { [void]$codes.Add($s.code) }
    }
    return @($records | Where-Object { ($_.puid -and $hashes.Contains($_.puid)) -or ($_.hash -and $hashes.Contains($_.hash)) -or ($_.code -and $codes.Contains($_.code)) } | Sort-Object { $_.file.LastWriteTimeUtc })
}

# v0.5.5 review 2026-09-23: what the mod's AegisPrivacyCore.EvidenceFate would no longer keep must not go into a zip either.
# The evidence ids any entry of aegis-bans.json still names (the same regex the mod uses on a file it cannot parse): a record
# it names may be evidence of a ban that still applies, which is kept whatever its age and whatever the erase list says.
function Get-EnforcedEvidenceIds {
    $ids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    try {
        $p = Join-Path $script:Modded 'BepInEx\PocketRoles\aegis-bans.json'
        if (-not [IO.File]::Exists($p) -or (New-Object IO.FileInfo($p)).Length -gt 16MB) { return $ids }
        foreach ($m in [regex]::Matches((Read-TextShared $p), 'AEG-[0-9A-Z]{5,6}')) { [void]$ids.Add($m.Value) }
    } catch { Log-Quiet ('evidence export (ban file): ' + $_.Exception.Message) }
    return $ids
}

# The [erase] list of the cached definitions file (BepInEx\PocketRoles\aegis-rules-cache.txt, the same file the mod reads at
# start): erase code -> the cutoff (the request's date + AegisPrivacyCore.EraseGraceDays). The signature is NOT checked here
# on purpose: this list is used only to LEAVE records out of a zip, so a file that is wrong or old can only make the zip
# smaller, never keep or delete anything. Records with no code are matched through the ban file's entries (their hashes).
function Get-EraseCutoffs {
    $out = New-Object 'System.Collections.Generic.Dictionary[string,datetime]' ([StringComparer]::Ordinal)
    try {
        $p = Join-Path $script:Modded 'BepInEx\PocketRoles\aegis-rules-cache.txt'
        if (-not [IO.File]::Exists($p) -or (New-Object IO.FileInfo($p)).Length -gt 256KB -or -not (Initialize-EvidenceHelper)) { return $out }
        $section = ''
        $header = $null
        foreach ($raw in [IO.File]::ReadAllLines($p, [Text.Encoding]::UTF8)) {
            $line = $raw
            $h = $line.IndexOf('#')
            if ($h -ge 0) { $line = $line.Substring(0, $h) }
            try { $line = $line.Normalize([Text.NormalizationForm]::FormKC) } catch { }
            $line = $line.Trim([char]0xFEFF).Trim()
            if (-not $line) { continue }
            if ($line.StartsWith('[')) {
                $section = $(if ($line.EndsWith(']')) { $line.Substring(1, $line.Length - 2).Trim().ToLowerInvariant() } else { '' })
                $header = $null
                continue
            }
            if ($section -ne 'erase') { continue }
            $t = @($line -split '[ \t]+' | Where-Object { $_ })
            if ($t.Count -eq 0) { continue }
            $d = [datetime]::MinValue
            if ($t[0].StartsWith('@')) {
                $header = $null
                if ($t.Count -eq 1 -and [datetime]::TryParseExact($t[0].Substring(1), 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { $header = $d }
                continue
            }
            $sb = ''; $used = 0; $letters = 0
            while ($used -lt $t.Count -and $letters -lt 16 -and $t[$used] -notmatch '[0-9]') { $sb += $t[$used]; $letters += ($t[$used] -replace '[ \-]', '').Length; $used++ }
            $code = [PocketRolesLauncher.Evidence]::NormalizeEraseCode($sb)
            if (-not $code) { continue }
            $date = $null
            if ($used -lt $t.Count) { if ([datetime]::TryParseExact($t[$used], 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { $date = $d } }
            elseif ($null -ne $header) { $date = $header }
            if ($null -eq $date) { continue }
            $cut = $date.AddDays(2)
            if (-not $out.ContainsKey($code) -or $out[$code] -lt $cut) { $out[$code] = $cut }
        }
    } catch { Log-Quiet ('evidence export (erase list): ' + $_.Exception.Message) }
    return $out
}

# the hashes of the players on the erase list, from aegis-bans.json (AegisBans.CollectEraseHashes does the same for the mod):
# a record without a code is matched by its hash / puidHash. hash -> cutoff.
function Add-EraseHashes($cutoffs) {
    try {
        if ($cutoffs.Count -eq 0) { return $cutoffs }
        $p = Join-Path $script:Modded 'BepInEx\PocketRoles\aegis-bans.json'
        if (-not [IO.File]::Exists($p) -or (New-Object IO.FileInfo($p)).Length -gt 16MB) { return $cutoffs }
        $o = (Read-TextShared $p) | ConvertFrom-Json
        foreach ($e in @($o.bans)) {
            if (-not $e) { continue }
            $code = [PocketRolesLauncher.Evidence]::NormalizeEraseCode([string]$e.eraseCode)
            if (-not $code -or -not $cutoffs.ContainsKey($code)) { continue }
            foreach ($h in @([string]$e.hash, [string]$e.puidHash)) {
                if ($h -and (-not $cutoffs.ContainsKey($h) -or $cutoffs[$h] -lt $cutoffs[$code])) { $cutoffs[$h] = $cutoffs[$code] }
            }
        }
    } catch { Log-Quiet ('evidence export (erase hashes): ' + $_.Exception.Message) }
    return $cutoffs
}

# the log files the backing lines may be in (newest first): the current log, the archive's session logs and zips, logs moved aside
function Get-SearchableLogs {
    $list = New-Object Collections.Generic.List[string]
    try {
        if ([IO.File]::Exists($script:LogPath)) { $list.Add($script:LogPath) }
        $more = @()
        if ([IO.Directory]::Exists($script:LogArchiveDir)) {
            $more += @((New-Object IO.DirectoryInfo($script:LogArchiveDir)).GetFiles() | Where-Object { $_.Name -match '^(LogOutput-.+\.log|logs-.+\.zip)$' })
        }
        $bep = Split-Path -Parent $script:LogPath
        if ($bep -and [IO.Directory]::Exists($bep)) { $more += @((New-Object IO.DirectoryInfo($bep)).GetFiles('LogOutput-*.log')) }
        foreach ($fi in @($more | Sort-Object LastWriteTime -Descending)) { $list.Add($fi.FullName) }
    } catch { Log-Quiet ('evidence export: ' + $_.Exception.Message) }
    return $list
}

function Invoke-ExportOne([string]$who) {
    $key = Resolve-ExportKey $who
    if (-not $key) { Log (T 'ex_bad'); return $null }
    Log (T 'ex_creating')
    $dir = Get-EvidenceDir
    $records = @()
    if ([IO.Directory]::Exists($dir)) {
        foreach ($f in [IO.Directory]::GetFiles($dir, 'AEG-*.json')) { $r = Read-EvidenceRecord $f; if ($r) { $records += $r } }
    }
    $all = @(Select-PlayerEvidence $records $key)
    if ($all.Count -eq 0) { Log (T 'ex_none'); return $null }
    # v0.5.5 review 2026-09-23: only what this PC may still keep goes in. Left out: a record an erase request already emptied,
    # a record the erase list covers, and a record past its 90 days that the mod has not deleted yet (the game was not started
    # since) - unless an entry of aegis-bans.json still names it, which is how the mod keeps the evidence of a ban in force.
    $enforced = Get-EnforcedEvidenceIds
    $cutoffs = Add-EraseHashes (Get-EraseCutoffs)
    $nowUtc = (Get-Date).ToUniversalTime()
    $mine = @()
    $left = @{ blanked = 0; erased = 0; old = 0 }
    foreach ($r in $all) {
        $keep = $enforced.Contains($r.id)
        if ($r.blanked) { $left.blanked++; continue }
        if (-not $keep) {
            $cut = $null
            foreach ($k in @($r.code, $r.hash, $r.puid)) { if ($k -and $cutoffs.ContainsKey($k) -and ($null -eq $cut -or $cutoffs[$k] -gt $cut)) { $cut = $cutoffs[$k] } }
            if ($null -ne $cut -and $r.time -lt $cut) { $left.erased++; continue }
            if (($nowUtc - $r.time).TotalDays -ge $script:EvidenceKeepDays) { $left.old++; continue }
        }
        $mine += $r
    }
    foreach ($k in @('blanked', 'erased', 'old')) { if ($left[$k] -gt 0) { Log-Quiet ('evidence export: ' + $left[$k] + ' record(s) left out (' + $k + ')') } }
    if ($mine.Count -eq 0) { Log (T 'ex_none'); return $null }
    # the backing lines: the record's own <id>.log, else searched in the logs still here
    $backing = @{}
    $wanted = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $mine) {
        $b = Get-MaskedBacking $r.id $r.blanked
        if ($b) { $backing[$r.id] = $b }
        elseif ($null -ne $r.detection) { $wanted[$r.id] = [string]$r.detection }
    }
    if ($wanted.Count -gt 0) {
        foreach ($lp in (Get-SearchableLogs)) {
            if ($wanted.Count -eq 0) { break }
            $found = Find-EvidenceBacking $lp $wanted
            foreach ($id in @($found.Keys)) {
                $text = ((@(Get-BackingHeader $id $found[$id].log -FromLiveLog) + @($found[$id].lines)) -join "`r`n") + "`r`n"
                $backing[$id] = Mask-Identities (Mask-Secrets $text)
                [void]$wanted.Remove($id)
            }
            Pump
        }
    }
    # the name goes to the second, and an existing file is never replaced: two players exported in the same minute must not
    # overwrite each other (review 2026-09-23)
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    Ensure-Dir $script:Desktop
    $zip = Join-Path $script:Desktop ('PocketRoles-evidence-' + $stamp + '.zip')
    for ($i = 2; [IO.File]::Exists($zip) -and $i -lt 100; $i++) { $zip = Join-Path $script:Desktop ('PocketRoles-evidence-' + $stamp + '-' + $i + '.zip') }
    if ([IO.File]::Exists($zip)) { Log (T 'err' ('too many zips named PocketRoles-evidence-' + $stamp)); return $null }
    $tmp = Join-Path $script:Cache ('evidence-' + $stamp)
    Remove-Dir $tmp
    Ensure-Dir $tmp
    $evDir = Join-Path $tmp 'evidence'
    Ensure-Dir $evDir
    $utf8 = New-Object Text.UTF8Encoding($false)
    $n = 0
    $withLog = 0
    foreach ($r in $mine) {
        $text = ConvertTo-ReportEvidence (Mask-Secrets $r.text)
        if (-not $text) { Log-Quiet ('evidence export ' + $r.id + ': left out (not in the expected shape)'); continue }
        [IO.File]::WriteAllText((Join-Path $evDir ($r.id + '.json')), $text, $utf8)
        $n++
        if ($backing.ContainsKey($r.id)) { [IO.File]::WriteAllText((Join-Path $evDir ($r.id + '.log')), $backing[$r.id], $utf8); $withLog++ }
    }
    if ($n -eq 0) { Remove-Dir $tmp; Log (T 'ex_none'); return $null }
    $by = switch ($key.kind) { 'id' { 'evidence id ' + $key.value } 'code' { 'erase code (the player''s /cmd id code)' } default { 'friend code (neither the friend code nor its hash is in this zip)' } }
    $L = @()
    $L += 'PocketRoles one-player evidence ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $L += '!! for the author only: send this zip to ' + $script:MailHost + ' and to nobody else; do not pass it on or post it (play rules, article 7(1)).'
    $L += '!! it holds this player''s erase code (/cmd id) and the hash of their PUID, which the public restriction list uses.'
    $L += '!! ' + (T 'ex_warn' $script:MailHost)
    $L += 'searched by     : ' + $by
    $L += 'records         : ' + $n + ' (what this PC still keeps of that player: evidence records are kept ' + $script:EvidenceKeepDays + ' days, those of a ban in force until at least 30 days after it ends; records an erase request emptied or covers are not in this zip)'
    $L += 'backing lines   : ' + $withLog + ' of ' + $n + ' in evidence\<id>.log (the log lines that back the record; the others'' logs are gone or never had the record)'
    $L += 'identity        : "player.hash" is the PUID''s hash (the friend code''s hash is replaced, as in the report zip); "player.eraseCode" is the player''s /cmd id code. The code ties an appeal to these records; it does not prove who sent it (hosts, and anyone who saw a /cmd id answer in an unregistered room, know other players'' codes).'
    $L += 'other players   : no other player''s records and no other lines of the logs. A detection line of THIS player''s records can name another player of that game (the player killed, reported or voted) or the moderator who banned them.'
    [IO.File]::WriteAllText((Join-Path $tmp 'export.txt'), ($L -join "`r`n"), [Text.Encoding]::UTF8)
    $summary = (Get-SystemSummary) + "`r`n" + 'aegis evidence  : ' + $n + ' record(s) of one player in evidence/ (one-player export)'
    [IO.File]::WriteAllText((Join-Path $tmp 'system.txt'), $summary, [Text.Encoding]::UTF8)
    if ([IO.File]::Exists($script:StateFile)) {
        try { [IO.File]::WriteAllText((Join-Path $tmp 'launcher-state.json'), (Mask-Identities (Mask-Secrets (Read-TextShared $script:StateFile))), [Text.Encoding]::UTF8) } catch { }
    }
    New-ReportZip $tmp $zip
    Remove-Dir $tmp
    # the ids go with the "done" line: the host can see whose zip it is before they attach it (review 2026-09-23)
    Log ((T 'ex_done' $n $zip) + ' [' + ((@($mine | ForEach-Object { $_.id }) | Select-Object -First 3) -join ' ') + $(if ($mine.Count -gt 3) { ' …' } else { '' }) + ']')
    if ($withLog -lt $n) { Log (T 'ex_nolog' ($n - $withLog)) }
    Log (T 'ex_warn' $script:MailHost)
    Log (T 'rp_autodelete')
    # one line in launcher.log: that an export was made and how it was searched, never the key itself (review 2026-09-23)
    Log-Quiet ('evidence export: ' + $n + ' record(s), ' + $withLog + ' with backing lines, searched by ' + $key.kind + ' (' + (Split-Path -Leaf $zip) + ', ids ' + ((@($mine | ForEach-Object { $_.id }) | Select-Object -First 5) -join ' ') + $(if ($mine.Count -gt 5) { ' …' } else { '' }) + ')')
    $script:ExportCount = $n
    if (-not $script:Headless) { Show-ExportDialog $zip $n }
    return $zip
}

# the host's input: the player's code, friend code or evidence id ($null: cancelled)
function Show-ExportInput {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = (T 'ex_title')
    $f.Size = New-Object System.Drawing.Size(520, 350)   # v0.5.5 review: the prompt says what a detection line can name
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = Get-UiFont 9
    if (Test-Path $script:IconPath) { try { $f.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { } }
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = (T 'ex_prompt' ([Environment]::NewLine))
    $lbl.Location = New-Object System.Drawing.Point(16, 12)
    $lbl.Size = New-Object System.Drawing.Size(476, 210)
    $f.Controls.Add($lbl)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(16, 228)
    $box.Size = New-Object System.Drawing.Size(476, 24)
    $f.Controls.Add($box)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = (T 'ex_make'); $ok.Location = New-Object System.Drawing.Point(232, 266); $ok.Size = New-Object System.Drawing.Size(126, 32)
    $ok.DialogResult = 'OK'
    $f.Controls.Add($ok)
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = (T 'ex_cancel'); $cancel.Location = New-Object System.Drawing.Point(366, 266); $cancel.Size = New-Object System.Drawing.Size(126, 32)
    $cancel.DialogResult = 'Cancel'
    $f.Controls.Add($cancel)
    $f.AcceptButton = $ok
    $f.CancelButton = $cancel
    $r = $f.ShowDialog()
    $text = $box.Text
    $f.Dispose()
    if ($r -ne 'OK' -or -not $text -or -not $text.Trim()) { return $null }
    return $text.Trim()
}

function Show-ExportDialog([string]$zip, [int]$count) {
    $ver = Get-DllVersionString $script:DllPath
    if (-not $ver) { $ver = $script:LauncherVersion }
    $name = Split-Path -Leaf $zip
    $f = New-Object System.Windows.Forms.Form
    $f.Text = (T 'ex_title')
    # v0.5.5 review: the text says more now (what a detection line can name, "the author only"), so the window is taller
    $f.Size = New-Object System.Drawing.Size(540, 460)
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = Get-UiFont 9
    if (Test-Path $script:IconPath) { try { $f.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { } }
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = (T 'ex_msg' ([Environment]::NewLine) $name $count $script:MailHost)
    $lbl.Location = New-Object System.Drawing.Point(16, 12)
    $lbl.Size = New-Object System.Drawing.Size(500, 324)
    $f.Controls.Add($lbl)
    $mail = New-Object System.Windows.Forms.Button
    $mail.Text = (T 'ex_mail'); $mail.Location = New-Object System.Drawing.Point(16, 344); $mail.Size = New-Object System.Drawing.Size(160, 32)
    $uri = 'mailto:' + $script:MailHost + '?subject=' + [Uri]::EscapeDataString((T 'ex_subject' $ver)) + '&body=' + [Uri]::EscapeDataString((T 'ex_body' $name "`r`n"))
    $mail.Add_Click({ try { Start-Process $uri | Out-Null } catch { } }.GetNewClosure())
    $f.Controls.Add($mail)
    $open = New-Object System.Windows.Forms.Button
    $open.Text = (T 'rp_open'); $open.Location = New-Object System.Drawing.Point(184, 344); $open.Size = New-Object System.Drawing.Size(160, 32)
    $open.Add_Click({ Start-Process explorer.exe -ArgumentList ('/select,"' + $zip + '"') | Out-Null }.GetNewClosure())
    $f.Controls.Add($open)
    $close = New-Object System.Windows.Forms.Button
    $close.Text = (T 'rp_close'); $close.Location = New-Object System.Drawing.Point(352, 344); $close.Size = New-Object System.Drawing.Size(160, 32)
    $close.DialogResult = 'OK'
    $f.Controls.Add($close)
    $f.AcceptButton = $close
    [void]$f.ShowDialog()
    $f.Dispose()
}

# the report zip with '/' in entry names (ZipFile.CreateFromDirectory on .NET Framework writes '\' for subfolders):
# the files of $dir at the root, the files of each subfolder under "<subfolder>/"
function New-ReportZip([string]$dir, [string]$zip) {
    $fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
    try {
        $za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            foreach ($f in @(Get-ChildItem -LiteralPath $dir -File | Sort-Object Name)) {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f.FullName, $f.Name, [IO.Compression.CompressionLevel]::Optimal)
            }
            foreach ($d in @(Get-ChildItem -LiteralPath $dir -Directory | Sort-Object Name)) {
                foreach ($f in @(Get-ChildItem -LiteralPath $d.FullName -File | Sort-Object Name)) {
                    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f.FullName, ($d.Name + '/' + $f.Name), [IO.Compression.CompressionLevel]::Optimal)
                }
            }
        } finally { $za.Dispose() }
    } finally { $fs.Dispose() }
}

function Invoke-Report {
    Log (T 'rp_creating')
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
    Ensure-Dir $script:Desktop
    $zip = Join-Path $script:Desktop ('PocketRoles-report-' + $stamp + '.zip')
    $tmp = Join-Path $script:Cache ('report-' + $stamp)
    Remove-Dir $tmp
    Ensure-Dir $tmp
    # 収集するのは現在のログ・launcher-state.json・launcher.log と、過去のセッションのログ 3 件、
    # Aegis の証拠の記録 (直近 90 日・200 件・5 MB まで。evidence/ フォルダ。ログが消えた記録は、それを裏づけるログの 2 行 <id>.log も) だけ (v0.5.5)。
    # zip は 30 日で自動で消える (Remove-ExpiredLocalData)。
    # 設定ファイル (BepInEx\config\*.cfg) は Discord の webhook URL などを含むので入れない。report-mail.json やパスワードも決して含めない
    $items = @()
    foreach ($f in @($script:LogPath, $script:StateFile, $script:LauncherLog)) { $items += @{ src = $f; name = (Split-Path -Leaf $f) } }
    # past sessions keep their dated names at the zip root (CreateFromDirectory on .NET Framework writes '\' into subfolder entry names)
    # (at most $script:ReportPastLogMax each: a larger one keeps its first 1 MB and its end)
    foreach ($f in (Get-RecentArchivedLogs 3)) { $items += @{ src = $f; name = [IO.Path]::GetFileName($f); max = $script:ReportPastLogMax } }
    foreach ($it in $items) {
        $f = $it.src
        $leaf = Split-Path -Leaf $f
        if ($leaf -match 'deepl-key|report-mail|password|\.key$|\.cfg$' -or $f -match '\\BepInEx\\config\\') { continue }   # 秘密ファイルは名前と場所で必ず除外
        if (Test-Path -LiteralPath $f) {
            try {
                # DeepL などの API キー (UUID 形式, 末尾 :fx あり/なし) や webhook URL が紛れ込んでいても伏せる
                # (v0.5.5: and PUIDs, friend codes and short hashes, which /ban and the permission lists log as they are)
                $text = Mask-Identities (Mask-Secrets $(if ($it.max) { Read-TextCapped $f $it.max } else { Read-TextShared $f }))
                $out = Join-Path $tmp $it.name
                Ensure-Dir (Split-Path -Parent $out)
                [IO.File]::WriteAllText($out, $text, [Text.Encoding]::UTF8)
            } catch { Log (T 'err' $_.Exception.Message) }
        }
    }
    $ev = @(Get-ReportEvidence)
    if ($ev.Count -gt 0) {
        $evDir = Join-Path $tmp 'evidence'
        Ensure-Dir $evDir
        $utf8 = New-Object Text.UTF8Encoding($false)
        foreach ($e in $ev) {
            try {
                [IO.File]::WriteAllText((Join-Path $evDir $e.name), $e.text, $utf8)
                if ($e.backing) { [IO.File]::WriteAllText((Join-Path $evDir ($e.name.Substring(0, $e.name.Length - 5) + '.log')), $e.backing, $utf8) }
            } catch { Log-Quiet ('report evidence ' + $e.name + ': ' + $_.Exception.Message) }
        }
    }
    $script:ReportEvidenceCount = $ev.Count
    $summary = (Get-SystemSummary) + "`r`n" + 'aegis evidence  : ' + $ev.Count + ' record(s) in evidence/ (last ' + $script:ReportEvidenceDays + ' days, at most ' + $script:ReportEvidenceMax + ' / ' + (Format-Size $script:ReportEvidenceBytes) + '; ' + @($ev | Where-Object { $_.backing }).Count + ' with the backing lines of a deleted log, <id>.log)'
    [IO.File]::WriteAllText((Join-Path $tmp 'system.txt'), $summary, [Text.Encoding]::UTF8)
    Remove-FileQuiet $zip
    New-ReportZip $tmp $zip
    Remove-Dir $tmp
    try { Log-Quiet ('report zip: ' + (Format-Size (New-Object IO.FileInfo($zip)).Length)) } catch { }
    Log (T 'rp_done' $zip)
    Log (T 'rp_autodelete')
    if (-not $script:Headless) { Show-ReportDialog $zip }
    return $zip
}

function Open-Mailto([string]$to, [string]$subject, [string]$zipName) {
    $body = T 'rp_body' $zipName "`r`n"
    $uri = 'mailto:' + $to + '?subject=' + [Uri]::EscapeDataString($subject) + '&body=' + [Uri]::EscapeDataString($body)
    try { Start-Process $uri | Out-Null } catch { Log (T 'err' $_.Exception.Message) }
}

function Show-ReportDialog([string]$zip) {
    $ver = Get-DllVersionString $script:DllPath
    if (-not $ver) { $ver = $script:LauncherVersion }
    $name = Split-Path -Leaf $zip
    $f = New-Object System.Windows.Forms.Form
    $f.Text = (T 'rp_title')
    $f.Size = New-Object System.Drawing.Size(540, 400)
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = Get-UiFont 9
    if (Test-Path $script:IconPath) { try { $f.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { } }
    $lbl = New-Object System.Windows.Forms.Label
    # v0.5.5: says how many Aegis evidence records went in (and what they hold); a short line when there were none
    $evText = if ($script:ReportEvidenceCount -gt 0) { T 'rp_ev' $script:ReportEvidenceCount } else { T 'rp_ev_none' }
    $lbl.Text = (T 'rp_msg' ([Environment]::NewLine) $name $script:MailBug $script:MailReq) + [Environment]::NewLine + [Environment]::NewLine + $evText
    $lbl.Location = New-Object System.Drawing.Point(16, 12)
    $lbl.Size = New-Object System.Drawing.Size(500, 262)
    $f.Controls.Add($lbl)
    $y = 280
    $mk = {
        param($text, $x, $w, $onClick)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, 32)
        $b.Add_Click($onClick)
        $f.Controls.Add($b)
    }
    & $mk (T 'rp_mail_bug') 16 160 ({ Open-Mailto $script:MailBug (T 'rp_subject_bug' $ver) $name }.GetNewClosure())
    & $mk (T 'rp_mail_req') 184 160 ({ Open-Mailto $script:MailReq (T 'rp_subject_req' $ver) $name }.GetNewClosure())
    & $mk (T 'rp_open') 352 160 ({ Start-Process explorer.exe -ArgumentList ('/select,"' + $zip + '"') | Out-Null }.GetNewClosure())
    $close = New-Object System.Windows.Forms.Button
    $close.Text = (T 'rp_close'); $close.Location = New-Object System.Drawing.Point(352, 320); $close.Size = New-Object System.Drawing.Size(160, 32)
    $close.DialogResult = 'OK'
    $f.Controls.Add($close)
    $f.AcceptButton = $close
    [void]$f.ShowDialog()
}

# ---------- status ----------
function Get-StatusLines {
    $steamVer = Get-GameVersion $script:Steam
    $info = Get-InstallInfo
    $modVer = $info.gameVer
    $steamRun = Steam-Running
    $script:SteamVer = $steamVer; $script:ModVer = $modVer
    $script:Installed = ($info.exe -and $info.bep -and $info.dll -and -not (Test-ModExtractionPending))
    $script:GameVersionsKnown = [bool]($steamVer -and $modVer)
    $state = Load-State
    $script:CopyPending = Test-GameCopyPending $modVer $state
    $script:NeedsUpdate = [bool]($script:CopyPending -or ($script:GameVersionsKnown -and ($steamVer -ne $modVer)))
    $unk = T 'v_unknown'
    $L = @()
    if ($script:DevMode) {
        $builtFor = if ($state) { $state.lastBuiltGameVersion } else { $null }
        $sdkOk = Test-Path $script:Dotnet
        $script:NeedsRebuild = [bool](($modVer -and ($builtFor -ne $modVer)) -or (-not $info.dll))
        $L += (Pad (T 'st_steam') 26) + ': ' + $(if ($steamVer) { $steamVer } else { $unk })
        $L += (Pad (T 'st_mod') 26) + ': ' + $(if ($modVer) { $modVer } else { $unk })
        $L += (Pad (T 'st_dll') 26) + ': ' + $(if (Test-ModExtractionPending) { T 'v_mod_repair' } elseif ($info.dll) { $info.dllVer + '  ' + $info.dllTime } else { T 'v_none' }) + $(if ($builtFor) { '  ' + (T 'v_for' $builtFor) } else { '' })
        $L += (Pad 'BepInEx / interop' 26) + ': ' + $(if ($info.bep) { T 'v_ok' } else { T 'v_none' }) + ' / ' + $(if ($info.interop) { T 'v_ok' } else { T 'v_pending' })
        $L += (Pad (T 'st_sdk') 26) + ': ' + $(if ($sdkOk) { T 'v_ok' } else { T 'v_none' })
    } else {
        $script:NeedsRebuild = $false
        $L += (Pad (T 'st_steam') 26) + ': ' + $(if ($script:Steam) { if ($steamVer) { $steamVer } else { $unk } } else { T 'v_notfound' })
        $L += (Pad (T 'st_mod') 26) + ': ' + $(if ($info.exe) { if ($modVer) { $modVer } else { $unk } } else { T 'v_none' })
        $L += (Pad (T 'st_bep') 26) + ': ' + $(if ($info.bep) { $info.bepVer + $(if ($info.bepOk) { '  ' + (T 'v_ok') } else { '  ' + (T 'v_needs') }) } else { T 'v_none' })
        $L += (Pad (T 'st_dll') 26) + ': ' + $(if (Test-ModExtractionPending) { T 'v_mod_repair' } elseif ($info.dll) { $info.dllVer + '  ' + $info.dllTime } else { T 'v_none' })
        $L += (Pad (T 'st_interop') 26) + ': ' + $(if ($info.interop) { T 'v_ok' } else { T 'v_pending' })
    }
    # v0.5.5 required update: shown only when the signed definitions file has a minimum version
    $script:UpdFloor = Get-UpdateFloor
    $script:NeedsModUpdate = $false
    if ($script:UpdFloor -and -not (Test-ModExtractionPending)) {
        $iv = ConvertTo-ModVersion $info.dllVer
        $below = [bool]($iv -and (Compare-ModVersion $iv $script:UpdFloor.ver) -lt 0)
        $script:NeedsModUpdate = $below
        $L += (Pad (T 'rq_status_label') 26) + ': ' + $(if ($below) { T 'rq_status_below' $script:UpdFloor.floor } else { T 'rq_status_ok' $script:UpdFloor.floor }) + $(if ($script:UpdFloor.test) { T 'rq_test' } else { '' })
    }
    $L += (Pad (T 'st_client') 26) + ': ' + $(if ($steamRun) { T 'v_running' } else { T 'v_stopped' })
    return $L
}

function Refresh-Status {
    $lines = Get-StatusLines
    $savedWarning = Load-State
    $script:InstallWarning = if ($savedWarning) { [string]$savedWarning.installWarning } else { '' }
    if (-not $script:StatusLabel) { return }
    $script:StatusLabel.Text = ($lines -join [Environment]::NewLine)
    if (Test-ModExtractionPending) { $script:AlertLabel.Text = (T 'v_mod_repair'); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
    elseif ($script:CopyPending) { $script:AlertLabel.Text = (T 'al_copypending'); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
    elseif ($script:DevMode) {
        if ($script:NeedsUpdate) { $script:AlertLabel.Text = (T 'al_update' $script:ModVer $script:SteamVer); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
        elseif ($script:NeedsRebuild) { $script:AlertLabel.Text = (T 'al_rebuild'); $script:AlertLabel.ForeColor = [Drawing.Color]::DarkOrange }
        elseif (-not $script:GameVersionsKnown) { $script:AlertLabel.Text = (T 'al_gameunknown_dev'); $script:AlertLabel.ForeColor = [Drawing.Color]::DarkOrange }
        else { $script:AlertLabel.Text = (T 'al_ok_dev'); $script:AlertLabel.ForeColor = [Drawing.Color]::ForestGreen }
    } else {
        if (-not $script:Installed) { $script:AlertLabel.Text = (T 'al_notinstalled'); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
        else {
            $dll = Join-Path $script:Modded 'winhttp.dll'
            $core = Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'
            $key = Get-BepStatusKey ([IO.File]::Exists($dll)) (Get-PeArch $dll) ([IO.File]::Exists((Join-Path $script:Modded 'doorstop_config.ini'))) (Get-PeArch (Join-Path $script:Modded 'Among Us.exe')) (Get-ProductVer $core) (Test-FileFingerprint $dll $script:DoorstopBytes $script:DoorstopSha256)
            $key = Get-StatusAlertKey $key $script:NeedsModUpdate $script:InstallWarning $script:NeedsUpdate $script:GameVersionsKnown
            if ($key -eq 'rq_alert') { $script:AlertLabel.Text = (T $key (Get-DllVersionString $script:DllPath) $script:UpdFloor.floor); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
            elseif ($key -eq 'la_doorstop_diff') { $script:AlertLabel.Text = (T $key); $script:AlertLabel.ForeColor = [Drawing.Color]::DarkOrange }
            elseif ($key -eq $script:InstallWarning -and $script:InstallWarning) { $script:AlertLabel.Text = (T $key $script:Here (T 'btn_check')); $script:AlertLabel.ForeColor = [Drawing.Color]::DarkOrange }
            elseif ($key -eq 'al_gameupdated') { $script:AlertLabel.Text = (T $key $script:ModVer $script:SteamVer); $script:AlertLabel.ForeColor = [Drawing.Color]::DarkOrange }
            elseif ($key -eq 'al_ok') { $script:AlertLabel.Text = (T $key); $script:AlertLabel.ForeColor = [Drawing.Color]::ForestGreen }
            else { $script:AlertLabel.Text = (T $key); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick }
        }
    }
    Update-LogSizeLabel
}

# ---------- developer actions (build / update from source) ----------
function Invoke-Build {
    if (-not (Test-Path $script:Dotnet)) { Log (T 'sdk_missing' $script:Dotnet); return $false }
    $env:DOTNET_ROOT = Split-Path -Parent $script:Dotnet
    $env:PATH = (Split-Path -Parent $script:Dotnet) + ';' + $env:PATH
    $out = Join-Path $env:TEMP 'pocketroles-build.log'
    Remove-FileQuiet $out
    Log 'PocketRoles をビルドしています (1〜2 分)...'
    $p = Start-Process -FilePath $script:Dotnet -ArgumentList 'build','-c','Release' -WorkingDirectory $script:Src -RedirectStandardOutput $out -WindowStyle Hidden -PassThru
    [void](Wait-Proc $p)
    $text = if (Test-Path $out) { Get-Content $out -Encoding Default } else { @() }
    $errors = $text | Where-Object { $_ -match 'error CS|error MSB|エラー CS|エラー MSB' } | Select-Object -Unique
    if ($p.ExitCode -eq 0 -and (Test-Path $script:DllPath)) {
        Log 'ビルド成功。PocketRoles.dll を BepInEx\plugins に配置しました。'
        Save-AegisFingerprint
        $modVer = Get-GameVersion $script:Modded
        if ($modVer) { Save-State $modVer }
        return $true
    }
    Log ('ビルド失敗 (exit ' + $p.ExitCode + ')。ゲームの API が変わった可能性があります。')
    foreach ($e in ($errors | Select-Object -First 8)) { Log ('  ' + $e) }
    Log 'エラー内容を添えて「PocketRoles をアップデート対応して」と Claude に依頼してください。'
    return $false
}

function Invoke-Update {
    if (Game-Running) { Log (T 'game_running'); return $false }
    if (-not $script:Steam -or -not (Test-Path (Join-Path $script:Steam 'Among Us.exe'))) { Log (T 'in_steam_notfound'); return $false }
    if (-not (Steam-Running)) { Log 'Steam を起動してから更新してください (interop 生成にゲームの起動が必要です)。'; return $false }

    Log '=== 更新開始 ==='
    Log '[1/4] Steam 版のゲームファイルを mod 用コピーへコピー...'
    if (-not (Copy-GameFiles $script:Steam $script:Modded)) { return $false }

    Log '[2/4] 古い interop / cache を削除...'
    Clear-Interop

    Log '[3/4] ゲームを起動して interop を生成します (1〜3 分。自動で閉じます)...'
    # keep the previous session before the log is removed (v0.5.5 review: a log that could not be archived is moved aside, never deleted)
    if (Save-GameLog) { Remove-FileQuiet $script:LogPath } else { Move-GameLogAside }
    if (Test-GameCopyPending (Get-GameVersion $script:Modded) (Load-State)) { Log (T 'al_copypending'); return $false }
    $game = Start-Process -FilePath (Join-Path $script:Modded 'Among Us.exe') -WorkingDirectory $script:Modded -PassThru
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $done = $false
    while ($sw.Elapsed.TotalSeconds -lt 420) {
        Pump
        Start-Sleep -Milliseconds 500
        if ($game.HasExited) { break }
        if ((Test-Path (Join-Path $script:Modded 'BepInEx\interop\Assembly-CSharp.dll')) -and (Test-Path $script:LogPath)) {
            $tail = Get-Content $script:LogPath -Tail 30 -ErrorAction SilentlyContinue
            if ($tail -match 'Chainloader startup complete') { $done = $true; break }
        }
    }
    if (-not $game.HasExited) { Start-Sleep -Seconds 5; Stop-Process -Id $game.Id -Force -ErrorAction SilentlyContinue }
    if (-not $done -and -not (Test-Path (Join-Path $script:Modded 'BepInEx\interop\Assembly-CSharp.dll'))) {
        Log 'interop が生成されませんでした。BepInEx\LogOutput.log を確認してください。'
        return $false
    }
    Log 'interop 生成完了。'

    Log '[4/4] PocketRoles を再ビルド...'
    $ok = Invoke-Build
    Refresh-Status
    if ($ok) { Log '=== 更新完了。「mod 付きで起動」で遊べます ===' }
    return $ok
}

# ---------- required update (v0.5.5, 2026-09-22 owner decision 「アップデート必須」) ----------
# The signed definitions file's [update] minmod: a PocketRoles below it cannot create rooms (the mod refuses), and 「起動」
# offers only 「アップデート」 (or plain Among Us from Steam; no "play anyway"). The floor is read as the tray app
# (%LOCALAPPDATA%\PocketRoles\Aegis\update-floor.txt, from its signature-verified file) and the mod itself
# (BepInEx\PocketRoles\update-required.txt, from its own verified cache) last wrote it: the file of the newer definitions
# version counts (the higher floor when both are of the same version). These plain files only gate this launcher; the mod
# enforces the floor from its own verified cache. Versions compare as the mod compares them (src\Net\RuleScope.cs, the "cmp"
# lines of tests\aegis-scope-vectors.txt): up to 4 numbers, a "-suffix" build below its base version, the part from '+'
# dropped (not Normalize-Version: 3 parts, no pre-release).
function ConvertTo-ModVersion([string]$s) {
    if (-not $s) { return $null }
    $s = $s.Trim()
    $plus = $s.IndexOf('+'); if ($plus -ge 0) { $s = $s.Substring(0, $plus) }
    $pre = $false
    $dash = $s.IndexOf('-'); if ($dash -ge 0) { $pre = $true; $s = $s.Substring(0, $dash) }
    $m = [regex]::Match($s, '^[vV]?([0-9]{1,9}(\.[0-9]{1,9}){0,3})$')
    if (-not $m.Success) { return $null }
    $parts = @($m.Groups[1].Value -split '\.')
    $p = @(0, 0, 0, 0)
    for ($i = 0; $i -lt $parts.Count; $i++) { $p[$i] = [int]$parts[$i] }
    return [pscustomobject]@{ P = $p; Pre = $pre }
}

# -1 / 0 / 1
function Compare-ModVersion($a, $b) {
    for ($i = 0; $i -lt 4; $i++) { if ($a.P[$i] -ne $b.P[$i]) { if ($a.P[$i] -lt $b.P[$i]) { return -1 } else { return 1 } } }
    if ($a.Pre -ne $b.Pre) { if ($a.Pre) { return -1 } else { return 1 } }
    return 0
}

function Read-FloorFile([string]$path) {
    try {
        if (-not (Test-Path -LiteralPath $path)) { return $null }
        $t = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
        $r = @{ floor = ''; defs = 0; test = $false }
        $m = [regex]::Match($t, '(?m)^defs=([0-9]{1,9})\r?$'); if ($m.Success) { $r.defs = [int]$m.Groups[1].Value }
        $m = [regex]::Match($t, '(?m)^minmod=([0-9][0-9.]*)\r?$'); if ($m.Success) { $r.floor = $m.Groups[1].Value }
        $r.test = [regex]::IsMatch($t, '(?m)^test=1\r?$')
        return $r
    } catch { return $null }
}

# the floor to meet: @{ floor = '0.5.6'; ver; defs; test } or $null (none, or no file yet)
function Get-UpdateFloor {
    $files = @((Join-Path $env:LOCALAPPDATA 'PocketRoles\Aegis\update-floor.txt'), (Join-Path $script:Modded 'BepInEx\PocketRoles\update-required.txt'))
    $cands = @()
    foreach ($p in $files) { $r = Read-FloorFile $p; if ($r) { $cands += $r } }
    if ($cands.Count -eq 0) { return $null }
    $maxDefs = ($cands | ForEach-Object { $_.defs } | Measure-Object -Maximum).Maximum
    $best = $null
    foreach ($r in $cands) {
        if ($r.defs -ne $maxDefs -or -not $r.floor) { continue }
        $v = ConvertTo-ModVersion $r.floor
        if (-not $v) { continue }
        if (-not $best -or (Compare-ModVersion $v $best.ver) -gt 0) { $best = @{ floor = $r.floor; ver = $v; defs = $r.defs; test = $r.test } }
    }
    return $best
}

# the API's rate limit (60 requests an hour per IP; a school or shared IP can use it up): the latest release from the
# redirect of the releases page instead (not rate-limited). The asset name is the one build-release.ps1 gives it.
function Get-LatestReleaseByRedirect {
    $r = @{ ok = $false; error = ''; status = 0 }
    try {
        $req = [Net.HttpWebRequest]::Create('https://github.com/' + $script:Repo + '/releases/latest')
        $req.AllowAutoRedirect = $false
        $req.Method = 'HEAD'
        $req.UserAgent = $script:UserAgent
        $req.Timeout = 15000
        $resp = $req.GetResponse()
        try { $loc = [string]$resp.Headers['Location'] } finally { $resp.Close() }
        $m = [regex]::Match($loc, '/releases/tag/([^/?#]+)$')
        if (-not $m.Success) { $r.error = 'redirect: ' + $loc; return $r }
        $tag = [Uri]::UnescapeDataString($m.Groups[1].Value)
        $ver = $tag -replace '^[vV]', ''
        if ($ver -notmatch '^[0-9][0-9A-Za-z.\-]*$') { $r.error = 'tag: ' + $tag; return $r }
        $r.tag = $tag
        $r.version = Normalize-Version $tag
        $r.assetName = 'PocketRoles-' + $ver + '.zip'
        $r.assetUrl = 'https://github.com/' + $script:Repo + '/releases/download/' + $tag + '/' + $r.assetName
        $r.assetKey = 'gh:' + $r.assetName + ':tag:' + $tag
        $r.ok = [bool]$r.version
    } catch [Net.WebException] {
        $resp = $_.Exception.Response
        if ($resp) { try { $r.status = [int]$resp.StatusCode } catch { } }
        $r.error = $_.Exception.Message
    } catch { $r.error = $_.Exception.Message }
    return $r
}

# 'update' | 'vanilla' | 'cancel': the only ways on (no "play anyway")
function Show-RequiredUpdateDialog([string]$msg) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = (T 'rq_title')
    $f.ClientSize = New-Object System.Drawing.Size(520, 230)
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = Get-UiFont 9
    if (Test-Path $script:IconPath) { try { $f.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { } }
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $msg
    $lbl.Location = New-Object System.Drawing.Point(16, 14)
    $lbl.Size = New-Object System.Drawing.Size(488, 156)
    $f.Controls.Add($lbl)
    $mk = {
        param($text, $x, $w, $result)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, 182); $b.Size = New-Object System.Drawing.Size($w, 34)
        $b.DialogResult = $result
        $f.Controls.Add($b)
        return $b
    }
    $upd = & $mk (T 'rq_update') 16 150 'Yes'
    $upd.Font = Get-UiFont 9 ([System.Drawing.FontStyle]::Bold)
    [void](& $mk (T 'rq_vanilla') 176 200 'No')
    $cancel = & $mk (T 'rq_cancel') 386 118 'Cancel'
    $f.AcceptButton = $upd
    $f.CancelButton = $cancel
    $r = $f.ShowDialog()
    $f.Dispose()
    if ($r -eq 'Yes') { return 'update' }
    if ($r -eq 'No') { return 'vanilla' }
    return 'cancel'
}

# $true: go on with the launch; $false: stop (after the update, or plain Among Us, or cancel)
function Test-RequiredUpdate {
    $fl = Get-UpdateFloor
    if (-not $fl) { return $true }
    $instText = Get-DllVersionString $script:DllPath
    $inst = ConvertTo-ModVersion $instText
    if (-not $inst -or (Compare-ModVersion $inst $fl.ver) -ge 0) { return $true }
    # review: the numbers alone go into the sentences; with the test setting one line at the end says so (not 「v0.5.6（テスト）」)
    $testTag = if ($fl.test) { T 'rq_test' } else { '' }
    $testLine = if ($fl.test) { [Environment]::NewLine + [Environment]::NewLine + (T 'rq_testnote') } else { '' }
    if ($script:DevMode) { Log ((T 'rq_dev' $fl.floor $instText) + $testTag); return $true }
    $msg = (T 'rq_msg' $instText $fl.floor ([Environment]::NewLine)) + $testLine
    if ($script:Headless) { Log $msg; return $false }
    $choice = Show-RequiredUpdateDialog $msg
    if ($choice -eq 'vanilla') { Start-Process ('steam://rungameid/' + $script:SteamAppId) | Out-Null; Log (T 'la_vanilla'); return $false }
    if ($choice -ne 'update') { return $false }
    if (Game-Running) { Log (T 'game_running'); return $false }
    Log ((T 'rq_updating' $fl.floor) + $testTag)
    $rel = Get-LatestRelease
    if (-not $rel.ok -and ($rel.status -eq 403 -or $rel.status -eq 429)) { Log-ReleaseError $rel; Log (T 'rq_redirect'); $rel = Get-LatestReleaseByRedirect }
    if ($rel.ok) {
        # never install a release below the floor, never downgrade: the author's floor may be ahead of every release
        $rv = ConvertTo-ModVersion $rel.tag
        # the one way on with a PocketRoles below the floor (owner decision pending): the mod itself refuses to create rooms
        if ($rv -and (Compare-ModVersion $rv $fl.ver) -lt 0) { Show-Info ((T 'rq_norelease' $fl.floor) + $testLine); return $true }
        if (-not (Test-ModCurrent (Normalize-Version $instText) $rel.version $rel.assetKey)) {
            if (Install-ModRelease $rel) { Update-State @{ modSource = $rel.assetKey } }
        }
    } else {
        Log-ReleaseError $rel
        # the same local sources as the install (Step-Mod), only when they meet the floor
        $local = Find-LocalModZip
        if ($local) {
            $localVersion = Get-LocalModZipVersion $local
            if (-not $localVersion) { Log (T 'in_local_unknown' $local) }
            $lv = if ($localVersion) { ConvertTo-ModVersion ([string]$localVersion) } else { $null }
            if ($lv -and (Compare-ModVersion $lv $fl.ver) -ge 0) {
                Log (T 'in_mod_local' $local)
                if (Install-ModZip $local ([string]$localVersion)) { Update-State @{ modSource = (Get-FileSourceKey 'zip' $local) } }
            }
        }
        $now = ConvertTo-ModVersion (Get-DllVersionString $script:DllPath)
        $localDll = Find-LocalModDll
        if ($localDll -and (-not $now -or (Compare-ModVersion $now $fl.ver) -lt 0)) {
            $lv = ConvertTo-ModVersion (Get-DllVersionString $localDll)
            if ($lv -and (Compare-ModVersion $lv $fl.ver) -ge 0) {
                if (Install-ModDir $localDll) { Update-State @{ modSource = (Get-FileSourceKey 'dll' $localDll) } }
            }
        }
    }
    $instText = Get-DllVersionString $script:DllPath
    $inst = ConvertTo-ModVersion $instText
    if ($inst -and (Compare-ModVersion $inst $fl.ver) -ge 0) { Log (T 'rq_done' $instText); Refresh-Status; return $true }
    Show-Info (T 'rq_fail')
    return $false
}

# ---------- launch ----------
function Test-AegisPreLaunch {
    # v0.5.4: Aegis scans again right before the start; exit code 3 = a cheat-related problem (the start is stopped).
    # Aegis missing or failing never blocks the game.
    $a = Join-Path $script:Here 'aegis\Aegis.ps1'
    if (-not (Test-Path $a)) { return $true }
    try {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $a + '"'), '-PreLaunch',
                     '-GameDir', ('"' + $script:Modded + '"'), '-Lang', $script:Lang)
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden -PassThru
        $deadline = (Get-Date).AddSeconds(60)
        while (-not $p.HasExited -and (Get-Date) -lt $deadline) { Pump; Start-Sleep -Milliseconds 100 }
        if (-not $p.HasExited) { return $true }
        if ($p.ExitCode -ne 3) { return $true }
        $script:AegisBlockLines = @()
        $r = Join-Path $env:LOCALAPPDATA 'PocketRoles\Aegis\prelaunch-result.txt'
        # v0.5.5 review: the file names are for the dialog only; the file is removed once it has been read (launcher.log keeps a count)
        if (Test-Path $r) {
            $script:AegisBlockLines = @(Get-Content -LiteralPath $r -Encoding UTF8 | Where-Object { $_ })
            try { Remove-Item -LiteralPath $r -Force -ErrorAction SilentlyContinue } catch { }
        }
        return $false
    } catch { Log ('Aegis: ' + $_.Exception.Message); return $true }
}

function Invoke-Launch {
    if (Test-ModExtractionPending) { Show-Info (Get-ModRepairMessage); return }
    if (Game-Running) { $msg = T 'la_running' (T 'btn_launch'); Log $msg; if (-not $script:Headless) { Show-Info $msg }; return }
    [void](Get-StatusLines)
    if (-not $script:DevMode -and [IO.File]::Exists($script:DllPath) -and -not [IO.File]::Exists((Join-Path $script:Modded 'winhttp.dll'))) { Show-Info (T 'la_missing_winhttp'); return }
    if (-not $script:DevMode -and -not $script:Installed) { $msg = T 'la_notinstalled'; $old = Load-State; if (-not [IO.File]::Exists($script:DllPath) -and (($old -and $old.installedVersion) -or [IO.File]::Exists((Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll')))) { $msg += ' ' + (T 'la_missing_mod') }; Show-Info $msg; return }
    if (-not $script:DevMode -and -not (Test-InstalledModDll)) { Show-Info (Get-ModInvalidMessage); return }
    if (-not (Steam-Running)) { Show-Info (T 'la_steam'); return }
    if ($script:CopyPending) {
        # 通常の版違いと違い、「いいえ」で混在したコピーを起動することはできない。
        if (Ask-YesNo (T 'sync_retry_q')) {
            if ($script:DevMode) { [void](Invoke-Update) } else { [void](Sync-GameCopy) }
        }
        return
    }
    if ($script:DevMode) {
        if ($script:NeedsUpdate) {
            $r = [System.Windows.Forms.MessageBox]::Show((T 'la_update_q'), 'PocketRoles Launcher', 'YesNoCancel', 'Question')
            if ($r -eq 'Cancel') { return }
            if ($r -eq 'Yes') { if (-not (Invoke-Update)) { return } }
        } elseif ($script:NeedsRebuild) {
            if (Ask-YesNo (T 'la_rebuild_q')) { if (-not (Invoke-Build)) { return } }
        }
    } elseif ($script:NeedsUpdate) {
        $r = [System.Windows.Forms.MessageBox]::Show((T 'sync_q' $script:ModVer $script:SteamVer), 'PocketRoles Launcher', 'YesNoCancel', 'Question')
        if ($r -eq 'Cancel') { return }
        if ($r -eq 'Yes') { if (-not (Sync-GameCopy)) { return } }
    }
    # v0.5.5 required update: below the signed file's minimum version only 「アップデート」 (or plain Among Us) goes on
    if (-not (Test-RequiredUpdate)) { Refresh-Status; return }
    if (-not (Test-InstalledModDll)) { Show-Info (Get-ModInvalidMessage); return }
    if (-not $script:DevMode) {
        if (-not (Test-BepMarker)) { Show-Info (T 'la_bep_repair'); return }
        $winhttp = Join-Path $script:Modded 'winhttp.dll'
        $decision = Get-LaunchBepDecision ([IO.File]::Exists($winhttp)) (Get-PeArch $winhttp) ([IO.File]::Exists((Join-Path $script:Modded 'doorstop_config.ini'))) (Get-PeArch (Join-Path $script:Modded 'Among Us.exe'))
        if ($decision -ne 'skip') { if (-not [IO.File]::Exists($winhttp)) { Show-Info (T 'la_missing_winhttp') } elseif ($decision -eq 'exe32') { Show-Info (T 'al_exe32') } elseif ((Get-PeArch $winhttp) -eq '32') { Show-Info (T 'al_arch') } else { Show-Info (T 'la_bep_repair') }; return }
        try { $copyDecision = Get-CopyBepDecision } catch { Show-Info (T 'in_ini_read_error'); return }
        if (($copyDecision -ne 'skip' -or -not (Test-FileFingerprint $winhttp $script:DoorstopBytes $script:DoorstopSha256)) -and -not (Ask-YesNo (T 'la_bep_continue'))) { return }
    }
    if (-not (Test-Path (Join-Path $script:Modded 'BepInEx\interop\Assembly-CSharp.dll'))) { Log (T 'in_firstrun') }
    if (-not (Test-AegisPreLaunch)) {
        # v0.5.5 review: launcher.log (and the log box) get a count only; the names of what was found stay in the dialog
        Log ('Aegis: launch stopped (' + @($script:AegisBlockLines).Count + ' items)')
        if (-not $script:Headless) {
            $msg = (T 'la_aegis_block')
            foreach ($line in $script:AegisBlockLines) { $msg += "`n・" + $line }
            [void][System.Windows.Forms.MessageBox]::Show($msg, 'PocketRoles Launcher')
        }
        return
    }
    [void](Save-GameLog)   # v0.5.5: BepInEx overwrites LogOutput.log when the game starts; keep the previous session first
    if (Test-GameCopyPending (Get-GameVersion $script:Modded) (Load-State)) { Show-Info (T 'al_copypending'); return }
    Log (T 'la_start')
    if ($Windowed) {
        # Unity の起動引数: フルスクリーン解除 + サイズ指定 (前回の設定に関係なくウィンドウで開く)
        Start-Process -FilePath (Join-Path $script:Modded 'Among Us.exe') -WorkingDirectory $script:Modded -ArgumentList '-screen-fullscreen 0 -screen-width 1600 -screen-height 900' | Out-Null
        Log 'ウィンドウモード (1600x900) で起動しました'
    } else {
        Start-Process -FilePath (Join-Path $script:Modded 'Among Us.exe') -WorkingDirectory $script:Modded | Out-Null
    }
    Log (T 'la_started')
    Log (T 'in_howto' $script:Modded (T 'btn_vanilla_friend'))
}

function Open-File([string]$path, [string]$what) {
    if (Test-Path $path) { Start-Process notepad.exe -ArgumentList ('"' + $path + '"') | Out-Null }
    else { Log (T 'op_notfound' $what $path) }
}

function Get-ReadmePath {
    $base = if ($script:DevMode) { $script:Src } else { $script:Modded }
    $names = @('README.md')
    if ($script:Lang -eq 'zh-CN') { $names = @('README.zh-CN.md', 'README.md') }
    elseif ($script:Lang -eq 'en') { $names = @('README.en.md', 'README.md') }
    foreach ($n in $names) { $p = Join-Path $base $n; if (Test-Path $p) { return $p } }
    return (Join-Path $base 'README.md')
}

# ---------- language ----------
$script:LangCodes = @('ja', 'zh-CN', 'en')
$script:LangNames = @('日本語', '中文 (简体)', 'English')
function Detect-Lang {
    if ($Language -and ($script:LangCodes -contains $Language)) { return $Language }
    if ($Action -eq 'SelfTest') { return 'ja' }
    $st = Load-State
    if ($st -and $st.lang -and ($script:LangCodes -contains [string]$st.lang)) { return [string]$st.lang }
    $c = (Get-UICulture).Name
    if ($c -like 'ja*') { return 'ja' }
    if ($c -like 'zh*') { return 'zh-CN' }
    return 'en'
}
$script:Lang = Detect-Lang

# Self-test must bypass startup housekeeping before any real log or game path can be changed.
function Initialize-LauncherStartup {
    if ($Action -eq 'SelfTest') { return }
    try { if ((Test-Path $script:LauncherLog) -and ((Get-Item $script:LauncherLog).Length -gt 1MB)) { [IO.File]::Delete($script:LauncherLog) } } catch { }
    $script:Steam = Find-SteamAmongUs
}
Initialize-LauncherStartup

# ---------- v0.5.5 -Action SelfTest (no window, no game, no network; only a new folder in %TEMP%) ----------
# The 90-day evidence window of the report zip, the backing lines kept before a 30-day log is deleted, and the one-player
# evidence zip. -Fixture: the backing-lines fixture of the mod's headless test (the same lines as AegisPrivacyCore).
function Invoke-LauncherSelfTest {
    $fails = 0; $passes = 0
    $check = { param([bool]$ok, [string]$what) if ($ok) { $script:StPass++ } else { $script:StFail++; [Console]::WriteLine('FAIL: ' + $what) } }
    $script:StPass = 0; $script:StFail = 0
    $root = Join-Path ([IO.Path]::GetTempPath()) ('PocketRolesLauncherSelfTest-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $savedSelfTestPaths = @($script:Modded, $script:Steam, $script:SteamOverride, $script:Desktop, $script:Cache, $script:LauncherLog, $script:StateFile, $script:LogPath, $script:LogArchiveDir, $script:DllPath, $script:CfgPath, $env:LOCALAPPDATA)
    try {
        # everything this test touches lives under $root (review 2026-09-23: the Steam folder too, or Get-SystemSummary reads
        # the real install through the registry while the owner may be playing)
        $script:Modded = Join-Path $root 'game'
        $script:Steam = Join-Path $root 'steam'
        $script:SteamOverride = $script:Steam
        $script:Desktop = Join-Path $root 'desktop'
        $script:Cache = Join-Path $root 'cache'
        $script:LauncherLog = Join-Path $root 'launcher.log'
        $script:StateFile = Join-Path $root 'launcher-state.json'
        $script:LogPath = Join-Path $script:Modded 'BepInEx\LogOutput.log'
        $script:LogArchiveDir = Join-Path $script:Modded 'BepInEx\PocketRoles\logs'
        $script:DllPath = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
        $script:CfgPath = Join-Path $script:Modded 'BepInEx\config\jp.pocketroles.mod.cfg'
        $env:LOCALAPPDATA = Join-Path $root 'localappdata'
        $evDir = Get-EvidenceDir
        foreach ($d in @($evDir, $script:LogArchiveDir, $script:Desktop, $script:Cache)) { [void][IO.Directory]::CreateDirectory($d) }
        # Simulate the normal log location without ever pointing at the user's actual log.
        $fakeRealLog = Join-Path $root 'normal-location\launcher.log'
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $fakeRealLog))
        $largeLog = New-Object byte[] (1MB + 1); $largeLog[0] = 42; $largeLog[$largeLog.Length - 1] = 43
        [IO.File]::WriteAllBytes($fakeRealLog, $largeLog)
        $testLog = $script:LauncherLog
        try {
            $script:LauncherLog = $fakeRealLog
            Initialize-LauncherStartup
            $afterLog = [IO.File]::ReadAllBytes($fakeRealLog)
            & $check ($afterLog.Length -eq $largeLog.Length -and $afterLog[0] -eq 42 -and $afterLog[$afterLog.Length - 1] -eq 43) 'FIX3jc: self-test startup leaves large normal log intact'
        } finally { $script:LauncherLog = $testLog }
        [IO.File]::WriteAllText($script:StateFile, '{ "lang": "zh-CN" }')
        $expectedSelfTestLang = if ($Language -and ($script:LangCodes -contains $Language)) { $Language } else { 'ja' }
        & $check ((Detect-Lang) -eq $expectedSelfTestLang -and $script:Lang -eq $expectedSelfTestLang) 'FIX3ka: self-test language ignores state file'
        [IO.File]::WriteAllText($script:StateFile, '{ "lastBuiltAt": "2026-09-01T00:00:00Z" }')
        $utf8 = New-Object Text.UTF8Encoding($false)

        # FIX1: only small test files beneath the self-test root; no install, network, UI or process launch.
        $makePe = { param([string]$name, [int]$machine, [int]$offset = 64)
            $bytes = New-Object byte[] 80; $bytes[0] = 0x4d; $bytes[1] = 0x5a
            [Array]::Copy([BitConverter]::GetBytes([uint32]$offset), 0, $bytes, 60, 4)
            if ($offset -eq 64) { $bytes[64] = 0x50; $bytes[65] = 0x45; [Array]::Copy([BitConverter]::GetBytes([uint16]$machine), 0, $bytes, 68, 2) }
            $file = Join-Path $root $name; [IO.File]::WriteAllBytes($file, $bytes); return $file
        }
        $p64 = & $makePe 'pe64.bin' 0x8664
        $p32 = & $makePe 'pe32.bin' 0x014c
        $outside = & $makePe 'outside.bin' 0x8664 4096
        $bad = Join-Path $root 'bad.bin'; [IO.File]::WriteAllBytes($bad, (New-Object byte[] 80))
        $short = Join-Path $root 'short.bin'; [IO.File]::WriteAllBytes($short, [byte[]]@(0x4d,0x5a))
        foreach ($case in @(@($p64,'64'), @($p32,'32'), @($bad,'invalid'), @($short,'invalid'), @($outside,'invalid'), @((Join-Path $root 'absent.bin'),'unknown'))) {
            & $check ((Get-PeArch $case[0]) -eq $case[1]) ('FIX1: PE ' + (Split-Path -Leaf $case[0]))
        }
        foreach ($case in @(
            @('6.0.0-be.735',$true,'64',$true,'64','skip'),
            @('6.0.0-be.735',$true,'32',$true,'64','repair'),
            @('6.0.0-be.735',$false,'unknown',$true,'64','repair'),
            @('6.0.0-be.735',$true,'64',$false,'64','repair'),
            @('6.0.0-be.735',$true,'32',$true,'32','exe32'),
            @('6.0.0-be.735',$true,'unknown',$true,'64','skip')
        )) { & $check ((Get-BepDecision $case[0] $case[1] $case[2] $case[3] $case[4]) -eq $case[5]) ('FIX1: Bep decision ' + ($case -join '/')) }
        foreach ($lang in @('ja','zh-CN','en')) {
            foreach ($key in @('al_arch','al_exe32','warn_latest','warn_dir','in_howto','la_missing_winhttp','la_missing_mod','folder_missing','la_bep_repair')) {
                & $check ([bool]$script:Strings[$lang][$key]) ('FIX1: string ' + $lang + ' ' + $key)
            }
            $how = $script:Strings[$lang]['in_howto']
            $panel = switch ($lang) { 'ja' { 'パネル' } 'zh-CN' { '面板' } default { 'panel' } }
            & $check ($how.Contains('{0}') -and $how.Contains('{1}') -and $how.Contains('PocketRoles') -and $how.Contains($panel)) ('FIX1: howto ' + $lang)
            $old = switch ($lang) { 'ja' { '左上に "PocketRoles v..." と表示されれば' } 'zh-CN' { '左上角显示 "PocketRoles v..." 即表示' } default { 'when "PocketRoles v..." appears at the top-left' } }
            & $check (-not $script:Strings[$lang]['la_started'].Contains($old)) ('FIX1: started text ' + $lang)
        }
        & $check ($script:LauncherVersion -eq '0.4.2') 'FIX1: launcher version'
        & $check ((Get-BepDecision '6.0.0-be.735' $true 'invalid' $true '64') -eq 'repair') 'FIX3: invalid needs repair'
        & $check ((Get-LaunchBepDecision $true '64' $true '64') -eq 'skip') 'FIX3: version does not block launch'
        & $check ((Get-LaunchBepDecision $true 'invalid' $true '64') -eq 'repair') 'FIX3: invalid blocks launch'
        & $check ((Get-LaunchBepDecision $false 'unknown' $true '64') -eq 'repair') 'FIX3: missing blocks launch'
        & $check ((Get-LaunchBepDecision $true '32' $true '64') -eq 'repair') 'FIX3: 32-bit dll blocks launch'
        & $check ((Get-LaunchBepDecision $true '64' $true '32') -eq 'exe32') 'FIX3: 32-bit game blocks launch'
        & $check ((Test-BepIndexUrl 'https://builds.bepinex.dev/a.zip') -and -not (Test-BepIndexUrl 'http://builds.bepinex.dev/a.zip') -and -not (Test-BepIndexUrl '/a.zip') -and -not (Test-BepIndexUrl 'https://evil@builds.bepinex.dev/a.zip') -and -not (Test-BepIndexUrl 'https://builds.bepinex.dev.evil/a.zip')) 'FIX3: index URL'
        $knownHash = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
        $hashFile = Join-Path $root 'hash.bin'; [IO.File]::WriteAllText($hashFile, 'abc', (New-Object Text.UTF8Encoding($false)))
        & $check ((Test-FileFingerprint $hashFile 3 $knownHash) -and -not (Test-FileFingerprint $hashFile 4 $knownHash) -and -not (Test-FileFingerprint $hashFile 3 ('0' * 64))) 'FIX3: size and SHA-256'
        & $check ((Test-ModSourceEqual 'gh:PocketRoles-0.5.7.zip:tag:v0.5.7' 'gh:PocketRoles-0.5.7.zip:123:date') -and -not (Test-ModSourceEqual 'gh:a:123:date' 'gh:a:124:date') -and -not (Test-ModSourceEqual 'gh:a:tag:v1' 'gh:b:123:date')) 'FIX3: release source comparison'
        & $check ((Get-BepStatusKey $false 'unknown' $true '64' '6.0.0-be.735' $false) -eq 'la_missing_winhttp') 'FIX3: missing status'
        & $check ((Get-BepStatusKey $true '32' $true '64' '6.0.0-be.735' $false) -eq 'al_arch') 'FIX3: architecture status'
        & $check ((Get-BepStatusKey $true '64' $false '64' '6.0.0-be.735' $true) -eq 'la_bep_repair') 'FIX3: missing ini status'
        & $check ((Get-BepStatusKey $true '64' $true '64' 'other' $true) -eq 'la_doorstop_diff') 'FIX3: version warning status'
        $savedModded = $script:Modded
        $script:Modded = Join-Path $root 'bep-case'
        $bepCoreDir = Join-Path $script:Modded 'BepInEx\core'; [void][IO.Directory]::CreateDirectory($bepCoreDir)
        [IO.File]::Copy($p64, (Join-Path $script:Modded 'winhttp.dll'))
        [IO.File]::Copy($p64, (Join-Path $script:Modded 'Among Us.exe'))
        [IO.File]::WriteAllText((Join-Path $script:Modded 'doorstop_config.ini'), "[General]`nenabled=true`ntarget_assembly=winhttp.dll")
        Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyInformationalVersion("6.0.0-be.735")] public class Fix3cBepCore {}' -OutputAssembly (Join-Path $bepCoreDir 'BepInEx.Core.dll')
        & $check ((Get-BepFilesDecision) -eq 'skip' -and (Get-CopyBepDecision) -eq 'repair') 'FIX3c: old DLL and new core without marker requires repair'
        & $check (-not (Complete-BepExtraction 1) -and -not [IO.File]::Exists((Get-BepMarkerPath))) 'FIX3c: extraction failure leaves marker absent'
        & $check ((Complete-BepExtraction 0) -and (Get-CopyBepDecision) -eq 'skip') 'FIX3c: validated extraction creates marker'
        [IO.File]::WriteAllText((Get-BepMarkerPath), 'incomplete')
        & $check ((Get-CopyBepDecision) -eq 'repair') 'FIX3c: incomplete marker prevents skip'
        Clear-BepMarker
        & $check ((Get-CopyBepDecision) -eq 'repair') 'FIX3c: clearing marker prevents skip'
        # Run the actual BepInEx extraction twice with a synthetic local archive and no network.
        $bepTestZip = Join-Path $script:Cache $script:BepZipName
        $za = [IO.Compression.ZipFile]::Open($bepTestZip, [IO.Compression.ZipArchiveMode]::Create)
        try {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, (Join-Path $bepCoreDir 'BepInEx.Core.dll'), 'BepInEx/core/BepInEx.Core.dll')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $p64, 'winhttp.dll')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $p64, 'BepInEx/core/BepInEx.Unity.IL2CPP.Preloader.dll')
            $entry = $za.CreateEntry('doorstop_config.ini'); $writer = New-Object IO.StreamWriter($entry.Open()); try { $writer.Write([char]91 + 'General]' + [Environment]::NewLine + 'enabled=true' + [Environment]::NewLine + 'target_assembly=BepInEx\core\BepInEx.Unity.IL2CPP.Preloader.dll') } finally { $writer.Dispose() }
        } finally { $za.Dispose() }
        $bepCases = & {
            function Test-FileFingerprint { return $true }
            function Get-Text { throw 'network forbidden in self-test' }
            function Download-File { throw 'network forbidden in self-test' }
            function Update-State { }
            function Log([string]$message) { $script:Fix3ibLines += $message }
            $script:Fix3ibLines = @()
            $ini = Join-Path $script:Modded 'doorstop_config.ini'
            $validIni = [char]91 + 'General]' + [Environment]::NewLine + 'enabled=true' + [Environment]::NewLine + 'target_assembly=custom\loader.dll' + [Environment]::NewLine + 'custom_setting=keep'
            [void][IO.Directory]::CreateDirectory((Join-Path $script:Modded 'custom'))
            [IO.File]::WriteAllText((Join-Path $script:Modded 'custom\loader.dll'), 'custom loader')
            [IO.File]::WriteAllText($ini, $validIni)
            $kept = (Step-BepInEx) -and ([IO.File]::ReadAllText($ini) -eq $validIni) -and (@($script:Fix3ibLines | Where-Object { $_ -eq (T 'in_ini_kept') }).Count -eq 1)
            Clear-BepMarker
            [IO.File]::Delete($ini)
            $created = (Step-BepInEx) -and (Test-DoorstopIni $ini)
            # Fixed time forces backup-name collisions without relying on timing or ACL changes.
            function Get-Date { param([string]$Format) return '20261114-120000' }
            $badCases = @(
                "[General]`nenabled=true",
                "[General]`nenabled=false`ntarget_assembly=loader.dll",
                "[General]`nenabled=true`ntarget_assembly=",
                "[General]`nenabled=true`ntarget_assembly=missing\loader.dll"
            )
            $repairResults = @()
            foreach ($bad in $badCases) {
                [IO.File]::WriteAllText($ini, $bad)
                $before = $script:Fix3ibLines.Count
                $requiresRepair = (Get-CopyBepDecision) -eq 'repair'
                $repaired = $requiresRepair -and (Step-BepInEx) -and (Test-DoorstopIni $ini)
                $newLines = @($script:Fix3ibLines | Select-Object -Skip $before)
                $repairResults += ($repaired -and @($newLines | Where-Object { $_ -like (T 'in_ini_backup' '*') }).Count -eq 1)
            }
            Clear-BepMarker
            [IO.File]::WriteAllBytes($ini, [byte[]](0xFF, 0xFE, 0xFF))
            $badBytes = [IO.File]::ReadAllBytes($ini)
            $invalidEncoding = (Step-BepInEx) -and (Test-DoorstopIni $ini)
            Clear-BepMarker
            [IO.File]::WriteAllText($ini, 'unreadable simulation')
            $originalReadIni = ${function:Read-DoorstopIni}
            $beforeFailure = $script:Fix3ibLines.Count
            $readFailure = & {
                function Read-DoorstopIni([string]$path) {
                    if ([IO.File]::ReadAllText($path) -eq 'unreadable simulation') { throw 'simulated read failure' }
                    return (& $originalReadIni $path)
                }
                try { return (Step-BepInEx) } catch { Log (T 'err' $_.Exception.Message); return $false }
            }
            $failureLines = @($script:Fix3ibLines | Select-Object -Skip $beforeFailure)
            $readFailureSafe = -not $readFailure -and [IO.File]::ReadAllText($ini) -eq 'unreadable simulation' -and @($failureLines | Where-Object { $_.Contains((T 'in_ini_read_error')) }).Count -eq 1
            $expandReadFailure = & {
                function Read-DoorstopIni { throw 'simulated read failure during extraction' }
                try { [void](Expand-ZipOver $bepTestZip $script:Modded @() 'doorstop_config.ini'); return $false } catch { return ($_.Exception.Message -eq (T 'in_ini_read_error')) }
            }
            $readFailureSafe = $readFailureSafe -and $expandReadFailure -and [IO.File]::ReadAllText($ini) -eq 'unreadable simulation'
            $backups = @([IO.Directory]::GetFiles($script:Modded, 'doorstop_config.ini.20261114-120000*.bak'))
            $backupValues = @($backups | ForEach-Object { [Convert]::ToBase64String([IO.File]::ReadAllBytes($_)) })
            $allBackedUp = $true
            foreach ($bad in $badCases) { if ($backupValues -notcontains [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($bad))) { $allBackedUp = $false } }
            $allBackedUp = $allBackedUp -and ($backupValues -contains [Convert]::ToBase64String($badBytes))
            return @($kept, $created, $repairResults[0], $repairResults[1], $repairResults[2], $repairResults[3], $invalidEncoding, $readFailureSafe, ($backups.Count -eq 5 -and $allBackedUp))
        }
        & $check $bepCases[0] 'FIX3ib: BepInEx reinstall preserves existing ini and logs once'
        & $check $bepCases[1] 'FIX3ib: BepInEx reinstall creates missing ini'
        $iniChecks = @('missing key', 'disabled', 'empty target', 'missing target file', 'invalid encoding', 'read failure', 'distinct backups preserve original bytes')
        for ($i = 0; $i -lt $iniChecks.Count; $i++) { & $check $bepCases[$i + 2] ('FIX3jd: ' + $iniChecks[$i]) }
        foreach ($language in @('ja', 'en', 'zh-CN')) { & $check ($script:Strings[$language]['in_ini_backup'].Contains('{0}')) ('FIX3jd: backup message ' + $language) }
        $stoppedInstall = & {
            function Game-Running { return $false }
            function Log { }
            function Step-CopyGame { return $true }
            function Get-CopyBepDecision { return 'skip' }
            function Step-BepInEx { $script:IniReadFailed = $true; return $false }
            function Step-Mod { $script:Fix3laLater++; return $true }
            function Step-Finish { $script:Fix3laLater++; return $true }
            function Update-State { $script:Fix3laLater++ }
            $script:Fix3laLater = 0
            $result = Invoke-Install
            return (-not $result -and $script:Fix3laLater -eq 0)
        }
        & $check $stoppedInstall 'FIX3kb: unreadable ini stops remaining install steps'
        # Every real entry point below is fenced by substitutes for game, network, UI and installation work.
        $savedLang3la = $script:Lang
        foreach ($language in @('ja', 'en', 'zh-CN')) {
            $script:Lang = $language
            $iniCases = & {
                function Read-DoorstopIni { throw 'simulated unreadable ini' }
                function Game-Running { return $false }
                function Log([string]$message) { $script:Fix3laMessages += $message }
                function Show-Info([string]$message) { $script:Fix3laMessages += $message }
                function Step-CopyGame { return $true }
                function Step-Mod { $script:Fix3laLater++; return $true }
                function Step-Finish { $script:Fix3laLater++; return $true }
                function Update-State { $script:Fix3laLater++ }
                function Get-Text { $script:Fix3laLater++; throw 'network forbidden' }
                function Download-File { $script:Fix3laLater++; throw 'network forbidden' }
                function Start-Process { $script:Fix3laLater++; throw 'launch forbidden' }
                function Test-ModExtractionPending { return $false }
                function Get-StatusLines { }
                function Test-InstalledModDll { return $true }
                function Steam-Running { return $true }
                function Test-RequiredUpdate { return $true }
                function Test-BepMarker { return $true }
                function Get-LaunchBepDecision { return 'skip' }
                function Ask-YesNo { $script:Fix3laLater++; return $true }
                function Test-AegisPreLaunch { $script:Fix3laLater++; return $true }
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0
                $install = -not (Invoke-Install) -and $script:Fix3laLater -eq 0 -and (($script:Fix3laMessages -join ' ').Contains((T 'in_ini_read_error')))
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0

                $bep = -not (Step-BepInEx) -and $script:Fix3laLater -eq 0 -and (($script:Fix3laMessages -join ' ').Contains((T 'in_ini_read_error')))
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0
                $oldInstalled = $script:Installed; $oldDev = $script:DevMode; $oldNeedsUpdate = $script:NeedsUpdate
                $script:Installed = $true; $script:DevMode = $false; $script:NeedsUpdate = $false
                try { Invoke-Launch } finally { $script:Installed = $oldInstalled; $script:DevMode = $oldDev; $script:NeedsUpdate = $oldNeedsUpdate }
                $launch = $script:Fix3laLater -eq 0 -and @($script:Fix3laMessages | Where-Object { $_ -eq (T 'in_ini_read_error') }).Count -eq 1
                return @($install, $bep, $launch)
            }
            & $check $iniCases[0] ('FIX3la: headless install stops on unreadable ini ' + $language)
            & $check $iniCases[1] ('FIX3la: BepInEx reinstall stops on unreadable ini ' + $language)
            & $check $iniCases[2] ('FIX3la: launch stops on unreadable ini ' + $language)
            $lateCases = & {
                function Game-Running { return $false }
                function Log([string]$message) { $script:Fix3laMessages += $message }
                function Step-CopyGame { return $true }
                function Step-BepInEx { return $true }
                function Step-Mod { return $true }
                function Step-Finish { return $true }
                function Get-InstallInfo { return @{ dllVer = ''; gameVer = ''; bepVer = '' } }
                function Update-State { }
                function Test-InstalledModDll { $script:Fix3laLater++; return $true }
                function Refresh-Status { $script:Fix3laLater++ }
                function Get-CopyBepDecision {
                    $script:Fix3laDecisions++
                    if ($script:Fix3laDecisions -eq 5) { $script:IniReadFailed = $true; throw (T 'in_ini_read_error') }
                    return 'skip'
                }
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0; $script:Fix3laDecisions = 0
                $result = Invoke-Install
                return (-not $result -and $script:Fix3laDecisions -eq 5 -and $script:Fix3laLater -eq 0 -and (($script:Fix3laMessages -join ' ').Contains((T 'in_ini_read_error'))))
            }
            & $check $lateCases ('FIX3la: final install check stops on unreadable ini ' + $language)
            $extractCase = & {
                function Get-CopyBepDecision { return 'repair' }
                function Test-FileFingerprint { return $true }
                function Test-ZipHas { return $true }
                function Clear-BepMarker { }
                function Log([string]$message) { $script:Fix3laMessages += $message }
                function Expand-ZipOver { $script:IniReadFailed = $true; throw (T 'in_ini_read_error') }
                function Complete-BepExtraction { $script:Fix3laLater++; return $true }
                function Update-State { $script:Fix3laLater++ }
                function Get-Text { $script:Fix3laLater++; throw 'network forbidden' }
                function Download-File { $script:Fix3laLater++; throw 'network forbidden' }
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0; $script:IniReadFailed = $false
                $result = Step-BepInEx
                return (-not $result -and $script:Fix3laLater -eq 0 -and (($script:Fix3laMessages -join ' ').Contains((T 'in_ini_read_error'))))
            }
            & $check $extractCase ('FIX3la: BepInEx extraction stops on unreadable ini ' + $language)
            $completeCase = & {
                function Get-CopyBepDecision { return 'repair' }
                function Test-FileFingerprint { return $true }
                function Test-ZipHas { return $true }
                function Clear-BepMarker { }
                function Log([string]$message) { $script:Fix3laMessages += $message }
                function Expand-ZipOver { return 1 }
                function Complete-BepExtraction { $script:IniReadFailed = $true; throw (T 'in_ini_read_error') }
                function Update-State { $script:Fix3laLater++ }
                function Get-Text { $script:Fix3laLater++; throw 'network forbidden' }
                function Download-File { $script:Fix3laLater++; throw 'network forbidden' }
                $script:Fix3laMessages = @(); $script:Fix3laLater = 0; $script:IniReadFailed = $false
                $result = Step-BepInEx
                return (-not $result -and $script:Fix3laLater -eq 0 -and (($script:Fix3laMessages -join ' ').Contains((T 'in_ini_read_error'))))
            }
            & $check $completeCase ('FIX3la: BepInEx final validation stops on unreadable ini ' + $language)
        }
        $script:Lang = $savedLang3la
        $script:Modded = $savedModded
        & $check (-not (Test-BepExtractionComplete $false 0 'skip')) 'FIX3c: old DLL and interrupted extraction'
        & $check (-not (Test-BepExtractionComplete $true 1 'skip')) 'FIX3c: one extraction failure'
        & $check ((Test-BepExtractionComplete $true 0 'skip') -and -not (Test-BepExtractionComplete $true 0 'repair')) 'FIX3c: final validation'
        $emptyMod = Join-Path $root 'empty-mod.dll'; [IO.File]::WriteAllBytes($emptyMod, [byte[]]@())
        & $check (-not (Test-ModDll $emptyMod)) 'FIX3c: empty mod DLL'
        & $check (-not (Test-ModDll $short)) 'FIX3c: MZ-only mod DLL'
        $validDir = Join-Path $root 'valid'; [void][IO.Directory]::CreateDirectory($validDir)
        $validMod = Join-Path $validDir 'PocketRoles.dll'
        Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyVersion("0.5.7.0")] [assembly: System.Reflection.AssemblyFileVersion("0.5.7.0")] public class Fix3cTestMod {}' -OutputAssembly $validMod
        & $check (Test-ModDll $validMod) 'FIX3c: valid managed DLL'
        $otherMod = Join-Path $root 'OtherMod.dll'
        Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyVersion("0.5.7.0")] [assembly: System.Reflection.AssemblyFileVersion("0.5.7.0")] public class Fix3iaOtherMod {}' -OutputAssembly $otherMod
        & $check (-not (Test-ModDll $otherMod '0.5.7')) 'FIX3ia: same version with another assembly name is rejected'
        $wrongDir = Join-Path $root 'wrong'; [void][IO.Directory]::CreateDirectory($wrongDir)
        $wrongMod = Join-Path $wrongDir 'PocketRoles.dll'
        Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyVersion("0.5.6.0")] [assembly: System.Reflection.AssemblyFileVersion("0.5.6.0")] public class Fix3cWrongMod {}' -OutputAssembly $wrongMod
        & $check (-not (Test-ModDll $wrongMod '0.5.7')) 'FIX3c: wrong mod version'
        & $check (-not (Test-ModDll $p64)) 'FIX3c: native or incomplete PE is not a managed DLL'
        # Exercise the cached release and local ZIP paths entirely within the self-test root.
        $savedPaths = @($script:Modded, $script:DllPath, $script:CfgPath, $script:StateFile, $script:Cache, $env:LOCALAPPDATA, $script:DevMode, $script:LauncherLog)
        try {
            $caseRoot = Join-Path $root 'fix3d'
            $script:Modded = Join-Path $caseRoot 'game'
            $script:DllPath = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
            $script:CfgPath = Join-Path $script:Modded 'BepInEx\config\jp.pocketroles.mod.cfg'
            $script:StateFile = Join-Path $caseRoot 'state.json'
            $script:Cache = Join-Path $caseRoot 'cache'
            $env:LOCALAPPDATA = Join-Path $caseRoot 'localappdata'
            [void][IO.Directory]::CreateDirectory($script:Cache)
            $script:DevMode = $false
            $newDir = Join-Path $root 'new'; [void][IO.Directory]::CreateDirectory($newDir)
            $newMod = Join-Path $newDir 'PocketRoles.dll'
            Add-Type -TypeDefinition '[assembly: System.Reflection.AssemblyVersion("0.5.8.0")] [assembly: System.Reflection.AssemblyFileVersion("0.5.8.0")] public class Fix3dTestMod {}' -OutputAssembly $newMod
            $zipSource = Join-Path $caseRoot 'zip-source'
            $zipPlugins = Join-Path $zipSource 'BepInEx\plugins'
            [void][IO.Directory]::CreateDirectory($zipPlugins)
            [IO.File]::Copy($newMod, (Join-Path $zipPlugins 'PocketRoles.dll'))
            $newZip = Join-Path $script:Cache 'new.zip'
            [IO.Compression.ZipFile]::CreateFromDirectory($zipSource, $newZip)
            [IO.File]::Copy($validMod, (Join-Path $zipPlugins 'PocketRoles.dll'), $true)
            $oldZip = Join-Path $script:Cache 'old.zip'
            [IO.Compression.ZipFile]::CreateFromDirectory($zipSource, $oldZip)
            # A pending repair uses a local ZIP and reaches its ini entry after extracting a harmless file.
            $repairReadZip = Join-Path $script:Cache 'PocketRoles-0.5.7.zip'
            $za = [IO.Compression.ZipFile]::Open($repairReadZip, [IO.Compression.ZipArchiveMode]::Create)
            try {
                $entry = $za.CreateEntry('repair-before-ini.txt'); $writer = New-Object IO.StreamWriter($entry.Open()); try { $writer.Write('extracted') } finally { $writer.Dispose() }
                $entry = $za.CreateEntry('doorstop_config.ini'); $writer = New-Object IO.StreamWriter($entry.Open()); try { $writer.Write('replacement') } finally { $writer.Dispose() }
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $validMod, 'BepInEx/plugins/PocketRoles.dll')
            } finally { $za.Dispose() }
            $savedLang3ma = $script:Lang
            $savedModded3na = $script:Modded
            foreach ($language in @('ja', 'en', 'zh-CN')) {
                $script:Lang = $language
                $script:Modded = Join-Path $caseRoot ('repair-' + $language)
                $repairReadCase = & {
                    function Game-Running { return $false }
                    function Find-LocalModZip { return $repairReadZip }
                    function Read-DoorstopIni { $script:Fix3maReads++; throw 'simulated ini read failure' }
                    function Log([string]$message) { $script:Fix3maMessages += $message }
                    function Update-State { $script:Fix3maLater++ }
                    function Finish-ModInstall { $script:Fix3maLater++; return $true }
                    function Get-Text { $script:Fix3maLater++; throw 'network forbidden' }
                    function Download-File { $script:Fix3maLater++; throw 'network forbidden' }
                    function Start-Process { $script:Fix3maLater++; throw 'launch forbidden' }
                    function Step-CopyGame { $script:Fix3maLater++; throw 'copy forbidden' }
                    $script:Fix3maMessages = @(); $script:Fix3maReads = 0; $script:Fix3maLater = 0
                    [void][IO.Directory]::CreateDirectory($script:Modded)
                    $ini = Join-Path $script:Modded 'doorstop_config.ini'
                    [IO.File]::WriteAllText($ini, 'original ini')
                    [IO.File]::WriteAllText((Get-ModExtractionMarkerPath), 'MOD extraction in progress')
                    $pendingBefore = Test-ModExtractionPending
                    $beforeFileAbsent = -not [IO.File]::Exists((Join-Path $script:Modded 'repair-before-ini.txt'))
                    $result = Invoke-RepairButton $false
                    return (-not $result -and $pendingBefore -and $beforeFileAbsent -and (Test-ModExtractionPending) -and $script:Fix3maReads -eq 1 -and $script:Fix3maLater -eq 0 -and [IO.File]::ReadAllText($ini) -eq 'original ini' -and [IO.File]::ReadAllText((Join-Path $script:Modded 'repair-before-ini.txt')) -eq 'extracted' -and @($script:Fix3maMessages | Where-Object { $_.Contains((T 'in_ini_read_error')) }).Count -eq 1)
                }
                & $check $repairReadCase ('FIX3ma: pending repair stops during local ZIP ini read ' + $language)
            }
            $script:Lang = $savedLang3ma
            $script:Modded = $savedModded3na
            [IO.File]::Delete($repairReadZip)
            $unknownZip = Join-Path $script:Cache 'unknown.zip'
            $za = [IO.Compression.ZipFile]::Open($unknownZip, [IO.Compression.ZipArchiveMode]::Create)
            try { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $p64, 'BepInEx/plugins/PocketRoles.dll') } finally { $za.Dispose() }
            $unmarked = Join-Path $script:Cache ('PocketRolesZipVersion-' + ('a' * 32))
            [void][IO.Directory]::CreateDirectory($unmarked)
            [IO.File]::WriteAllText((Join-Path $unmarked 'user-file.txt'), 'keep')
            $cleanupCase = & {
                function Remove-ZipVersionDirectory([string]$path) {
                    if ($script:Fix3jcFailDelete) { throw 'simulated removal failure' }
                    [IO.Directory]::Delete($path, $true)
                }
                function Log-Quiet([string]$message) { $script:Fix3jcCleanupLogs += $message }
                $script:Fix3jcFailDelete = $true; $script:Fix3jcCleanupLogs = @()
                $version = Get-LocalModZipVersion $oldZip
                $left = @([IO.Directory]::GetDirectories($script:Cache, 'PocketRolesZipVersion-*'))
                $logged = $script:Fix3jcCleanupLogs.Count -eq 1 -and $script:Fix3jcCleanupLogs[0] -eq 'local zip version: could not remove temporary folder in cache'
                $script:Fix3jcFailDelete = $false
                $retryVersion = Get-LocalModZipVersion $oldZip
                return @(($version -eq [Version]'0.5.7'), ($left.Count -eq 2 -and $logged), ($retryVersion -eq [Version]'0.5.7' -and @([IO.Directory]::GetDirectories($script:Cache, 'PocketRolesZipVersion-*')).Count -eq 1 -and [IO.File]::Exists((Join-Path $unmarked 'user-file.txt'))))
            }
            & $check $cleanupCase[0] 'FIX3jc: cleanup failure preserves local zip version'
            & $check $cleanupCase[1] 'FIX3jc: cleanup failure leaves folder and logs without path'
            & $check $cleanupCase[2] 'FIX3jc: next version read retries cleanup'
            $localCases = & {
                function Get-LatestRelease { return @{ ok = $true; version = [Version]'0.5.8'; assetKey = 'release' } }
                function Get-CopyBepDecision { return 'repair' }
                function Install-ModRelease { $script:ModDownloadFailed = $true; return $false }
                function Test-InstalledModDll { return $false }
                function Find-LocalModZip { return $script:Fix3ibZip }
                function Ask-YesNo([string]$message) { $script:Fix3ibQuestions++; $script:Fix3ibQuestion = $message; return $script:Fix3ibAnswer }
                function Install-ModZip([string]$zip, [string]$expected) { $script:Fix3ibInstalls++; return ($expected -eq '0.5.7') }
                function Update-State { }
                $script:Fix3ibZip = $oldZip; $script:Fix3ibQuestions = 0; $script:Fix3ibInstalls = 0; $script:Fix3ibAnswer = $false
                $declined = -not (Step-Mod) -and $script:Fix3ibQuestions -eq 1 -and $script:Fix3ibInstalls -eq 0 -and $script:Fix3ibQuestion.Contains('0.5.7') -and $script:Fix3ibQuestion.Contains('0.5.8')
                $script:Fix3ibAnswer = $true
                $accepted = (Step-Mod) -and $script:Fix3ibQuestions -eq 2 -and $script:Fix3ibInstalls -eq 1
                $script:Fix3ibZip = $unknownZip; $script:Fix3ibQuestions = 0; $script:Fix3ibInstalls = 0
                $unknown = -not (Step-Mod) -and $script:Fix3ibQuestions -eq 0 -and $script:Fix3ibInstalls -eq 0
                return @($declined, $accepted, $unknown)
            }
            & $check $localCases[0] 'FIX3ib: declining older local zip stops installation'
            & $check $localCases[1] 'FIX3ib: accepting older local zip installs its verified version'
            & $check $localCases[2] 'FIX3ib: unknown local zip version is rejected'
            foreach ($language in @('ja', 'zh-CN', 'en')) {
                $text = $script:Strings[$language]['in_local_old']
                & $check ($text.Contains('{0}') -and $text.Contains('{1}') -and [bool]$script:Strings[$language]['in_local_unknown'] -and [bool]$script:Strings[$language]['in_ini_kept']) ('FIX3ib: translated messages ' + $language)
            }
            $repairCases = & {
                function Game-Running { return $false }
                function Find-LocalModZip { return $script:Fix3kbZip }
                function Log([string]$message) { $script:Fix3kbLines += $message }
                function Ask-YesNo([string]$message) { $script:Fix3kbQuestions++; $script:Fix3kbQuestion = $message; return $script:Fix3kbAnswer }
                function Install-ModZip([string]$zip, [string]$expected) { $script:Fix3kbInstalls++; return $true }
                function Update-State { }
                $script:Fix3kbLines = @(); $script:Fix3kbQuestions = 0; $script:Fix3kbInstalls = 0; $script:Fix3kbAnswer = $false
                $script:Fix3kbZip = Join-Path $script:Cache 'PocketRoles-0.5.8.zip'
                [IO.File]::Copy($oldZip, $script:Fix3kbZip)
                $mismatch = -not (Repair-PendingMod) -and $script:Fix3kbInstalls -eq 0 -and $script:Fix3kbLines.Count -eq 1 -and $script:Fix3kbLines[0].Contains((Split-Path -Leaf $script:Fix3kbZip))
                $script:Fix3kbZip = Join-Path $script:Cache 'PocketRoles-0.5.7.1.zip'
                [IO.File]::Copy($oldZip, $script:Fix3kbZip)
                $fourthBad = -not (Repair-PendingMod) -and $script:Fix3kbInstalls -eq 0
                $script:Fix3kbZip = Join-Path $script:Cache 'PocketRoles-0.5.7.0.zip'
                [IO.File]::Copy($oldZip, $script:Fix3kbZip)
                $fourthZero = (Repair-PendingMod) -and $script:Fix3kbInstalls -eq 1
                $script:Fix3kbInstalls = 0; $script:Fix3kbQuestions = 0
                $script:Fix3kbZip = Join-Path $script:Cache 'PocketRoles-0.5.7.zip'
                [IO.File]::Copy($oldZip, $script:Fix3kbZip)
                [IO.File]::WriteAllText($script:StateFile, '{ "modVersion": "0.5.8" }')
                $declined = -not (Repair-PendingMod) -and $script:Fix3kbQuestions -eq 1 -and $script:Fix3kbInstalls -eq 0 -and $script:Fix3kbQuestion.Contains('0.5.7') -and $script:Fix3kbQuestion.Contains('0.5.8')
                $script:Fix3kbAnswer = $true
                $accepted = (Repair-PendingMod) -and $script:Fix3kbQuestions -eq 2 -and $script:Fix3kbInstalls -eq 1
                [IO.Directory]::CreateDirectory((Split-Path -Parent $script:DllPath)) | Out-Null
                [IO.File]::Copy($newMod, $script:DllPath, $true)
                [IO.File]::WriteAllText($script:StateFile, '{ "modVersion": "0.5.6" }')
                $script:Fix3kbAnswer = $false; $script:Fix3kbQuestions = 0; $script:Fix3kbInstalls = 0
                $installedDeclined = -not (Repair-PendingMod) -and $script:Fix3kbQuestions -eq 1 -and $script:Fix3kbInstalls -eq 0 -and $script:Fix3kbQuestion.Contains('0.5.8')
                return @($mismatch, $declined, $accepted, $installedDeclined, $fourthBad, $fourthZero)
            }
            & $check $repairCases[0] 'FIX3kb: mismatched archive name rejected'
            & $check $repairCases[1] 'FIX3kb: older repair declined'
            & $check $repairCases[2] 'FIX3kb: older repair accepted'
            & $check $repairCases[3] 'FIX3kb: older than installed DLL prompts'
            & $check $repairCases[4] 'FIX3la: nonzero fourth archive version rejected'
            & $check $repairCases[5] 'FIX3la: zero fourth archive version accepted'
            foreach ($language in @('ja', 'en', 'zh-CN')) {
                $strings = $script:Strings[$language]
                & $check ($strings['in_repair_old'].Contains('{0}') -and $strings['in_repair_old'].Contains('{1}') -and [bool]$strings['in_ini_read_error'] -and [bool]$strings['in_local_mismatch']) ('FIX3kb: translated repair messages ' + $language)
            }
            $release = @{ version = [Version]'0.5.8'; assetName = 'new.zip' }
            & $check (Install-ModRelease $release) 'FIX3d: release 0.5.8 installs DLL 0.5.8'
            & $check ((Load-State).modVersion -eq '0.5.8.0') 'FIX3d: install records DLL version'
            & $check (Test-InstalledModDll) 'FIX3d: stored version matches before launch'
            $brokenZip = Join-Path $script:Cache 'broken.zip'
            $za = [IO.Compression.ZipFile]::Open($brokenZip, [IO.Compression.ZipArchiveMode]::Create)
            try {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $newMod, 'BepInEx/plugins/PocketRoles.dll')
                [void]$za.CreateEntry('../escape.txt')
            } finally { $za.Dispose() }
            & $check (-not (Install-ModZip $brokenZip '0.5.8') -and (Test-ModExtractionPending) -and -not (Test-InstalledModDll)) 'FIX3ia: partial ZIP leaves marker and blocks launch'
            $blocked = & {
                function Show-Info([string]$message) { $script:Fix3iaLaunchMessage = $message }
                function Game-Running { throw 'launch advanced past the marker' }
                $script:Fix3iaLaunchMessage = ''
                Invoke-Launch
                return ($script:Fix3iaLaunchMessage -eq (Get-ModRepairMessage))
            }
            & $check $blocked 'FIX3ia: pending marker blocks launch and gives repair instructions'
            & $check (-not (Install-ModDir $validMod)) 'FIX3ia: extracted directory cannot clear pending ZIP extraction'
            $script:DevMode = $true
            & $check (-not (Test-InstalledModDll)) 'FIX3ia: pending marker blocks developer mode'
            $script:DevMode = $false
            $markerZip = Join-Path $script:Cache 'marker.zip'
            $za = [IO.Compression.ZipFile]::Open($markerZip, [IO.Compression.ZipArchiveMode]::Create)
            try {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $validMod, 'BepInEx/plugins/PocketRoles.dll')
                [void]$za.CreateEntry('pocketroles-mod-extracting.txt')
            } finally { $za.Dispose() }
            & $check (-not (Install-ModZip $markerZip) -and (Test-ModExtractionPending)) 'FIX3ia: ZIP cannot overwrite the marker'
            $bepZip = Join-Path $script:Cache 'with-bep.zip'
            $za = [IO.Compression.ZipFile]::Open($bepZip, [IO.Compression.ZipArchiveMode]::Create)
            try {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $validMod, 'BepInEx/plugins/PocketRoles.dll')
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $p64, 'winhttp.dll')
            } finally { $za.Dispose() }
            & $check (-not (Install-ModZip $bepZip) -and (Test-ModExtractionPending)) 'FIX3ia: bundled BepInEx validation failure keeps marker'
            # Drive interrupted and resumed local MOD installs through the real ZIP and Step-Mod paths.
            foreach ($bundled in @($false, $true)) {
                $kind = if ($bundled) { 'with BepInEx' } else { 'without BepInEx' }
                $repairRoot = Join-Path $caseRoot $(if ($bundled) { 'resume-bundled' } else { 'resume-mod-only' })
                $script:Modded = Join-Path $repairRoot 'game'
                $script:DllPath = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
                $script:CfgPath = Join-Path $script:Modded 'BepInEx\config\jp.pocketroles.mod.cfg'
                $script:StateFile = Join-Path $repairRoot 'state.json'
                $script:Cache = Join-Path $repairRoot 'cache'
                $script:LauncherLog = Join-Path $repairRoot 'launcher.log'
                $env:LOCALAPPDATA = Join-Path $repairRoot 'localappdata'
                [void][IO.Directory]::CreateDirectory($script:Cache)
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $script:DllPath))
                [void][IO.Directory]::CreateDirectory((Join-Path $script:Modded 'BepInEx\core'))
                [IO.File]::Copy($p64, (Join-Path $script:Modded 'Among Us.exe'))
                [IO.File]::Copy($p64, (Join-Path $script:Modded 'winhttp.dll'))
                [IO.File]::Copy((Join-Path $bepCoreDir 'BepInEx.Core.dll'), (Join-Path $script:Modded 'BepInEx\core\BepInEx.Core.dll'))
                [void][IO.Directory]::CreateDirectory((Join-Path $script:Modded 'custom'))
                [IO.File]::WriteAllText((Join-Path $script:Modded 'custom\loader.dll'), 'custom loader')
                [IO.File]::WriteAllText((Join-Path $script:Modded 'doorstop_config.ini'), "[General]`nenabled=true`ntarget_assembly=custom\loader.dll")
                [IO.File]::WriteAllText((Get-BepMarkerPath), $script:BepVer, [Text.Encoding]::ASCII)
                [IO.File]::Copy($newMod, $script:DllPath)
                [IO.File]::WriteAllText($script:StateFile, '{"modVersion":"0.5.8","modSource":"old"}')
                $badResumeZip = Join-Path $script:Cache 'interrupted.zip'
                $goodResumeZip = Join-Path $script:Cache 'complete.zip'
                foreach ($zipCase in @($badResumeZip, $goodResumeZip)) {
                    $za = [IO.Compression.ZipFile]::Open($zipCase, [IO.Compression.ZipArchiveMode]::Create)
                    try {
                        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $validMod, 'BepInEx/plugins/PocketRoles.dll')
                        if ($bundled) {
                            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $p64, 'winhttp.dll')
                            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, (Join-Path $bepCoreDir 'BepInEx.Core.dll'), 'BepInEx/core/BepInEx.Core.dll')
                            $entry = $za.CreateEntry('doorstop_config.ini'); $writer = New-Object IO.StreamWriter($entry.Open()); try { $writer.Write([char]91 + 'General]' + [Environment]::NewLine + 'enabled=true' + [Environment]::NewLine + 'target_assembly=BepInEx\core\BepInEx.Unity.IL2CPP.Preloader.dll') } finally { $writer.Dispose() }
                        }
                        if ($zipCase -eq $badResumeZip) { [void]$za.CreateEntry('../escape.txt') }
                    } finally { $za.Dispose() }
                }
                $savedHere = $script:Here
                $script:Here = $script:Cache
                [IO.File]::Copy($goodResumeZip, (Join-Path $script:Here 'PocketRoles-0.5.7.zip'))
                $resumeResult = & {
                    function Log([string]$message) { $script:Fix3icLines += $message; if ($message -eq (T 'in_mod_done' (Get-DllVersionString $script:DllPath)) -and (Test-ModExtractionPending)) { $script:Fix3jbPremature = $true } }
                    function Get-LatestRelease { return @{ ok = $false; status = 0; error = 'offline self-test' } }
                    function Get-Text { throw 'network forbidden in self-test' }
                    function Download-File { throw 'network forbidden in self-test' }
                    function Start-Process { throw 'process launch forbidden in self-test' }
                    function Show-Info([string]$message) { $script:Fix3icLaunchMessage = $message }
                    function Game-Running { return $false }
                    function Steam-Running { return $false }
                    function Get-UpdateFloor { return $null }
                    function Update-LogSizeLabel { }
                    $script:Fix3icLines = @(); $script:Fix3icLaunchMessage = ''; $script:Fix3jbPremature = $false
                    $failed = -not (Install-ModZip $badResumeZip '0.5.7')
                    $partial = (Test-ModDll $script:DllPath '0.5.7') -and (Test-ModExtractionPending) -and -not (Test-InstalledModDll)
                    $bepAfterFailure = Test-BepMarker
                    $donePattern = '^' + [regex]::Escape($script:Strings[$script:Lang]['in_extract_done']).Replace('\{0\}', '\d+') + '$'
                    $modDonePattern = '^' + [regex]::Escape($script:Strings[$script:Lang]['in_mod_done']).Replace('\{0\}', '.*') + '$'
                    $noDone = @($script:Fix3icLines | Where-Object { $_ -match $donePattern -or $_ -match $modDonePattern }).Count -eq 0
                    Invoke-Launch
                    $blocked = $script:Fix3icLaunchMessage -eq (Get-ModRepairMessage)
                    $needsRepair = -not (Test-InstalledModDll) -and ((Get-CopyBepDecision) -eq $(if ($bundled) { 'repair' } else { 'skip' }))
                    $savedLang = $script:Lang; $savedDev = $script:DevMode; $savedStatusLabel = $script:StatusLabel; $savedAlertLabel = $script:AlertLabel
                    try {
                        foreach ($language in @('ja', 'en', 'zh-CN')) {
                            $script:Lang = $language
                            foreach ($dev in @($false, $true)) {
                                $script:DevMode = $dev
                                $script:StatusLabel = [pscustomobject]@{ Text = '' }
                                $script:AlertLabel = [pscustomobject]@{ Text = ''; ForeColor = [Drawing.Color]::Empty }
                                Refresh-Status
                                $button = if ($dev) { T 'btn_ghcheck' } else { T 'btn_install' }
                                $invalidMessage = Get-ModInvalidMessage
                                & $check ($invalidMessage.Contains($button)) ('FIX3kb: invalid DLL names actual button ' + $language + '/' + $dev)
                                $message = Get-ModRepairMessage
                                & $check ($message.Contains($button) -and $message.Contains('PocketRoles-') -and $message.Contains('.zip')) ('FIX3jb: local repair instructions and actual button ' + $language + '/' + $dev)
                                $dllLine = @($script:StatusLabel.Text -split [Environment]::NewLine | Where-Object { $_.StartsWith((T 'st_dll')) })
                                & $check (-not $script:Installed -and $dllLine.Count -eq 1 -and $dllLine[0].Contains((T 'v_mod_repair')) -and $script:AlertLabel.Text -eq (T 'v_mod_repair')) ('FIX3jb: pending status and alert ' + $language + '/' + $dev)
                            }
                        }
                    } finally { $script:Lang = $savedLang; $script:DevMode = $savedDev; $script:StatusLabel = $savedStatusLabel; $script:AlertLabel = $savedAlertLabel }
                    $script:Fix3icLines = @()
                    $clearFailed = & { function Test-ModExtractionPending { return $true }; return (-not (Install-ModZip $goodResumeZip '0.5.7')) }
                    $noPrematureDone = @($script:Fix3icLines | Where-Object { $_ -match $modDonePattern }).Count -eq 0
                    [IO.File]::WriteAllText((Get-ModExtractionMarkerPath), 'MOD extraction in progress')
                    $script:Fix3icLines = @()
                    $script:DevMode = $false
                    $resumed = Step-Mod
                    $done = @($script:Fix3icLines | Where-Object { $_ -eq (T 'in_extract_done' $(if ($bundled) { 3 } else { 1 })) }).Count -eq 1
                    $repaired = (Test-BepMarker) -and -not (Test-ModExtractionPending) -and (Test-InstalledModDll)
                    $loggedOnce = @($script:Fix3icLines | Where-Object { $_ -eq (T 'in_mod_done' (Get-DllVersionString $script:DllPath)) }).Count -eq 1
                    foreach ($dev in @($false, $true)) {
                        $script:DevMode = $dev
                        $statusLines = @(Get-StatusLines)
                        $dllLine = @($statusLines | Where-Object { $_.StartsWith((T 'st_dll')) })
                        & $check ($script:Installed -and $dllLine.Count -eq 1 -and $dllLine[0].Contains('0.5.7') -and -not $dllLine[0].Contains((T 'v_mod_repair'))) ('FIX3jc: repaired installed status ' + $kind + '/' + $dev)
                    }
                    $script:DevMode = $false
                    [IO.File]::WriteAllText((Get-ModExtractionMarkerPath), 'MOD extraction in progress')
                    $friendRepaired = (Invoke-RepairButton $false) -and -not (Test-ModExtractionPending) -and (Test-InstalledModDll)
                    [IO.File]::WriteAllText((Get-ModExtractionMarkerPath), 'MOD extraction in progress')
                    $script:DevMode = $true
                    $devRepaired = (Invoke-RepairButton $true) -and -not (Test-ModExtractionPending) -and (Test-InstalledModDll)
                    $normalButtons = & {
                        function Invoke-Install { return 'friend-normal' }
                        function Invoke-CheckUpdate { return 'dev-normal' }
                        return ((Invoke-RepairButton $false) -eq 'friend-normal' -and (Invoke-RepairButton $true) -eq 'dev-normal')
                    }
                    & $check $normalButtons ('FIX3kb: both buttons use normal actions without marker ' + $kind)
                    $script:DevMode = $false
                    $matchingHash = Test-ModZipContents $goodResumeZip $script:DllPath
                    $originalExpand = ${function:Expand-ZipOver}
                    $corruptResult = & {
                        function Expand-ZipOver([string]$zip, [string]$dest, [string[]]$skip, [string]$only = '', [string]$protectedPath = '') {
                            $count = & $originalExpand $zip $dest $skip $only $protectedPath
                            $stream = [IO.File]::Open($script:DllPath, [IO.FileMode]::Append, [IO.FileAccess]::Write)
                            try { $stream.WriteByte(42) } finally { $stream.Dispose() }
                            return $count
                        }
                        return (-not (Install-ModZip $goodResumeZip '0.5.7'))
                    }
                    $mismatchBlocked = $corruptResult -and (Test-ModExtractionPending) -and -not (Test-ModZipContents $goodResumeZip $script:DllPath) -and -not (Test-InstalledModDll)
                    $hashRecovery = (Install-ModZip $goodResumeZip '0.5.7') -and -not (Test-ModExtractionPending) -and (Test-ModZipContents $goodResumeZip $script:DllPath)
                    & $check $matchingHash ('FIX3jd: matching DLL hash ' + $kind)
                    & $check $mismatchBlocked ('FIX3jd: changed extracted DLL leaves marker ' + $kind)
                    & $check $hashRecovery ('FIX3jd: matching reinstall clears marker ' + $kind)
                    foreach ($language in @('ja', 'en', 'zh-CN')) {
                        $script:Lang = $language
                        foreach ($dev in @($false, $true)) {
                            $script:DevMode = $dev; $script:Fix3icLines = @()
                            $failedHash = & { function Test-ModZipContents { return $false }; return (-not (Install-ModZip $goodResumeZip '0.5.7')) }
                            $button = if ($dev) { T 'btn_ghcheck' } else { T 'btn_install' }
                            $invalidLines = @($script:Fix3icLines | Where-Object { $_ -eq (Get-ModInvalidMessage) })
                            & $check ($failedHash -and (Test-ModExtractionPending) -and $invalidLines.Count -eq 1 -and $invalidLines[0].Contains($button)) ('FIX3kb: hash failure reports actual button ' + $language + '/' + $dev + '/' + $kind)
                        }
                    }
                    $script:Lang = $savedLang; $script:DevMode = $false
                    [void](Install-ModZip $goodResumeZip '0.5.7')
                    return @($failed, $partial, ($bepAfterFailure -eq (-not $bundled)), $noDone, $blocked, $needsRepair, $resumed, $repaired, $done, ($clearFailed -and $noPrematureDone), (-not $script:Fix3jbPremature), $loggedOnce, $friendRepaired, $devRepaired)
                }
                $script:Here = $savedHere
                $names = @('interrupted extraction fails', 'partial DLL leaves MOD marker and blocks installed check', 'BepInEx marker reflects archive contents', 'interrupted extraction does not report completion', 'launch is blocked', 'next run requires repair', 'next run reinstalls local ZIP', 'successful install has valid completion markers', 'successful install reports extraction complete', 'failed marker clearance never reports MOD installed', 'MOD installed is logged only after marker clearance', 'successful repair reports MOD installed once', 'friend mode repairs local ZIP offline', 'developer mode repairs local ZIP offline')
                for ($i = 0; $i -lt $names.Count; $i++) { & $check $resumeResult[$i] ('FIX3ic: ' + $kind + ': ' + $names[$i]) }
            }
            # Restore this enclosing FIX3d case before its remaining checks.
            $script:Modded = Join-Path $caseRoot 'game'
            $script:DllPath = Join-Path $script:Modded 'BepInEx\plugins\PocketRoles.dll'
            $script:CfgPath = Join-Path $script:Modded 'BepInEx\config\jp.pocketroles.mod.cfg'
            $script:StateFile = Join-Path $caseRoot 'state.json'
            $script:Cache = Join-Path $caseRoot 'cache'
            $script:LauncherLog = Join-Path $root 'launcher.log'
            $env:LOCALAPPDATA = Join-Path $caseRoot 'localappdata'
            $release.assetName = 'old.zip'
            & $check (-not (Install-ModRelease $release)) 'FIX3d: release 0.5.8 rejects DLL 0.5.7'
            & $check (-not (Test-InstalledModDll)) 'FIX3d: stored version mismatch blocks launch'
            & $check ((Load-State).modVersion -eq '0.5.8.0') 'FIX3d: failed install preserves stored version'
            [IO.File]::WriteAllText($script:StateFile, '{"installedVersion":"0.5.8"}')
            & $check (-not (Test-InstalledModDll)) 'FIX3ia: failed extraction blocks legacy state too'
            & $check ((Install-ModZip $oldZip) -and (Test-InstalledModDll) -and -not (Test-ModExtractionPending)) 'FIX3ia: successful ZIP extraction clears marker'
            [IO.File]::WriteAllText($script:StateFile, '{"modVersion":"0.5.8"}')
            $script:DevMode = $true
            & $check (Test-InstalledModDll) 'FIX3ia: developer mode accepts another valid version'
            [IO.File]::Copy($otherMod, $script:DllPath, $true)
            & $check (-not (Test-InstalledModDll)) 'FIX3ia: developer mode still checks assembly name'
            $script:DevMode = $false
            [IO.File]::Copy($validMod, $script:DllPath, $true)
            & $check (-not (Test-InstalledModDll)) 'FIX3ia: friend mode still checks saved version'
        } finally {
            $script:Modded = $savedPaths[0]; $script:DllPath = $savedPaths[1]; $script:CfgPath = $savedPaths[2]
            $script:StateFile = $savedPaths[3]; $script:Cache = $savedPaths[4]; $env:LOCALAPPDATA = $savedPaths[5]; $script:DevMode = $savedPaths[6]; $script:LauncherLog = $savedPaths[7]
        }
        & $check ((Get-StatusAlertKey 'la_doorstop_diff' $true '' $false) -eq 'rq_alert') 'FIX3b: required update takes priority over version warning'
        & $check ((Get-BepStatusKey $true '64' $true '64' '6.0.0-be.735' $true) -eq '') 'FIX3: healthy status'
        & $check ((Get-InstallWarning 'existing') -eq 'warn_latest') 'FIX1: existing warning'
        & $check ((Get-InstallWarning 'directory') -eq 'warn_dir') 'FIX1: directory warning'
        & $check ((Test-InstallSuccess 0) -and -not (Test-InstallSuccess 1)) 'FIX1: warnings do not count as failures'
        [IO.File]::Copy($p64, (Join-Path $script:Modded 'winhttp.dll'))
        [IO.File]::WriteAllText($script:LogPath, '[Info   :PocketRoles] PocketRoles v0.5.6 loaded (for Among Us 2026.9.29).')
        $summary = @(Get-Fix1Summary $script:Modded)
        & $check ($summary[0].Contains('present / 64') -and $summary[1].Contains('0.5.6')) 'FIX1: summary reads architecture and loaded version'
        $summaryFile = Join-Path $root 'system.txt'
        [IO.File]::WriteAllLines($summaryFile, [string[]]$summary, $utf8)
        $summary = @([IO.File]::ReadAllLines($summaryFile, $utf8))
        & $check ($summary.Count -eq 3) 'FIX1: summary has three lines'
        & $check (-not (($summary -join "`n").Contains($root))) 'FIX1: summary does not expose path'

        # ---- strings: the new keys in all 3 languages, the 90 days in the report text
        foreach ($lang in @('ja', 'zh-CN', 'en')) {
            foreach ($k in @('btn_export', 'ex_title', 'ex_prompt', 'ex_make', 'ex_cancel', 'ex_bad', 'ex_none', 'ex_creating', 'ex_done', 'ex_nolog', 'ex_msg', 'ex_warn', 'ex_mail', 'ex_subject', 'ex_body', 'ex_backing')) {
                & $check ([bool]$script:Strings[$lang][$k]) ('string ' + $lang + ' ' + $k)
            }
            & $check ($script:Strings[$lang]['rp_ev'] -match '90' -and $script:Strings[$lang]['rp_ev'] -notmatch '(直近|最近|last) 30') ('rp_ev ' + $lang + ' says 90 days')
            & $check ($script:Strings[$lang]['ex_msg'] -match '30') ('ex_msg ' + $lang + ' says the zip goes after 30 days')
        }
        # review 2026-09-23: a detection line can name another player of that game (CheatDetector KillRole: "killed … <name>"),
        # so no text may promise that the zip holds nothing about anyone else
        foreach ($pair in @(@('ja', 'ほかのプレイヤーのことは入りません'), @('zh-CN', '不包含其他玩家的任何内容'), @('en', 'nothing about any other player'))) {
            foreach ($k in @('ex_msg', 'ex_prompt')) {
                & $check ($script:Strings[$pair[0]][$k].IndexOf($pair[1]) -lt 0) ($k + ' ' + $pair[0] + ' does not promise "nothing about any other player"')
            }
        }
        foreach ($pair in @(@('ja', 'ほかの人の名前'), @('zh-CN', '其他玩家的名字'), @('en', 'name another player'))) {
            & $check ($script:Strings[$pair[0]]['ex_msg'].IndexOf($pair[1]) -ge 0) ('ex_msg ' + $pair[0] + ' says a detection line can name another player')
        }
        foreach ($lang in @('ja', 'zh-CN', 'en')) { & $check ($script:Strings[$lang]['ex_warn'] -match '7') ('ex_warn ' + $lang + ' points at the play rules article 7') }
        & $check ($script:ReportEvidenceDays -eq 90 -and $script:ReportEvidenceMax -eq 200 -and $script:ReportEvidenceBytes -eq 5MB) 'report zip: 90 days, still 200 records, 5 MB'

        # ---- the helper (the mod's rules)
        & $check (Initialize-EvidenceHelper) 'evidence helper compiles'
        $puidA = '0123456789abcdef0123456789abcdef'
        $codeA = 'BDZNXHNJJSXDGZDG'   # AegisPrivacyCore.EraseCodeOf(puidA) (the mod's test prints it)
        & $check ([PocketRolesLauncher.Evidence]::NormalizeEraseCode('bdzn xhnj-jsxd　gzdg') -eq $codeA) 'erase code: case, spaces, hyphen, full-width space'
        & $check ([PocketRolesLauncher.Evidence]::NormalizeEraseCode('BDZNXHNJJSXDGZDB') -eq '') 'erase code: a wrong check letter is refused'
        & $check ([PocketRolesLauncher.Evidence]::EvidenceId(' aeg-7f3k2 ') -eq 'AEG-7F3K2') 'evidence id: case and spaces'
        $sha = [Security.Cryptography.SHA256]::Create()
        $hex = { param([string]$s) (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') }) -join '') }
        $fcA = & $hex ('PocketRoles.Aegis.v1' + 'taro#1234')
        $phA = & $hex ('PocketRoles.Aegis.v1' + $puidA)
        & $check ([PocketRolesLauncher.Evidence]::FriendCodeHash('Taro＃１２３４') -eq $fcA) 'friend code hash: AegisBans.HashOf of the lower-case code (full-width typed)'
        & $check ([PocketRolesLauncher.Evidence]::FriendCodeHash('Taro 1234') -eq '') 'friend code: not a friend code'
        & $check ((Resolve-ExportKey 'hello') -eq $null) 'export key: garbage refused'

        if ($Fixture -and [IO.File]::Exists($Fixture)) {
            $sec = ''; $trail = New-Object 'System.Collections.Generic.List[string]'; $log = New-Object 'System.Collections.Generic.List[string]'
            $want = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase); $expect = @()
            foreach ($l in [IO.File]::ReadAllLines($Fixture, $utf8)) {
                if ($l -match '^\[(trail|log|want|expect)\]$') { $sec = $Matches[1]; continue }
                if ($l.StartsWith('#') -or $l -eq '') { continue }
                switch ($sec) { 'trail' { $trail.Add($l) } 'log' { $log.Add($l) } 'want' { $p = $l.Split("`t", 2); $want[$p[0]] = $(if ($p.Length -gt 1) { $p[1] } else { '' }) } 'expect' { $expect += $l } }
            }
            & $check ([PocketRolesLauncher.Evidence]::Detection($trail) -eq $want['AEG-7F3K2']) 'fixture: the same detection text as the mod'
            $got = [PocketRolesLauncher.Evidence]::Backing($log, $want)
            $flat = @(); foreach ($k in @($got.Keys | Sort-Object)) { foreach ($x in $got[$k]) { $flat += ($k + "`t" + $x) } }
            & $check ((($flat | Sort-Object) -join "`n") -eq (($expect | Sort-Object) -join "`n")) 'fixture: the same backing lines as the mod'
        } else { [Console]::WriteLine('(no -Fixture: the mod fixture comparison was skipped)') }

        # ---- a small evidence folder: player A (2 records), player B (1), A's older record's log is 40 days old
        $fcB = & $hex ('PocketRoles.Aegis.v1' + 'jiro#5678')
        $phB = & $hex ('PocketRoles.Aegis.v1' + 'fedcba9876543210fedcba9876543210')
        $now = Get-Date
        $mk = {
            param([string]$id, [string]$name, [string]$fc, [string]$ph, [string]$code, [datetime]$t, [string]$src, [string]$rule, [string[]]$trailLines, [string]$erased = '')
            $o = '{' + "`n" + '  "format": "PocketRoles.AegisEvidence",' + "`n" + '  "version": 1,' + "`n" + '  "id": "' + $id + '",' + "`n" + '  "time": "' + $t.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') + '",' + "`n" +
                '  "action": "ban",' + "`n" + '  "source": "' + $src + '",' + "`n" + '  "rule": "' + $rule + '",' + "`n" +
                $(if ($erased) { '  "erased": "' + $erased + '",' + "`n" } else { '' }) +
                '  "player": {' + "`n" + '    "name": "' + $name + '",' + "`n" + '    "hash": "' + $fc + '",' + "`n" + '    "puidHash": "' + $ph + '",' + "`n" + '    "eraseCode": "' + $code + '",' + "`n" + '    "clientId": 5' + "`n" + '  },' + "`n" +
                '  "lobby": { "code": "ABCDEF" },' + "`n" + '  "log": [ ' + ((@($trailLines) | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ' ],' + "`n" + '  "note": ""' + "`n" + '}'
            $p = Join-Path $evDir ($id + '.json')
            [IO.File]::WriteAllText($p, $o, $utf8)
            [IO.File]::SetLastWriteTime($p, $t)
        }
        $tA1 = $now.AddDays(-40); $tA2 = $now.AddDays(-5); $tB1 = $now.AddDays(-10); $tA0 = $now.AddDays(-80); $tOld = $now.AddDays(-95)
        $detA1 = 'CheatDetector: KillRole #3 たろう (client 5): killed #4 without a killing role'
        & $mk 'AEG-AAAA1' 'たろう' $fcA $phA $codeA $tA1 'auto' 'KillRole' @(('10:00:00Z joined as たろう'), ($tA1.ToUniversalTime().ToString('HH:mm:ss') + 'Z ' + $detA1))
        & $mk 'AEG-AAAA2' 'たろう' $fcA $phA $codeA $tA2 'manual' 'manual' @('10:00:00Z joined as たろう')
        & $mk 'AEG-AAAA0' 'たろう' $fcA $phA $codeA $tA0 'manual' 'manual' @()
        & $mk 'AEG-BBBB1' 'じろう' $fcB $phB '' $tB1 'auto' 'ChatFlood' @('10:00:00Z CheatDetector: ChatFlood (Repeat) #1 じろう (client 7): 5 chat lines')
        & $mk 'AEG-OLD95' 'さぶろう' $fcB $phB '' $tOld 'manual' 'manual' @()
        # review 2026-09-23: A's 200-day record, kept because an entry of aegis-bans.json still names it (a ban in force);
        # A's blanked record (an erase request), with a leftover backing file; player C, whose code is on the erase list
        & $mk 'AEG-AAAA9' 'たろう' $fcA $phA $codeA $now.AddDays(-200) 'manual' 'manual' @()
        & $mk 'AEG-AAAA3' '' $fcA $phA $codeA $now.AddDays(-10) 'manual' 'manual' @() ($now.AddDays(-9).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
        [IO.File]::WriteAllText((Join-Path $evDir 'AEG-AAAA3.log'), "# PocketRoles: left over`r`n[Info   :PocketRoles] AegisEvidence: AEG-AAAA3 written (ban, manual, puid-hash " + $phA.Substring(0, 8) + ")`r`n", $utf8)
        $mkCode = {
            param([string]$base15)
            foreach ($c in 'BDFGHJKMNPRSTVXZ'.ToCharArray()) { $v = [PocketRolesLauncher.Evidence]::NormalizeEraseCode($base15 + $c); if ($v) { return $v } }
            return ''
        }
        $codeC = & $mkCode 'BDFGHJKMNPRSTVX'
        $phC = & $hex ('PocketRoles.Aegis.v1' + '11112222333344445555666677778888')
        & $check ([bool]$codeC) 'self-test: a second valid erase code was made'
        & $mk 'AEG-CCCC1' 'しろう' '' $phC $codeC $now.AddDays(-20) 'manual' 'manual' @()   # erase list covers it: left out
        & $mk 'AEG-CCCC2' 'しろう' '' $phC $codeC $now.AddDays(-20) 'manual' 'manual' @()   # named by a ban in force: stays
        $prDir = Join-Path $script:Modded 'BepInEx\PocketRoles'
        [void][IO.Directory]::CreateDirectory($prDir)
        [IO.File]::WriteAllText((Join-Path $prDir 'aegis-bans.json'),
            '{ "format": "PocketRoles.AegisBans", "bans": [ { "hash": "' + $phA + '", "evidence": "AEG-AAAA9", "active": true }, { "hash": "' + $phC + '", "eraseCode": "' + $codeC + '", "evidence": "AEG-CCCC2", "active": true } ] }', $utf8)
        [IO.File]::WriteAllText((Join-Path $prDir 'aegis-rules-cache.txt'),
            ("version=9`r`n[erase]`r`n# a request`r`n@" + $now.AddDays(-5).ToUniversalTime().ToString('yyyy-MM-dd') + "`r`n" + [PocketRolesLauncher.Evidence]::NormalizeEraseCode($codeC).Insert(8, ' ') + "`r`n"), $utf8)
        $oldLog = Join-Path $script:LogArchiveDir (Get-LogArchiveName $tA1)
        [IO.File]::WriteAllText($oldLog, (@(
            '[Info   :PocketRoles] loaded',
            '[Warning:PocketRoles] CheatDetector: ChatFlood (Repeat) #1 じろう (client 7): 5 chat lines',
            '[Info   :PocketRoles] chat: じろう: jiro#5678 is my friend code',
            ('[Warning:PocketRoles] ' + $detA1 + ' (puid ' + $puidA + ')'),
            '[Info   :PocketRoles] AegisEvidence: AEG-AAAA1 written (ban, KillRole, puid-hash ' + $phA.Substring(0, 8) + ')',
            '[Info   :PocketRoles] AegisEvidence: AEG-AAAA0 written (ban, manual, puid-hash ' + $phA.Substring(0, 8) + ')'
        ) -join "`r`n"), $utf8)
        [IO.File]::WriteAllText($script:LogPath, (@(
            '[Info   :PocketRoles] loaded',
            '[Info   :PocketRoles] AegisEvidence: AEG-AAAA2 written (ban, manual, puid-hash ' + $phA.Substring(0, 8) + ')',
            '[Info   :PocketRoles] AegisEvidence: AEG-BBBB1 written (ban, ChatFlood, puid-hash ' + $phB.Substring(0, 8) + ')'
        ) -join "`r`n"), $utf8)
        # the Desktop zips: one 31 days old (goes), one 29 days old (stays)
        $zOld = Join-Path $script:Desktop ('PocketRoles-evidence-' + $now.AddDays(-31).ToString('yyyyMMdd-HHmm') + '.zip')
        $zNew = Join-Path $script:Desktop ('PocketRoles-evidence-' + $now.AddDays(-29).ToString('yyyyMMdd-HHmm') + '.zip')
        # v0.5.5 review: the new name goes to the second, and a second zip of the same second gets -2
        $zSec = Join-Path $script:Desktop ('PocketRoles-evidence-' + $now.AddDays(-31).ToString('yyyyMMdd-HHmmss') + '.zip')
        $zSec2 = Join-Path $script:Desktop ('PocketRoles-evidence-' + $now.AddDays(-31).ToString('yyyyMMdd-HHmmss') + '-2.zip')
        foreach ($z in @($zOld, $zNew, $zSec, $zSec2)) { [IO.File]::WriteAllText($z, 'x') }

        # ---- 「A」: the 40-day log goes, its 2 backing lines stay next to AEG-AAAA1 (and 1 next to AEG-AAAA0)
        Remove-ExpiredLocalData
        & $check (-not [IO.File]::Exists($oldLog)) 'the 40-day log is deleted (logs keep 30 days)'
        $bk = Join-Path $evDir 'AEG-AAAA1.log'
        & $check ([IO.File]::Exists($bk)) 'backing file kept for AEG-AAAA1'
        if ([IO.File]::Exists($bk)) {
            $bl = @([IO.File]::ReadAllLines($bk, $utf8))
            & $check ($bl.Count -eq 3 -and $bl[0].StartsWith('# ') -and $bl[1].Contains('KillRole #3') -and $bl[2].Contains('AegisEvidence: AEG-AAAA1 written')) 'backing: header, the detection line, the written line'
            & $check (-not (($bl -join "`n").Contains('じろう'))) 'backing: nothing about player B (no chat, no other detection)'
        }
        & $check ([IO.File]::Exists((Join-Path $evDir 'AEG-AAAA0.log')) -and @([IO.File]::ReadAllLines((Join-Path $evDir 'AEG-AAAA0.log'), $utf8)).Count -eq 2) 'backing: a manual record keeps its written line only'
        & $check (-not [IO.File]::Exists((Join-Path $evDir 'AEG-BBBB1.log'))) 'no backing file for a record whose log is not deleted'
        & $check (-not [IO.File]::Exists($zOld) -and [IO.File]::Exists($zNew)) 'one-player zips: deleted after 30 days like report zips'
        & $check (-not [IO.File]::Exists($zSec) -and -not [IO.File]::Exists($zSec2)) 'one-player zips with seconds (and -2) in the name are deleted too'
        & $check ([IO.File]::Exists($script:LogPath)) 'the current log stays'

        # ---- 「B」: A by erase code, by friend code, by evidence id; B alone; unknown; garbage
        foreach ($who in @(('bdzn-xhnj-jsxd-gzdg'), ('taro#1234'), ('aeg-aaaa2'))) {
            $zip = Invoke-ExportOne $who
            & $check ([bool]$zip -and [IO.File]::Exists($zip)) ('export by ' + $who + ': zip made')
            if (-not $zip -or -not [IO.File]::Exists($zip)) { continue }
            $za = [IO.Compression.ZipFile]::OpenRead($zip)
            try {
                $names = @($za.Entries | ForEach-Object { $_.FullName } | Sort-Object)
                & $check ((($names) -join ',') -eq 'evidence/AEG-AAAA0.json,evidence/AEG-AAAA0.log,evidence/AEG-AAAA1.json,evidence/AEG-AAAA1.log,evidence/AEG-AAAA2.json,evidence/AEG-AAAA2.log,evidence/AEG-AAAA9.json,export.txt,launcher-state.json,system.txt') ('export by ' + $who + ': only A''s records and their backing lines (the blanked one left out, the 200-day one kept by a ban in force): ' + ($names -join ','))
                $all = ''
                foreach ($e in $za.Entries) { $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $all += $sr.ReadToEnd() + "`n" } finally { $sr.Dispose() } }
                & $check (-not $all.Contains('じろう') -and -not $all.Contains('BBBB1') -and -not $all.Contains($phB) -and -not $all.Contains($fcB)) ('export by ' + $who + ': nothing about player B')
                & $check (-not $all.Contains($fcA) -and -not $all.ToLowerInvariant().Contains('taro#1234')) ('export by ' + $who + ': neither the friend code nor its hash')
                & $check (-not $all.Contains($puidA) -and $all.Contains($phA) -and $all.Contains($codeA)) ('export by ' + $who + ': identity = PUID hash + erase code, the PUID itself masked')
                & $check ($all.Contains('AegisEvidence: AEG-AAAA2 written') -and $all.Contains('KillRole #3')) ('export by ' + $who + ': backing lines from the current log and from the kept file')
                # review 2026-09-23: the notice for the author, the honest "other players" line, and the two headers apart
                $txt = ''
                $e = $za.GetEntry('export.txt')
                if ($e) { $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $txt = $sr.ReadToEnd() } finally { $sr.Dispose() } }
                & $check ($txt.Contains('!! for the author only') -and $txt.Contains($script:MailHost)) ('export by ' + $who + ': export.txt says "the author only"')
                & $check ($txt.Contains('other players   : no other player''s records') -and $txt.Contains('can name another player') -and -not $txt.Contains('other players   : none')) ('export by ' + $who + ': export.txt is honest about names in a detection line')
                & $check ($txt.Contains('does not prove who sent it')) ('export by ' + $who + ': export.txt says the code is no proof of identity')
                $bkLive = ''; $bkKept = ''
                $e = $za.GetEntry('evidence/AEG-AAAA2.log'); if ($e) { $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $bkLive = $sr.ReadToEnd() } finally { $sr.Dispose() } }
                $e = $za.GetEntry('evidence/AEG-AAAA1.log'); if ($e) { $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $bkKept = $sr.ReadToEnd() } finally { $sr.Dispose() } }
                & $check ($bkLive.Contains('copied from that log for this export') -and -not $bkLive.Contains('kept after that log was deleted')) ('export by ' + $who + ': lines found in a live log say so')
                & $check ($bkKept.Contains('kept after that log was deleted')) ('export by ' + $who + ': lines kept from a deleted log say so')
            } finally { $za.Dispose() }
            Remove-FileQuiet $zip
        }
        $zb = Invoke-ExportOne 'AEG-BBBB1'
        if ($zb) {
            $za = [IO.Compression.ZipFile]::OpenRead($zb)
            try { & $check ((@($za.Entries | Where-Object { $_.FullName -like 'evidence/*.json' } | ForEach-Object { $_.Name }) -join ',') -eq 'AEG-BBBB1.json') 'export of B: B''s records only, and not the 95-day one the mod has not deleted yet' } finally { $za.Dispose() }
            Remove-FileQuiet $zb
        } else { & $check $false 'export of B: zip made' }
        # review 2026-09-23: the erase list of the cached definitions file is applied to the zip; a ban in force still keeps its record
        $zc = Invoke-ExportOne $codeC
        if ($zc) {
            $za = [IO.Compression.ZipFile]::OpenRead($zc)
            try {
                $names = @($za.Entries | Where-Object { $_.FullName -like 'evidence/*.json' } | ForEach-Object { $_.Name })
                & $check (($names -join ',') -eq 'AEG-CCCC2.json') ('export of C: only the record of the ban in force (the erased one is left out): ' + ($names -join ','))
            } finally { $za.Dispose() }
            Remove-FileQuiet $zc
        } else { & $check $false 'export of C: zip made' }
        & $check ((Invoke-ExportOne 'KMNP RSTV XZBD FGHJ') -eq $null) 'export: an unknown or invalid code gives no zip'
        & $check ((Invoke-ExportOne 'nobody#0000') -eq $null) 'export: a friend code without records gives no zip'
        $llog = $(if ([IO.File]::Exists($script:LauncherLog)) { [IO.File]::ReadAllText($script:LauncherLog, $utf8) } else { '' })
        & $check ($llog.Contains('evidence export: ') -and $llog.Contains('searched by code') -and -not $llog.Contains($codeA)) 'launcher.log: one line per export, without the typed key'

        # ---- the report zip: 90 days, with the backing file
        # 旧版の通信診断は現在・過去の両ログから取り除き、前後の通常行は残す。
        $pastWire = Get-LogArchiveName $now.AddDays(-1)
        $wireLines = @(
            '[Info   :PocketRoles] keep-before',
            "[Info   :PocketRoles] Wire: SEND 仮の発言`r続き hex=616263",
            '[Info   :PocketRoles] Wire:   last unreliable | RECV hex=646566',
            '[Info   :PocketRoles] Wire: OnPlayerJoined 仮の表示名',
            '[Warning:PocketRoles] WireLog recv: 仮の例外',
            '[続き] 任意の文字',
            '[Info   :PocketRoles] keep-after'
        )
        [IO.File]::AppendAllText($script:LogPath, "`r`n" + ($wireLines -join "`r`n"), $utf8)
        [IO.File]::WriteAllText((Join-Path $script:LogArchiveDir $pastWire), ($wireLines -join "`n") + "`nWireLog: Tags: 末尾", $utf8)
        $rz = Invoke-Report
        if ($rz -and [IO.File]::Exists($rz)) {
            $za = [IO.Compression.ZipFile]::OpenRead($rz)
            try {
                foreach ($entryName in @('LogOutput.log', $pastWire)) {
                    $entry = $za.GetEntry($entryName)
                    & $check ($null -ne $entry) "報告に通常のログがある $entryName"
                    if (!$entry) { continue }
                    $sr = [IO.StreamReader]::new($entry.Open(), [Text.Encoding]::UTF8)
                    try { $body = $sr.ReadToEnd() } finally { $sr.Dispose() }
                    & $check ($body.Contains('keep-before') -and $body.Contains('keep-after')) "通常行を保持 $entryName"
                    & $check ($body -notmatch 'Wire|仮の|続き|任意の文字|616263|646566|末尾') "旧版の診断行を除外 $entryName"
                }
                $names = @($za.Entries | Where-Object { $_.FullName -like 'evidence/*' } | ForEach-Object { $_.Name } | Sort-Object)
                & $check (($names -join ',') -eq 'AEG-AAAA0.json,AEG-AAAA0.log,AEG-AAAA1.json,AEG-AAAA1.log,AEG-AAAA2.json,AEG-AAAA3.json,AEG-BBBB1.json,AEG-CCCC1.json,AEG-CCCC2.json') ('report zip: the last 90 days (80 in, 95 and 200 out) with their backing files, and no backing file for the blanked record: ' + ($names -join ','))
                $e = $za.GetEntry('evidence/AEG-AAAA1.log')
                if ($e) { $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); try { $t = $sr.ReadToEnd() } finally { $sr.Dispose() }; & $check ($t.Contains('<puid-masked>') -and -not $t.Contains($puidA)) 'report zip: backing lines masked like the logs' }
            } finally { $za.Dispose() }
        } else { & $check $false 'report zip made' }
    } catch {
        & $check $false ('self-test threw: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
    } finally {
        try { if ($sha) { $sha.Dispose() } } catch { }
        try { [IO.Directory]::Delete($root, $true) } catch { }
        $script:Modded = $savedSelfTestPaths[0]; $script:Steam = $savedSelfTestPaths[1]; $script:SteamOverride = $savedSelfTestPaths[2]
        $script:Desktop = $savedSelfTestPaths[3]; $script:Cache = $savedSelfTestPaths[4]; $script:LauncherLog = $savedSelfTestPaths[5]
        $script:StateFile = $savedSelfTestPaths[6]; $script:LogPath = $savedSelfTestPaths[7]; $script:LogArchiveDir = $savedSelfTestPaths[8]
        $script:DllPath = $savedSelfTestPaths[9]; $script:CfgPath = $savedSelfTestPaths[10]; $env:LOCALAPPDATA = $savedSelfTestPaths[11]
    }
    [Console]::WriteLine('launcher self-test: ' + $script:StPass + ' passed, ' + $script:StFail + ' failed')
    return ($script:StFail -eq 0)
}

# ---------- headless ----------
if ($script:Headless -and $Action -eq 'SelfTest') {
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
    exit $(if (Invoke-LauncherSelfTest) { 0 } else { 1 })
}
if ($script:Headless) {
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
    Log ('PocketRoles Launcher ' + $script:LauncherVersion + ' headless: ' + $Action)
    Log (T 'log_mode' $(if ($script:DevMode) { T 'mode_dev' $script:Src } else { T 'mode_friend' }))
    Log (T 'log_modded' $script:Modded)
    Log (T 'log_steam' $(if ($script:Steam) { $script:Steam } else { T 'v_notfound' }))
    Remove-ExpiredLocalData   # v0.5.5 privacy: 30 days (before Save-GameLog: an old log is not archived first)
    [void](Save-GameLog)
    Compress-OldGameLogs
    $ok = $true
    switch ($Action) {
        'Install' { $ok = Invoke-Install }
        'Check'   { $ok = Invoke-CheckUpdate }
        'Report'  { $ok = [bool](Invoke-Report) }
        'ExportOne' { $ok = [bool](Invoke-ExportOne $Who) }
        'Status'  { foreach ($l in (Get-StatusLines)) { Log $l }; $ok = $true }
        default   { Log ('unknown -Action: ' + $Action + ' (Install | Check | Report | ExportOne -Who <code> | Status | SelfTest)'); $ok = $false }
    }
    exit $(if ($ok) { 0 } else { 1 })
}

# ---------- UI ----------
$form = New-Object System.Windows.Forms.Form
$form.Size = New-Object System.Drawing.Size(640, 610)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Meiryo UI', 9)
if (Test-Path $script:IconPath) { try { $form.Icon = New-Object System.Drawing.Icon($script:IconPath) } catch { } }

$script:TitleLabel = New-Object System.Windows.Forms.Label
$script:TitleLabel.Font = New-Object System.Drawing.Font('Meiryo UI', 13, [System.Drawing.FontStyle]::Bold)
$script:TitleLabel.AutoSize = $true
$script:TitleLabel.Location = New-Object System.Drawing.Point(16, 12)
$form.Controls.Add($script:TitleLabel)

$script:LangLabel = New-Object System.Windows.Forms.Label
$script:LangLabel.AutoSize = $true
$script:LangLabel.Location = New-Object System.Drawing.Point(468, 18)
$form.Controls.Add($script:LangLabel)

$script:LangBox = New-Object System.Windows.Forms.ComboBox
$script:LangBox.DropDownStyle = 'DropDownList'
$script:LangBox.Location = New-Object System.Drawing.Point(512, 14)
$script:LangBox.Size = New-Object System.Drawing.Size(100, 24)
foreach ($n in $script:LangNames) { [void]$script:LangBox.Items.Add($n) }
$script:LangBox.SelectedIndex = [array]::IndexOf($script:LangCodes, $script:Lang)
$form.Controls.Add($script:LangBox)

$script:AlertLabel = New-Object System.Windows.Forms.Label
$script:AlertLabel.AutoSize = $false
$script:AlertLabel.Size = New-Object System.Drawing.Size(600, 22)
$script:AlertLabel.Location = New-Object System.Drawing.Point(16, 46)
$script:AlertLabel.Font = New-Object System.Drawing.Font('Meiryo UI', 9, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($script:AlertLabel)

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.AutoSize = $false
$script:StatusLabel.Size = New-Object System.Drawing.Size(600, 112)
$script:StatusLabel.Location = New-Object System.Drawing.Point(16, 72)
$script:StatusLabel.Font = New-Object System.Drawing.Font('MS Gothic', 10)
$form.Controls.Add($script:StatusLabel)

$panel = New-Object System.Windows.Forms.FlowLayoutPanel
$panel.Location = New-Object System.Drawing.Point(12, 190)
$panel.Size = New-Object System.Drawing.Size(610, 120)
$form.Controls.Add($panel)

function Add-Button([string]$key, [scriptblock]$action, [int]$width = 140) {
    $b = New-Object System.Windows.Forms.Button
    $b.Tag = $key
    $b.Text = (T $key)
    $b.AutoSize = $true
    $b.AutoSizeMode = 'GrowAndShrink'
    $b.MinimumSize = New-Object System.Drawing.Size($width, 32)
    $b.Padding = New-Object System.Windows.Forms.Padding(8, 0, 8, 0)
    $b.Add_Click({
        if ($script:Busy) { return }
        Set-Busy $true
        try { & $action } catch { Log (T 'err' $_.Exception.Message) }
        finally { Set-Busy $false; Refresh-Status }
    }.GetNewClosure())
    $panel.Controls.Add($b)
    $script:Buttons += $b
}

if ($script:DevMode) {
    Add-Button 'btn_launch_dev' { Invoke-Launch } 150
    Add-Button 'btn_update_dev' {
        Refresh-Status
        if ($script:NeedsUpdate) { [void](Invoke-Update) } else {
            if ($script:GameVersionsKnown) { Log 'ゲームは最新です (Steam 版と同じバージョン)。' } else { Log (T 'al_gameunknown_dev') }
            if ($script:NeedsRebuild) { [void](Invoke-Build) }
        }
    } 150
    Add-Button 'btn_rebuild' { [void](Invoke-Build) } 120
    Add-Button 'btn_ghcheck' { [void](Invoke-RepairButton $true) } 150
    Add-Button 'btn_vanilla' { Start-Process 'steam://rungameid/945360' | Out-Null; Log (T 'la_vanilla') } 170
    Add-Button 'btn_cfg' { Open-File $script:CfgPath (T 'f_cfg') } 150
    Add-Button 'btn_log' { Open-File $script:LogPath (T 'f_log') } 120
    Add-Button 'btn_readme' { Open-File (Get-ReadmePath) (T 'f_readme') } 140
    Add-Button 'btn_folder' { if (Test-Path -LiteralPath $script:Modded -PathType Container) { Start-Process explorer.exe -ArgumentList ('"' + $script:Modded + '"') | Out-Null } else { $script:AlertLabel.Text = (T 'folder_missing'); $script:AlertLabel.ForeColor = [Drawing.Color]::Firebrick } } 150
    Add-Button 'btn_report' { [void](Invoke-Report) } 150
    Add-Button 'btn_export' { $w = Show-ExportInput; if ($w) { [void](Invoke-ExportOne $w) } } 150
    Add-Button 'btn_logdir' { Open-LogArchiveDir } 150
} else {
    Add-Button 'btn_install' { [void](Invoke-RepairButton $false) } 150
    Add-Button 'btn_check' {
        $r = Invoke-CheckUpdate
        Refresh-Status
        if ($script:Installed -and $script:NeedsUpdate) {
            $question = if ($script:CopyPending) { T 'sync_retry_q' } else { T 'sync_q' $script:ModVer $script:SteamVer }
            if (Ask-YesNo $question) { [void](Sync-GameCopy) }
        }
    } 150
    Add-Button 'btn_launch' { Invoke-Launch } 150
    # v0.5.5 (「バニラを遊びたくなったらどうするの？」): plain Among Us from Steam, always one click away
    Add-Button 'btn_vanilla_friend' { Start-Process ('steam://rungameid/' + $script:SteamAppId) | Out-Null; Log (T 'la_vanilla') } 170
    Add-Button 'btn_report' { [void](Invoke-Report) } 150
    Add-Button 'btn_export' { $w = Show-ExportInput; if ($w) { [void](Invoke-ExportOne $w) } } 150
    Add-Button 'btn_cfg' { Open-File $script:CfgPath (T 'f_cfg') } 140
    Add-Button 'btn_log' { Open-File $script:LogPath (T 'f_log') } 120
    Add-Button 'btn_readme' { Open-File (Get-ReadmePath) (T 'f_readme') } 140
    Add-Button 'btn_folder' { Start-Process explorer.exe -ArgumentList ('"' + $script:Modded + '"') | Out-Null } 150
    Add-Button 'btn_logdir' { Open-LogArchiveDir } 150
}

# size of the past-session logs, right after the logs-folder button (last row of the panel: 2-3 buttons, room to spare)
$script:LogSizeLabel = New-Object System.Windows.Forms.Label
$script:LogSizeLabel.AutoSize = $true
$script:LogSizeLabel.Margin = New-Object System.Windows.Forms.Padding(6, 11, 3, 3)
$panel.Controls.Add($script:LogSizeLabel)
$script:LogTip = New-Object System.Windows.Forms.ToolTip
$script:LogDirButton = $script:Buttons[$script:Buttons.Count - 1]   # btn_logdir (added last in both modes)

$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Multiline = $true
$script:LogBox.ReadOnly = $true
$script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.Location = New-Object System.Drawing.Point(16, 316)
$script:LogBox.Size = New-Object System.Drawing.Size(596, 245)
$script:LogBox.Font = New-Object System.Drawing.Font('MS Gothic', 9)
$form.Controls.Add($script:LogBox)

# UI fonts per language: the Japanese UI fonts have no Simplified-Chinese glyphs (boxes in the 中文 mode).
function Get-UiFont([single]$size, [System.Drawing.FontStyle]$style = [System.Drawing.FontStyle]::Regular, [switch]$Mono) {
    $name = if ($Mono) { 'MS Gothic' } else { 'Meiryo UI' }
    if ($script:Lang -eq 'zh-CN') { $name = if ($Mono) { 'Microsoft YaHei' } else { 'Microsoft YaHei UI' } }
    elseif ($script:Lang -eq 'en') { $name = if ($Mono) { 'Consolas' } else { 'Segoe UI' } }
    try { return New-Object System.Drawing.Font($name, $size, $style) } catch { return New-Object System.Drawing.Font('Meiryo UI', $size, $style) }
}

function Apply-Fonts {
    try {
        $form.Font = Get-UiFont 9
        $script:TitleLabel.Font = Get-UiFont 13 ([System.Drawing.FontStyle]::Bold)
        $script:AlertLabel.Font = Get-UiFont 9 ([System.Drawing.FontStyle]::Bold)
        $script:StatusLabel.Font = Get-UiFont 10 -Mono
        $script:LogBox.Font = Get-UiFont 9 -Mono
    } catch { }
}

# v0.5.5: the button panel is as tall as its rows (the one-player evidence button can add a row, and button widths change
# with the language); the log box and the window follow. 3 rows (or fewer) = the old fixed layout.
function Update-ButtonLayout {
    try {
        $pref = $panel.GetPreferredSize((New-Object System.Drawing.Size($panel.Width, 0)))
        $h = [Math]::Max(120, $pref.Height)
        if ($panel.Height -ne $h) {
            $panel.Height = $h
            $script:LogBox.Top = $panel.Top + $h + 6
            $form.ClientSize = New-Object System.Drawing.Size($form.ClientSize.Width, ($script:LogBox.Top + $script:LogBox.Height + 10))
        }
    } catch { }
}

function Apply-Language {
    Apply-Fonts
    $form.Text = 'PocketRoles Launcher'
    $script:TitleLabel.Text = if ($script:DevMode) { T 'title_dev' } else { T 'title_friend' }
    $script:LangLabel.Text = (T 'lang')
    foreach ($b in $script:Buttons) { $b.Text = (T $b.Tag) }
    Refresh-Status
    Update-ButtonLayout
}

$script:UiReady = $false
$script:LangBox.Add_SelectedIndexChanged({
    if (-not $script:UiReady) { return }
    $i = $script:LangBox.SelectedIndex
    if ($i -lt 0) { return }
    $script:Lang = $script:LangCodes[$i]
    Update-State @{ lang = $script:Lang }
    Apply-Language
})

Apply-Language

function Start-Aegis {
    # v0.5.4: Aegis Anti-Cheat (aegis\Aegis.ps1), its own app: the scan screen, then a tray icon while the launcher / game run.
    # Started once per launcher window; it quits by itself when the launcher is closed and no game runs.
    if ($script:Headless) { return }
    $a = Join-Path $script:Here 'aegis\Aegis.ps1'
    if (-not (Test-Path $a)) { return }
    try {
        # a second launcher window keeps an already running Aegis alive (it reads this file)
        $dir = Join-Path $env:LOCALAPPDATA 'PocketRoles\Aegis'
        if (-not (Test-Path $dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        [IO.File]::WriteAllText((Join-Path $dir 'launcher.pid'), [string]$PID)
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $a + '"'),
                     '-GameDir', ('"' + $script:Modded + '"'), '-LauncherPid', $PID, '-Lang', $script:Lang)
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden | Out-Null
    } catch { Log ('Aegis: ' + $_.Exception.Message) }
}

function New-AegisBanShortcut {
    # v0.5.5: the maintainer's ban console (aegis\AegisBan.cmd) as the desktop shortcut "Aegis BAN 管理", only in developer
    # mode on a PC that holds the definitions signing key (%APPDATA%\PocketRoles\signing\definitions-private*, or
    # protected-keys.txt once tools\sign-definitions.ps1 -Protect replaced it with a password-protected copy: only the names
    # are looked for, the key is never read). Made again when it points elsewhere; never removed.
    if ($script:Headless -or -not $script:DevMode) { return }
    try {
        $signDir = Join-Path $env:APPDATA 'PocketRoles\signing'
        if (-not (Test-Path -Path (Join-Path $signDir 'definitions-private*')) -and -not (Test-Path -LiteralPath (Join-Path $signDir 'protected-keys.txt'))) { return }
        $cmd = Join-Path $script:Here 'aegis\AegisBan.cmd'
        if (-not (Test-Path -LiteralPath $cmd)) { return }
        $icon = Join-Path $script:Src 'assets\Aegis.ico'
        if (-not (Test-Path -LiteralPath $icon)) { $icon = $script:IconPath }
        $lnk = Join-Path $script:Desktop 'Aegis BAN 管理.lnk'
        $ws = New-Object -ComObject WScript.Shell
        if (Test-Path -LiteralPath $lnk) {
            $old = $ws.CreateShortcut($lnk)
            if ($old.TargetPath -eq $cmd -and $old.IconLocation -eq ($icon + ',0')) { return }
        }
        $s = $ws.CreateShortcut($lnk)
        $s.TargetPath = $cmd
        $s.WorkingDirectory = Split-Path -Parent $cmd
        $s.Description = 'Aegis BAN 管理 (PocketRoles)'
        $s.WindowStyle = 7   # minimized: the .cmd only starts the hidden PowerShell
        if (Test-Path -LiteralPath $icon) { $s.IconLocation = $icon + ',0' }
        $s.Save()
        Log (T 'in_shortcut' $lnk)
    } catch { Log ('Aegis BAN: ' + $_.Exception.Message) }
}

$form.Add_Shown({
    $script:UiReady = $true
    Start-Aegis
    New-AegisBanShortcut
    Refresh-Status
    Log (T 'log_mode' $(if ($script:DevMode) { T 'mode_dev' $script:Src } else { T 'mode_friend' }))
    Log (T 'log_modded' $script:Modded)
    Log (T 'log_steam' $(if ($script:Steam) { $script:Steam } else { T 'v_notfound' }))
    # v0.5.5: delete what is 30 days old, keep the last session's log, zip week-old ones (clicks during the Pump inside Log
    # are ignored meanwhile)
    $script:Busy = $true
    try { Remove-ExpiredLocalData; [void](Save-GameLog); Compress-OldGameLogs } finally { $script:Busy = $false }
    Update-LogSizeLabel -Announce
    if ($AutoLaunch) { Log (T 'auto_launch'); Set-Busy $true; try { Invoke-Launch } finally { Set-Busy $false; Refresh-Status } }
    if ($script:CopyPending) { Log (T 'al_copypending') }
    elseif ($script:DevMode -and $script:NeedsUpdate) { Log (T 'al_update' $script:ModVer $script:SteamVer) }
    if (Test-ModExtractionPending) { Log (Get-ModRepairMessage) }
    elseif (-not $script:DevMode -and -not $script:Installed) { Log (T 'al_notinstalled') }
})

[void]$form.ShowDialog()

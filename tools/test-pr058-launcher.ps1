# ランチャーの必要な関数と文言だけを取り出し、窓・通信・実際のゲームやログを使わずに調べる。
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Drawing
$launcher = Join-Path (Split-Path -Parent $PSScriptRoot) 'PocketRolesLauncher.ps1'
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($launcher, [ref]$null, [ref]$errors)
if ($errors.Count) { throw $errors[0] }
$names = @('Format-Size', 'Read-TextCapped', 'Mask-Identities', 'Mask-Secrets', 'Mask-Text', 'Mask-ShortHashes',
           'T', 'Pad', 'Get-GameVersion', 'Get-StatusLines', 'Get-StatusAlertKey', 'Refresh-Status',
           'Get-ModRepairMessage', 'Get-GameCopyMarkerPath', 'Test-GameCopyPending', 'Ensure-Dir', 'Copy-GameFiles',
           'Invoke-GameCopyPasses', 'Step-CopyGame', 'Sync-GameCopy', 'Invoke-Launch', 'Invoke-Update')
foreach ($statement in $ast.EndBlock.Statements) {
    if (($statement -is [Management.Automation.Language.FunctionDefinitionAst] -and $statement.Name -in $names) -or
        ($statement -is [Management.Automation.Language.AssignmentStatementAst] -and
         $statement.Left.Extent.Text -in '$script:Strings', '$script:ReportPastLogMax')) {
        # 起動の分岐が壊れても、試験中は実際の確認窓を開かない。
        . ([scriptblock]::Create($statement.Extent.Text.Replace('[System.Windows.Forms.MessageBox]', '[UnexpectedDialog]')))
    }
}

$ok = $ng = 0
function Test-Result([bool]$passed, [string]$name) {
    if ($passed) { $script:ok++ } else { $script:ng++; Write-Output "NG $name" }
}
function Read-ReportLog([string]$text, [int]$max) {
    [IO.File]::WriteAllText($logFile, $text, [Text.Encoding]::ASCII)
    return (Mask-Identities (Mask-Secrets (Read-TextCapped $logFile $max)))
}

# Get-StatusLines と Refresh-Status は実物を通す。版以外の導入状態と表示先だけを仮にする。
function Get-InstallInfo {
    return @{ gameVer = Get-GameVersion $script:Modded; exe = $true; dll = $true; bep = $true
              bepOk = $true; bepVer = 'test'; dllVer = 'test'; dllTime = ''; interop = $true }
}
function Steam-Running { return $true }
function Test-ModExtractionPending { return $false }
function Get-UpdateFloor { return $null }
function Get-PeArch { return '64' }
function Get-ProductVer { return 'test' }
function Test-FileFingerprint { return $true }
function Get-BepStatusKey { return '' }
function Load-State { return $script:fakeState }
function Update-State($changes) { foreach ($key in $changes.Keys) { $script:fakeState[$key] = $changes[$key] } }
function Log {}
function Game-Running { return $false }
function Test-InstalledModDll { return $true }
function Show-Info($text) { $script:shown = $text }
function Ask-YesNo($text) { $script:question = $text; return $script:answer }
function Test-RequiredUpdate { $script:launchChecks++; return $false }
function Clear-Interop { $script:cleared++ }
function Save-GameLog {
    # 最初の確認から起動までの間に、別の窓でコピーを始める場合。
    [IO.File]::WriteAllText($marker, '')
    return $false
}
function Move-GameLogAside {}
function Wait-Proc {}
function Start-Process($FilePath, $ArgumentList, $WindowStyle, [switch]$PassThru) {
    if ($FilePath -ne 'robocopy.exe') { throw '試験でのアプリ起動は禁止' }
    $verify = $ArgumentList -contains '/L'
    $script:steps += $(if ($verify) { '照合' } else { 'コピー' })
    if (![IO.File]::Exists($marker)) { $script:missingMarker = $true }
    if (!$verify) { Write-Version $script:Modded '2026.12.1' }
    return @{ ExitCode = $(if ($verify) { $script:verifyCode } else { $script:copyCode }) }
}
function Update-LogSizeLabel {}
function Write-Version([string]$dir, [string]$version) {
    $data = Join-Path $dir 'Among Us_Data'
    [void][IO.Directory]::CreateDirectory($data)
    [IO.File]::WriteAllText((Join-Path $data 'globalgamemanagers'), "2022.3.44f1`0$version`0", [Text.Encoding]::ASCII)
}

$work = Join-Path $PSScriptRoot ('.pr058-launcher-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $work
try {
    $logFile = Join-Path $work 'past.log'
    $before = "[Info   :PocketRoles] before`r`n"
    $wire = "[Warning:PocketRoles] Wire: disconnect`r`nprivate-1`r`nprivate-2`r`n"
    $after = "[Info   :PocketRoles] after`r`n"
    $short = Read-ReportLog ($before + $wire + $after) $script:ReportPastLogMax
    Test-Result ($short -ceq ($before + $after)) '4 短いログの通信診断だけを除去'
    # 最後の 7 MiB が切断理由の途中から始まり、最初の改行を過ぎても診断が続く。
    $prefix = $before + ('-' * 1MB) + "`n[Warning:PocketRoles] Wire: disconnect`nprivate-"
    $tail = ("1`nprivate-2`n[detail] private-3`n" + $after).PadRight(7MB, '-')
    $large = Read-ReportLog ($prefix + $tail) $script:ReportPastLogMax
    Test-Result ($large.Contains($before) -and $large.Contains($after)) '4 大きなログの前後の通常行を保持'
    Test-Result ($large -notmatch 'private|Wire:') '4 末尾 7 MiB の切れ目に残った続きも除去'
    $small = $before + ('-' * 128) + "`n" + $wire
    $body = Read-ReportLog ($small + "end`nprivate-3".PadRight(96, '-')) 128
    Test-Result ($body.Contains($before) -and !$body.Contains('private')) '4 次の見出しがないときは末尾を除外'
    $body = Read-ReportLog ($small + $after.PadRight(96, '-')) 128
    Test-Result ($body.Contains($after)) '4 見出しと切れ目が一致した通常行を保持'

    $script:Steam = Join-Path $work 'steam'
    $script:Modded = Join-Path $work 'copy'
    $script:StateFile = Join-Path $work 'launcher-state.json'
    $script:fakeState = @{ lastBuiltGameVersion = '2026.12.1'; installWarning = ''; copiedGameVersion = $null }
    $script:DllPath = Join-Path $work 'dummy.dll'
    $script:Dotnet = $work
    $script:DoorstopBytes = 0
    $script:DoorstopSha256 = ''
    $script:StatusLabel = @{ Text = '' }
    $script:AlertLabel = @{ Text = ''; ForeColor = $null }
    $script:DevMode = $false
    $script:Lang = 'ja'
    Test-Result ($null -eq (Get-GameVersion $script:Steam)) '5 ファイルなし'
    foreach ($bad in '2022.3.44', '2026.12.100', '2026.12.1f1', '2026.12.1SS', '2026.12.1.1', '12026.12.1') {
        Write-Version $script:Steam $bad
        Test-Result ($null -eq (Get-GameVersion $script:Steam)) "5 誤検出なし $bad"
    }
    Write-Version $script:Steam '2026.12.1s'
    Write-Version $script:Modded '2026.9.29'
    Refresh-Status
    Test-Result ($script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_gameupdated' '2026.9.29' '2026.12.1')) '5 小文字付きの更新案内'
    foreach ($v in '2026.12.1', '2026.12.1S', '2026.12.1.0') {
        Write-Version $script:Modded $v
        Refresh-Status
        Test-Result (!$script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_ok')) "5 表記揺れを同じ版と判定 $v"
    }
    Write-Version $script:Modded 'unknown'
    Refresh-Status
    Test-Result (!$script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_gameunknown')) '5 コピー側が不明'
    Write-Version $script:Modded '2026.12.1'
    $lock = [IO.File]::Open((Join-Path $script:Steam 'Among Us_Data\globalgamemanagers'), 'Open', 'Read', 'None')
    try {
        Refresh-Status
        Test-Result (!$script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_gameunknown')) '5 Steam 側の読み取り失敗'
    } finally { $lock.Dispose() }
    Write-Version $script:Steam 'unknown'
    foreach ($script:Lang in 'ja', 'en', 'zh-CN') {
        Refresh-Status
        Test-Result (!$script:NeedsUpdate -and $script:Strings[$script:Lang]['al_gameunknown'] -and
            $script:AlertLabel.Text -ceq (T 'al_gameunknown') -and $script:AlertLabel.Text -cne (T 'al_ok')) "5 Steam 側が不明 $script:Lang"
        Test-Result ($script:AlertLabel.Text.Contains((T 'btn_install'))) "版不明の作り直しボタン $script:Lang"
        $message = Get-ModRepairMessage
        Test-Result ($message.Contains((T 'btn_check')) -and $message.Contains((T 'btn_install')) -and
            $message.Contains('PocketRoles-')) "MOD の通信・手元両方の修復案内 $script:Lang"
        $script:DevMode = $true
        Refresh-Status
        Test-Result ($script:Strings[$script:Lang]['al_gameunknown_dev'] -and
            $script:AlertLabel.Text -ceq (T 'al_gameunknown_dev') -and !$script:AlertLabel.Text.Contains((T 'btn_install'))) "開発用の版不明 $script:Lang"
        $script:DevMode = $false
    }
    Test-Result ((Get-StatusAlertKey 'la_doorstop_diff' $true '' $false) -eq 'rq_alert') '5 必須更新の優先順位を維持'

    $script:Lang = 'ja'
    $script:launchChecks = $script:cleared = 0
    $script:question = $script:shown = ''
    $script:answer = $false
    Invoke-Launch
    Test-Result ($script:launchChecks -eq 1 -and !$script:question) '版不明だけなら起動前の質問を増やさない'
    $script:launchChecks = 0
    Write-Version $script:Steam '2026.12.1'
    foreach ($dir in $script:Steam, $script:Modded) { [IO.File]::WriteAllText((Join-Path $dir 'Among Us.exe'), 'dummy') }
    $marker = Get-GameCopyMarkerPath
    Test-Result ((Split-Path -Parent $marker) -eq $work -and $marker -ne $script:StateFile) '途中の印は状態と同じ場所の別ファイル'
    $script:steps = @()
    $script:missingMarker = $false
    $script:copyCode = 8
    $script:verifyCode = 0
    Write-Version $script:Modded '2026.9.29'
    Test-Result (!(Copy-GameFiles $script:Steam $script:Modded) -and [IO.File]::Exists($marker) -and
        ($script:steps -join ',') -eq 'コピー' -and !$script:fakeState.copiedGameVersion) '版だけ更新後にコピー失敗、完了扱いしない'
    foreach ($script:Lang in 'ja', 'en', 'zh-CN') {
        Refresh-Status
        Test-Result ($script:SteamVer -eq $script:ModVer -and $script:NeedsUpdate -and
            $script:Strings[$script:Lang]['al_copypending'] -and $script:AlertLabel.Text -ceq (T 'al_copypending')) "同じ版でも中断を表示 $script:Lang"
        $script:question = ''
        Invoke-Launch
        Test-Result ($script:Strings[$script:Lang]['sync_retry_q'] -and $script:question -ceq (T 'sync_retry_q') -and
            !$script:launchChecks -and $script:steps.Count -eq 1) "再コピーを断ったら起動しない $script:Lang"
    }
    $script:fakeState.copiedGameVersion = '2026.12.1'
    $script:copyCode = 1
    foreach ($script:verifyCode in 1, 8, -2, $null) {
        $script:steps = @()
        Test-Result (!(Step-CopyGame) -and ($script:steps -join ',') -eq 'コピー,照合' -and
            [IO.File]::Exists($marker)) "完了版が同じでも再コピーし、照合失敗なら印を残す $script:verifyCode"
    }
    Write-Version $script:Steam 'unknown'
    Refresh-Status
    Test-Result ($script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_copypending')) '版が不明でも途中の印を優先'
    Write-Version $script:Steam '2026.12.1'
    $script:verifyCode = 0
    $script:steps = @()
    $script:answer = $true
    Invoke-Launch
    Refresh-Status
    Test-Result (!$script:missingMarker -and ($script:steps -join ',') -eq 'コピー,照合' -and $script:cleared -eq 1 -and
        ![IO.File]::Exists($marker) -and !$script:NeedsUpdate -and !$script:launchChecks) '再コピーを承諾、照合成功でのみ印を消し今回は起動しない'
    $script:fakeState.copiedGameVersion = '2026.9.29'
    $script:answer = $false
    Refresh-Status
    Invoke-Launch
    Test-Result ($script:NeedsUpdate -and $script:AlertLabel.Text -ceq (T 'al_copypending') -and
        !$script:launchChecks) '途中の印なしでも完了版と違うコピーは起動しない'
    $script:DevMode = $true
    $script:answer = $true
    Invoke-Launch
    Test-Result ($script:cleared -eq 2 -and !$script:launchChecks -and [IO.File]::Exists($marker)) '開発用の再コピー後、別の窓での開始を検出して起動を停止'
    $script:DevMode = $false
    Test-Result ((Step-CopyGame) -and $script:fakeState.copiedGameVersion -eq '2026.12.1') '成功した版を保存'
    $script:steps = @()
    Test-Result ((Step-CopyGame) -and !$script:steps.Count) '完了版が同じならインストールのコピーを省略'
    & {
        function Test-RequiredUpdate { return $true }
        function Test-BepMarker { return $true }
        function Get-LaunchBepDecision { return 'skip' }
        function Get-CopyBepDecision { return 'skip' }
        function Test-AegisPreLaunch { return $true }
        Invoke-Launch
        Test-Result ($script:shown -ceq (T 'al_copypending') -and [IO.File]::Exists($marker)) '通常起動の直前にも別の窓のコピーを検出'
    }
} finally {
    if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($work)) -ne $PSScriptRoot) { throw '一時箱の場所が違います。' }
    Remove-Item -LiteralPath $work -Recurse -Force
}
Write-Output "ok $ok / NG $ng"
if ($ng) { exit 1 }

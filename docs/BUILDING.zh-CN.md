# 构建方法

[日本語](BUILDING.md) | [English](BUILDING.en.md) | [简体中文](BUILDING.zh-CN.md)

本页面向想自己构建 PocketRoles（从源代码生成程序）的人。
如果只是想玩，不需要构建。请使用 GitHub Releases 上的 zip 和启动器（[README](../README.zh-CN.md)）。

## 1. 模组本体（`PocketRoles.dll`）

### 需要的东西

| 项目 | 说明 |
|---|---|
| Windows 10 / 11（64 位） | 从 2026.9.29 起游戏本体是 64 位的。在 32 位的 Windows 上，Among Us 本身已经无法运行。 |
| .NET SDK 8.0 | 如果有 `%USERPROFILE%\.dotnet\dotnet.exe`，`build.cmd` 就用它，否则用 PATH 里的 `dotnet`。作者使用 8.0.424。 |
| Among Us 的副本（Steam 版 2026.12.1） | 模组是按这个版本制作的（`src/PocketRolesPlugin.cs` 里的 `SupportedGameVersion`）。 |
| 装在副本里的 BepInEx 6.0.0-be.735（Unity.IL2CPP、**win-x64**） | **启动一次游戏**，BepInEx 就会在 `BepInEx\interop` 里生成 DLL。构建需要这些文件。这时 BepInEx 会从 `unity.bepinex.dev` 下载 Unity 的组件（这是 BepInEx 自己的行为）。**BepInEx 必须和游戏是同一种位数（64 位）。**详见下面的[游戏更新到新版本时](#游戏更新到新版本时)。 |
| 网络（第一次构建时，以及生成 interop 的那次游戏启动时） | 生成 interop 时，BepInEx 会像上面那样下载。模组面向 `net6.0`。.NET 8 SDK 不包含 .NET 6 的参考包（`Microsoft.NETCore.App.Ref` 6.0.x 等），所以第一次构建时会从 nuget.org 下载。不使用其他 NuGet 包。 |

最简单的准备方法：把 GitHub Releases 上的 `PocketRoles-Setup-<版本>.zip` 解压到源代码文件夹以外的地方，在那个启动器里按“安装”。
桌面上会生成 `Among Us PocketRoles`（装有 BepInEx 的游戏副本）。
然后启动 Steam，在启动器里按“启动”，让游戏打开一次（第一次到标题画面需要 1〜2 分钟）。
在源代码文件夹里打开启动器时会进入开发模式，没有“安装”按钮。
> 更改支持的 Among Us 版本时，请同时更新 Aegis 托盘程序（`aegis\Aegis.ps1` 中的支持版本列表）和模组（`src\PocketRolesPlugin.cs` 中的 `SupportedGameVersion`），然后运行 `ClientHintTests` 和 `tools\test-aegis-game-version.ps1`。

如果电脑的桌面由 OneDrive 备份，副本会生成在 `%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles`。
这时构建请加上 `-p:GameDir="%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles"`。

### 构建时使用的游戏文件

`PocketRoles.csproj` 会使用游戏副本文件夹（`GameDir`）里的下列文件。
它们都属于 Innersloth、Unity 或 BepInEx，所以不在这个仓库里。

- `BepInEx\core\BepInEx.Core.dll`
- `BepInEx\core\BepInEx.Unity.IL2CPP.dll`
- `BepInEx\core\BepInEx.Unity.Common.dll`
- `BepInEx\core\0Harmony.dll`
- `BepInEx\core\Il2CppInterop.Runtime.dll`
- `BepInEx\core\Il2CppInterop.Common.dll`
- `BepInEx\interop\*.dll`（带 BepInEx 启动游戏时生成）

因此，按现在的构建方式，模组本体不能在公开的 GitHub Actions 上构建，也不签名（[代码签名政策](CODE-SIGNING.zh-CN.md)）。

### 文件夹的放法

不指定 `GameDir` 时，会使用源代码文件夹**旁边**的 `Among Us PocketRoles`。

```
桌面\
  PocketRoles\             ← 这个仓库（源代码）
  Among Us PocketRoles\    ← 装有 BepInEx 的游戏副本
```

放在其他位置时，加上 `-p:GameDir="<游戏副本的文件夹>"`。

### 构建

在源代码文件夹里运行 `build.cmd`。它执行的是 `dotnet build -c Release`（加上的参数会原样传过去）。

```
build.cmd
build.cmd -p:NoCopy=true
build.cmd -p:GameDir="D:\Games\Among Us PocketRoles"
```

- 生成的文件：`bin\PocketRoles.dll`
- 如果 `GameDir` 里有 `BepInEx\plugins`，也会复制到那里。加上 `-p:NoCopy=true` 就不复制。
- `lang\*.json`（语言文件）和 `assets\PocketRoles-256.png`（菜单图标）会嵌入到 DLL 里。
- 版本号在两个地方：`PocketRoles.csproj` 里的 `<Version>`（DLL 文件的版本）和 `src/PocketRolesPlugin.cs` 里的 `Version`（BepInEx 看到的版本）。现在都是 0.5.8。升级版本时两处都要改。

不用 `build.cmd` 时，例如：

```
dotnet build PocketRoles.csproj -c Release -p:NoCopy=true
```

`stubs\` 里是用来单独构建某一个部分的替代部件（存根）。普通构建不会使用它们（`PocketRoles.csproj` 会把它们排除）。
现在的 `src` 里已经有同名的部件，所以加上 `-p:UseStubs=true` 会出现两个同名的类，构建会因错误而停止。

### 用启动器的开发模式构建

在 `PocketRoles.csproj` 所在的文件夹里打开 `PocketRoles Launcher.cmd`，启动器就会进入开发模式。
开发模式使用 `%USERPROFILE%\.dotnet\dotnet.exe`。

- “仅重新编译”：运行 `dotnet build -c Release`，并把生成的 DLL 放到 `BepInEx\plugins`。
- “检查 / 更新游戏”：重新复制 Steam 版 → **确认 BepInEx 和游戏是同一种位数（32 位 / 64 位）** →
  删除旧的 `BepInEx\interop` 和 `BepInEx\cache` → 启动游戏重新生成 interop → 重新构建。请先启动 Steam。

### 游戏更新到新版本时

先重新生成 `BepInEx\interop`，再构建（上面的“检查 / 更新游戏”，或者命令行版的 `update-game.cmd` 会自动完成）。
游戏版本和 `SupportedGameVersion` 不同时，模组不会运行（只有设置 `[General] IgnoreVersionMismatch = true` 时才会运行）。

`update-game.cmd` 由下面 5 个步骤组成。

| 步骤 | 内容 |
|---|---|
| [1/5] | 把 Steam 版的游戏文件覆盖到模组用的副本上（`BepInEx`、`dotnet`、`winhttp.dll`、`doorstop_config.ini`、`steam_appid.txt` 会保留不动） |
| [2/5] | **确认 BepInEx 和游戏是同一种位数（32 位 / 64 位）**（请看下面） |
| [3/5] | 删除旧的 `BepInEx\interop` 和 `BepInEx\cache` |
| [4/5] | 启动一次游戏重新生成 interop（请先启动 Steam；出现标题画面后关闭游戏） |
| [5/5] | 用 `build.cmd` 重新构建模组 |

#### 最需要注意的一点：BepInEx 的位数（32 位 / 64 位）

**游戏更新时，游戏本体的位数有可能改变。**
2026.9.29（v19.0.0）就真的发生了：Among Us **从 32 位变成了 64 位**。

BepInEx 以 `winhttp.dll` 这个名字挂进游戏。
**Windows 不会加载与游戏位数不同的 `winhttp.dll`。**
这时 **不会报任何错误，只是什么都不会发生。** 结果和没装模组完全一样，
变成“游戏能玩，只有模组不出现”这种最难察觉的情况。

[1/5] 会把 `BepInEx` 文件夹和 `winhttp.dll` 排除在复制之外。
所以只有游戏变新了，BepInEx 仍然是旧的位数。因此 [2/5] 一定会做确认。

**确认方法**

- 一般来说 `update-game.cmd` 的 [2/5] 会自动检查。它会把 `game` 和 `winhttp` 两边的位数都显示出来，不一致就在那里停止。
- 手动确认时，读取 PE 头里的 `Machine`。文件偏移 0x3C 处的数值是 PE 头的位置，再往后 4 字节处的 2 个字节就是 `Machine`。
  `0x014C`（十进制 332）是 32 位，`0x8664`（十进制 34404）是 64 位。
  把 `Among Us.exe` 和 `winhttp.dll` 都读一遍，两者相同就没问题。

**修复方法**

1. 最简单的办法是使用 StarPocket Client（启动器）的“修复”。它会发现位数不一致，并重新安装匹配的 BepInEx。
2. 手动修复时，从 builds.bepinex.dev 取得与游戏位数相同的 zip，替换下面 4 项：
   - `BepInEx\core`
   - `dotnet`
   - `winhttp.dll`
   - `doorstop_config.ini`

   **不要删除 `BepInEx\config`、`BepInEx\plugins` 和 `BepInEx\PocketRoles`。** 设置、模组和语言文件都在这里面。
3. 替换完成后，删除 `BepInEx\interop` 和 `BepInEx\cache`，再启动一次游戏并重新构建（从 [3/5] 重新开始）。

当前版本（2026.12.1）使用的 BepInEx 如下。

| 项目 | 内容 |
|---|---|
| 文件名 | `BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip` |
| 大小 | 34,202,062 字节（约 34 MB） |
| SHA-256 | `badef8112853a00939a0df6ca143bc0a4e3dc02bd4d21b873302731bfa0e4df4` |
| 来源 | https://builds.bepinex.dev/projects/bepinex_be/735/ |
| `winhttp.dll` | 26,112 字节（doorstop 4.3.0、64 位） |

BepInEx 的版本本身仍然是 be.735，没有变化，变的只是位数。
如果你的 `winhttp.dll` 是 22,016 字节，那就是旧的 32 位版本，请替换掉。

## 2. 发布用 zip（`build-release.ps1`，作者用）

```
powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 -SourceZipDir <文件夹> [-GameDir <文件夹>] [-BepZip <zip>] [-SkipBuild] [-OutDir <文件夹>] [-NoSign]
```

`-SourceZipDir` 指定一个只放了 LGPL 组件（BepInEx、Il2CppInterop、Unity Doorstop）的 3 个源代码 zip 的文件夹。
要签名的构建（不加 `-NoSign`）必须加上它；没有的话脚本会在一开始就停止，什么也不生成。只有加 `-NoSign` 的试做构建可以省略。

`-GameDir`（从 v0.5.6 起）是构建和 64 位检查要读取的游戏文件夹：请传入启动过一次 BepInEx、已经有 `BepInEx\core` 和 `BepInEx\interop` 的文件夹。省略时使用仓库旁边的 `Among Us PocketRoles`。只读取，不写入任何东西。
`-BepZip`（从 v0.5.6 起）是放进 MOD zip 的 BepInEx（win-x64）的 zip。省略时按 `<OutDir>\_cache`、`%TEMP%\PocketRolesLauncher` 的顺序查找，都没有就从发布方下载。无论哪种情况，大小或 SHA-256 与上面的表不一致都会停止。

按顺序执行下面的步骤，任何一步不通过就会停止。

1. 读取 `PocketRoles.csproj` 的 `<Version>`。
2. 确认 `-GameDir` 的文件夹里有 `BepInEx\core` 和 `BepInEx\interop`，游戏的版本（`Among Us_Data\globalgamemanagers`）与 `SupportedGameVersion` 相同，并且 `BepInEx\interop` 是在游戏本体（`GameAssembly.dll`）之后生成的；然后运行 `tools\test-aegis-game-version.ps1`（因为即使传入旧版本的副本，构建和 64 位检查也会通过）。
3. 准备 BepInEx（win-x64）的 zip，确认大小和 SHA-256 与上面的表相同。
4. 确认 `src\Net\SelfScan.cs` 的 `DoorstopSha256` 里有 x64 的 `winhttp.dll`（Doorstop 4.3.0）的指纹（没有的话，MOD 会拒绝和它一起装进去的 `winhttp.dll`）。
5. 确认 `PocketRolesLauncher.ps1` 里 BepInEx 的值全部是 win-x64（免得 Setup zip 里的启动器装上 32 位的）。
6. 确认 `licenses\` 的文件里没有残留 `[UNVERIFIED]`（还没有对照原文确认许可的标记）。加 `-NoSign` 的试做构建只会提示并继续（之后也不要为那个 `dist\` 签名）。
7. 加了 `-SourceZipDir` 时，确认那个文件夹里除了规定名称的 3 个以外没有别的东西，并确认这 3 个的大小和 SHA-256 与脚本里写的值相同。
8. 确认 `src\Net\AegisRules.cs` 的 `MinDefinitionsVersion` 和 `aegis\definitions.txt` 的 `version=` 相同。
9. 确认 git 会公开的文件里没有像私钥的内容（只在装了 git 时进行；没有 git 时会不提示地跳过）。
10. 用 `dotnet build -c Release -p:NoCopy=true` 构建（引用 `-GameDir` 文件夹里的 BepInEx；加 `-SkipBuild` 则跳过；日志在 `dist\build.log`）。
11. 确认 `src\PocketRolesPlugin.cs` 的 `Version` 和生成的 DLL 的版本与 `<Version>` 相同。
12. 用 `tools\PatchAbiCheck` 检查有没有会让 64 位游戏崩溃的补丁（对按值接收小结构体的游戏方法打的补丁；加载检查发现不了）。出现 NG 行就会停止。
13. 如果这台电脑上还留着没有密码的签名密钥就停止（只检查文件是否存在）。
14. 用 `tools\sign-definitions.ps1 -Verify` 确认定义文件的签名（不使用私钥）。
15. 确认托盘（`aegis\Aegis.ps1`）和 BAN 管理（`aegis\AegisBan.ps1`）里嵌入的 AegisHash 与 `src\Net\AegisHash.cs` 相同，并且与 `tests\aegis-hash-vectors.txt` 一致。
16. 在 `dist\` 里生成下面的文件。制作 MOD zip 时，还会确认 `winhttp.dll` 与 x64 的 Doorstop 4.3.0 的指纹相同且是 64 位、BepInEx 的文件与原来的 zip 相同，以及 zip 里的顺序（`winhttp.dll` 在倒数第 2 个、`PocketRoles.dll` 在最后，这样安装中途停下也不会只装一半）：
    - `PocketRoles-<版本>.zip`：`BepInEx\plugins\PocketRoles.dll`、`BepInEx\PocketRoles\lang-defaults\*.json`、README（3 种语言）、`LICENSE`、`NOTICE`（从 v0.5.6 起还有确认过的 BepInEx 6.0.0-be.735 win-x64 的内容、`licenses\` 和 `!README-64bit.txt`）
    - `PocketRoles-Setup-<版本>.zip`：`PocketRolesLauncher.ps1`、`PocketRoles Launcher.cmd`、`assets\PocketRoles.ico`、
      `aegis\Aegis.ps1`、`Aegis.cmd`、`definitions.txt`、`definitions.txt.sig`、`はじめに.txt`（入门说明）
    - `Source-BepInEx-6.0.0-be.735-5fef357.zip`、`Source-Il2CppInterop-1.4.6-ci.426-56bf1da.zip`、`Source-UnityDoorstop-4.3.0.zip`：从 `-SourceZipDir` 复制来的源代码 zip（内容就是 GitHub 生成的 zip，没有改动）
    - `SHA256SUMS.txt`：上面 5 个 zip 的哈希值（5 行；不加 `-SourceZipDir` 的试做构建只有 2 个 zip 的 2 行）
17. 为 `SHA256SUMS.txt` 签名并生成 `SHA256SUMS.txt.sig`，这时会询问一次签名密钥的密码（调用 `tools\sign-definitions.ps1 -SignRelease`；加 `-NoSign` 则跳过）。

请把 `dist\` 里的 7 个文件附加到 GitHub Releases（2 个 zip、3 个源代码 zip、`SHA256SUMS.txt`、`SHA256SUMS.txt.sig`）。步骤见 `support\RELEASE-SIGNING.md`（日文）。

这个脚本不为定义文件（`aegis\definitions.txt`）签名（只确认）。定义文件的签名由作者用 `tools\sign-definitions.ps1` 输入密码完成。

## 3. 脚本（启动器、托盘、BAN 管理）

不需要构建。它们用 Windows 自带的 PowerShell 5.1 和 .NET Framework 运行。
托盘（`aegis\Aegis.ps1`）和 BAN 管理（`aegis\AegisBan.ps1`）每次启动时都会在内存里编译其中的 C# 部分（不生成 `.exe`）。

| 打开这个 | 内容 |
|---|---|
| `PocketRoles Launcher.cmd` | 启动器（`PocketRolesLauncher.ps1`） |
| `aegis\Aegis.cmd` | 托盘（平时由启动器启动） |
| `aegis\AegisBan.cmd` | BAN 管理（参数会原样传过去，例如 `-Admin`） |

测试时可以用：

- `PocketRolesLauncher.ps1 -Action Install|Check|Report|Status`：不显示窗口运行。用 `-GameDir`、`-SteamDir`、`-DesktopDir`、`-CacheDir` 可以避开真实的文件夹。
- `aegis\Aegis.ps1 -ScanOnly`：只显示扫描画面，然后退出。
- `aegis\AegisBan.ps1 -SelfTest`：不显示窗口，只编译 C# 部分并运行自检（PASS / FAIL，退出代码 0 / 1）。
- `tools\sign-definitions.ps1 -Verify`：确认定义文件的签名（不使用私钥）。
- `tools\make-admin-kit.ps1`：在 `dist\` 里生成交给管理员的 `Aegis-管理人キット-<版本>.zip`（管理员工具包）。

PowerShell 脚本不做成 `.exe`，按原样发布。把启动器和托盘程序（Aegis）合为一体的 `.exe` 是 StarPocket Client，从 1.2.0 起带有公司的签名，在[分发页面](https://github.com/StarPocketGames/starpocket-client-releases/releases)和官方网站分发（不在本仓库中）。Aegis BAN 管理仍然是 PowerShell 脚本。

## 4. ReportFetcher（只有作者使用的工具）

读取支持邮件的工具，不对外发布。

```
dotnet build tools\ReportFetcher\ReportFetcher.csproj -c Release
```

- 面向 `net8.0`，会从 NuGet 下载 MailKit 4.x。
- `fetch-reports.cmd` 和 `reply-mail.cmd` 使用生成的 `tools\ReportFetcher\bin\Release\net8.0\ReportFetcher.dll`。
- 邮件设置文件 `report-mail.json` 里有密码，所以不会提交（已写在 `.gitignore` 里）。

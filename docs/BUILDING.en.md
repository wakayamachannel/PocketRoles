# How to build

[日本語](BUILDING.md) | [English](BUILDING.en.md) | [简体中文](BUILDING.zh-CN.md)

This page is for people who want to build PocketRoles themselves (make the program from the source).
If you only want to play, you do not need to build anything. Use the zips on GitHub Releases and the launcher ([README](../README.en.md)).

## 1. The mod (`PocketRoles.dll`)

### What you need

| Item | Details |
|---|---|
| Windows 10 / 11 (64-bit) | Since 2026.9.29 the game itself is 64-bit. Among Us no longer runs at all on 32-bit Windows. |
| .NET SDK 8.0 | `build.cmd` uses `%USERPROFILE%\.dotnet\dotnet.exe` when it exists, otherwise the `dotnet` on PATH. The author uses 8.0.424. |
| A copy of Among Us (Steam, 2026.12.1) | The mod is made for this version (`SupportedGameVersion` in `src/PocketRolesPlugin.cs`). |
| BepInEx 6.0.0-be.735 (Unity.IL2CPP, **win-x64**) in that copy | **Start the game once** and BepInEx generates DLLs in `BepInEx\interop`. The build needs them. While doing this, BepInEx downloads Unity parts from `unity.bepinex.dev` (BepInEx's own behavior). **BepInEx must be the same architecture as the game (64-bit).** See [When the game gets a new version](#when-the-game-gets-a-new-version) below. |
| Internet (first build, and game starts that generate interop) | When interop is generated, BepInEx downloads as described above. The mod targets `net6.0`. The .NET 8 SDK does not include the .NET 6 reference packs (`Microsoft.NETCore.App.Ref` 6.0.x and others), so the first build downloads them from nuget.org. No other NuGet packages are used. |

The easiest way to prepare: extract `PocketRoles-Setup-<version>.zip` from GitHub Releases somewhere outside the source folder, and press "Install" in that launcher.
It makes `Among Us PocketRoles` (a game copy with BepInEx) on your desktop.
Then start Steam, press "Launch" in the launcher and let the game open once (the first time takes 1-2 minutes to reach the title screen).
A launcher opened inside the source folder runs in developer mode, which has no "Install" button.
> When changing the supported Among Us version, update both the list of supported versions in Aegis (`aegis\Aegis.ps1`) and the mod’s `SupportedGameVersion` in `src\PocketRolesPlugin.cs`, then run `ClientHintTests` and `tools\test-aegis-game-version.ps1`.

On a PC whose Desktop is backed up by OneDrive, the copy is made in `%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles` instead.
In that case, add `-p:GameDir="%LOCALAPPDATA%\PocketRoles\Among Us PocketRoles"` when you build.

### Game files the build uses

`PocketRoles.csproj` uses these files in the game copy's folder (`GameDir`).
They all belong to Innersloth, Unity or BepInEx, so they are not in this repository.

- `BepInEx\core\BepInEx.Core.dll`
- `BepInEx\core\BepInEx.Unity.IL2CPP.dll`
- `BepInEx\core\BepInEx.Unity.Common.dll`
- `BepInEx\core\0Harmony.dll`
- `BepInEx\core\Il2CppInterop.Runtime.dll`
- `BepInEx\core\Il2CppInterop.Common.dll`
- `BepInEx\interop\*.dll` (generated when the game starts with BepInEx)

That is why, with the current build setup, the mod cannot be built on public GitHub Actions, and it is not signed either ([Code signing policy](CODE-SIGNING.en.md)).

### Folder layout

Without `GameDir`, the build uses the `Among Us PocketRoles` folder **next to** the source folder.

```
Desktop\
  PocketRoles\             <- this repository (source)
  Among Us PocketRoles\    <- game copy with BepInEx
```

If your copy is somewhere else, add `-p:GameDir="<folder of the game copy>"`.

### Build

Run `build.cmd` in the source folder. It runs `dotnet build -c Release` (any arguments you add are passed on).

```
build.cmd
build.cmd -p:NoCopy=true
build.cmd -p:GameDir="D:\Games\Among Us PocketRoles"
```

- Result: `bin\PocketRoles.dll`
- If `GameDir` has a `BepInEx\plugins` folder, the DLL is copied there too. `-p:NoCopy=true` skips the copy.
- `lang\*.json` (language files) and `assets\PocketRoles-256.png` (the menu icon) are embedded in the DLL.
- The version number is in two places: `<Version>` in `PocketRoles.csproj` (the DLL file version) and `Version` in `src/PocketRolesPlugin.cs` (the version BepInEx sees). Both are 0.5.8 now. Change both when you raise the version.

Without `build.cmd`, for example:

```
dotnet build PocketRoles.csproj -c Release -p:NoCopy=true
```

`stubs\` holds stand-ins (stubs) for building a single part on its own. A normal build does not use them (`PocketRoles.csproj` leaves them out).
Today's `src` already has parts with the same names, so `-p:UseStubs=true` would make two classes with the same name, and the build stops with an error.

### Building from the launcher's developer mode

Open `PocketRoles Launcher.cmd` in the same folder as `PocketRoles.csproj` and the launcher runs in developer mode.
Developer mode uses `%USERPROFILE%\.dotnet\dotnet.exe`.

- "Rebuild only": runs `dotnet build -c Release` and puts the DLL in `BepInEx\plugins`.
- "Check / update game": copies the Steam game again -> **checks that BepInEx has the same architecture (32-bit / 64-bit) as the game** ->
  deletes the old `BepInEx\interop` and `BepInEx\cache` -> starts the game to generate interop again -> rebuilds. Start Steam first.

### When the game gets a new version

Generate `BepInEx\interop` again, then build ("Check / update game" above, or the command-line `update-game.cmd`, does this for you).
On a game version other than `SupportedGameVersion` the mod stays inactive (it runs only with `[General] IgnoreVersionMismatch = true`).

`update-game.cmd` has these five steps.

| Step | What it does |
|---|---|
| [1/5] | Copies the Steam game files over the modded copy (`BepInEx`, `dotnet`, `winhttp.dll`, `doorstop_config.ini` and `steam_appid.txt` are left alone) |
| [2/5] | **Checks that BepInEx has the same architecture (32-bit / 64-bit) as the game** (read below) |
| [3/5] | Deletes the old `BepInEx\interop` and `BepInEx\cache` |
| [4/5] | Starts the game once to generate interop again (start Steam first; close the game when the title screen appears) |
| [5/5] | Rebuilds the mod with `build.cmd` |

#### The one thing to watch: BepInEx architecture (32-bit / 64-bit)

**A game update can change the architecture of the game itself.**
It really happened in 2026.9.29 (v19.0.0): Among Us **went from 32-bit to 64-bit**.

BepInEx hooks into the game under the name `winhttp.dll`.
**Windows will not load a `winhttp.dll` whose architecture differs from the game's.**
When that happens **there is no error at all - nothing simply happens.** The result is the same as having no mod installed:
"the game runs, but only the mod is missing", which is the hardest failure to notice.

Step [1/5] excludes the `BepInEx` folder and `winhttp.dll` from the copy.
So only the game becomes new, while BepInEx stays at the old architecture. That is why [2/5] always checks.

**How to check**

- Normally `update-game.cmd` step [2/5] checks it for you. It prints the architecture of both `game` and `winhttp`, and stops there if they differ.
- To check by hand, read `Machine` in the PE header. The value at offset 0x3C is where the PE header starts, and the 2 bytes 4 bytes after that are `Machine`.
  `0x014C` (332 decimal) means 32-bit, `0x8664` (34404 decimal) means 64-bit.
  Read both `Among Us.exe` and `winhttp.dll`; if they match, you are fine.

**How to fix it**

1. The easiest way is "Repair" in StarPocket Client (the launcher). It notices the mismatch and reinstalls the matching BepInEx.
2. To fix it by hand, get the zip with the same architecture as the game from builds.bepinex.dev and replace these four:
   - `BepInEx\core`
   - `dotnet`
   - `winhttp.dll`
   - `doorstop_config.ini`

   **Do not delete `BepInEx\config`, `BepInEx\plugins` or `BepInEx\PocketRoles`.** Your settings, the mod and the language files live there.
3. After replacing them, delete `BepInEx\interop` and `BepInEx\cache`, start the game once more and rebuild (start again from step [3/5]).

The BepInEx build used for the current version (2026.12.1):

| Item | Value |
|---|---|
| File name | `BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.735+5fef357.zip` |
| Size | 34,202,062 bytes (about 34 MB) |
| SHA-256 | `badef8112853a00939a0df6ca143bc0a4e3dc02bd4d21b873302731bfa0e4df4` |
| Source | https://builds.bepinex.dev/projects/bepinex_be/735/ |
| `winhttp.dll` | 26,112 bytes (doorstop 4.3.0, 64-bit) |

The BepInEx version itself is still be.735 - only the architecture changed.
If your `winhttp.dll` is 22,016 bytes, that is the old 32-bit one; replace it.

## 2. Release zips (`build-release.ps1`, for the author)

```
powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 -SourceZipDir <folder> [-GameDir <folder>] [-BepZip <zip>] [-SkipBuild] [-OutDir <folder>] [-NoSign]
```

`-SourceZipDir` is a folder that holds only the three source zips of the LGPL parts (BepInEx, Il2CppInterop, Unity Doorstop).
A signed build (without `-NoSign`) always needs it; without it the script stops at the start before making anything. Only a `-NoSign` test build may leave it out.

`-GameDir` (since v0.5.6) is the game folder that the build and the 64-bit check read: a folder where BepInEx has run once, so `BepInEx\core` and `BepInEx\interop` exist. Without it the script uses `Among Us PocketRoles` next to the repository. It only reads that folder and writes nothing.
`-BepZip` (since v0.5.6) is the BepInEx (win-x64) zip that goes into the MOD zip. Without it the script looks in `<OutDir>\_cache`, then in `%TEMP%\PocketRolesLauncher`, and downloads it from the BepInEx site if neither has it. In every case it stops when the size or SHA-256 differs from the table above.

It does these steps in order and stops at the first one that fails.

1. Reads `<Version>` from `PocketRoles.csproj`.
2. Checks that the `-GameDir` folder has `BepInEx\core` and `BepInEx\interop`, that the game version (`Among Us_Data\globalgamemanagers`) equals `SupportedGameVersion`, and that `BepInEx\interop` was made after the game itself (`GameAssembly.dll`); then runs `tools\test-aegis-game-version.ps1` (with a copy of an older version, the build and the 64-bit check would still pass).
3. Gets the BepInEx (win-x64) zip and checks that its size and SHA-256 match the table above.
4. Checks that `DoorstopSha256` in `src\Net\SelfScan.cs` holds the fingerprint of the x64 `winhttp.dll` (Doorstop 4.3.0); without it the mod would refuse the `winhttp.dll` that comes with it.
5. Checks that every BepInEx value in `PocketRolesLauncher.ps1` is win-x64 (so the launcher in the Setup zip does not install the 32-bit one).
6. Checks that no file in `licenses\` still has `[UNVERIFIED]` (a licence line not yet checked against the original text). A `-NoSign` test build only warns and goes on (never sign that `dist\` later).
7. With `-SourceZipDir`, checks that the folder holds nothing but the three expected names, and that their sizes and SHA-256 equal the values written in the script.
8. Checks that `MinDefinitionsVersion` in `src\Net\AegisRules.cs` equals `version=` in `aegis\definitions.txt`.
9. Checks that no file git would publish holds something that looks like a private key (only when git is installed; without git this step is skipped silently).
10. Builds with `dotnet build -c Release -p:NoCopy=true` against the BepInEx in the `-GameDir` folder (skipped with `-SkipBuild`; log in `dist\build.log`).
11. Checks that `Version` in `src\PocketRolesPlugin.cs` and the version of the built DLL equal `<Version>`.
12. Runs `tools\PatchAbiCheck` to find patches that would crash the 64-bit game (patches on game methods that take a small struct by value; the load check cannot see them). It stops on any NG line.
13. Stops if a signing key without a password is still on this PC (it only checks whether the file exists).
14. Checks the definitions file's signature with `tools\sign-definitions.ps1 -Verify` (no private key is used).
15. Checks that the AegisHash copies embedded in the tray (`aegis\Aegis.ps1`) and the BAN console (`aegis\AegisBan.ps1`) equal `src\Net\AegisHash.cs`, and that they match `tests\aegis-hash-vectors.txt`.
16. Makes these in `dist\`. While making the MOD zip it also checks that `winhttp.dll` matches the x64 Doorstop 4.3.0 fingerprint and is 64-bit, that the BepInEx files equal those in the original zip, and the order inside the zip (`winhttp.dll` second to last and `PocketRoles.dll` last, so an install that stops halfway is never left half done):
    - `PocketRoles-<version>.zip`: `BepInEx\plugins\PocketRoles.dll`, `BepInEx\PocketRoles\lang-defaults\*.json`, the README (3 languages), `LICENSE`, `NOTICE` (since v0.5.6 also the checked BepInEx 6.0.0-be.735 win-x64 contents, `licenses\` and `!README-64bit.txt`)
    - `PocketRoles-Setup-<version>.zip`: `PocketRolesLauncher.ps1`, `PocketRoles Launcher.cmd`, `assets\PocketRoles.ico`,
      `aegis\Aegis.ps1`, `Aegis.cmd`, `definitions.txt`, `definitions.txt.sig`, `はじめに.txt` (getting started)
    - `Source-BepInEx-6.0.0-be.735-5fef357.zip`, `Source-Il2CppInterop-1.4.6-ci.426-56bf1da.zip`, `Source-UnityDoorstop-4.3.0.zip`: the source zips copied from `-SourceZipDir` (the GitHub zips, unchanged)
    - `SHA256SUMS.txt`: the hashes of the five zips above (5 lines; a test build without `-SourceZipDir` has only the 2 lines of the two zips)
17. Signs `SHA256SUMS.txt` and writes `SHA256SUMS.txt.sig`, asking once for the signing key's password (it calls `tools\sign-definitions.ps1 -SignRelease`; skipped with `-NoSign`).

Attach the seven files in `dist\` to the GitHub release (both zips, the three source zips, `SHA256SUMS.txt`, `SHA256SUMS.txt.sig`). The procedure is in `support\RELEASE-SIGNING.md` (Japanese).

This script does not sign the definitions file (`aegis\definitions.txt`); it only checks it. The author signs the definitions file with `tools\sign-definitions.ps1`, typing the password.

## 3. Scripts (launcher, tray, BAN console)

No build is needed. They run on PowerShell 5.1 and .NET Framework, which come with Windows.
The tray (`aegis\Aegis.ps1`) and the BAN console (`aegis\AegisBan.ps1`) compile their C# part in memory every time they start (no `.exe` is made).

| Open this | What it is |
|---|---|
| `PocketRoles Launcher.cmd` | The launcher (`PocketRolesLauncher.ps1`) |
| `aegis\Aegis.cmd` | The tray (usually the launcher starts it) |
| `aegis\AegisBan.cmd` | The BAN console (arguments are passed on, e.g. `-Admin`) |

Useful for testing:

- `PocketRolesLauncher.ps1 -Action Install|Check|Report|Status`: runs without a window. `-GameDir`, `-SteamDir`, `-DesktopDir` and `-CacheDir` keep it away from your real folders.
- `aegis\Aegis.ps1 -ScanOnly`: shows only the scan screen, then exits.
- `aegis\AegisBan.ps1 -SelfTest`: no window; only compiles the C# part and runs the self-test (PASS / FAIL, exit code 0 / 1).
- `tools\sign-definitions.ps1 -Verify`: checks the definitions file's signature (no private key is used).
- `tools\make-admin-kit.ps1`: makes `Aegis-管理人キット-<version>.zip` (the admin kit) in `dist\`.

The PowerShell scripts are shipped as plain script files, not as `.exe` files. The `.exe` that combines the launcher and the tray app (Aegis) is StarPocket Client; since 1.2.0 it carries the company's signature and is distributed from its [download page](https://github.com/StarPocketGames/starpocket-client-releases/releases) and the official site (it is not in this repository). Aegis BAN 管理 (the ban console) stays a PowerShell script.

## 4. ReportFetcher (a tool only the author uses)

A tool that reads support mail. It is not distributed.

```
dotnet build tools\ReportFetcher\ReportFetcher.csproj -c Release
```

- It targets `net8.0` and downloads MailKit 4.x from NuGet.
- `fetch-reports.cmd` and `reply-mail.cmd` use the result, `tools\ReportFetcher\bin\Release\net8.0\ReportFetcher.dll`.
- The mail settings file `report-mail.json` holds a password, so it is never committed (it is in `.gitignore`).

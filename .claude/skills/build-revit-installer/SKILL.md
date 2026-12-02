---
name: build-revit-installer
description: Build or regenerate the TWO MSI installers (All Users = needs admin, Current User = no admin) of a multi-version Revit add-in created by the create-revit-addin skill, with WiX (dotnet build - no Visual Studio needed), and collect both finished files in the "Final Installers" folder. Use when the user asks for an installer, MSI, setup, deployment package, or wants to package/ship an add-in in OutPut\<Name>.
---

# Build the two MSI installers (WiX, no Visual Studio)

Works on any add-in created by `create-revit-addin` (folder `OutPut\<ProductName>\`). Every add-in gets **two** installers built from the same Release build:

| Installer | Needs admin? | Installs into | Visible to |
|---|---|---|---|
| **All Users** | **Yes** (UAC prompt; strictly per-machine, `ALLUSERS=1`) | `%ProgramData%\Autodesk\ApplicationPlugins\<ProductName>.bundle\` | every Windows user of the PC |
| **Current User** | **No** (per-user, no `ALLUSERS`) | `%APPDATA%\Autodesk\ApplicationPlugins\<ProductName>.bundle\` | only the user who installed it |

Both put `PackageContents.xml`, `Contents\<ProductName>-LOGO.ico` and `Contents\<year>\<AssemblyName>.dll + <ProductName>.addin` for each year in the bundle.

**Final files** (both, always together):
```
OutPut\<ProductName>\<ProductName> INSTALLER\Final Installers\
    <ProductName> <Version> - All Users (admin).msi
    <ProductName> <Version> - Current User (no admin).msi
```

## Build (one command, from the Creator root)

```powershell
.\.claude\skills\build-revit-installer\scripts\Build-Installer.ps1 -SolutionRoot "OutPut\<ProductName>"
```

In order: Release build of all years → regenerates both WiX projects (so dependency DLLs found in each Release output are packaged) → `dotnet build -c Release` on each → copies both finished MSIs into `Final Installers` → reads each MSI back with the Windows Installer API (ALLUSERS, version, UpgradeCode, file count) and prints PASS / CHECK / FAIL. Build intermediates stay in `<ProductName> INSTALLER\CurrentUser\` and `\AllUsers\` (`bin`, `obj`, `build.log`). Use `-SkipBuild` to reuse existing Release outputs, `-Years` for a subset.

## Requirements

- The **.NET SDK** (already needed for the add-in) and **NuGet access**: the first build downloads the `WixToolset.Sdk` package (WiX v5, pinned to 5.0.2 in `New-RevitInstaller.ps1`). Nothing else - **no Visual Studio, no extension, no separate WiX install**.
- If a build fails: read `<ProductName> INSTALLER\<CurrentUser|AllUsers>\build.log`. Typical causes: no NuGet access; a Release DLL missing (build Release first); a WiX validation (ICE) error after hand-editing `Package.wxs`.
- Do not bump WiX to v7 or later without the user's say-so: those versions carry different (Open Source Maintenance Fee) licence terms. v5 stays under MS-RL.

## Tell the user which one to use

- **One person, no admin rights** (or a locked-down PC where they can't elevate) → *Current User (no admin)*.
- **Shared PC / company roll-out / every Windows account should have the add-in** → *All Users (admin)*, run by an administrator (UAC prompt appears).
- **Install only ONE of the two per PC.** They have different UpgradeCodes and do not replace each other; having both would make Revit load the add-in twice. To switch, uninstall one (Windows → Installed apps) before installing the other.
- The installers show only Windows' standard progress window (no wizard pages, no licence page).

## Regenerate only (no MSI build)

```powershell
.\.claude\skills\build-revit-installer\scripts\New-RevitInstaller.ps1 -SolutionRoot "OutPut\<ProductName>"
```
Writes `CurrentUser\<ProductName> - Current User.wixproj` + `Package.wxs` and `AllUsers\<ProductName> - All Users.wixproj` + `Package.wxs` (inside `<ProductName> INSTALLER\`) from `Directory.Build.props` (Product, Company, Version, AssemblyName, contact e-mail, website) and lists both in the `.sln` under solution folder `MSI Installer` (`ActiveCfg` only, so a solution build never builds them). `Package.wxs` is generated - change the add-in props and re-run instead of hand-editing it.

**Migration:** add-ins built with the earlier Visual Studio method have `.vdproj` files. The script reads their `UpgradeCode` (so the new MSI upgrades an MSI built the old way), writes the WiX projects, deletes the `.vdproj` files and removes them from the `.sln`. `Build-Installer.ps1` also deletes the old `Release\`, `Debug\` and `build-*.log` leftovers (build intermediates only; `Final Installers` is untouched).

## Identity rules (important for upgrades)

- Each installer has its **own** `UpgradeCode`, generated once and **never changed** (read back from its existing `Package.wxs`).
- Component GUIDs are derived from the UpgradeCode + component id, so they are identical in every version (a Windows Installer rule).
- `ProductCode` is new on every build; `MajorUpgrade` removes the previous version **of the same kind** (All Users replaces All Users, Current User replaces Current User), also when the version number is unchanged (`AllowSameVersionUpgrades`). Downgrades are blocked with a message.
- New version: `create-revit-addin\scripts\Set-AddinVersion.ps1 -SolutionRoot … -Version x.y.z`, then `Build-Installer.ps1`. Older versions' files in `Final Installers` are left in place (the file names contain the version).

## Verification (state honestly what was and was not done)

Done by `Build-Installer.ps1`: both MSIs build with 0 warnings and 0 errors (WiX runs the Windows Installer ICE validation), and each is read back (ALLUSERS = `1` for All Users / not set for Current User, version, UpgradeCode, number of files). You can also extract an MSI **without installing it**: `msiexec /a "<msi>" /qn TARGETDIR="<empty temp folder>"` - the temp folder then shows the exact bundle layout.

Runtime checks - install, Revit loads the ribbon, upgrade removes the old version, uninstall removes the bundle folder - touch the user's real `%APPDATA%` / `%ProgramData%` and Revit (the All Users MSI also needs administrator rights): do them only when the user asks, ideally on a test account, and otherwise report them as "not tested". Never install an MSI on the user's PC without being asked.

## Notes

- Files are plain files; extra DLLs from the Release output (e.g. NuGet packages) are added automatically, Revit's own DLLs (`RevitAPI`, `RevitAPIUI`, `AdWindows`, `UIFramework`) never are.
- Sources are always `bin\Release\<tfm>\` - never Debug.
- Package is x64; no .NET Framework launch condition (Revit 2019-2024 already ships with .NET Framework 4.8, 2025+ with .NET 8 / 10).
- Manufacturer, contact e-mail and website (Add/Remove Programs entry) come from `Directory.Build.props` (`Company`, `AddinContactEmail`, `AddinWebsite`).
- Every component is keyed by a registry value (`HKCU` or `HKLM\Software\<Vendor>\<Product>\Installer`) - the standard way to make the same package layout valid for per-user and per-machine installs. These values are removed on uninstall.

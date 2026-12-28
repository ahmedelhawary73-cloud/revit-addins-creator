---
name: build-revit-installer
description: Build or regenerate the MSI installer of a multi-version Revit add-in created by the create-revit-addin skill - ONE installer whose first screen asks All users (needs admin) or Current user (no admin) and removes previous versions - with WiX (dotnet build, no Visual Studio needed), collected in the "Final Installers" folder. Use when the user asks for an installer, MSI, setup, deployment package, or wants to package/ship an add-in in OutPut\<Name>.
---

# Build the MSI installer (one file, WiX, no Visual Studio)

Works on any add-in created by `create-revit-addin` (folder `OutPut\<ProductName>\`). Every add-in gets **one** installer:

```
OutPut\<ProductName>\<ProductName> INSTALLER\Final Installers\<ProductName> <Version>.msi
```

## What its first screen does (standard - do not change without the user's approval)

| Choice | Needs admin? | Installs into | Visible to |
|---|---|---|---|
| **Current user only** (preselected) | **No** | `%APPDATA%\Autodesk\ApplicationPlugins\<ProductName>.bundle\` | only the user who installed it |
| **All users of this PC** (shield on Install) | **Yes** (UAC prompt) | `%ProgramData%\Autodesk\ApplicationPlugins\<ProductName>.bundle\` | every Windows user of the PC |

- **Previous versions, same choice:** removed automatically (also installs made by the earlier two-MSI or `.vdproj` installers), and every file left in the bundle's own folders is deleted before copying.
- **A copy under the other choice:** setup stops and says what to uninstall or delete. An installer cannot cleanly remove a copy of the other scope, and two copies would load the add-in twice.
- **Log files:** the checkbox "Also delete my log files from previous versions" is ticked by default. It reaches only `%LOCALAPPDATA%\<Vendor>\<Product>\Logs\*.log` of the person running setup.
- Revit models are never touched. The window is a standard Windows Installer dialog (light only).

## Build (one command, from the Creator root)

```powershell
.\.claude\skills\build-revit-installer\scripts\Build-Installer.ps1 -SolutionRoot "OutPut\<ProductName>"
```

In order: Release build of all years → regenerates the WiX project (so dependency DLLs found in each Release output are packaged) → `dotnet build -c Release` → copies the MSI into `Final Installers` → reads it back with the Windows Installer API (two-scope package, version, UpgradeCode, file count, choice screen, sequence) and prints PASS or what failed. Build intermediates stay in `<ProductName> INSTALLER\Setup\` (`bin`, `obj`, `build.log`). Use `-SkipBuild` to reuse existing Release outputs, `-Years` for a subset.

## Silent installs (company roll-out)

```powershell
msiexec /i "<ProductName> <Version>.msi" /qn                                        # current user
msiexec /i "<ProductName> <Version>.msi" /qn ALLUSERS=1 MSIINSTALLPERUSER=""        # all users, from an elevated prompt
```
Add `KEEPLOGS=1` to keep the log files.

## Requirements

- The **.NET SDK** and **NuGet access**: the first build downloads `WixToolset.Sdk` and `WixToolset.UI.wixext` (WiX v5, pinned to 5.0.2 in `New-RevitInstaller.ps1`). **No Visual Studio, no extension, no separate WiX install.**
- New computer: run `.\tools\Test-Prerequisites.ps1` and ask the user before installing anything (`AGENTS.md`).
- Record the built MSI (and what was not tested) in the add-in's `PROGRESS.md`.
- If a build fails: read `<ProductName> INSTALLER\Setup\build.log`. Typical causes: no NuGet access; a Release DLL missing (build Release first); a WiX validation (ICE) error after hand-editing `Package.wxs`.
- Do not bump WiX to v7 or later without the user's say-so: those versions carry different (Open Source Maintenance Fee) licence terms. v5 stays under MS-RL.

## Regenerate only (no MSI build)

```powershell
.\.claude\skills\build-revit-installer\scripts\New-RevitInstaller.ps1 -SolutionRoot "OutPut\<ProductName>"
```
Writes `<ProductName> INSTALLER\Setup\<ProductName> - Setup.wixproj` + `Package.wxs` from `Directory.Build.props` (Product, Company, Version, AssemblyName, contact e-mail, website) and lists it in the `.sln` under solution folder `MSI Installer` (`ActiveCfg` only, so a solution build never builds it). `Package.wxs` is generated - change the add-in props or the script, do not hand-edit it.

**Migration:** the earlier layouts (`AllUsers\` + `CurrentUser\` WiX projects, or Visual Studio `.vdproj` files) are converted automatically: their UpgradeCodes are kept (so the new MSI removes those installs), the old projects are deleted and removed from the `.sln`, and `Build-Installer.ps1` deletes the two replaced MSIs of the same version from `Final Installers`.

## Identity rules (important for upgrades)

- The `UpgradeCode` (and the list of earlier ones) is generated once and **never changed** - it is read back from `Setup\Package.wxs`. Do not delete that folder.
- Component GUIDs are derived from the UpgradeCode + component id, so they are identical in every version.
- `ProductCode` is new on every build; `MajorUpgrade` also replaces an equal version number (`AllowSameVersionUpgrades`). Downgrades are blocked with a message.
- Every update of the add-in raises the version first (`create-revit-addin\scripts\Set-AddinVersion.ps1 -SolutionRoot …`; add `-Version x.y.z` only for a number the user chose), then `Build-Installer.ps1`.

## Verification (state honestly what was and was not done)

Done by `Build-Installer.ps1`: the MSI builds with 0 warnings and 0 errors (WiX runs the Windows Installer ICE validation) and is read back as listed above.

Runtime checks - install, upgrade over an older version, the stop message, uninstall, Revit loading the add-in - change the user's real PC: do them only when the user asks, ideally on a test account, and otherwise report them as "not tested". **Never install an MSI on the user's PC without being asked, and do not even open its setup window on their desktop without asking first** (Install is one click away).

## Notes

- The add-in is one DLL (third-party libraries are embedded in it). Any DLL that is still in a Release output (a native library, or an older add-in's packages) is added automatically, Revit's own DLLs never are. Sources are always `bin\Release\<tfm>\`. Package is x64.
- Manufacturer, contact e-mail and website (Add/Remove Programs entry) come from `Directory.Build.props`.
- Design: dual-scope package (`Scope="perUserOrMachine"`: `ALLUSERS=2`, `MSIINSTALLPERUSER=1`). Components are keyed by a registry value under `HKMU\Software\<Vendor>\<Product>\Installer`. `FindRelatedProducts` is deliberately removed from the UI sequence, because previous versions must be searched after the scope is chosen.

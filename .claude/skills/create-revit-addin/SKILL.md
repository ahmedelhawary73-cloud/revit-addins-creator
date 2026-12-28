---
name: create-revit-addin
description: Create a NEW multi-version Revit add-in (Revit 2019-2027) with one shared project, one csproj per Revit year, an .sln, logging, one-Ctrl+Z transactions, light/dark themes, a normal/modeless/dockable WPF UI and an MSI installer project. Use whenever the user asks to create, start, scaffold or generate a new Revit add-in / plugin / extension / tool. First ASK the user the intake questions (vendor, e-mail, UI type, theme ...), then PREVIEW the UI as an image and get approval before writing any code. The add-in is created in its own sub-folder named after the add-in inside OutPut, using the Revit API and Revit UI DLLs from the "Revit Api References" folder.
---

# Create a new Revit add-in

Everything is automated by `scripts/New-RevitAddin.ps1`. Do not hand-write the solution - ask the intake questions, run the script, then add features with `add-revit-feature`.
Paths are relative to the repository root.

## Step 0 - references present?

First run `.\tools\Test-Prerequisites.ps1`, before any intake question; if something is missing, ask the user to allow the install (AGENTS.md, "CHECK the prerequisites first").

`Revit Api References\<NN>\RevitAPI.dll` and `RevitAPIUI.dll` must exist for the years to support. If the folder is empty or missing: run `.\.claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1` (copies from `C:\Program Files\Autodesk\Revit 20xx`); if no Revit is installed, ask the user for the DLLs. Years without DLLs are simply not generated.

## Step 1 - intake (ASK, never assume)

Do not guess or default vendor details. Ask what the user has not already told you.

Free text, one chat message:

| # | Ask | Maps to |
|---|---|---|
| 1 | Add-in name | `-ProductName` (output folder `OutPut\<name>`) |
| 2 | What should it do? | features to implement afterwards |
| 3 | Vendor / company / author name | `-Vendor` (manufacturer, log folder) |
| 4 | Contact e-mail (may decline) | `-ContactEmail` |
| 5 | Website (optional) | `-Website` |

Choices, asked after the free-text answers: 5 questions = two `AskUserQuestion` calls (ribbon tab, UI, theme and Revit versions first, then the installer):

| # | Question | Options → parameter |
|---|---|---|
| 6 | Ribbon tab (choose Other to type a tab name) | Add-Ins tab, the default, listed first → `-TabName "Add-Ins"` · A tab named after the vendor → `-TabName "<vendor>"` · Analyze tab → `-TabName Analyze` · Other: the typed name (a new tab, or the exact spelling of an existing add-in tab) |
| 7 | UI | Normal modal WPF window → `-UiType Window` · Modeless window → `Modeless` · Dockable panel → `Dockable` · No UI → `None` |
| 8 | Theme | Light + dark, follows Revit/Windows → `-Theme Auto` · Light only → `Light` · Dark only → `Dark` |
| 9 | Revit versions | All available years (list them) → omit `-Years` · Custom range → `-Years 2023,2024,2025` |
| 10 | MSI installer | Yes (one MSI that asks All users / Current user on its first screen) → default · No → `-SkipInstaller` |

Logging and one-Ctrl+Z undo are always generated - do not ask. **Never ask for a VendorId or a version number:** leave out `-VendorId` (guessed from the vendor name) and `-Version` (`1.0.0`) unless the user gave them; later updates raise the version (AGENTS.md, "VERSION"). Then show a short summary (name, vendor, VendorId, version, ribbon tab, UI, theme, years, installer, output folder).

**Ribbon tab:** always assume the tab may already exist. The generated `app\RibbonBuilder.cs` reuses an existing tab / panel and adds to it, creates a missing custom tab, and falls back to the Add-Ins tab if that fails. The script refuses Revit's other built-in tabs (Architecture, Structure, Modify, Manage ...) because the API cannot add panels there - explain that and ask for another name.

**Start the progress record now:** write `OutPut\<name>\PROGRESS.md` from `templates\PROGRESS.md.tmpl` with the intake answers (replace every `__TOKEN__`, set Stage to `Intake`, write "declined" or "none" for skipped optional answers), and keep it updated through every step below (AGENTS.md, "RECORD the progress").

## Step 1b - always suggest the UI and get approval (mandatory, before Step 2)

**Propose the design yourself** (layout, controls, defaults, labels, messages), even when the user did not describe a UI. Do **not** scaffold or write code until the user has approved it. Follow `reference/ui-preview.md`:

1. Build an interactive mock-up of the window / panel (inline widget tools such as Claude Code's `visualize`; otherwise `scripts\New-UiPreview.ps1` creates an HTML file to edit and open - see `reference/ui-preview.md`) (or the ribbon for "No UI") with the real labels, controls, defaults and buttons, in the chosen UI type and theme(s); make it interactive where useful.
2. State what is illustrative and list the behaviour decisions (units, limits, what each button does).
3. Ask one approval question (approve / change something). If the user rejects or corrects it, ask what is wrong and show **several labelled alternatives** to choose from; repeat until approved.
4. Only then continue with Step 2. Build exactly what was approved.

## Step 2 - scaffold + build (only after the UI preview is approved)

```powershell
.\.claude\skills\create-revit-addin\scripts\New-RevitAddin.ps1 -ProductName "<name>" -Vendor "<vendor>" `
    -ContactEmail "<mail>" -Website "<url>" -TabName "<tab, default Add-Ins>" -UiType <None|Window|Modeless|Dockable> -Theme <Auto|Light|Dark> -Build
```
Creates `OutPut\<name>\`, runs the convention check, builds Debug + Release for every year **without deploying to Revit**, then generates the installer project. Expect `Convention check passed`, `All N builds PASSED`, `DONE: <path>`. The script refuses to overwrite an existing folder (one holding only `PROGRESS.md` is fine; that file is kept).

## Step 3 - implement the feature

Replace the sample `HelloCommand` / window / panel with what the user asked for, following `add-revit-feature` (all code in `<Prefix>.SharedProject`, commands derive from `CommandBase`, model changes through `RevitTx`, errors through `Logger`).

## Step 4 - verify and report

`Build-AllVersions.ps1 -SolutionRoot "OutPut\<name>"` - convention check + Debug/Release for every year must pass. MSI only when requested (`build-revit-installer`). **Offer a test DLL** for Revit's Add-In Manager (`test-revit-addin` skill: `Build-ForAddInManager.ps1`) and give the user the printed path and the load steps. Report the checklist below, with the real output path, saying what was **not** tested (loading in Revit, Ctrl+Z behaviour, installing).

## What gets generated

```
OutPut\<Name>\
├─ <Name>.sln                          solution folders "MV Folders" (version projects) + "MSI Installer"
├─ PROGRESS.md                         progress record for the next agent (kept if it already exists)
├─ Directory.Build.props               names, version, vendor/e-mail/website, UI type, theme, RvtDllDir (relative path to Revit Api References)
├─ Directory.Build.targets             R20xx / _OR_GREATER / _OR_LESS symbols + Debug copy-to-bundle
├─ <Prefix>.SharedProject\
│   ├─ app\      ExtApp, RibbonBuilder (reuses an existing tab / panel), CommandBase, ONE command (HelloCommand | ShowPanelCommand), <Name>.addin, PackageContents.xml
│   │             (OpenLogCommand only for "No UI" add-ins; otherwise "Open log" is a button inside the UI)
│   ├─ Core\     Logger, RevitTx (one Ctrl+Z), SvgRenderer + SvgIcon (ribbon AND window icons from SVG), EmbeddedAssemblies + EmbeddedFiles (one DLL), RevitActionHandler (Window/Modeless/Dockable)
│   ├─ UI\       MainWindow | MainPanel + PaneProvider, Themes\ (Light, Dark, Styles, ThemeManager)
│   ├─ Revit\    MultiMethod.cs          ← the ONLY file with #if R20xx
│   └─ Resources\Icons\*.svg (ribbon icon designs) + <Name>-LOGO.ico (drawn from main.svg), Embedded resource\
├─ <Prefix>.<year>\                    csproj only (2019-2024 net48, 2025-2026 net8.0-windows, 2027 net10.0-windows)
└─ <Name> INSTALLER\                   WiX project (Setup\ : .wixproj + Package.wxs)
    └─ Final Installers\               <Name> <Version>.msi (created by Build-Installer.ps1)
```
`<Prefix>` = `<PascalCaseName>.Revit`. UI `None` omits `UI\` and themes; `Window` also generates `RevitActionHandler` because `MainWindow` shares its constructor with the modeless variant.

## Hard rules

1. **Output location:** always `OutPut\<ProductName>\`. Never elsewhere.
2. **Revit references** only from `Revit Api References\<NN>\`, `<Private>False</Private>`; never NuGet Revit packages / install folders; never modify that folder.
3. Version projects contain **no classes and no XAML**; each sets only `<RevitYear>`.
4. Same `AssemblyName` in all version projects.
5. After adding/removing shared files: `Sync-SharedProject.ps1`.
6. Verification builds never deploy (`-p:CopyToBundle=false`); `Build-AllVersions.ps1 -Deploy` only on request with Revit closed.
7. No personal data in the repo: vendor/e-mail/website live only in the generated add-in.

## Final checklist (report each as PASS/FAIL)

- [ ] Intake answered by the user (vendor, e-mail, ribbon tab, UI, theme, years, installer)
- [ ] Ribbon tab is the one the user chose; tabs / panels are created only in `app\RibbonBuilder.cs`, which reuses existing ones (rule R8)
- [ ] UI preview shown and **approved** before any code was written; the built window matches it (real window rendered with `Render-Xaml.ps1` and shown to the user)
- [ ] Add-in lives in `OutPut\<ProductName>\`; repo files untouched
- [ ] `PROGRESS.md` is up to date (state, decisions, approved UI, verified / not verified, next step)
- [ ] Shared project: `.shproj` + `.projitems`, same GUID in `.shproj`, `.projitems`, `.sln`
- [ ] One version project per selected year, zero `.cs`/`.xaml` inside
- [ ] TFMs: 2019-2024 `net48`, 2025-2026 `net8.0-windows`, 2027 `net10.0-windows`
- [ ] Revit refs from `Revit Api References\<NN>`, `Private=False`
- [ ] Only `<RevitYear>` set per project; symbols verified (`-CheckSymbols`)
- [ ] `Test-AddinConventions.ps1` passes (no raw transactions, CommandBase everywhere, no silent catch, `#if` only in MultiMethod)
- [ ] Logger + Open log button (inside the UI) present; RevitTx used for every model change
- [ ] UI add-in has exactly ONE command that opens the whole UI (convention R6) - tell the user to run that one command in Add-In Manager
- [ ] Ribbon icons are SVG (`Resources\Icons\*.svg` through `AddButton`, rule R7); the placeholder `main.svg` is replaced by a real design that was shown in the UI preview; no PNG button images
- [ ] Every window shows the ribbon button's icon (`SvgIcon.Apply(this, "<name>")`, rule R9)
- [ ] One DLL: extra files are in `Embedded resource\` (read with `EmbeddedFiles`), third-party DLLs are embedded by the build (rule R10); the output folder holds no dependency DLL
- [ ] Debug + Release succeed for every selected year
- [ ] Installer project generated; the MSI built from Release outputs, verified by `Build-Installer.ps1` and present in `<Name> INSTALLER\Final Installers\` (if requested)
- [ ] Not tested (say so): loading in Revit, Ctrl+Z in Revit, MSI install/upgrade/uninstall (both choices)

## Scripts

| Script | Purpose |
|---|---|
| `Get-RevitReferences.ps1` | Copy Revit DLLs of installed Revit versions into `Revit Api References` |
| `New-RevitAddin.ps1` | Scaffold. `-ProductName`, `-Vendor` (required); `-TabName`, `-VendorId`, `-ContactEmail`, `-Website`, `-UiType`, `-Theme`, `-Version`, `-AssemblyName`, `-RootNamespace`, `-Years`, `-OutputRoot`, `-RevitRefsDir`, `-SkipInstaller`, `-Build`, `-Force` |
| `Sync-SharedProject.ps1 -SolutionRoot` | Regenerate `.projitems` |
| `Build-AllVersions.ps1 -SolutionRoot` | Convention check + build all years, PASS/FAIL table. `-Configuration`, `-Years`, `-CheckSymbols`, `-Deploy`, `-SkipConventions` |
| `Test-AddinConventions.ps1 -SolutionRoot` | Architecture rules linter |
| `Set-AddinVersion.ps1 -SolutionRoot -Version` | Raise the version (props + PackageContents); without `-Version` it takes the next number |
| `New-IconFromSvg.ps1 -Svg -Ico` | Draw the logo `.ico` (16-256 px) from an SVG design |

Prerequisites (checked by `.\tools\Test-Prerequisites.ps1`): .NET SDK 10.x and NuGet access (the MSI is built with WiX v5 through `dotnet build` - no Visual Studio needed). Details: `reference/solution-spec.md`.

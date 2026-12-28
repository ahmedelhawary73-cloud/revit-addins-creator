# Revit Add-Ins Creator - instructions for AI coding agents

These instructions are for any AI coding agent that works in this repository (Claude Code, OpenAI Codex, Google Antigravity, OpenCode, Cursor, Gemini CLI, ...). This file is the single source of truth; `CLAUDE.md` only imports it and adds Claude-specific tool notes.

This repository is a factory for **multi-version Revit add-ins (Revit 2019 → 2027)**. When the user asks for a new Revit add-in (or changes to one), you build it here with the skills in `.claude\skills\`, the Revit API/UI DLLs in `Revit Api References\`, and write the result to `OutPut\<Add-in name>\`.

Paths in this file are relative to the repository root (the folder that contains this `AGENTS.md`). Never assume a drive letter or a user name.

## Folder map

| Path | Purpose | Rules |
|---|---|---|
| `Revit Api References\<NN>\` (NN = 19…27) | `RevitAPI.dll`, `RevitAPIUI.dll` for each year; optional `AdWindows.dll`, `UIFramework.dll` | **Read-only.** The only source of Revit API / Revit UI references. Tracked in git. `Get-RevitReferences.ps1` can refresh or extend it from the Revit versions installed on the machine. |
| `OutPut\` | Generated add-ins, **one sub-folder per add-in, named after the add-in** | New add-ins go here and nowhere else. Git-ignored. |
| `.claude\skills\<skill>\` | `create-revit-addin`, `add-revit-feature`, `build-revit-installer`, `test-revit-addin` | Each has a `SKILL.md` (plain Markdown, YAML header), `scripts\`, `templates\`, `reference\`. |

## Skills = playbooks you must read

A skill is a folder with a `SKILL.md`. **Before doing a kind of task below, read that skill's `SKILL.md` (and the files it points to) and follow it.** Tools that discover skills natively (Claude Code, OpenCode; Codex and Antigravity after `tools\Sync-AgentSkills.ps1`) load them for you - everywhere else just open the file.

| The user wants… | Read and follow |
|---|---|
| a new Revit add-in / plugin / tool | `.claude\skills\create-revit-addin\SKILL.md` (always creates `OutPut\<Name>\`) |
| a command, button, window, panel, Revit API logic, bug fix in an existing add-in | `.claude\skills\add-revit-feature\SKILL.md` |
| an installer / MSI / setup / package to ship (builds ONE MSI that asks All users / Current user, into `Final Installers`) | `.claude\skills\build-revit-installer\SKILL.md` |
| to test / try / debug the add-in in a running Revit (Add-In Manager, hot reload, "give me a DLL") | `.claude\skills\test-revit-addin\SKILL.md` |

Do not hand-write what the scripts generate (solution, csproj files, `.projitems`, `.sln`, installer `.wixproj` / `Package.wxs`, `PackageContents.xml`).

## CHECK the prerequisites first (mandatory)

A new user's computer may not be ready. **Before the first intake question** (and before the first build of a session on an existing add-in) run:

```powershell
.\tools\Test-Prerequisites.ps1
```

- All OK: say so in one line and continue.
- Something MISSING (or a WARNING that will stop this task): **ask the user to allow the install, once, before doing anything.** For each item say what it is, why it is needed, where it comes from, the exact command, and whether Windows will ask for administrator permission or licence terms must be accepted. **Never install or change a setting without a clear yes**, and install only what was approved. The user clicks the Windows administrator prompt themselves. Never offer to install Revit.
- After installing, run the check again. A newly installed tool usually needs the terminal and the agent app restarted before it is found.
- If PowerShell refuses to run the script (scripts disabled, or files blocked after a ZIP download), that is the first missing item: ask before running `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, or `Get-ChildItem -Recurse | Unblock-File` in this repository only. Do not work around it (no `-ExecutionPolicy Bypass`); if Group Policy controls it, tell the user.
- If the user says no, or your tool is not allowed to install (sandbox), give them the commands, say what will not work without them, and do not keep asking. Intake and UI preview can still go on.

## ASK before creating anything (mandatory intake)

Never invent personal or company details and never silently pick defaults for them. Before scaffolding a new add-in, ask the user for everything below that they did not already state. Ask the free-text items in one chat message. For the 5 choices use your tool's interactive question UI if it has one (max 4 questions at a time, so two rounds); otherwise list them in chat as numbered options and wait for the answer.

**Free text:**
1. **Add-in name**
2. **What the add-in should do** (needed to implement it)
3. **Vendor / company / author name** - used for installer manufacturer, log folder
4. **Contact e-mail** (shown in PackageContents and the installer; the user may decline)
5. **Website** (optional)

**Choices** (ask after the free-text answers):
6. **Ribbon tab** (its own question, like the theme): Revit's **Add-Ins** tab (the default, offer it first) / a tab named after the vendor / Revit's **Analyze** tab / another name, which the user types (a new tab of their own, or the exact spelling of a tab another add-in already has). With a question UI that has a free-text "Other", say "choose Other to type a tab name" instead of adding an option for it; without one, ask for the name as a follow-up.
7. **UI**: normal modal WPF window / modeless WPF window / dockable panel / no UI (commands only)
8. **Theme**: light + dark (follows Revit/Windows) / light only / dark only
9. **Revit versions**: all available years (list the years that exist in `Revit Api References`) / a custom range
10. **Installer (MSI)**: yes (one file; its first screen asks All users with admin or Current user without admin) / no

Do not ask about logging or undo - those are always built in (below). **Do not ask for a VendorId or a version number either:** the VendorId is guessed from the vendor name (the scaffold script takes its first 4 letters / digits; pass `-VendorId` only if the user gives their own), and every new add-in starts at version `1.0.0` (see "VERSION"). If the user's request already answers some items, do not re-ask them. After the answers, show a one-screen summary of what will be generated (including the guessed VendorId and `1.0.0`, so the user can change them), then continue with the UI preview below - do not scaffold or write code yet.

## VERSION: starts at 1.0.0, every update raises it

A new add-in is `1.0.0`. Once the user has received a build (test DLL or MSI), **every request that changes the add-in raises the last number once** (1.0.0 → 1.0.1 → 1.0.2) - before building, not once per test build:

```powershell
.\.claude\skills\create-revit-addin\scripts\Set-AddinVersion.ps1 -SolutionRoot "OutPut\My Addin"      # next number
```

Do not ask about it. If the user wants another number (for example `2.0.0`), use theirs (`-Version 2.0.0`). Tell the user the new version and record it in `PROGRESS.md`.

## RECORD the progress of every add-in (mandatory)

Another agent, or a new session, must be able to continue an add-in without this chat: keep `OutPut\<Name>\PROGRESS.md` (layout: `.claude\skills\create-revit-addin\templates\PROGRESS.md.tmpl`). Your tool's private memory does not replace it.

- **Create it right after the intake** (create the folder for it; the scaffold script accepts a folder holding only this file and keeps it).
- **Read it first** whenever you work on an existing add-in, and check it against the actual files. If the folder holds only `PROGRESS.md`, resume from it; do not repeat the intake or treat the name as taken. An add-in without one: create it from the template on your first visit, writing only what the files and the user tell you.
- **Update it** after the intake, preview approval or rejection, scaffold, each feature or fix, builds, installer, and test results from the user - and **always before you end a turn**, including when you stop to wait for the user.
- Record what was asked, decided (rejected ideas too), done, verified, not verified, and the next step. Keep "Current state" short and overwrite it; add one dated line to the log. No secrets.

## ALWAYS SUGGEST the UI first: preview and approval BEFORE any code (mandatory)

Once you understand the add-in and have all the answers, **show the user the UI as an image or interactive mock-up and wait for approval before you scaffold or write any feature code.** **Propose the design yourself** - layout, controls, defaults, button labels and messages - even when the user did not describe or ask for a UI; never wait for them to design it, and never go straight to code. This applies to a new add-in and to any later request that changes what the user sees or clicks, however small (one new button, field, option or message; a window, panel, dialog or ribbon change). If a request changes nothing visible, say "no UI change" in one line before you start coding (for an add-in without UI, preview the ribbon: tab, panel, buttons, tooltips). Any ribbon mock-up shows the chosen tab name.

1. **Make the preview** - an interactive mock-up of the real window with the real labels, controls, default values, buttons and messages, in the chosen UI type (modal / modeless window or dockable panel width) and theme (light, and dark when the add-in supports it). Make it interactive where that explains the behaviour (a slider or field that redraws a drawing, buttons that change the status text). Use the best option your tool offers:
   - **Inline widgets / artifacts / canvas** (Claude Code's `visualize` tools, ChatGPT canvas ...): show the mock-up inline.
   - **Any other tool:** run `.\.claude\skills\create-revit-addin\scripts\New-UiPreview.ps1 -Name "<Add-in name>" -UiType <Window|Modeless|Dockable|None> -Open`. It creates a self-contained HTML file `OutPut\_previews\<Name>-ui-preview.html` (light/dark toggle, window frame, styled controls) and opens it in the user's browser. Edit that file into the real mock-up, tell the user the path, and ask them to open/refresh it.
2. **Say what the preview shows and what it does not** (e.g. "illustrative drawing, the real one uses the view's crop"), and list the behaviour decisions you made (units, limits, what each button does).
3. **Ask for approval** with one decision question: approve / change something. Never start implementing on silence or on a partial answer.
4. **When the user rejects or corrects it, do not guess again with one new design.** Ask what is wrong, and show several labelled alternatives side by side (choosable) until they pick one. Update the preview and ask again.
5. **Implement exactly what was approved**: same labels, controls and flow. If something has to differ, tell the user before building.
6. **After the build, render the real window** with `.\.claude\skills\test-revit-addin\scripts\Render-Xaml.ps1` (light and dark PNGs from the built DLL and the XAML) and show the images to the user (send/attach them, or give the file paths if your tool cannot display files), so they can compare the result with the approved preview. Check the images yourself first.

Order of work: prerequisites check → intake → summary → **UI preview → approval** → scaffold → implement → build every year → render the real window → offer the Add-In Manager DLL.

## Built into EVERY add-in (generated, do not skip)

- **Log file.** `%LOCALAPPDATA%\<Vendor>\<Product>\Logs\<Product>-yyyyMMdd.log`, written by `Logger` (`Core\Logger.cs`). Startup header (Revit year, runtime, OS), every command start/finish, every exception with its inner exceptions. An **Open log** button inside the UI (a ribbon button for add-ins without UI) opens the folder. Never swallow an exception silently: `Logger.Error("what failed", ex)`.
- **One Ctrl+Z per command.** Every model change goes through `RevitTx.Run(doc, "name", d => …)` (one transaction) or `RevitTx.RunGroup(doc, "name", () => …)` (several transactions merged by `TransactionGroup.Assimilate()`). Nobody else calls `new Transaction(` / `new TransactionGroup(`. Modeless windows and dockable panels use `RevitActionHandler.PostModelChange(...)`, which wraps the work in `RevitTx.Run`.
- **ONE command opens the whole UI.** An add-in with a window or panel has exactly one external command (`ShowWindowCommand` / `ShowPanelCommand` / `HelloCommand`) that opens the entire UI; every feature (create, preview, reset, settings, open log ...) is a button inside that UI. No separate ribbon "quick action" commands unless the user asks for them. Reason: testing with Add-In Manager is then one DLL, one command. `Test-AddinConventions.ps1` rule R6 enforces it.
- **`CommandBase`.** Every `IExternalCommand` derives from it (logging, error message with log path, `Result.Cancelled` handling).
- **Themes** (when a UI exists): `UI\Themes\Light.xaml`, `Dark.xaml`, `Styles.xaml`, `ThemeManager.Apply(this)` in every window/panel constructor, brushes via `{DynamicResource Theme.*}`.
- **One installer.** Every add-in gets ONE MSI, `OutPut\<Name>\<Name> INSTALLER\Final Installers\<Name> <Version>.msi`. Its first screen asks **Current user only** (preselected, no admin, `%APPDATA%\Autodesk\ApplicationPlugins`) or **All users of this PC** (administrator needed, `%ProgramData%\Autodesk\ApplicationPlugins`). It removes previous versions of the same choice (program files, and log files unless unticked) and stops if a copy exists under the other choice. Never install an MSI, or open its setup window on the user's desktop, unless they ask.
- **Add-In Manager friendly.** Commands are self-contained (never depend on `ExtApp.OnStartup` having run), `OnStartup` tolerates running twice, the logger writes its header lazily, and a dockable panel falls back to a normal window (`PanelHostWindow`) when the pane could not be registered. `Build-ForAddInManager.ps1` builds a DLL that the user can load and reload in a running Revit. **Every build replaces the same file** (`AddInManager\<year>\<Assembly>.dll`; only the assembly name inside it changes), so the user loads one path once and never gets a new path per build.
- **Ribbon tab: ask, and never crash on an existing one.** The panel goes to the tab the user chose (`-TabName`, default `Add-Ins`). Assume the tab - and the panel - **may already exist** (another add-in made it, or `OnStartup` ran twice): the existing one is reused and the buttons are added to it. All of this is in the generated `app\RibbonBuilder.cs`; never call `CreateRibbonTab` / `CreateRibbonPanel` anywhere else (rule R8). If a custom tab cannot be created, the panel falls back to the Add-Ins tab. The Revit API cannot add panels to the other built-in tabs (Architecture, Structure, Modify, Manage ...): say so and ask for another name. Tab names are matched exactly, so ask for the existing tab's exact spelling and capitals.
- **Ribbon icons are SVG designs, not image files.** Every push button gets its icon from `Resources\Icons\<name>.svg` through the generated `AddButton(panel, data, "<name>")` / `SvgIcon.Apply` (the SVG is drawn to a bitmap at startup, because Revit's API only takes an `ImageSource`). Never add PNG/ICO/BMP button images. The bundle/installer logo `.ico` is drawn from `main.svg` by `New-IconFromSvg.ps1`. Design rules and the supported SVG subset: `.claude\skills\add-revit-feature\reference\ribbon-icons.md`. Show the icon design in the UI preview (ribbon mock-up).
- **Every window has the ribbon button's icon.** Each WPF window (main, secondary dialogs, the `PanelHostWindow` fallback) calls `SvgIcon.Apply(this, "<name>")` in its constructor, with the icon name of the push button that opens it - title bar, Alt+Tab and ribbon show the same SVG design (rule R9). A docked Revit pane and a `TaskDialog` have no icon of their own. The UI preview shows the icon in the window's title bar.
- **ONE DLL: every extra file is an embedded resource.** Nothing the main DLL needs is shipped as a file beside it (rule R10). Data files, templates, families, shared parameter files ... go into the shared project's `Embedded resource\` folder and are read with `EmbeddedFiles.Open` / `ReadText` / `Extract` (a temporary path for Revit API calls that need one). Third-party NuGet DLLs are embedded automatically at build time and loaded by `EmbeddedAssemblies` (registered in `ExtApp` and `CommandBase`); never copy them next to the add-in. Native (C++) libraries are the exception the build warns about: embed them and extract before use. The `.addin`, `PackageContents.xml` and the installer logo stay files because Revit and the installer read them from disk.
- `Test-AddinConventions.ps1` enforces these rules (R1-R10) and runs inside `Build-AllVersions.ps1`.

## Non-negotiable rules

1. **Output location.** "Create an add-in called X" ⇒ `OutPut\X\` as its own sub-folder (solution, projects, installer all inside it). Never create add-ins in the repository root, in `Revit Api References`, or elsewhere. Do not overwrite an existing add-in folder.
2. **Revit API and Revit UI come from `Revit Api References\<NN>`** (`RevitAPI.dll` + `RevitAPIUI.dll`, plus `AdWindows.dll`/`UIFramework.dll` where they exist), referenced with `<Private>False</Private>`. Never use NuGet Revit packages or the Autodesk install folders directly, never copy those DLLs into outputs, never modify that folder. If a needed year is missing, run `Get-RevitReferences.ps1` (or ask the user where their Revit is installed).
3. **Architecture (fixed):** one shared project holds *all* code/XAML/resources; one version project per selected Revit year (`<Prefix>.2019` … `.2027`) contains **only a csproj** and sets only `<RevitYear>`. Same `AssemblyName` everywhere. Frameworks: 2019–2024 `net48`, 2025–2026 `net8.0-windows`, 2027 `net10.0-windows`.
4. **Version differences** live only in `Revit\MultiMethod.cs` (`#if R2024_OR_GREATER` etc.). The rest of the code calls `MultiMethod.*`. Compiling every selected year decides where an API boundary is.
5. After adding/removing files in the shared project, run `Sync-SharedProject.ps1`; never hand-edit the `.projitems`.
6. **Always build every selected year (Debug + Release) before saying "done"** - `Build-AllVersions.ps1`. Report PASS/FAIL per year with real output, including warnings.
7. **Do not deploy to the user's Revit unless asked.** Verification builds use `-p:CopyToBundle=false` (the scripts do). A plain Debug build copies into `%APPDATA%\Autodesk\ApplicationPlugins\<Name>.bundle`; only do that on request, with Revit closed.
8. **Never write feature code before the user approved the UI you suggested** (see "ALWAYS SUGGEST the UI first"). A detailed request, a small change or "just do it quickly" is not an approval of a design they have not seen.
9. Never say an add-in "works in Revit" / "undoes with one Ctrl+Z" / "installs cleanly" unless it was actually loaded / installed and tried. Say what was verified (compiled, MSI built, conventions checked) and what was not.
10. **No personal data in the repository.** Vendor, e-mail and website exist only in a generated add-in (inside `OutPut`, which is git-ignored). Do not write the user's name, e-mail, machine paths or test data into skills, templates, scripts or docs. Clean up test log folders you create under `%LOCALAPPDATA%`.

## Quick commands (PowerShell, from the repository root)

```powershell
# first on a new computer: what is missing? (reports only, installs nothing)
.\tools\Test-Prerequisites.ps1

# once per machine: copy Revit DLLs from the installed Revit versions
.\.claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1

# UI preview for tools without inline widgets (writes OutPut\_previews\<Name>-ui-preview.html and opens it)
.\.claude\skills\create-revit-addin\scripts\New-UiPreview.ps1 -Name "My Addin" -UiType Modeless -Open

# new add-in (scaffold + conventions check + build everything, no deploy)
.\.claude\skills\create-revit-addin\scripts\New-RevitAddin.ps1 -ProductName "My Addin" -Vendor "My Company" `
    -ContactEmail "support@example.com" -Website "https://example.com" -UiType Dockable -Theme Auto -TabName "Add-Ins" -Build

# after adding/removing files in <Prefix>.SharedProject
.\.claude\skills\create-revit-addin\scripts\Sync-SharedProject.ps1 -SolutionRoot "OutPut\My Addin"

# verify all years (also runs the convention check)
.\.claude\skills\create-revit-addin\scripts\Build-AllVersions.ps1 -SolutionRoot "OutPut\My Addin"

# DLL for Revit's Add-In Manager - same path on every build (load it once, then just run again after every change)
.\.claude\skills\test-revit-addin\scripts\Build-ForAddInManager.ps1 -SolutionRoot "OutPut\My Addin"

# render the real window (light + dark PNG) from a built DLL, to compare with the approved preview
.\.claude\skills\test-revit-addin\scripts\Render-Xaml.ps1 -Dll "OutPut\My Addin\MyAddin.Revit.2019\bin\Debug\net48\MyAddin.dll" -Xaml "OutPut\My Addin\MyAddin.Revit.SharedProject\UI\MainWindow.xaml"

# ONE MSI -> OutPut\My Addin\My Addin INSTALLER\Final Installers\My Addin <version>.msi  (WiX v5 via dotnet build - no Visual Studio needed)
#   its first screen asks: Current user (%APPDATA%, no admin) or All users (%ProgramData%, admin / UAC)
.\.claude\skills\build-revit-installer\scripts\Build-Installer.ps1 -SolutionRoot "OutPut\My Addin"

# optional: mirror the skills to .agents\skills so Codex and Antigravity discover them natively (git-ignored copy)
.\tools\Sync-AgentSkills.ps1
```

After finishing a new add-in or a feature, **offer the Add-In Manager DLL** so the user can try it right away, and give the printed DLL path plus the load steps from the `test-revit-addin` skill (the path stays the same for every later build - say so, and do not create copies under other names). Tell the user which single command to run (the one that opens the whole UI). Never claim "it works in Revit" before the user has run it.

`-TabName`: `Add-Ins` (default), `Analyze` or a custom tab name. `-UiType`: `None | Window | Modeless | Dockable`. `-Theme`: `Auto | Light | Dark`. `-Years` limits the Revit years (default: all years found in `Revit Api References`).

## Environment

Windows, PowerShell 5.1+ for the scripts, .NET SDK 10.x (the first build of net8/net10 needs NuGet access for targeting packs; the first MSI build downloads the WiX SDK package from NuGet). No Visual Studio is needed. Agents that run in a sandbox need permission to run `dotnet` and PowerShell, to write inside `OutPut\` and to reach NuGet - see `docs\other-ai-agents.md`.

## Reference

Design and pitfalls: `.claude\skills\create-revit-addin\reference\solution-spec.md`. API differences and code patterns: `.claude\skills\add-revit-feature\reference\`. Using other AI tools: `docs\other-ai-agents.md`.

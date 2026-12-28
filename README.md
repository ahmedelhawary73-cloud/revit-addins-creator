<p align="center">
  <img src="docs/logo.png" width="220" alt="Revit Add-Ins Creator logo">
</p>

# Revit Add-Ins Creator

An AI-agent workspace (for [Claude Code](https://claude.com/claude-code), OpenAI Codex, Google Antigravity and similar agents) that creates **multi-version Revit add-ins - Revit 2019 to 2027 - from one source tree**, with an MSI installer.

Ask the agent for a new add-in; it interviews you (add-in name, vendor, contact e-mail, ribbon tab, UI type, light/dark theme, Revit versions, installer), scaffolds the solution into `OutPut\<Add-in name>\`, builds every Revit year and reports the result.

## What every generated add-in contains

- **One shared project** with all code, XAML and resources + **one csproj per Revit year** (2019-2024 `net48`, 2025-2026 `net8.0-windows`, 2027 `net10.0-windows`). Version differences live only in `MultiMethod.cs`.
- **Log file** - `%LOCALAPPDATA%\<Vendor>\<Product>\Logs\…`, every command start/finish and every exception; an **Open log** button in the UI.
- **One command opens the whole UI** - every feature is a button inside it, so testing in Revit means running a single command.
- **One Ctrl+Z per command** - all model changes go through `RevitTx` (`Transaction` / `TransactionGroup.Assimilate`).
- **UI of your choice** - normal modal WPF window, modeless window, dockable panel, or no UI.
- **Your ribbon tab** - the Add-Ins tab by default, or another tab you name; an existing tab or panel is reused instead of causing an error.
- **A progress record** - `PROGRESS.md` in each add-in folder, so another agent or a new session can continue where the last one stopped.
- **SVG ribbon icons** - buttons are designed as `.svg` files and drawn at startup (no PNG button images); the installer logo `.ico` is drawn from the same SVG.
- **Matching window icons** - every window shows the same icon as its ribbon button.
- **One DLL** - extra files and third-party libraries are embedded in the add-in DLL.
- **Light / dark theme** (follows Revit 2024+ / Windows, or fixed).
- **One MSI installer** (built with WiX v5 through `dotnet build` - no Visual Studio needed) in `<Name> INSTALLER\Final Installers\`. Its first screen asks **Current user only** (no admin, `%APPDATA%\Autodesk\ApplicationPlugins`) or **All users** (admin, `%ProgramData%\Autodesk\ApplicationPlugins`), and it removes previous versions.
- A **UI preview and approval step** before any code is written: the agent shows an interactive mock-up of the window, waits for your approval, and after the build renders the real window (light and dark) so you can compare.
- A **convention checker** that fails the build when the rules above are broken.
- A **test DLL for Revit's Add-In Manager**: load it into a running Revit, run the commands, change the code, build again and run again - every build replaces the same DLL path, no installer and no restart (`test-revit-addin` skill).

## Requirements

- Windows, PowerShell 5.1+. If scripts are blocked ("running scripts is disabled"), run once: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`; if you downloaded the repo as a ZIP instead of `git clone`, also run `Get-ChildItem -Recurse | Unblock-File` in the repo folder
- `git`, only to clone the repository
- .NET SDK 10.x (builds net48 / net8 / net10; first build downloads targeting packs from NuGet)
- Revit is **not** needed to build (the Revit API / UI DLLs are in `Revit Api References\`); install Revit only to run and test the add-ins
- NuGet access for the first MSI build (it downloads the WiX v5 SDK package); **no Visual Studio needed**
- An AI coding agent: Claude Code, OpenAI Codex, Google Antigravity, OpenCode or similar (the scripts also run without one)

## Setup

```powershell
git clone <this repository>
cd "Revit Add-Ins Creator"
```
Check that your computer is ready (it reports what is missing and how to fix it; your AI agent runs it too and asks before installing anything):

```powershell
.\tools\Test-Prerequisites.ps1
```
Optional: refresh or add Revit years from your installed Revit versions with `.\.claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1`.
The Revit API / UI DLLs for each year are included in `Revit Api References\`, so nothing more is needed to build. `Get-RevitReferences.ps1` refreshes or adds years from the Revit versions installed on your machine. Years that have no DLLs are skipped.

## Use

Open the folder in your agent (Claude Code, Codex, Antigravity, ...) and ask, e.g. *"Create a new Revit add-in that renames sheets"*. The agent follows `AGENTS.md` (`CLAUDE.md` for Claude Code): it asks the intake questions, runs `New-RevitAddin.ps1`, implements the feature (`add-revit-feature` skill) and builds the MSI on request (`build-revit-installer` skill).

Without an agent, the scripts work stand-alone:

```powershell
.\.claude\skills\create-revit-addin\scripts\New-RevitAddin.ps1 -ProductName "Sheet Tools" -Vendor "My Company" `
    -ContactEmail "support@example.com" -UiType Dockable -Theme Auto -Build
.\.claude\skills\build-revit-installer\scripts\Build-Installer.ps1 -SolutionRoot "OutPut\Sheet Tools"
```

## Works with several AI tools

The rules live in [`AGENTS.md`](AGENTS.md), the format read by **OpenAI Codex**, **Google Antigravity**, **OpenCode** and many other agents; `CLAUDE.md` imports it for **Claude Code**. The playbooks are plain Markdown in `.claude\skills\*\SKILL.md`, and all the work is done by PowerShell scripts, so any agent that can read files and run commands can drive the Creator. Tools without inline mock-ups get the UI preview as an HTML file. Setup notes for Codex, Antigravity, OpenCode, ChatGPT and others: [`docs/other-ai-agents.md`](docs/other-ai-agents.md). (Only Claude Code has been used end to end so far.)

## Repository layout

| Path | Content |
|---|---|
| `AGENTS.md` | Instructions for any AI agent (intake questions, UI preview, rules) |
| `CLAUDE.md` | Imports `AGENTS.md` + Claude Code tool notes |
| `docs\` | Using other AI tools (Codex, Antigravity, OpenCode, ChatGPT) |
| `tools\` | Repository tooling (`Sync-AgentSkills.ps1`) |
| `.claude\skills\create-revit-addin` | Scaffold script, templates, build / sync / lint scripts, design spec |
| `.claude\skills\add-revit-feature` | Rules and patterns for adding commands, windows, panels, API logic |
| `.claude\skills\build-revit-installer` | Generator and builder of the MSI installer (all users / current user) |
| `.claude\skills\test-revit-addin` | Builds the Add-In Manager test DLL |
| `Revit Api References\` | Revit API / UI DLLs per year (tracked) |
| `OutPut\` | Generated add-ins (git-ignored) |

## Status / honesty

Scaffolding, all UI variants, builds for every year, the convention checker, theme rendering, the logger and MSI creation are tested. **Not tested inside a running Revit:** add-in loading, dockable pane behaviour, Revit-theme detection, the one-Ctrl+Z behaviour, and MSI install/upgrade/uninstall. Test those on your machine before shipping.

## License

The scripts, templates, skills and documentation in this repository are released under the [MIT License](LICENSE): anyone may use, copy, modify and redistribute them, including commercially.

- **Add-ins you generate are yours.** The generated code carries no license obligation back to this repository.
- **Autodesk files are not covered.** `RevitAPI.dll`, `RevitAPIUI.dll`, `AdWindows.dll` and `UIFramework.dll` in `Revit Api References\` belong to Autodesk and stay under Autodesk's own license terms; the MIT license does not apply to them.

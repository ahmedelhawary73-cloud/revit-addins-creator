# Using the Revit Add-Ins Creator with other AI tools

The repository is written for **any** AI coding agent, not only Claude Code.

| File | What it is |
|---|---|
| `AGENTS.md` | The instructions every agent follows (single source of truth). Read automatically by Codex, Antigravity and OpenCode, and by many other tools. |
| `CLAUDE.md` | One line importing `AGENTS.md` plus Claude Code tool notes. |
| `.claude\skills\<skill>\SKILL.md` | Four task playbooks with scripts and templates. Plain Markdown: `AGENTS.md` tells every agent which one to read. |
| `tools\Sync-AgentSkills.ps1` | Optional: mirrors the skills to `.agents\skills` for native skill discovery (Codex, Antigravity, OpenCode). |

All the real work is done by PowerShell scripts, so the result is the same whichever agent drives them.

## What every tool needs

- Check first with `.\tools\Test-Prerequisites.ps1` (reports only). Installing what is missing needs the user's yes (`AGENTS.md`); a sandboxed agent gives the user the commands instead.
- Windows, PowerShell 5.1+, .NET SDK 10.x. No Visual Studio needed: the MSIs are built with WiX v5 through `dotnet build`. See the README.
- Permission to run `dotnet` and PowerShell scripts, to write inside `OutPut\`, and to reach NuGet (first build of net8/net10 downloads targeting packs).
- The MSI step is plain `dotnet build` (WiX SDK package from NuGet), so it needs no extra permission beyond NuGet access.
- The agent must **not** install the generated MSIs or deploy the add-in into Revit unless you ask (rule 7 in `AGENTS.md`).

## OpenAI Codex (CLI, IDE extension, cloud)

1. Open this folder as the workspace. Codex reads `AGENTS.md` at the repository root automatically.
2. Optional, for native skills: run `.\tools\Sync-AgentSkills.ps1` once (Codex discovers skills in `.agents\skills`). Without it Codex still follows `AGENTS.md`, which points to each `SKILL.md`.
3. Start with a plain request, e.g. *"Create a new Revit add-in that renames sheets."* The agent asks the intake questions, then makes the UI preview (below), waits for your approval, scaffolds, builds and reports.
4. Codex has no inline mock-up tool: the preview is an HTML file (`OutPut\_previews\<Name>-ui-preview.html`) created by `New-UiPreview.ps1`; open it in your browser.
5. Cloud tasks run on Linux and cannot build the Windows-only parts (WPF, the MSI); use the CLI/IDE on your Windows machine for the full flow.

## Google Antigravity (app, IDE, CLI)

1. Open this folder (the repository root) as the workspace. Antigravity reads `AGENTS.md` there as an always-on rule - **no `GEMINI.md` or `.agents\rules` file is needed**; adding one would only duplicate the instructions.
2. Optional, for native skills: run `.\tools\Sync-AgentSkills.ps1` once (Antigravity discovers workspace skills in `.agents\skills`). Without it the agent still follows `AGENTS.md`, which points to each `SKILL.md`.
3. Start with the same plain request. The agent must ask the intake questions and wait for your approval of the UI preview before it writes code.
4. UI preview: HTML file via `New-UiPreview.ps1`, as for Codex.
5. If Antigravity asks to approve terminal commands, allow the repository's PowerShell scripts and `dotnet`; do not give it permission to install MSIs for you unless you want that.

## OpenCode

1. Run `opencode` in this folder. It loads `AGENTS.md` as the project rules (older versions also fall back to `CLAUDE.md`, which imports `AGENTS.md` for Claude only - rely on `AGENTS.md`).
2. Skills: OpenCode can read `.claude\skills` and `.agents\skills` (behaviour depends on the OpenCode version). If it does not list the skills, run `.\tools\Sync-AgentSkills.ps1` or just tell it to *"read AGENTS.md and the matching SKILL.md"*.
3. UI preview: HTML file via `New-UiPreview.ps1`, as for Codex.

## ChatGPT (chat, Projects, Custom GPTs)

Plain ChatGPT chat cannot run scripts on your PC or see your folders, so it cannot do the whole flow by itself:

- **Best:** use Codex (it is part of ChatGPT) on this repository, as above.
- **Chat only:** create a ChatGPT *Project* (or Custom GPT), paste `docs\chatgpt-project-instructions.md` as the instructions, and upload `AGENTS.md` plus the `SKILL.md`, `reference\*.md` and `templates\*` files as knowledge. ChatGPT can do the intake, design the UI preview (it can show an HTML mock-up in canvas), write the code, and tell you which PowerShell commands to run; **you** run them and paste back the output or errors. Treat its results as untested until the scripts pass.

## Other agents (Cursor, Gemini CLI, Copilot agent, ...)

Point the tool at `AGENTS.md` (most read it automatically). If it only supports its own rules file, create that file with one line: *"Follow AGENTS.md in the repository root."*

## Keeping things in sync

- Change the rules only in `AGENTS.md`; `CLAUDE.md` imports it.
- Change the playbooks only in `.claude\skills`; run `tools\Sync-AgentSkills.ps1` if you use the `.agents\skills` mirror.
- Keep `AGENTS.md` short enough to be read whole: Codex stops at 32 KiB of project instructions by default and Antigravity truncates a rule file after 24,000 bytes. Put details in the skills.
- Generated add-ins live in `OutPut\` (git-ignored) and are independent of the agent that made them.

## What has and has not been verified

The scripts, templates and instructions were developed and tested with Claude Code. The `AGENTS.md` / skills layout follows the documented conventions of Codex, Antigravity and OpenCode, and the UI preview HTML and the skills mirror were checked to work, but **this repository has not been run end to end inside Codex, Antigravity, OpenCode or ChatGPT**. Tool behaviour changes between versions - if a tool ignores `AGENTS.md`, tell it explicitly to read it first.

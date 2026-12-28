---
name: test-revit-addin
description: Build a Debug DLL of an add-in from OutPut\<Name> that Revit's Add-In Manager can load and reload at runtime, so the user can test commands and windows in a running Revit without installing the MSI or restarting Revit. Use when the user wants to test, try, run, debug or hot-reload an add-in in Revit, mentions Add-In Manager, or asks for a DLL to load/test.
---

# Test an add-in in a running Revit with Add-In Manager

Add-In Manager (Autodesk's SDK tool or an open-source equivalent) loads a copy of a DLL into the running Revit and lets you run its external commands - no `.addin` file, no restart. The Creator builds the DLL in the right shape with one script. Paths are relative to the repository root.

## Build the test DLL

```powershell
.\.claude\skills\test-revit-addin\scripts\Build-ForAddInManager.ps1 -SolutionRoot "OutPut\<Add-in name>"
# a specific year:  -Years 2024      several: -Years 2023,2024
```

- Output: `OutPut\<Add-in name>\AddInManager\<year>\<Assembly>.dll` (one file: third-party DLLs and the PDB are embedded; an older add-in may have dependency DLLs beside it). **Every build replaces this same file** - never hand the user a new path per build. The script prints the full path per Revit year.
- **Default years** = the Revit versions installed on this machine that the add-in supports (falls back to all years if none is found).
- Debug build with PDB (so a debugger attached to `Revit.exe` can hit breakpoints), no deployment: nothing is copied into `%APPDATA%\Autodesk` and the normal `bin\` outputs, the `.addin` and the installer are untouched.
- The **file name never changes**, only the assembly name *inside* it (`<Assembly>_dev<timestamp>`). That is deliberate: a second copy with the *same* assembly name would make WPF load XAML / theme resources from the first copy, so edited windows would keep their old layout. Namespace, class and command names do not change. If Revit holds the file, the script renames it aside (`*.old_*`, removed on a later run) and writes the new one at the same path.
- Always build the test DLL with this script; do not copy or rename it to another folder or name for the user.

## Render the real window (no Revit needed)

```powershell
.\.claude\skills\test-revit-addin\scripts\Render-Xaml.ps1 -Dll "OutPut\<Name>\<Prefix>.2019\bin\Debug\net48\<Assembly>.dll" -Xaml "OutPut\<Name>\<Prefix>.SharedProject\UI\MainWindow.xaml"
```
Saves `<name>-Light.png` and `<name>-Dark.png` (default folder `%TEMP%\xaml-render`) using the add-in's own `ThemeManager`. Use it to compare the built window with the UI preview the user approved, and to show the result. It shows layout and theme only; code-filled controls stay empty.

## Tell the user how to run it

1. Start Revit of that year and open a project (some commands need an active document or a sheet).
2. **Add-Ins tab → External Tools → Add-In Manager** (Manual mode).
3. **Load** (once) → pick the printed `<Assembly>.dll`. The list shows every command (`ShowWindowCommand`, `ApplyCommand`, …).
4. Select the command → **Run**. A UI add-in has **one** command (`ShowWindowCommand`, `ShowPanelCommand` or `HelloCommand`) that opens the whole UI; everything else is a button inside that window. Logs go to `%LOCALAPPDATA%\<Vendor>\<Product>\Logs` (the *Open log* button in the window opens that folder).
5. After a code change: run the script again, then **Run** the command again - same path, nothing new to pick. Record the user's test result in the add-in's `PROGRESS.md`. If the old behaviour still shows (some Add-In Manager forks read the file only on Load), press **Load** on the same file. Older copies stay in memory until Revit restarts (that is how .NET works).

Debugging: Visual Studio → *Debug → Attach to Process → Revit.exe*, then run the command.

## What works / what is different in Add-In Manager

| Add-in part | Via Add-In Manager |
|---|---|
| The one UI command (`IExternalCommand` / `CommandBase`) | Runs. It is self-contained (no dependence on `OnStartup`) and opens the whole UI. |
| Modeless / modal windows, `RevitActionHandler`, themes, logging, `RevitTx` undo | Works the same. |
| `IExternalApplication` (`ExtApp`) | Add-In Manager may run `OnStartup` late. It tolerates that: no duplicate ribbon panel or handlers. |
| **Dockable panel** | Cannot be registered after Revit has started. `ShowPanelCommand` therefore opens the same panel in a normal window (`PanelHostWindow`) when the pane is not registered. The real docking behaviour must be tested with the installed add-in (restart Revit). |
| `.addin` manifest, ribbon tab/buttons, installer | Not part of this flow - test them with the MSI (`build-revit-installer`). |

Add-In Manager behaviour differs between its versions and forks; this flow has been verified only up to the DLL (builds, fixed path, new assembly name per build, replacing a file that a process holds - all outside Revit). Say so when reporting, and never claim the add-in "works in Revit" until the user has run it.

## Rules for add-in code (so it stays testable this way)

- Commands must not rely on state created in `ExtApp.OnStartup` (only the dockable `ActionHandler` is startup-created; commands create their own handler in an API context, as `HelloCommand`/`ShowWindowCommand` do).
- `Logger` writes its header lazily - never require `Logger.Initialize` first.
- Keep the dockable fallback (`PanelHostWindow`) when changing the dockable template.
- Do not use `Assembly.Location`-relative file lookups for resources (use embedded resources / pack URIs by assembly *name*).
- Never hard-code the assembly name; use `typeof(X).Assembly.GetName().Name` (as `ThemeManager` does).

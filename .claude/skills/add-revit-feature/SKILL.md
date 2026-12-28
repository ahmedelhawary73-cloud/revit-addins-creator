---
name: add-revit-feature
description: Add or change functionality in a multi-version Revit add-in from OutPut\<Name> - external commands, ribbon buttons, WPF windows, modeless windows and dockable panels (ExternalEvent), light/dark theming, Revit API logic, logging, undoable transactions, resources, NuGet dependencies, and version-specific API differences (MultiMethod / R20xx symbols). Use for any "add a command/button/window/panel/feature/fix" request on an add-in created by create-revit-addin, and whenever Revit API or Revit UI code must work across Revit 2019-2027.
---

# Add features to a multi-version Revit add-in

The add-in lives in `OutPut\<ProductName>\` (paths relative to the repository root). All code goes into **`<Prefix>.SharedProject\`** - the version projects (`<Prefix>.2019` … `.2027`) never get `.cs` or `.xaml` files.
APIs come only from the Revit DLLs in `Revit Api References\<NN>` (already wired via `RvtDllDir`).

Read `Directory.Build.props` first: `AddinUiType` (None/Window/Modeless/Dockable) and `AddinTheme` (Auto/Light/Dark) tell you which UI infrastructure the add-in has. If the feature needs something the add-in lacks (e.g. a dockable panel in a "Window" add-in), ask the user, then add it following `reference/patterns.md`.

## Ask when unclear

If the request leaves open what the feature should do, which UI it needs (window / modeless / dockable), where the button goes, or which Revit versions must support it, ask the user (`AskUserQuestion` for choices) before coding.

## Always suggest the UI first

If the request changes anything the user sees or clicks, however small (button, field, option, message, window, panel, dialog, ribbon), **propose the design yourself, show it as an interactive preview and get approval before writing the code**. If nothing visible changes, say "no UI change" in one line before coding. Details: (`AGENTS.md`, `create-revit-addin/reference/ui-preview.md`). If they reject it, ask what is wrong and show several labelled alternatives rather than guessing again. After building, render the real window with `test-revit-addin\scripts\Render-Xaml.ps1`, check the images, and show them.

## Workflow

1. Read `PROGRESS.md` of the add-in first (create it from `create-revit-addin\templates\PROGRESS.md.tmpl` if it is missing, replacing every `__TOKEN__` and setting the real stage) and keep it updated as you go, and always before ending a turn. Then read `app\ExtApp.cs`, `Revit\MultiMethod.cs`, `Core\RevitTx.cs`, an existing command, and match the style.
2. (UI changes: only after the preview is approved.) Write the code in the shared project.
3. `.\.claude\skills\create-revit-addin\scripts\Sync-SharedProject.ps1 -SolutionRoot "OutPut\<ProductName>"` after adding/removing files (never hand-edit the `.projitems`).
4. If the user already received a build of this add-in, raise its version once for this request: `.\.claude\skills\create-revit-addin\scripts\Set-AddinVersion.ps1 -SolutionRoot "OutPut\<ProductName>"` (AGENTS.md, "VERSION"). Then `.\.claude\skills\create-revit-addin\scripts\Build-AllVersions.ps1 -SolutionRoot "OutPut\<ProductName>"` - convention check + Debug/Release for every year; fix until all PASS. **Compiling every year is the authority** on whether an API exists.
5. Offer the user a DLL to try in a running Revit: `.\.claude\skills\test-revit-addin\scripts\Build-ForAddInManager.ps1 -SolutionRoot "OutPut\<ProductName>"` (see the `test-revit-addin` skill for the load steps).
6. Report what was built, and say explicitly that it was not run inside Revit unless it was.

## The mandatory conventions (enforced by `Test-AddinConventions.ps1`)

0. **One command opens the whole UI.** In an add-in with a window or panel, a new feature is a **button / control inside the existing UI**, not a new command or ribbon button (R6 fails the build otherwise). Add a separate command only for an add-in without UI, or when the user explicitly asks for a ribbon quick action - and then keep the same feature reachable from the UI.
1. **Every command derives from `CommandBase`** and implements `Run(UIApplication, ref string, ElementSet)`, with `[Transaction(TransactionMode.Manual)]` on the class. Never implement `IExternalCommand` directly.
2. **One Ctrl+Z per command.** Every model change goes through `RevitTx`:
   - `RevitTx.Run(doc, "Name", d => { … })` - one transaction = one undo entry.
   - `RevitTx.RunGroup(doc, "Name", () => { RevitTx.Run(…); doc.Regenerate(); RevitTx.Run(…); })` - several transactions merged into ONE undo entry (`TransactionGroup.Assimilate`); everything rolls back on an exception.
   - Never write `new Transaction(` / `new TransactionGroup(` anywhere except `Core\RevitTx.cs`.
   - From modeless windows / dockable panels: `handler.PostModelChange("Name", doc => { … })`.
   - A loop over many elements belongs inside ONE `Run`/`RunGroup`, not one transaction per element.
3. **Log everything that can fail.** `Logger.Info/Warn/Error(message, ex)`; every `catch` logs (`Logger.Error("what failed", ex)`) or rethrows; no empty catch blocks (only the infrastructure files are exempt). Users read `%LOCALAPPDATA%\<Vendor>\<Product>\Logs\`.
4. **Version differences only in `Revit\MultiMethod.cs`** (`#if R2024_OR_GREATER`…). Everything else calls `MultiMethod.*` (`GetIdValue`, `NewElementId`, `FeetToMm`, `MmToFeet`, `IsTextParameter`, `IsLengthParameter`, `IsRevitDarkTheme`, …; add more as needed). `AdWindows`/`UIFramework` exist only for 2019-2025 → wrap in `MultiMethod` under `#if R2025_OR_LESS`.
5. **Themes.** In XAML use `{DynamicResource Theme.Background / Surface / Foreground / ForegroundMuted / Border / Accent / ControlHover …}`, never hard-coded colors; every new window/panel calls `ThemeManager.Apply(this)` right after `InitializeComponent()`. New control types (ComboBox, DataGrid, …) get implicit styles in `UI\Themes\Styles.xaml` using the `Theme.*` brushes.

6. **Ribbon icons are SVG designs, never PNG files.** A new ribbon button is added with `AddButton(panel, new PushButtonData(…), "<name>")` and needs `Resources\Icons\<name>.svg` (then `Sync-SharedProject.ps1`); enforced by rule R7. Design rules, the supported SVG subset and the `.ico` logo: `reference/ribbon-icons.md`. Show the icon in the UI preview.

## Other rules

- **Stay Add-In Manager friendly:** a command must work when it is run from a DLL loaded with Add-In Manager, i.e. without `ExtApp.OnStartup` having run - create handlers/windows inside the command, never read startup-only statics (`ExtApp.ActionHandler` exists only for the dockable panel). Details: `test-revit-addin` skill.
- Revit API only on Revit's main thread. Modeless windows/panels must use `RevitActionHandler` (`Post` for read-only work, `PostModelChange` for changes); create the handler once in an API context (`OnStartup` or a command's `Run`).
- **Ribbon tab / panel:** assume they may already exist. Get the panel only through `RibbonBuilder.GetOrCreatePanel(application, ExtApp.TabName, name)` and add buttons with `AddButton` (it skips one that is already there); never call `CreateRibbonTab` / `CreateRibbonPanel` yourself (rule R8). Keep an existing add-in's tab unless the user asks to move it. An add-in generated before `RibbonBuilder` existed: copy `create-revit-addin\templates\RibbonBuilder.cs.tmpl` to `app\RibbonBuilder.cs` (set the namespace) when you change its ribbon, then Sync.
- Own WPF windows to Revit: `new WindowInteropHelper(win).Owner = uiApp.MainWindowHandle`.
- Never keep `Document`/`UIDocument`/`Element` references in statics across commands.
- User cancellation (`Autodesk.Revit.Exceptions.OperationCanceledException`) is handled by `CommandBase` → `Result.Cancelled`.
- New command = new class + button in `ExtApp.cs` (`PushButtonData(name, text, AssemblyPath, typeof(X).FullName)`), then Sync + build.
- **A new window** calls `SvgIcon.Apply(this, "<name>")` after `ThemeManager.Apply(this)`, with the icon of the ribbon button that opens it (rule R9).
- **One DLL:** an extra file goes into `Embedded resource\` (then `Sync-SharedProject.ps1`) and is read with `EmbeddedFiles`, never copied next to the DLL (rule R10). Third-party NuGet packages: add `PackageReference` to **each** version project csproj (version compatible per TFM); the build embeds their DLLs and `EmbeddedAssemblies` loads them. An add-in created before this has no `Core\EmbeddedAssemblies.cs`: its package DLLs are still copied and shipped beside it - leave it so unless the user asks to convert it. Rebuild the installer afterwards.
- Do not change `AssemblyName`, `AddInId`, `FullClassName`, the dockable pane GUID or the installer `UpgradeCode` (in `<Name> INSTALLER\Setup\Package.wxs`) of an existing add-in.
- Keep the add-in loadable on every selected year: avoid APIs missing in older years unless wrapped in `MultiMethod`.
- Never put the user's personal data (name, e-mail, paths) into code; vendor data comes from the generated props/PackageContents.

References: `reference/patterns.md` (commands, ribbon, WPF, modeless/dockable, transactions, themes), `reference/ribbon-icons.md` (SVG ribbon icons), `reference/api-differences.md` (breaking API changes 2019-2027).

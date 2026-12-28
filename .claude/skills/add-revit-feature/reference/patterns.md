# Code patterns for the shared project

All snippets follow the add-in conventions (CommandBase, RevitTx, Logger, ThemeManager, `#if` only in MultiMethod) and are meant to compile on net48 and net8/net10 (explicit usings, no nullable annotations). Replace `MyAddin` with the add-in's root namespace. The infrastructure they rely on (`CommandBase`, `RevitTx`, `RevitActionHandler`, `Logger`, themes, dockable pane) is compiled for every year by the generated add-ins; the snippets themselves are illustrative - always rebuild all years after using them.

## External command (+ button in ExtApp.cs)

```csharp
using Autodesk.Revit.Attributes;
using Autodesk.Revit.DB;
using Autodesk.Revit.UI;

namespace MyAddin
{
    [Transaction(TransactionMode.Manual)]
    public class RenameSheetsCommand : CommandBase
    {
        protected override Result Run(UIApplication uiApp, ref string message, ElementSet elements)
        {
            UIDocument uiDoc = uiApp.ActiveUIDocument;
            if (uiDoc == null) { message = "Open a project first."; return Result.Failed; }
            Document doc = uiDoc.Document;

            RevitTx.Run(doc, "Rename sheets", d =>                 // ONE Ctrl+Z
            {
                foreach (ViewSheet sheet in new FilteredElementCollector(d).OfClass(typeof(ViewSheet)))
                {
                    // ... modify ...
                }
            });
            return Result.Succeeded;                                // exceptions are logged + reported by CommandBase
        }
    }
}
```
In `ExtApp.OnStartup`: `panel.AddItem(new PushButtonData("RenameSheets", "Rename\nSheets", AssemblyPath, typeof(RenameSheetsCommand).FullName) { ToolTip = "..." });`

## Several transactions, still ONE Ctrl+Z

```csharp
RevitTx.RunGroup(doc, "Create levels and views", () =>
{
    RevitTx.Run(doc, "Create levels", d => { /* ... */ });
    doc.Regenerate();
    RevitTx.Run(doc, "Create views", d => { /* uses the new levels */ });
});
```
Exceptions anywhere roll back the whole group. If no step changes anything, no undo entry is created.

## Logging

```csharp
Logger.Info("Processing " + ids.Count + " elements");
try { ... }
catch (Exception ex) { Logger.Error("Could not read parameter 'Comments'", ex); throw; }   // or handle + log, never swallow
```

## Ribbon: several buttons, stacked buttons, separators, pulldown

The tab or panel may already exist (another add-in, or `OnStartup` run twice). Get the panel only through `RibbonBuilder`, which reuses it:

```csharp
RibbonPanel panel = RibbonBuilder.GetOrCreatePanel(application, TabName, "Panel name");   // TabName "Add-Ins" = Revit's own tab
// stacked / pulldown items: check RibbonBuilder.HasItem(panel, internalName) first, as AddButton does
```

```csharp
AddButton(panel, buttonA, "tool-a");               // generated helper: icon from Resources\Icons\tool-a.svg
panel.AddSeparator();
SvgIcon.Apply(buttonB, "tool-b"); SvgIcon.Apply(buttonC, "tool-c");
panel.AddStackedItems(buttonB, buttonC);
PulldownButton pd = (PulldownButton)panel.AddItem(new PulldownButtonData("More", "More"));
var d = new PushButtonData("D", "Tool D", AssemblyPath, typeof(DCommand).FullName); SvgIcon.Apply(d, "tool-d");
pd.AddPushButton(d);
```
**Icons are SVG designs, never PNG files** - see `ribbon-icons.md` (design rules, supported SVG subset, the `.ico` logo).

## Modal WPF window (UiType Window)

```csharp
var win = new MainWindow(...);                                      // constructor calls ThemeManager.Apply(this)
new System.Windows.Interop.WindowInteropHelper(win).Owner = uiApp.MainWindowHandle;
win.ShowDialog();
```

## Modeless window (UiType Modeless)

Keep one instance, create the `RevitActionHandler` once inside the command, `win.Show()` (not `ShowDialog`). From the window:

```csharp
_handler.PostModelChange("Apply settings", doc => { /* model changes - ONE Ctrl+Z */ });
_handler.Post("Read selection", app => { /* read-only; update UI via Dispatcher.Invoke */ });
```

## Dockable panel (UiType Dockable)

Generated: `PaneIds.MainPane` (fixed GUID), `PaneProvider`, `MainPanel` (UserControl), `ShowPanelCommand` (toggle). Registration happens in `ExtApp.OnStartup` (`application.RegisterDockablePane(...)`) - it must be done during startup. Panel code uses `ExtApp.ActionHandler` / the handler passed to its constructor exactly like the modeless window. To add a second panel: new GUID, new `DockablePaneId`, new UserControl + provider, register in `OnStartup`, new toggle command.

## New window or control with the theme

```xml
<Window ... Background="{DynamicResource Theme.Background}" Foreground="{DynamicResource Theme.Foreground}">
    <Border Background="{DynamicResource Theme.Surface}" BorderBrush="{DynamicResource Theme.Border}" BorderThickness="1" />
</Window>
```
```csharp
public MyWindow() { InitializeComponent(); ThemeManager.Apply(this); }
```
Switch theme at runtime before opening a window: `ThemeManager.Mode = ThemeMode.Dark;` (`Auto` follows Revit 2024+ / Windows).

## Collecting elements, ids and parameters across versions

```csharp
var walls = new FilteredElementCollector(doc).OfClass(typeof(Wall)).WhereElementIsNotElementType().ToElements();
foreach (Element e in walls)
{
    long id = MultiMethod.GetIdValue(e.Id);                         // never IntegerValue / Value directly
    Parameter p = e.LookupParameter("Comments");
    if (MultiMethod.IsTextParameter(p)) { /* p.AsString() */ }
}
double mm = MultiMethod.FeetToMm(lengthInFeet);
```

## Selection

```csharp
var ids = uiDoc.Selection.GetElementIds();
Reference r = uiDoc.Selection.PickObject(Autodesk.Revit.UI.Selection.ObjectType.Element, "Pick an element");   // cancel => OperationCanceledException => Result.Cancelled
```

## Message boxes

`TaskDialog.Show("Title", "text")` for Revit-styled dialogs; WPF `MessageBox` only from your own windows. For errors prefer throwing - `CommandBase` logs it and shows the message with the log path.

## One DLL: extra files and third-party libraries

```csharp
// a file in <Prefix>.SharedProject\Embedded resource\Data\defaults.json (run Sync-SharedProject.ps1 after adding it)
string json = EmbeddedFiles.ReadText("Data/defaults.json");
string familyPath = EmbeddedFiles.Extract("Families/Tag.rfa");   // Revit API calls that need a path
```

- **NuGet package:** only add the `PackageReference` to every version csproj. `Directory.Build.targets` embeds its DLLs and `EmbeddedAssemblies` loads them - no code needed.
- **A DLL that is not a package:** reference it with `<Private>True</Private>` (in every version csproj) and it is embedded the same way.
- **Native (C++) DLL:** the build warns and copies it. Put it in `Embedded resource\`, `Extract` it and load it before first use.
- Never look for files next to `Assembly.Location`.

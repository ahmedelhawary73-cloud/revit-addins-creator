# Ribbon icons are SVG designs (never PNG files)

Every ribbon push button gets its icon from an **SVG file**: `<Prefix>.SharedProject\Resources\Icons\<name>.svg`. Revit's API only accepts an `ImageSource` (a bitmap) for `PushButtonData.LargeImage` / `.Image`, so the add-in draws the SVG into a bitmap **at startup** (`Core\SvgRenderer.cs`, `Core\SvgIcon.cs`, both generated) - there are no PNG/ICO button images in the project. To change an icon you edit the SVG.

## Using it

```csharp
// in app\ExtApp.cs - the generated helper
AddButton(panel, new PushButtonData("MyCommand", "My\nTool", AssemblyPath, typeof(MyCommand).FullName)
{
    ToolTip = "…"
}, "my-tool");                       // → Resources\Icons\my-tool.svg
```

1. Create `Resources\Icons\my-tool.svg` (design below).
2. Run `Sync-SharedProject.ps1` (the `.svg` becomes an embedded resource named `Icons.my-tool.svg`).
3. Build every year. `Test-AddinConventions.ps1` rule **R7** fails the build when a button does not go through `AddButton`, when its SVG file is missing, or when a PNG/JPG/BMP is added to `Resources`.

Stacked buttons / pulldown items: call `SvgIcon.Apply(data, "name")` on each `PushButtonData` before adding it.

## The same icon on every window

```csharp
// in the window constructor, after ThemeManager.Apply(this)
SvgIcon.Apply(this, "my-tool");      // the icon of the ribbon button that opens this window
```

Title bar and Alt+Tab then match the ribbon (rule **R9**). WPF scales the 32 px drawing down for the title bar, so keep the design readable at 16 px. A docked Revit pane and a `TaskDialog` cannot have an icon.

## How to design the SVG

- `viewBox="0 0 32 32"`, flat shapes, 2 px strokes, one or two colours. The icon is drawn at **32 px (large)** and **16 px (small)**: keep details ≥ 1.5 px.
- Colours that work on both the light and the dark ribbon: mid-saturated blues/greens/oranges, a light fill with a darker outline, or a solid coloured shape. Avoid pure white-on-transparent and pure black.
- Supported subset: `svg viewBox`, `g`, `path` (full SVG path syntax: M L H V C S Q T A Z, absolute and relative), `rect` (x y width height rx ry), `circle`, `ellipse`, `line`, `polyline`, `polygon`; attributes `fill`, `stroke`, `stroke-width`, `stroke-linecap`, `stroke-linejoin`, `fill-rule`, `opacity`, `fill-opacity`, `stroke-opacity`, `transform` (translate / scale / rotate), `style="a:b;c:d"`. Colours: `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb()`, named, `none`, `currentColor`.
- **Not supported:** `<text>` (convert text to paths), gradients, filters, masks, clip paths, `<use>`, embedded images. An unsupported element is skipped and written to the log as a warning.
- Check the design: show it in the UI preview (the ribbon mock-up), and after building render it from the DLL (see `test-revit-addin`) or open the `.svg` in a browser.

## The logo .ico is drawn from the same SVG

`PackageContents.xml` and the MSI's Add/Remove Programs entry need a real `.ico`. Do not draw it separately: after changing `Resources\Icons\main.svg` run

```powershell
.\.claude\skills\create-revit-addin\scripts\New-IconFromSvg.ps1 -Svg "OutPut\<Name>\<Prefix>.SharedProject\Resources\Icons\main.svg" -Ico "OutPut\<Name>\<Prefix>.SharedProject\Resources\<Name>-LOGO.ico"
```
(`main.svg` = the main button's icon; the script compiles the same `SvgRenderer` and writes 16-256 px). The scaffold does this once with a placeholder design - replace the placeholder (a coloured rounded square with a check mark) with the real artwork.

## Limits

Drawing happens on Revit's UI thread while the ribbon is built; it was verified by rendering the embedded SVG from the compiled DLL, **not** inside a running Revit. The icons are 1x (32/16 px): on high-DPI screens Revit scales them like any 32 px PNG. If a different size is needed, change `SvgIcon.LargeSize` / `SmallSize`.

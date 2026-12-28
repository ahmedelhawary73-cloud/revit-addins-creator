# UI preview before implementation

Rule (AGENTS.md): always suggest the UI before implementing. After the intake and before any code, propose the design yourself, show it as an image and get approval. This file is the how-to. Paths are relative to the repository root.

## 1. What to show

| Add-in UI | Preview |
|---|---|
| Modal / modeless window | The window at its real width (about 340-420 px) with every control |
| Dockable panel | The panel at docked width (about 300-360 px), as it would sit beside the Revit canvas |
| No UI | The ribbon: tab (the one the user chose, default Add-Ins; `-TabName` for the HTML mock-up), panel, button names, tooltips, which command each button runs |

Ribbon buttons have an **SVG icon design** (`add-revit-feature\reference\ribbon-icons.md`): draw it in the preview too (inline `<svg>`, 32 x 32 viewBox, shown at 32 and 16 px, and in the title bar of every window) so the user approves the icon with the rest.

For add-ins WITH a UI the ribbon shows one button that opens the whole UI (every feature is a button inside the window / panel, including "Open log"); show that in the preview.
| Several windows | One preview per window, in the order the user meets them |

Include: real labels and units (e.g. "paper mm"), default values, every button with its result text, validation messages, disabled states (a button greyed out until it makes sense), the theme (light, and dark when the add-in supports it), and a drawing/list that responds to the controls when the add-in is about geometry or data.

## 2a. Tools without inline widgets (Codex, OpenCode, ChatGPT chat, ...)

Run `.\.claude\skills\create-revit-addin\scripts\New-UiPreview.ps1 -Name "<Name>" -UiType <Window|Modeless|Dockable|None> -Open`. It creates a self-contained HTML file `OutPut\_previews\<Name>-ui-preview.html` (git-ignored; window frame, light/dark toggle, styled controls, status line, ribbon mock-up for "No UI") and opens it in the browser. Edit the "EDIT HERE" parts into the real mock-up (same rules as below), tell the user the path, and wait for approval. The file is kept between runs so edits are not lost (`-Force` starts over). Do not scaffold yet (the only file allowed in `OutPut\<Name>\` is `PROGRESS.md`). Record the approved design there: labels, controls, defaults, buttons, and the preview file path. Another agent cannot see an inline mock-up from your chat.

## 2. How to build it (with inline widgets, e.g. Claude Code's `visualize` tools)

1. Call the `visualize` tool `read_me` with the modules `mockup` and `interactive`, then `show_widget` with an HTML fragment.
2. Use the widget's own CSS variables (`--surface-2`, `--border`, `--text-primary` ...) so it follows light and dark mode; use plain form elements (`input`, `button`, `select`, radio, checkbox).
3. Make it interactive with a short script: sliders and text fields update a drawing or a readout; buttons change a status line the way the real add-in will ("Done: 3 views processed. One Ctrl+Z undoes it."); buttons that are disabled until a step happened start disabled.
4. If the add-in draws something (crop shapes, tags, graphs), redraw it in the mock-up with the **same rules** the add-in will use (units, offsets, proportions), so the preview is honest.
5. Keep prose outside the widget short: what the preview shows, what is illustrative, the decisions you made.

## 3. Ask for approval

One decision question at the end: "Approve this UI, or what should change?" Do not scaffold or write feature code before an explicit yes. A mock-up answers the questions the user has not thought of yet - expect changes and iterate.

## 4. If the user says "this is not what I want"

Do not try a single new guess. Ask what is wrong (symbol, layout, wording, behaviour), then show **4-6 labelled alternatives side by side** in one widget, each with a "Choose X" button (`sendPrompt('I choose ...')`) and a "None of these" button. Repeat until the user picks one, then update the full preview and ask for approval again.

## 5. After implementation: compare with the real window

```powershell
.\.claude\skills\test-revit-addin\scripts\Render-Xaml.ps1 `
    -Dll  "OutPut\<Name>\<Prefix>.2019\bin\Debug\net48\<Assembly>.dll" `
    -Xaml "OutPut\<Name>\<Prefix>.SharedProject\UI\MainWindow.xaml"
```

It renders the built XAML with the add-in's own theme to `%TEMP%\xaml-render\<name>-Light.png` and `-Dark.png` (height follows the content). Look at the images yourself - check labels, spacing, clipping, disabled states, dark theme - fix differences from the approved preview, then send the images with `SendUserFile`. Controls filled by code (status text, drawings, lists) are empty in this render; say so, or set them in a one-off copy of the script when they matter.

Limits to remember: it shows layout and theming, not behaviour; nothing here has run inside Revit.

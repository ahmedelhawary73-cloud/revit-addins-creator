<#
.SYNOPSIS
  Checks that an add-in follows the Creator's architecture rules. Exit code 1 when a rule is broken.

.DESCRIPTION
  1. Version projects (<Prefix>.<year>) contain no .cs / .xaml files.
  2. '#if / #elif R20xx' only in Revit\MultiMethod.cs.
  3. 'new Transaction(' / 'new TransactionGroup(' only in Core\RevitTx.cs  (=> every command is ONE Ctrl+Z).
  4. Every IExternalCommand derives from CommandBase (=> logging + error handling); only CommandBase implements the interface.
  5. No empty catch blocks in commands/UI code that hide errors from the log: 'catch { }' / 'catch (Exception) { }'
     are only allowed in Core\Logger.cs, app\ExtApp.cs, UI\Themes\ThemeManager.cs and Revit\MultiMethod.cs.
  6. An add-in with a UI (AddinUiType Window / Modeless / Dockable in Directory.Build.props) has exactly ONE command
     (a CommandBase class) that opens the whole UI - every feature is a button inside that UI, so testing it in
     Add-In Manager means running a single command.
  7. Ribbon buttons get their icons from SVG designs (Resources\Icons\<name>.svg, drawn by SvgIcon): every
     'new PushButtonData(' in app\ExtApp.cs goes through AddButton(panel, data, "<name>") and the SVG exists; no PNG/JPG/BMP
     files in Resources (only the .ico logo of the bundle / installer, which is itself drawn from main.svg).
  8. Ribbon tabs and panels are created only through app\RibbonBuilder.cs, which reuses existing ones (add-ins made before
     RibbonBuilder existed may still do it in app\ExtApp.cs).

.PARAMETER SolutionRoot  Add-in solution folder.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SolutionRoot)

$ErrorActionPreference = 'Stop'
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
$shDir = Get-ChildItem $SolutionRoot -Directory -Filter '*.SharedProject' | Select-Object -First 1
if (-not $shDir) { Write-Host 'No *.SharedProject folder found.' -ForegroundColor Red; exit 1 }
$shBase = $shDir.FullName.TrimEnd('\') + '\'

$violations = New-Object System.Collections.Generic.List[string]
function Add-V([string]$rule, [string]$file, [int]$line, [string]$text) {
    $violations.Add(("{0}  {1}:{2}  {3}" -f $rule, $file, $line, $text.Trim()))
}

# 1. version projects
Get-ChildItem $SolutionRoot -Directory | Where-Object { $_.Name -match '\.Revit\.20\d\d$' } | ForEach-Object {
    Get-ChildItem $_.FullName -Recurse -File -Include *.cs,*.xaml | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | ForEach-Object {
        Add-V 'R1-no-code-in-version-projects' $_.FullName.Substring($SolutionRoot.Length+1) 0 'move this file to the shared project'
    }
}

# 2-5 shared code
$files = Get-ChildItem $shDir.FullName -Recurse -File -Filter *.cs | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' }
$okCatch = @('Core\Logger.cs','app\ExtApp.cs','UI\Themes\ThemeManager.cs','Revit\MultiMethod.cs')
$commands = New-Object System.Collections.Generic.List[string]
foreach ($f in $files) {
    $rel = $f.FullName.Substring($shBase.Length)
    $lines = [IO.File]::ReadAllLines($f.FullName)
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $t = $lines[$i].Trim()
        if ($t.StartsWith('//') -or $t.StartsWith('*') -or $t.StartsWith('///')) { continue }
        if ($t -match '^#(if|elif)\b.*\bR20\d\d' -and $rel -ne 'Revit\MultiMethod.cs') { Add-V 'R2-version-symbols-only-in-MultiMethod' $rel ($i+1) $t }
        if ($t -match '\bnew\s+(Transaction|TransactionGroup)\s*\(' -and $rel -ne 'Core\RevitTx.cs') { Add-V 'R3-use-RevitTx-not-raw-transactions' $rel ($i+1) $t }
        if ($t -match '\bclass\s+\w+\s*:[^{]*\bIExternalCommand\b' -and $rel -ne 'app\CommandBase.cs') { Add-V 'R4-derive-from-CommandBase' $rel ($i+1) $t }
        if ($t -match 'catch\s*(\(\s*[\w.]*Exception(\s+\w+)?\s*\))?\s*\{\s*\}' -and ($okCatch -notcontains $rel)) { Add-V 'R5-no-silent-catch-log-the-error' $rel ($i+1) $t }
        $m = [regex]::Match($t, '\bclass\s+(\w+)\s*:\s*CommandBase\b')
        if ($m.Success) { $commands.Add($m.Groups[1].Value) }
    }
}

# 8. ribbon tab / panel creation in one safe place
$ribbonHome = if (Test-Path (Join-Path $shDir.FullName 'app\RibbonBuilder.cs')) { 'app\RibbonBuilder.cs' } else { 'app\ExtApp.cs' }
foreach ($f in $files) {
    $rel = $f.FullName.Substring($shBase.Length)
    if ($rel -eq $ribbonHome) { continue }
    $lines = [IO.File]::ReadAllLines($f.FullName)
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $t = $lines[$i].Trim()
        if ($t.StartsWith('//') -or $t.StartsWith('*')) { continue }
        if ($t -match '\.(CreateRibbonTab|CreateRibbonPanel)\s*\(') { Add-V 'R8-ribbon-through-RibbonBuilder' $rel ($i+1) $t }
    }
}

# 6. one command for the whole UI
$props = [IO.File]::ReadAllText((Join-Path $SolutionRoot 'Directory.Build.props'))
$uiType = [regex]::Match($props, '<AddinUiType>(.*?)</AddinUiType>').Groups[1].Value
if ($uiType -in 'Window', 'Modeless', 'Dockable' -and $commands.Count -gt 1) {
    Add-V 'R6-one-command-opens-the-whole-UI' 'app' 0 ("$uiType add-in has $($commands.Count) commands ($($commands -join ', ')); keep ONE command that opens the UI and move the other features into it as buttons")
}

# 7. ribbon buttons use SVG icon designs, not image files
$extApp = Join-Path $shDir.FullName 'app\ExtApp.cs'
if (Test-Path $extApp) {
    $ext = [IO.File]::ReadAllText($extApp)
    $btnCount = [regex]::Matches($ext, '\bnew\s+PushButtonData\s*\(').Count
    $addCount = [regex]::Matches($ext, '\bAddButton\s*\(\s*panel\s*,').Count
    if ($btnCount -ne $addCount) {
        Add-V 'R7-ribbon-icons-are-svg' 'app\ExtApp.cs' 0 "$btnCount PushButtonData but $addCount AddButton(panel, data, ""icon"") calls - every button must get its icon through AddButton (SvgIcon.Apply)"
    }
    foreach ($m in [regex]::Matches($ext, 'AddButton\s*\(\s*panel\s*,[\s\S]*?\}\s*,\s*"([^"]+)"\s*\)')) {
        $svg = Join-Path $shDir.FullName ("Resources\Icons\" + $m.Groups[1].Value + '.svg')
        if (-not (Test-Path $svg)) { Add-V 'R7-ribbon-icons-are-svg' 'app\ExtApp.cs' 0 "icon '$($m.Groups[1].Value)' has no file Resources\Icons\$($m.Groups[1].Value).svg" }
    }
    if ($ext -match '\b(BitmapImage|BitmapFrame|LargeImage\s*=|\.Image\s*=)') { Add-V 'R7-ribbon-icons-are-svg' 'app\ExtApp.cs' 0 'set ribbon icons only through SvgIcon.Apply (SVG), not with bitmaps' }
}
$resDir = Join-Path $shDir.FullName 'Resources'
if (Test-Path $resDir) {
    Get-ChildItem $resDir -Recurse -File -Include *.png, *.jpg, *.jpeg, *.bmp, *.gif | ForEach-Object {
        Add-V 'R7-ribbon-icons-are-svg' $_.FullName.Substring($shBase.Length) 0 'bitmap image in Resources - draw icons as SVG (Resources\Icons\*.svg); keep only the .ico logo'
    }
}

# 9. every window carries the ribbon button's icon (add-ins generated with SvgIcon.Apply(Window, ...))
$svgIcon = Join-Path $shDir.FullName 'Core\SvgIcon.cs'
if ((Test-Path $svgIcon) -and [IO.File]::ReadAllText($svgIcon).Contains('System.Windows.Window window')) {
    Get-ChildItem $shDir.FullName -Recurse -File -Filter *.cs | ForEach-Object {
        $code = [IO.File]::ReadAllText($_.FullName)
        $xamlPath = $_.FullName -replace '\.cs$', ''
        $isWindow = $code -match '\bclass\s+\w+\s*:\s*(System\.Windows\.)?Window\b' -or
            ($_.Name -like '*.xaml.cs' -and (Test-Path $xamlPath) -and [IO.File]::ReadAllText($xamlPath) -match '^\s*(<!--[\s\S]*?-->\s*)*<Window[\s>]')
        if ($isWindow -and $code -notmatch 'SvgIcon\.Apply\s*\(\s*this\s*,') {
            Add-V 'R9-window-icon' $_.FullName.Substring($shBase.Length) 0 'call SvgIcon.Apply(this, "<icon of the ribbon button that opens it>") in the constructor'
        }
    }
}

# 10. one DLL: nothing is shipped as a file next to it (add-ins generated with Core\EmbeddedAssemblies.cs)
if (Test-Path (Join-Path $shDir.FullName 'Core\EmbeddedAssemblies.cs')) {
    Get-ChildItem $SolutionRoot -Recurse -File -Include *.csproj, *.projitems | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\|INSTALLER' } | ForEach-Object {
        if ([IO.File]::ReadAllText($_.FullName) -match 'CopyToOutputDirectory') {
            Add-V 'R10-one-dll' $_.Name 0 'do not copy files next to the DLL - put them in "Embedded resource" and read them with EmbeddedFiles'
        }
    }
}

if ($violations.Count -gt 0) {
    Write-Host "Convention check FAILED ($($violations.Count)):" -ForegroundColor Red
    $violations | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    exit 1
}
Write-Host "Convention check passed ($(@($files).Count) shared .cs files)." -ForegroundColor Green
exit 0

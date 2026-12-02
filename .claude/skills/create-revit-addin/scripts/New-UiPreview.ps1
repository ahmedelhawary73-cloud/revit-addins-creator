<#
.SYNOPSIS
  Creates a self-contained HTML file for the UI preview that must be approved BEFORE an add-in is implemented.
  Use it with AI tools that cannot show inline mock-ups (Codex, OpenCode, ChatGPT, ...).

.DESCRIPTION
  Copies templates\ui-preview.html.tmpl to  <Creator>\OutPut\_previews\<Name>-ui-preview.html  (OutPut is git-ignored).
  The agent then edits the "EDIT HERE" parts into a faithful mock-up of the window / panel / ribbon (real labels, units,
  defaults, buttons, status messages; light and dark theme) and the user opens the file in a browser to approve it.
  Nothing is scaffolded and no add-in folder is created.

.PARAMETER Name     Add-in name (used in the title and the file name).
.PARAMETER UiType   Window | Modeless | Dockable | None (None shows a ribbon mock-up).
.PARAMETER Vendor   Optional ribbon tab text for the "None" mock-up (default: your vendor name placeholder).
.PARAMETER OutDir   Output folder (default <Creator>\OutPut\_previews).
.PARAMETER Open     Open the file in the default browser.
.PARAMETER Force    Overwrite an existing preview file (by default an existing file is kept so edits are not lost).

.EXAMPLE
  .\New-UiPreview.ps1 -Name "Sheet Tools" -UiType Dockable -Open
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Name,
    [ValidateSet('Window', 'Modeless', 'Dockable', 'None')][string]$UiType = 'Window',
    [string]$Vendor = 'Your Company',
    [string]$OutDir,
    [switch]$Open,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$skillRoot   = Split-Path $PSScriptRoot -Parent
$creatorRoot = (Resolve-Path (Join-Path $skillRoot '..\..\..')).Path
if (-not $OutDir) { $OutDir = Join-Path $creatorRoot 'OutPut\_previews' }

$Name = $Name.Trim()
if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.\-]*$') { throw "Name '$Name' may only contain letters, digits, space, '_', '-' and '.'" }
if ($Vendor -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.\-]*$') { throw "Vendor '$Vendor' may only contain letters, digits, space, '_', '-' and '.'" }

$width = switch ($UiType) { 'Dockable' { 340 } 'None' { 640 } default { 420 } }
$target = Join-Path $OutDir "$Name-ui-preview.html"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if ((Test-Path $target) -and -not $Force) {
    Write-Host "Preview already exists (kept, so your edits are not lost): $target  (use -Force to start over)"
} else {
    $html = [IO.File]::ReadAllText((Join-Path $skillRoot 'templates\ui-preview.html.tmpl'))
    $html = $html.Replace('__PRODUCT__', $Name).Replace('__UITYPE__', $UiType).Replace('__WIDTH__', "$width").Replace('__VENDOR_TAB__', $Vendor)
    [IO.File]::WriteAllText($target, $html, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Created UI preview template: $target"
}
Write-Host 'Edit the "EDIT HERE" parts into the real mock-up, then show it to the user and wait for approval.'
if ($Open) { Start-Process $target }

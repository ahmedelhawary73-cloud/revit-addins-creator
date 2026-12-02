<#
.SYNOPSIS
  Copies the Revit API / UI DLLs of your installed Revit versions into "Revit Api References\<NN>\".

.DESCRIPTION
  The Creator references Revit only through the "Revit Api References" folder (never through NuGet or the
  install folders directly), and that folder is NOT part of the git repository (Autodesk files).
  Run this once on every new machine. For each installed Revit year it copies, when present:
  RevitAPI.dll, RevitAPIUI.dll, AdWindows.dll, UIFramework.dll   (AdWindows/UIFramework are optional).

.PARAMETER RevitRoot    Folder that contains the "Revit 20xx" install folders (default %ProgramFiles%\Autodesk).
.PARAMETER Years        Years to look for (default 2019..2027).
.PARAMETER Destination  Target folder (default <Creator>\Revit Api References).

.EXAMPLE
  .\Get-RevitReferences.ps1
  .\Get-RevitReferences.ps1 -RevitRoot "D:\Autodesk" -Years 2024,2025
#>
[CmdletBinding()]
param(
    [string]$RevitRoot = (Join-Path $env:ProgramFiles 'Autodesk'),
    [int[]]$Years = (2019..2027),
    [string]$Destination
)

$ErrorActionPreference = 'Stop'
$skillRoot   = Split-Path $PSScriptRoot -Parent
$creatorRoot = (Resolve-Path (Join-Path $skillRoot '..\..\..')).Path
if (-not $Destination) { $Destination = Join-Path $creatorRoot 'Revit Api References' }

$names = 'RevitAPI.dll','RevitAPIUI.dll','AdWindows.dll','UIFramework.dll'
$found = @()
foreach ($y in $Years) {
    $src = Join-Path $RevitRoot "Revit $y"
    if (-not (Test-Path (Join-Path $src 'RevitAPI.dll'))) { Write-Host "  Revit $y : not installed ($src)"; continue }
    $dst = Join-Path $Destination ('{0:00}' -f ($y - 2000))
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    $copied = @()
    foreach ($n in $names) {
        $p = Join-Path $src $n
        if (Test-Path $p) { Copy-Item $p $dst -Force; $copied += $n }
    }
    Write-Host "  Revit $y : $($copied -join ', ')" -ForegroundColor Green
    $found += $y
}
if ($found.Count -eq 0) {
    Write-Host "No Revit installation found under '$RevitRoot'. Copy RevitAPI.dll and RevitAPIUI.dll into '$Destination\<NN>\' by hand (NN = 19 .. 27)." -ForegroundColor Yellow
    exit 1
}
Write-Host "References ready for: $($found -join ', ')  ->  $Destination"

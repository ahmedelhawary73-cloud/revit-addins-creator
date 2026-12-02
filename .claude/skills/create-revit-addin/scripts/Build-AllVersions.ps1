<#
.SYNOPSIS
  Builds the add-in for every Revit year and prints a PASS/FAIL table.

.PARAMETER SolutionRoot  Add-in solution folder (contains Directory.Build.props).
.PARAMETER Configuration Debug, Release or Both (default Both).
.PARAMETER Years         Subset of years to build (default: every year found in the solution).
.PARAMETER Deploy        Let Debug builds copy into %APPDATA%\Autodesk\ApplicationPlugins\<Product>.bundle
                         (default: OFF for verification builds - nothing touches the user's Revit install).
.PARAMETER CheckSymbols  Also print the DefineConstants of each project.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [ValidateSet('Debug','Release','Both')][string]$Configuration = 'Both',
    [string[]]$Years,
    [switch]$Deploy,
    [switch]$CheckSymbols,
    [switch]$SkipConventions
)

$ErrorActionPreference = 'Stop'
if ($Years) { $Years = @($Years | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ }) }   # accepts 2024,2025 / "2024,2025" / 2024 2025
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
if (-not $Years) { $Years = @(Get-ChildItem $SolutionRoot -Recurse -Filter "*.Revit.20??.csproj" | ForEach-Object { [int]$_.BaseName.Substring($_.BaseName.Length - 4) } | Sort-Object) }
$props = [IO.File]::ReadAllText((Join-Path $SolutionRoot 'Directory.Build.props'))
$asm = [regex]::Match($props, '<AssemblyName>(.+?)</AssemblyName>').Groups[1].Value
if (-not $asm) { throw 'AssemblyName not found in Directory.Build.props' }

$configs = @(if ($Configuration -eq 'Both') { 'Debug','Release' } else { $Configuration })
$copy = if ($Deploy) { 'true' } else { 'false' }
$results = @()

if (-not $SkipConventions) {
    & (Join-Path $PSScriptRoot 'Test-AddinConventions.ps1') -SolutionRoot $SolutionRoot
    if ($LASTEXITCODE -ne 0) { Write-Host 'Fix the convention violations first (or pass -SkipConventions).' -ForegroundColor Red; exit 1 }
}

foreach ($cfg in $configs) {
    foreach ($y in $Years) {
        $csproj = Get-ChildItem $SolutionRoot -Recurse -Filter "*.$y.csproj" | Select-Object -First 1
        if (-not $csproj) { $results += [pscustomobject]@{ Year=$y; Config=$cfg; Result='FAIL'; Detail='csproj not found' }; continue }

        Write-Host "=== $cfg $y ===" -ForegroundColor Cyan
        & dotnet build $csproj.FullName -c $cfg -nologo -v:q "-p:CopyToBundle=$copy" | Out-Host
        $code = $LASTEXITCODE

        $dll = Get-ChildItem (Join-Path $csproj.DirectoryName "bin\$cfg") -Recurse -Filter "$asm.dll" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($code -eq 0 -and $dll) {
            $results += [pscustomobject]@{ Year=$y; Config=$cfg; Result='PASS'; Detail=($dll.FullName.Substring($SolutionRoot.Length+1)) }
        } else {
            $results += [pscustomobject]@{ Year=$y; Config=$cfg; Result='FAIL'; Detail="exit=$code dll=$([bool]$dll)" }
        }

        if ($CheckSymbols -and $cfg -eq $configs[0]) {
            $sym = & dotnet msbuild $csproj.FullName -getProperty:DefineConstants "-p:Configuration=$cfg" -nologo
            Write-Host "    DefineConstants: $sym"
        }
    }
}

Write-Host ''
$results | Format-Table -AutoSize | Out-String | Write-Host
$failed = @($results | Where-Object Result -eq 'FAIL')
if ($failed.Count -gt 0) { Write-Host "$($failed.Count) build(s) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "All $($results.Count) builds PASSED" -ForegroundColor Green

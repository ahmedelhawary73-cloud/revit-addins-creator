<#
.SYNOPSIS
  Builds a Debug DLL of the add-in that Revit's Add-In Manager can load and RELOAD while Revit keeps running.

.DESCRIPTION
  Every run produces a DLL with a UNIQUE assembly name  <Assembly>_dev<yyyyMMddHHmmss>.dll  in
      <SolutionRoot>\AddInManager\<year>\
  Why a unique name: Add-In Manager loads a copy of the DLL into the running Revit process. A second copy with the
  same assembly name makes WPF resolve XAML/theme resources (pack://...;component/...) from the FIRST copy, so
  changed windows would still show the old layout (or crash on missing controls). A new name per build avoids that.
  The namespace, class names, command names and settings are unchanged - only the assembly file name differs.

  Nothing is copied into Revit / %APPDATA%\Autodesk (no deployment). The normal Debug/Release outputs, the
  installer and the .addin are not touched.

.PARAMETER SolutionRoot  Add-in solution folder (contains Directory.Build.props).
.PARAMETER Years         Revit years to build, e.g. 2024 or "2023,2024". Default: the Revit versions installed on this
                         machine that the add-in supports; if none are installed, every year of the add-in.
.PARAMETER Keep          How many builds to keep per year (older dev DLLs are deleted, locked ones are skipped). Default 3.
.PARAMETER Open          Open the output folder in Explorer afterwards.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [string[]]$Years,
    [int]$Keep = 3,
    [switch]$Open
)

$ErrorActionPreference = 'Stop'
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
if ($Years) { $Years = @($Years | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ }) }

$props = [IO.File]::ReadAllText((Join-Path $SolutionRoot 'Directory.Build.props'))
$asmBase = [regex]::Match($props, '<AssemblyName>(.+?)</AssemblyName>').Groups[1].Value
if (-not $asmBase) { throw 'AssemblyName not found in Directory.Build.props' }

$available = @(Get-ChildItem $SolutionRoot -Recurse -Filter '*.Revit.20??.csproj' | ForEach-Object { [int]$_.BaseName.Substring($_.BaseName.Length - 4) } | Sort-Object)
if ($available.Count -eq 0) { throw "No version projects found in $SolutionRoot" }

if (-not $Years) {
    $installed = @($available | Where-Object { Test-Path (Join-Path $env:ProgramFiles "Autodesk\Revit $_\Revit.exe") })
    $Years = if ($installed.Count -gt 0) { $installed } else { $available }
    Write-Host "Years: $($Years -join ', ')  ($(if ($installed.Count -gt 0) { 'Revit versions installed on this machine' } else { 'no Revit found - all years of the add-in' }))"
}
$bad = @($Years | Where-Object { $available -notcontains $_ })
if ($bad) { throw "The add-in has no project for: $($bad -join ', '). Available: $($available -join ', ')" }

$stamp = Get-Date -Format 'yyyyMMddHHmmss'
$name  = "${asmBase}_dev$stamp"
$results = @()

foreach ($y in $Years) {
    $csproj = Get-ChildItem $SolutionRoot -Recurse -Filter "*.Revit.$y.csproj" | Select-Object -First 1
    $outDir = Join-Path $SolutionRoot "AddInManager\$y"
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    # keep only the newest builds
    $old = @(Get-ChildItem $outDir -Filter "${asmBase}_dev*.dll" | Sort-Object Name -Descending | Select-Object -Skip ([Math]::Max(0, $Keep - 1)))
    foreach ($f in $old) {
        foreach ($ext in '.dll', '.pdb', '.deps.json') {
            $p = Join-Path $outDir ($f.BaseName + $ext)
            try { if (Test-Path $p) { Remove-Item $p -Force -ErrorAction Stop } } catch { Write-Verbose "kept (in use): $p" }
        }
    }

    # Build into a staging folder, then copy out: MSBuild's incremental clean deletes the files of the previous
    # build from the output folder, which would remove the older DLLs this script wants to keep.
    $stage = Join-Path $SolutionRoot "AddInManager\_staging\$y"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null

    Write-Host "=== Revit $y -> $name ===" -ForegroundColor Cyan
    & dotnet build $csproj.FullName -c Debug -nologo -v:q "-p:CopyToBundle=false" "-p:AssemblyName=$name" "-p:OutputPath=$stage" "-p:AppendTargetFrameworkToOutputPath=false" | Out-Host
    $code = $LASTEXITCODE

    if ($code -eq 0 -and (Test-Path (Join-Path $stage "$name.dll"))) {
        foreach ($f in Get-ChildItem $stage -File) {
            try { Copy-Item $f.FullName (Join-Path $outDir $f.Name) -Force -ErrorAction Stop }
            catch { Write-Warning "Could not copy $($f.Name) (in use by Revit?): $($_.Exception.Message)" }
        }
    }

    $dll = Join-Path $outDir "$name.dll"
    if ($code -eq 0 -and (Test-Path $dll)) {
        $results += [pscustomobject]@{ Year = $y; Result = 'PASS'; Dll = $dll }
    } else {
        $results += [pscustomobject]@{ Year = $y; Result = 'FAIL'; Dll = "exit=$code" }
    }
}

Write-Host ''
$results | Format-Table -AutoSize | Out-String | Write-Host
$failed = @($results | Where-Object Result -eq 'FAIL')
if ($failed.Count -gt 0) { Write-Host "$($failed.Count) build(s) FAILED" -ForegroundColor Red; exit 1 }

Write-Host 'Load in Revit (Add-Ins tab > Add-In Manager > Load), then pick a command and Run:' -ForegroundColor Green
$results | ForEach-Object { Write-Host "  Revit $($_.Year): $($_.Dll)" }
Write-Host 'After code changes run this script again and load the NEW file (the old one stays loaded until Revit restarts).'
if ($Open) { Start-Process explorer.exe (Join-Path $SolutionRoot 'AddInManager') }
exit 0

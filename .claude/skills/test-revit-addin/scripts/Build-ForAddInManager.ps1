<#
.SYNOPSIS
  Builds a Debug DLL of the add-in that Revit's Add-In Manager can load and RELOAD while Revit keeps running.

.DESCRIPTION
  Every run REPLACES THE SAME FILE, so Add-In Manager keeps pointing at one path:
      <SolutionRoot>\AddInManager\<year>\<Assembly>.dll
  Only the assembly name INSIDE the file is new on every build (<Assembly>_dev<yyyyMMddHHmmss>): Add-In Manager loads a
  copy of the DLL into the running Revit, and a second copy with the same assembly name would make WPF resolve XAML/theme
  resources from the FIRST copy (changed windows would keep the old layout). Namespace, class names, command names and
  settings are unchanged. The PDB is embedded in the DLL. If Revit holds the file, it is renamed aside and replaced.

  Nothing is copied into Revit / %APPDATA%\Autodesk (no deployment). The normal Debug/Release outputs, the
  installer and the .addin are not touched.

.PARAMETER SolutionRoot  Add-in solution folder (contains Directory.Build.props).
.PARAMETER Years         Revit years to build, e.g. 2024 or "2023,2024". Default: the Revit versions installed on this
                         machine that the add-in supports; if none are installed, every year of the add-in.
.PARAMETER Open          Open the output folder in Explorer afterwards.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [string[]]$Years,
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
$name  = "${asmBase}_dev$stamp"   # assembly name inside the DLL: new on every build. The file name never changes.
$results = @()

# Replace a file at a fixed path. Windows refuses to overwrite a DLL a process has loaded, but lets it be renamed.
function Publish-File([string]$source, [string]$target) {
    try { Copy-Item -LiteralPath $source -Destination $target -Force -ErrorAction Stop; return $true }
    catch { Write-Verbose "in use, renaming aside: $target" }
    try {
        Move-Item -LiteralPath $target -Destination "$target.old_$stamp" -Force -ErrorAction Stop
        Copy-Item -LiteralPath $source -Destination $target -Force -ErrorAction Stop
        return $true
    } catch {
        Write-Warning "Could not replace $target : $($_.Exception.Message)"
        return $false
    }
}

foreach ($y in $Years) {
    $csproj = Get-ChildItem $SolutionRoot -Recurse -Filter "*.Revit.$y.csproj" | Select-Object -First 1
    $outDir = Join-Path $SolutionRoot "AddInManager\$y"
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    # leftovers: files renamed aside by earlier runs, and the timestamped DLLs of the previous naming
    Get-ChildItem $outDir -File | Where-Object { $_.Name -like '*.old_*' -or $_.Name -like "${asmBase}_dev*" } | ForEach-Object {
        try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } catch { Write-Verbose "kept (in use): $($_.FullName)" }
    }

    # Build into a staging folder, then copy out under the fixed names.
    $stage = Join-Path $SolutionRoot "AddInManager\_staging\$y"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null

    Write-Host "=== Revit $y -> $asmBase.dll  (build $stamp) ===" -ForegroundColor Cyan
    & dotnet build $csproj.FullName -c Debug -nologo -v:q "-p:CopyToBundle=false" "-p:AssemblyName=$name" "-p:DebugType=embedded" "-p:OutputPath=$stage" "-p:AppendTargetFrameworkToOutputPath=false" | Out-Host
    $code = $LASTEXITCODE

    $dll = Join-Path $outDir "$asmBase.dll"
    $published = $false
    if ($code -eq 0 -and (Test-Path (Join-Path $stage "$name.dll"))) {
        $published = $true
        foreach ($f in Get-ChildItem $stage -File) {
            $ok = Publish-File $f.FullName (Join-Path $outDir $f.Name.Replace($name, $asmBase))
            if (-not $ok -and $f.Name -eq "$name.dll") { $published = $false }
        }
    }

    if ($published) {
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
Write-Host 'The path is the same on every build: load it once. After code changes run this script again, then Run the command again.'
if ($Open) { Start-Process explorer.exe (Join-Path $SolutionRoot 'AddInManager') }
exit 0

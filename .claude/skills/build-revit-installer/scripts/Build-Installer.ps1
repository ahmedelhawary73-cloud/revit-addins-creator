<#
.SYNOPSIS
  Builds the add-in for every Revit year in Release, regenerates the two WiX installer projects and builds BOTH MSIs
  with `dotnet build` (WiX v5 SDK from NuGet - no Visual Studio needed), then puts the finished files into "Final Installers".

.DESCRIPTION
  Requires only the .NET SDK and NuGet access (the first run downloads the WixToolset.Sdk package, a few MB).

  Result:  <SolutionRoot>\<Product> INSTALLER\Final Installers\
      <Product> <Version> - All Users (admin).msi          per-machine, needs administrator rights (UAC prompt),
                                                           installs into %ProgramData%\Autodesk\ApplicationPlugins
      <Product> <Version> - Current User (no admin).msi    per-user, NO administrator rights needed,
                                                           installs into %APPDATA%\Autodesk\ApplicationPlugins
  Install only ONE of them per PC (uninstall one before switching).
  Build intermediates stay in <Product> INSTALLER\<CurrentUser|AllUsers>\bin and \obj.

  After building, each MSI is opened (read-only) with the Windows Installer API and checked: scope (ALLUSERS), version,
  UpgradeCode, bundle folder and file count. Nothing is installed.

.PARAMETER SolutionRoot  Add-in solution folder.
.PARAMETER Years         Years to package (default: every year found in the solution).
.PARAMETER SkipBuild     Reuse existing Release outputs.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [string[]]$Years,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
if ($Years) { $Years = @($Years | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ }) }   # accepts 2024,2025 / "2024,2025" / 2024 2025
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
if (-not $Years) { $Years = @(Get-ChildItem $SolutionRoot -Recurse -Filter "*.Revit.20??.csproj" | ForEach-Object { [int]$_.BaseName.Substring($_.BaseName.Length - 4) } | Sort-Object) }
$skills = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$buildAll = Join-Path $skills 'create-revit-addin\scripts\Build-AllVersions.ps1'
$newInst  = Join-Path $PSScriptRoot 'New-RevitInstaller.ps1'

$props = [IO.File]::ReadAllText((Join-Path $SolutionRoot 'Directory.Build.props'))
$product = [System.Net.WebUtility]::HtmlDecode([regex]::Match($props, '<Product>(.+?)</Product>').Groups[1].Value)
$version = [regex]::Match($props, '<Version>(.+?)</Version>').Groups[1].Value
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'dotnet (the .NET SDK) was not found on PATH.' }

# 1. Release outputs
if (-not $SkipBuild) {
    & $buildAll -SolutionRoot $SolutionRoot -Configuration Release -Years $Years
    if ($LASTEXITCODE -ne 0) { throw 'Release build failed - installers not built.' }
}

# 2. regenerate both WiX projects (picks up dependency DLLs present in the Release output)
& $newInst -SolutionRoot $SolutionRoot -Years $Years

# 3. build both MSIs
$instDirName = "$product INSTALLER"
$instDir = Join-Path $SolutionRoot $instDirName
$final = Join-Path $instDir 'Final Installers'
New-Item -ItemType Directory -Force -Path $final | Out-Null

$targets = @(
    @{ Id = 'CurrentUser'; Label = 'Current User'; Final = "$product $version - Current User (no admin).msi"; AllUsers = $false },
    @{ Id = 'AllUsers';    Label = 'All Users';    Final = "$product $version - All Users (admin).msi";       AllUsers = $true  }
)

# leftovers of the earlier Visual Studio based method (build intermediates only - the finished MSIs are in Final Installers)
foreach ($stale in 'Release', 'Debug', 'build-CurrentUser.log', 'build-AllUsers.log', 'build.log') {
    $p = Join-Path $instDir $stale
    if (Test-Path $p) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue }
}

# read-only look into an MSI: property values + row counts
function Open-Msi([string]$path) {
    $wi = New-Object -ComObject WindowsInstaller.Installer
    $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @($path, [int]0))   # 0 = read only
}
function Invoke-Com($obj, [string]$method, $args2) { $obj.GetType().InvokeMember($method, 'InvokeMethod', $null, $obj, $args2) }
function Get-MsiValue($db, [string]$sql) {
    $view = Invoke-Com $db 'OpenView' @($sql)
    [void](Invoke-Com $view 'Execute' $null)
    $rec = Invoke-Com $view 'Fetch' $null
    $val = $null
    if ($null -ne $rec) { $val = $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, @(1)) }
    [void](Invoke-Com $view 'Close' $null)
    $val
}
function Get-MsiCount($db, [string]$table) {
    $view = Invoke-Com $db 'OpenView' @("SELECT * FROM ``$table``")
    [void](Invoke-Com $view 'Execute' $null)
    $n = 0
    while ($null -ne (Invoke-Com $view 'Fetch' $null)) { $n++ }
    [void](Invoke-Com $view 'Close' $null)
    $n
}
function Get-MsiProperty($db, [string]$name) { Get-MsiValue $db "SELECT ``Value`` FROM ``Property`` WHERE ``Property``='$name'" }

$results = @()
foreach ($t in $targets) {
    $projDir  = Join-Path $instDir $t.Id
    $wixproj  = Join-Path $projDir "$product - $($t.Label).wixproj"
    $logFile  = Join-Path $projDir 'build.log'
    Write-Host "Building '$product - $($t.Label)' with WiX (dotnet build) ..." -ForegroundColor Cyan
    # clean first so a removed file can never linger in the package
    foreach ($d in 'bin','obj') { $p = Join-Path $projDir $d; if (Test-Path $p) { Remove-Item $p -Recurse -Force } }
    & dotnet build $wixproj -c Release -nologo -v:m 2>&1 | Tee-Object -FilePath $logFile | ForEach-Object { if ($_ -match 'error|warning') { Write-Host $_ } }
    $code = $LASTEXITCODE
    $built = Get-ChildItem (Join-Path $projDir 'bin') -Recurse -Filter '*.msi' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($code -eq 0 -and $built) {
        $dest = Join-Path $final $t.Final
        Copy-Item $built.FullName $dest -Force

        # verify the finished file
        $checks = @()
        try {
            $db = Open-Msi $dest
            $allUsersProp = Get-MsiProperty $db 'ALLUSERS'
            $msiVersion   = Get-MsiProperty $db 'ProductVersion'
            $upgrade      = Get-MsiProperty $db 'UpgradeCode'
            $files        = Get-MsiCount $db 'File'
            $expectAll    = if ($t.AllUsers) { '1' } else { $null }
            if ("$allUsersProp" -ne "$expectAll") { $checks += "ALLUSERS is '$allUsersProp', expected '$expectAll'" }
            if ($msiVersion -ne $version)         { $checks += "ProductVersion is '$msiVersion', expected '$version'" }
            $expectedFiles = (Select-String -Path (Join-Path $projDir 'Package.wxs') -Pattern '<File ' -AllMatches | Measure-Object).Count
            if ($files -ne $expectedFiles)        { $checks += "File table has $files rows, expected $expectedFiles" }
            $rootDirOk = (Select-String -Path (Join-Path $projDir 'Package.wxs') -Pattern ($(if ($t.AllUsers) { 'CommonAppDataFolder' } else { 'AppDataFolder' })) -Quiet)
            if (-not $rootDirOk) { $checks += 'install root folder not as expected' }
            Write-Host ("  checked: ALLUSERS={0}  Version={1}  UpgradeCode={2}  Files={3}" -f $(if ($allUsersProp) { $allUsersProp } else { '(not set = per-user)' }), $msiVersion, $upgrade, $files)
        } catch { $checks += "could not read the MSI: $($_.Exception.Message)" }

        $status = if ($checks.Count -eq 0) { 'PASS' } else { 'CHECK' }
        $results += [pscustomobject]@{ Installer = $t.Label; Result = $status; File = $dest; KB = [math]::Round((Get-Item $dest).Length / 1KB); Note = ($checks -join '; ') }
    } else {
        if (Test-Path $logFile) { Get-Content $logFile -Tail 25 }
        $results += [pscustomobject]@{ Installer = $t.Label; Result = 'FAIL'; File = "dotnet build exit $code - see $logFile"; KB = 0; Note = '' }
    }
}

Write-Host ''
$results | Format-Table Installer, Result, KB, File, Note -AutoSize | Out-String -Width 300 | Write-Host
if (@($results | Where-Object { $_.Result -ne 'PASS' }).Count -gt 0) {
    Write-Host "Installer build FAILED or did not verify." -ForegroundColor Red
    Write-Host "Common causes: no NuGet access for the WixToolset.Sdk package; a source DLL listed in Package.wxs does not exist (build Release first); a WiX validation (ICE) error - read build.log in the installer's folder."
    exit 1
}
Write-Host "Final installers: $final" -ForegroundColor Green
Write-Host '  All Users (admin)        -> %ProgramData%\Autodesk\ApplicationPlugins  (every Windows user of the PC)'
Write-Host '  Current User (no admin)  -> %APPDATA%\Autodesk\ApplicationPlugins      (only the installing user)'
Write-Host 'Install only one of them per PC; uninstall one before switching to the other.'
exit 0

<#
.SYNOPSIS
  Builds the add-in for every Revit year in Release, regenerates the WiX installer project and builds the MSI with
  `dotnet build` (WiX v5 SDK from NuGet - no Visual Studio needed), then puts the finished file into "Final Installers".

.DESCRIPTION
  Requires only the .NET SDK and NuGet access (the first run downloads the WiX packages, a few MB).

  Result:  <SolutionRoot>\<Product> INSTALLER\Final Installers\<Product> <Version>.msi
  ONE installer. Its first screen asks:
      All users of this PC    needs administrator (UAC prompt)   %ProgramData%\Autodesk\ApplicationPlugins
      Current user only       no administrator (preselected)     %APPDATA%\Autodesk\ApplicationPlugins
  Build intermediates stay in <Product> INSTALLER\Setup\bin and \obj.

  After building, the MSI is opened (read-only) with the Windows Installer API and checked: dual scope, version,
  UpgradeCode, file count, the choice screen and the sequence rules. Nothing is installed.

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
    if ($LASTEXITCODE -ne 0) { throw 'Release build failed - installer not built.' }
}

# 2. regenerate the WiX project (picks up dependency DLLs present in the Release output)
& $newInst -SolutionRoot $SolutionRoot -Years $Years

# 3. build the MSI
$instDirName = "$product INSTALLER"
$instDir = Join-Path $SolutionRoot $instDirName
$final = Join-Path $instDir 'Final Installers'
New-Item -ItemType Directory -Force -Path $final | Out-Null

# build leftovers of earlier methods (intermediates only)
foreach ($stale in 'Release', 'Debug', 'build-CurrentUser.log', 'build-AllUsers.log', 'build.log') {
    $p = Join-Path $instDir $stale
    if (Test-Path $p) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue }
}

# read-only look into an MSI
function Invoke-Com($obj, [string]$method, $args2) { $obj.GetType().InvokeMember($method, 'InvokeMethod', $null, $obj, $args2) }
function Open-Msi([string]$path) {
    $wi = New-Object -ComObject WindowsInstaller.Installer
    Invoke-Com $wi 'OpenDatabase' @($path, [int]0)   # 0 = read only
}
function Get-MsiColumn($db, [string]$sql) {
    $view = Invoke-Com $db 'OpenView' @($sql)
    [void](Invoke-Com $view 'Execute' $null)
    while ($null -ne ($rec = Invoke-Com $view 'Fetch' $null)) { $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, @(1)) }
    [void](Invoke-Com $view 'Close' $null)
}
function Get-MsiProperty($db, [string]$name) { Get-MsiColumn $db "SELECT ``Value`` FROM ``Property`` WHERE ``Property``='$name'" | Select-Object -First 1 }

$projDir = Join-Path $instDir 'Setup'
$wixproj = Join-Path $projDir "$product - Setup.wixproj"
$wxs     = Join-Path $projDir 'Package.wxs'
$logFile = Join-Path $projDir 'build.log'
Write-Host "Building '$product $version' installer with WiX (dotnet build) ..." -ForegroundColor Cyan
# clean first so a removed file can never linger in the package
foreach ($d in 'bin','obj') { $p = Join-Path $projDir $d; if (Test-Path $p) { Remove-Item $p -Recurse -Force } }
& dotnet build $wixproj -c Release -nologo -v:m 2>&1 | Tee-Object -FilePath $logFile | ForEach-Object { if ($_ -match 'error|warning') { Write-Host $_ } }
$code = $LASTEXITCODE
$built = Get-ChildItem (Join-Path $projDir 'bin') -Recurse -Filter '*.msi' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($code -ne 0 -or -not $built) {
    if (Test-Path $logFile) { Get-Content $logFile -Tail 25 }
    Write-Host "Installer build FAILED (dotnet build exit $code) - see $logFile" -ForegroundColor Red
    Write-Host 'Common causes: no NuGet access for the WiX packages; a source DLL listed in Package.wxs does not exist (build Release first); a WiX validation (ICE) error.'
    exit 1
}

$dest = Join-Path $final "$product $version.msi"
Copy-Item $built.FullName $dest -Force
# the two per-scope files of the earlier method are replaced by this one
foreach ($old in "$product $version - All Users (admin).msi", "$product $version - Current User (no admin).msi") {
    $p = Join-Path $final $old
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Write-Host "Removed the replaced installer '$old'." }
}

# verify the finished file
$checks = @()
try {
    $db = Open-Msi $dest
    $allUsers = Get-MsiProperty $db 'ALLUSERS'
    $perUser  = Get-MsiProperty $db 'MSIINSTALLPERUSER'
    $msiVer   = Get-MsiProperty $db 'ProductVersion'
    $upgrade  = Get-MsiProperty $db 'UpgradeCode'
    $files    = @(Get-MsiColumn $db 'SELECT `File` FROM `File`').Count
    $expectedFiles = @(Select-String -Path $wxs -Pattern '<File ').Count
    $dialogs  = @(Get-MsiColumn $db 'SELECT `Dialog` FROM `Dialog`')
    $uiSeq    = @(Get-MsiColumn $db 'SELECT `Action` FROM `InstallUISequence`')
    $exeSeq   = @(Get-MsiColumn $db 'SELECT `Action` FROM `InstallExecuteSequence`')
    $expectedCode = [regex]::Match([IO.File]::ReadAllText($wxs), '<Package[^>]*?UpgradeCode="([^"]+)"').Groups[1].Value
    if ($allUsers -ne '2' -or $perUser -ne '1') { $checks += "not a two-scope package (ALLUSERS='$allUsers', MSIINSTALLPERUSER='$perUser')" }
    if ($msiVer -ne $version)                   { $checks += "ProductVersion is '$msiVer', expected '$version'" }
    if ($upgrade -ne "{$expectedCode}")         { $checks += "UpgradeCode is '$upgrade', expected '{$expectedCode}'" }
    if ($files -ne $expectedFiles)              { $checks += "File table has $files rows, expected $expectedFiles" }
    if ($dialogs -notcontains 'ScopeDlg' -or $uiSeq -notcontains 'ScopeDlg') { $checks += 'the choice screen is missing' }
    if ($uiSeq -contains 'FindRelatedProducts') { $checks += 'FindRelatedProducts must not run before the scope is chosen' }
    foreach ($a in 'FindRelatedProducts','RemoveExistingProducts','StopMachineCopy','StopUserCopy','SetAutodeskDir') {
        if ($exeSeq -notcontains $a) { $checks += "execute sequence is missing $a" }
    }
    Write-Host ("  checked: scope=both (default current user)  Version={0}  UpgradeCode={1}  Files={2}" -f $msiVer, $upgrade, $files)
} catch { $checks += "could not read the MSI: $($_.Exception.Message)" }

Write-Host ''
if ($checks.Count) {
    Write-Host "Installer built but did not verify:" -ForegroundColor Red
    $checks | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
Write-Host ("PASS  {0}  ({1} KB)" -f $dest, [math]::Round((Get-Item $dest).Length / 1KB)) -ForegroundColor Green
Write-Host '  The first screen asks:  All users (admin)      -> %ProgramData%\Autodesk\ApplicationPlugins'
Write-Host '                          Current user (default) -> %APPDATA%\Autodesk\ApplicationPlugins'
exit 0

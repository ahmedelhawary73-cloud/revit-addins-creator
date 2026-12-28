<#
.SYNOPSIS
  Bumps the add-in version in Directory.Build.props and PackageContents.xml (AppVersion + every ComponentEntry).
  Without -Version it takes the next number: the third part of the current version + 1 (1.0.0 -> 1.0.1).
  Re-run New-RevitInstaller.ps1 / Build-Installer.ps1 afterwards (a new Version gets a new installer ProductCode).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [ValidatePattern('^\d+\.\d+\.\d+(\.\d+)?$')][string]$Version
)

$ErrorActionPreference = 'Stop'
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

$propsPath = Join-Path $SolutionRoot 'Directory.Build.props'
$t = [IO.File]::ReadAllText($propsPath)
if (-not $Version) {
    $m = [regex]::Match($t, '<Version>\s*(\d+)\.(\d+)\.(\d+)[^<]*</Version>')
    if (-not $m.Success) { throw "No <Version>x.y.z</Version> in $propsPath - pass -Version." }
    $Version = '{0}.{1}.{2}' -f $m.Groups[1].Value, $m.Groups[2].Value, ([int]$m.Groups[3].Value + 1)
}
$t = [regex]::Replace($t, '<Version>.*?</Version>', "<Version>$Version</Version>")
[IO.File]::WriteAllText($propsPath, $t, $utf8)

$pc = Get-ChildItem $SolutionRoot -Recurse -Filter PackageContents.xml | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' } | Select-Object -First 1
if ($pc) {
    $t = [IO.File]::ReadAllText($pc.FullName)
    $t = [regex]::Replace($t, '(AppVersion\s*=\s*")[^"]*(")', "`${1}$Version`${2}")
    $t = [regex]::Replace($t, '(\bVersion\s*=\s*")[^"]*(")', "`${1}$Version`${2}")
    [IO.File]::WriteAllText($pc.FullName, $t, $utf8)
}
Write-Host "Version set to $Version"

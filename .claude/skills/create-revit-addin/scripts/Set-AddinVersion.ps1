<#
.SYNOPSIS
  Bumps the add-in version in Directory.Build.props and PackageContents.xml (AppVersion + every ComponentEntry).
  Re-run New-RevitInstaller.ps1 / Build-Installer.ps1 afterwards (a new Version gets a new installer ProductCode).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+(\.\d+)?$')][string]$Version
)

$ErrorActionPreference = 'Stop'
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

$propsPath = Join-Path $SolutionRoot 'Directory.Build.props'
$t = [IO.File]::ReadAllText($propsPath)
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

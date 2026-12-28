<#
.SYNOPSIS
  Checks that this computer can build the add-ins of this repository. Reports only: installs and changes nothing.

.DESCRIPTION
  Prints one line per prerequisite (OK / MISSING / WARNING / INFO) with the command that fixes it.
  Exit code 0 = everything required is there, 1 = something required is missing.
  AI agents run it before the first intake question and ask the user before running any fix (AGENTS.md).

.PARAMETER RevitRefsDir  Folder with the 19..27 sub-folders of Revit DLLs (default <repo>\Revit Api References).
.PARAMETER NuGetUrl      NuGet feed to probe (default nuget.org).

.EXAMPLE
  .\tools\Test-Prerequisites.ps1
#>
[CmdletBinding()]
param(
    [string]$RevitRefsDir,
    [string]$NuGetUrl = 'https://api.nuget.org/v3/index.json'
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $RevitRefsDir) { $RevitRefsDir = Join-Path $root 'Revit Api References' }

$script:missing = 0
$script:warnings = 0
function Write-Check([string]$State, [string]$Name, [string]$Detail, [string[]]$Fix) {
    $color = @{ OK = 'Green'; MISSING = 'Red'; WARNING = 'Yellow'; INFO = 'Gray' }[$State]
    Write-Host ('[{0}] {1} - {2}' -f $State, $Name, $Detail) -ForegroundColor $color
    foreach ($line in $Fix) { if ($line) { Write-Host "          fix: $line" } }
    if ($State -eq 'MISSING') { $script:missing++ }
    if ($State -eq 'WARNING') { $script:warnings++ }
}

# ---------------------------------------------------------------- Windows + PowerShell
if ($env:OS -eq 'Windows_NT') { Write-Check OK 'Windows' ([Environment]::OSVersion.VersionString) }
else { Write-Check MISSING 'Windows' 'the add-ins and scripts need Windows' }

$ps = $PSVersionTable.PSVersion
if ($ps -ge [version]'5.1') { Write-Check OK 'PowerShell' "$ps" }
else { Write-Check MISSING 'PowerShell 5.1+' "found $ps" 'install Windows Management Framework 5.1 or PowerShell 7' }

# ---------------------------------------------------------------- .NET SDK 10+
function Get-Sdk10([string]$Exe) {
    try { return @(& $Exe --list-sdks 2>$null | Where-Object { $_ -match '^(1\d)\.' }) } catch { return @() }
}
$sdkFix = if (Get-Command winget -ErrorAction SilentlyContinue) {
    'winget install --id Microsoft.DotNet.SDK.10 --exact --source winget'
} else {
    'download and run the .NET 10 SDK (x64) installer from https://dotnet.microsoft.com/download/dotnet/10.0'
}
$onPath = Get-Command dotnet -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$sdks = @(if ($onPath) { Get-Sdk10 $onPath.Source })
if ($sdks.Count) {
    Write-Check OK '.NET SDK' (($sdks | ForEach-Object { ($_ -split ' ')[0] }) -join ', ')
} else {
    $installed = Join-Path "$env:ProgramFiles" 'dotnet\dotnet.exe'
    if ((Test-Path $installed) -and @(Get-Sdk10 $installed).Count) {
        Write-Check MISSING '.NET SDK on PATH' "installed in $(Split-Path $installed), but this terminal does not find it" 'close and reopen the terminal and the agent app (or restart Windows)'
    } else {
        Write-Check MISSING '.NET SDK 10 or newer' 'needed to build the add-ins and the MSI (the install asks for administrator permission)' $sdkFix
    }
}

# ---------------------------------------------------------------- Revit API DLLs
$years = @(Get-ChildItem -Path $RevitRefsDir -Directory -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -match '^\d\d$' -and (Test-Path (Join-Path $_.FullName 'RevitAPI.dll')) -and (Test-Path (Join-Path $_.FullName 'RevitAPIUI.dll'))
} | ForEach-Object { '20' + $_.Name } | Sort-Object)
if ($years.Count) { Write-Check OK 'Revit API DLLs' ($years -join ', ') }
else {
    Write-Check MISSING 'Revit API DLLs' "none found under $RevitRefsDir; the fix copies them from the Revit installed on this PC" '.\.claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1'
}

# ---------------------------------------------------------------- NuGet (first builds download packages)
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $null = Invoke-WebRequest -Uri $NuGetUrl -UseBasicParsing -TimeoutSec 15
    Write-Check OK 'NuGet access' $NuGetUrl
} catch {
    Write-Check WARNING 'NuGet access' "cannot reach $NuGetUrl" 'check the internet / proxy connection; builds still work if the packages are already cached'
}

# ---------------------------------------------------------------- optional
if (Get-Command git -ErrorAction SilentlyContinue) { Write-Check INFO 'git' 'installed (optional)' }
else { Write-Check INFO 'git' 'not installed - only needed to clone or update the repository' }

$revit = @(Get-ChildItem -Path "$env:ProgramFiles\Autodesk\Revit 20*" -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path (Join-Path $_.FullName 'Revit.exe') } | ForEach-Object { $_.Name })
if ($revit.Count) { Write-Check INFO 'Revit' "$($revit -join ', ') (only needed to run and test add-ins)" }
else { Write-Check INFO 'Revit' 'not found in Program Files - building works, running and testing needs Revit' }

# ---------------------------------------------------------------- result
Write-Host ''
if ($script:missing) { Write-Host "RESULT: $($script:missing) required item(s) missing, $($script:warnings) warning(s)." -ForegroundColor Red; exit 1 }
Write-Host "RESULT: ready, $($script:warnings) warning(s)." -ForegroundColor Green
exit 0

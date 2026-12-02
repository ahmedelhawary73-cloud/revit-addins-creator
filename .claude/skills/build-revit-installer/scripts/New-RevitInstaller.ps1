<#
.SYNOPSIS
  (Re)generates the TWO WiX installer projects of a multi-version Revit add-in and registers them in the .sln.
  No Visual Studio needed: WiX v5 is an MSBuild SDK that `dotnet build` restores from NuGet.

.DESCRIPTION
  Inside <SolutionRoot>\<Product> INSTALLER\ :
    CurrentUser\<Product> - Current User.wixproj + Package.wxs   per-user MSI, NO admin needed
        installs to  %APPDATA%\Autodesk\ApplicationPlugins\<Product>.bundle\          (only the installing Windows user)
    AllUsers\<Product> - All Users.wixproj + Package.wxs         per-machine MSI, REQUIRES admin (UAC prompt)
        installs to  %ProgramData%\Autodesk\ApplicationPlugins\<Product>.bundle\       (every Windows user of the PC)
  Both contain:
        PackageContents.xml
        Contents\<Product>-LOGO.ico
        Contents\<year>\<Assembly>.dll (+ any other DLL found in that year's Release output) + <Product>.addin

  Sources are the *Release* outputs:  <Prefix>.<year>\bin\Release\<tfm>\
  Safe to re-run: each installer keeps its UpgradeCode (read back from the existing Package.wxs). Installers made by
  earlier versions of this skill (Visual Studio .vdproj) are migrated: their UpgradeCode is kept - so the new MSI
  upgrades an MSI built by the old method - and the .vdproj files are removed.
  The two installers use different UpgradeCodes: install only ONE of them per PC (uninstall one before
  switching, otherwise Revit would load the add-in twice).

.PARAMETER SolutionRoot  Add-in solution folder (contains Directory.Build.props and the .sln).
.PARAMETER Years         Revit years to package (default: every year found in the solution).
.PARAMETER NoSolutionPatch  Do not touch the .sln.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SolutionRoot,
    [string[]]$Years,
    [switch]$NoSolutionPatch
)

$ErrorActionPreference = 'Stop'
$WixSdkVersion = '5.0.2'     # WiX v5 (MS-RL, free). Newer majors change the licence terms - bump deliberately.

if ($Years) { $Years = @($Years | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ }) }   # accepts 2024,2025 / "2024,2025" / 2024 2025
$SolutionRoot = (Resolve-Path $SolutionRoot).Path
if (-not $Years) { $Years = @(Get-ChildItem $SolutionRoot -Recurse -Filter "*.Revit.20??.csproj" | ForEach-Object { [int]$_.BaseName.Substring($_.BaseName.Length - 4) } | Sort-Object) }
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

# ---------------------------------------------------------------- read add-in metadata
$props   = [IO.File]::ReadAllText((Join-Path $SolutionRoot 'Directory.Build.props'))
function Prop($name) { [regex]::Match($props, "<$name>(.+?)</$name>").Groups[1].Value }
$product = Prop 'Product'; $vendor = Prop 'Company'; $version = Prop 'Version'; $assembly = Prop 'AssemblyName'
$email = [System.Net.WebUtility]::HtmlDecode((Prop 'AddinContactEmail')); $website = [System.Net.WebUtility]::HtmlDecode((Prop 'AddinWebsite'))
if (-not ($product -and $vendor -and $version -and $assembly)) { throw 'Directory.Build.props must define Product, Company, Version and AssemblyName.' }
$product = [System.Net.WebUtility]::HtmlDecode($product); $vendor = [System.Net.WebUtility]::HtmlDecode($vendor)

$sharedDir = Get-ChildItem $SolutionRoot -Directory -Filter '*.SharedProject' | Select-Object -First 1
if (-not $sharedDir) { throw 'Shared project folder not found.' }
$prefix = $sharedDir.Name -replace '\.SharedProject$',''
$sln = Get-ChildItem $SolutionRoot -Filter '*.sln' | Select-Object -First 1

$instDirName = "$product INSTALLER"
$instDir = Join-Path $SolutionRoot $instDirName
New-Item -ItemType Directory -Force -Path $instDir | Out-Null

$modes = @(
    @{ Id = 'CurrentUser'; Label = 'Current User'; StdDir = 'AppDataFolder';       Scope = 'perUser';    Hive = 'HKCU'; AllUsers = $false },
    @{ Id = 'AllUsers';    Label = 'All Users';    StdDir = 'CommonAppDataFolder'; Scope = 'perMachine'; Hive = 'HKLM'; AllUsers = $true  }
)
foreach ($m in $modes) {
    $m.Project = "$product - $($m.Label)"
    $m.Dir     = Join-Path $instDir $m.Id
    $m.Wixproj = Join-Path $m.Dir "$($m.Project).wixproj"
    $m.Wxs     = Join-Path $m.Dir 'Package.wxs'
    $m.Vdproj  = Join-Path $instDir "$($m.Project).vdproj"        # earlier method (Visual Studio)
}
$legacyVdproj = Join-Path $instDir "$instDirName.vdproj"

# ---------------------------------------------------------------- helpers
function NewG { [guid]::NewGuid().ToString().ToUpperInvariant() }
function X([string]$s) { [System.Security.SecurityElement]::Escape($s) }
# Component GUIDs must stay the same for the same component in every version (Windows Installer rule), and a component with
# a registry key path cannot use Guid="*". So derive them from the installer's UpgradeCode + the component id (MD5 -> GUID).
function Get-StableGuid([string]$seed) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try { $bytes = $md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($seed)) } finally { $md5.Dispose() }
    ([guid]::new($bytes)).ToString().ToUpperInvariant()
}
function Get-Tfm([int]$year) { if ($year -le 2024) { 'net48' } elseif ($year -le 2026) { 'net8.0-windows' } else { 'net10.0-windows' } }

# One empty Directory.Build.props/.targets so the add-in's own build settings do not leak into the installer projects.
$isolate = '<Project><!-- Intentionally empty: stops MSBuild from inheriting the add-in''s Directory.Build.props for the installer projects. --></Project>'
foreach ($n in 'Directory.Build.props','Directory.Build.targets') {
    [IO.File]::WriteAllText((Join-Path $instDir $n), $isolate, $utf8Bom)
}

# ================================================================= one WiX project per mode
foreach ($mode in $modes) {
    New-Item -ItemType Directory -Force -Path $mode.Dir | Out-Null

    # keep the identity of an existing installer of this mode (an old .vdproj - or a legacy single one for "Current User" - is migrated)
    $upgradeCode = NewG
    $oldFile = $null
    if (Test-Path $mode.Wxs) { $oldFile = $mode.Wxs; $pat = 'UpgradeCode="\{?([0-9A-Fa-f\-]{36})\}?"' }
    elseif (Test-Path $mode.Vdproj) { $oldFile = $mode.Vdproj; $pat = '"UpgradeCode" = "8:\{([0-9A-Fa-f\-]+)\}"' }
    elseif ($mode.Id -eq 'CurrentUser' -and (Test-Path $legacyVdproj)) { $oldFile = $legacyVdproj; $pat = '"UpgradeCode" = "8:\{([0-9A-Fa-f\-]+)\}"' }
    if ($oldFile) {
        $mm = [regex]::Match([IO.File]::ReadAllText($oldFile), $pat)
        if ($mm.Success) { $upgradeCode = $mm.Groups[1].Value.ToUpperInvariant() }
    }

    # ---- directories / files
    # Each directory of the bundle is one component (registry key path -> valid for per-user AND per-machine installs).
    $script:fileNo = 0
    $dirs = New-Object System.Collections.Generic.List[object]    # @{ Id; Name; ParentId; Files = list of @{ Id; Name; Source } }
    function Add-Dir([string]$id, [string]$name, [string]$parentId) {
        $d = @{ Id = $id; Name = $name; Parent = $parentId; Files = (New-Object System.Collections.Generic.List[object]) }
        $dirs.Add($d); return $d
    }
    function Add-File($dir, [string]$source, [string]$targetName) {
        $script:fileNo++
        $dir.Files.Add(@{ Id = "F$($script:fileNo)"; Name = $targetName; Source = $source })
    }

    $bundle   = Add-Dir 'BundleDir'   "$product.bundle" 'AppPluginsDir'
    $contents = Add-Dir 'ContentsDir' 'Contents'        'BundleDir'
    Add-File $bundle   "..\..\$prefix.SharedProject\app\PackageContents.xml" 'PackageContents.xml'
    Add-File $contents "..\..\$prefix.SharedProject\Resources\$product-LOGO.ico" "$product-LOGO.ico"
    $addinSrc = "..\..\$prefix.SharedProject\app\$product.addin"
    foreach ($y in $Years) {
        $yd = Add-Dir "Y$y" "$y" 'ContentsDir'
        $tfm = Get-Tfm $y
        $relOut = "$prefix.$y\bin\Release\$tfm"
        Add-File $yd "..\..\$relOut\$assembly.dll" "$assembly.dll"
        $outAbs = Join-Path $SolutionRoot $relOut
        if (Test-Path $outAbs) {
            # dependency DLLs copied to the Release output (NuGet packages etc.) must ship too; Revit's own DLLs never
            Get-ChildItem $outAbs -Filter '*.dll' -File |
                Where-Object { $_.Name -ne "$assembly.dll" -and $_.Name -notmatch '^(RevitAPI|RevitAPIUI|AdWindows|UIFramework)\.dll$' } |
                ForEach-Object {
                    Add-File $yd "..\..\$relOut\$($_.Name)" $_.Name
                    if ($mode.Id -eq 'CurrentUser') { Write-Host "  + $y : extra dependency $($_.Name)" }
                }
        }
        Add-File $yd $addinSrc "$product.addin"
    }

    # ---- WXS text
    $regKey = "Software\$vendor\$product\Installer"
    $sb = New-Object System.Text.StringBuilder
    function L([string]$s) { [void]$sb.AppendLine($s) }

    L '<?xml version="1.0" encoding="utf-8"?>'
    L '<!-- GENERATED by build-revit-installer\scripts\New-RevitInstaller.ps1 - do not edit; edit the add-in props / re-run the script. -->'
    L '<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">'
    L "  <Package Name=`"$(X $product)`" Manufacturer=`"$(X $vendor)`" Version=`"$(X $version)`" UpgradeCode=`"$upgradeCode`""
    L "           Scope=`"$($mode.Scope)`" InstallerVersion=`"500`" Compressed=`"yes`">"
    L "    <SummaryInformation Description=`"$(X $product) $(X $version) - $($mode.Label) installer`" Manufacturer=`"$(X $vendor)`" />"
    L '    <MediaTemplate EmbedCab="yes" />'
    L '    <MajorUpgrade AllowSameVersionUpgrades="yes" DowngradeErrorMessage="A newer version of [ProductName] is already installed." />'
    L "    <Icon Id=`"AppIcon.ico`" SourceFile=`"..\..\$prefix.SharedProject\Resources\$(X $product)-LOGO.ico`" />"
    L '    <Property Id="ARPPRODUCTICON" Value="AppIcon.ico" />'
    L "    <Property Id=`"ARPCONTACT`" Value=`"$(X $(if ($email) { $email } else { $vendor }))`" />"
    if ($website) {
        L "    <Property Id=`"ARPHELPLINK`" Value=`"$(X $website)`" />"
        L "    <Property Id=`"ARPURLINFOABOUT`" Value=`"$(X $website)`" />"
    }
    L "    <Property Id=`"ARPCOMMENTS`" Value=`"$($mode.Label) installer`" />"
    L ''
    L "    <StandardDirectory Id=`"$($mode.StdDir)`">"
    L '      <Directory Id="AutodeskDir" Name="Autodesk">'
    L '        <Directory Id="AppPluginsDir" Name="ApplicationPlugins">'
    # nested bundle tree
    function Write-Tree([string]$parentId, [int]$indent) {
        foreach ($d in ($dirs | Where-Object { $_.Parent -eq $parentId })) {
            $pad = ' ' * $indent
            L "$pad<Directory Id=`"$($d.Id)`" Name=`"$(X $d.Name)`">"
            Write-Tree $d.Id ($indent + 2)
            L "$pad</Directory>"
        }
    }
    Write-Tree 'AppPluginsDir' 10
    L '        </Directory>'
    L '      </Directory>'
    L '    </StandardDirectory>'
    L ''
    L '    <ComponentGroup Id="BundleFiles">'
    # the two parent folders (Autodesk\ApplicationPlugins) are removed on uninstall only when empty
    L "      <Component Id=`"C_Parents`" Directory=`"AppPluginsDir`" Guid=`"$(Get-StableGuid "$upgradeCode|C_Parents")`">"
    L "        <RegistryValue Root=`"$($mode.Hive)`" Key=`"$(X $regKey)`" Name=`"Parents`" Type=`"integer`" Value=`"1`" KeyPath=`"yes`" />"
    L '        <RemoveFolder Id="RM_AppPluginsDir" Directory="AppPluginsDir" On="uninstall" />'
    L '        <RemoveFolder Id="RM_AutodeskDir" Directory="AutodeskDir" On="uninstall" />'
    L '      </Component>'
    foreach ($d in $dirs) {
        L "      <Component Id=`"C_$($d.Id)`" Directory=`"$($d.Id)`" Guid=`"$(Get-StableGuid "$upgradeCode|C_$($d.Id)")`">"
        L "        <RegistryValue Root=`"$($mode.Hive)`" Key=`"$(X $regKey)`" Name=`"$($d.Id)`" Type=`"integer`" Value=`"1`" KeyPath=`"yes`" />"
        L "        <RemoveFolder Id=`"RM_$($d.Id)`" Directory=`"$($d.Id)`" On=`"uninstall`" />"
        foreach ($f in $d.Files) {
            L "        <File Id=`"$($f.Id)`" Name=`"$(X $f.Name)`" Source=`"$(X $f.Source)`" />"
        }
        L '      </Component>'
    }
    L '    </ComponentGroup>'
    L ''
    L "    <Feature Id=`"Main`" Title=`"$(X $product)`" Level=`"1`" AllowAdvertise=`"no`">"
    L '      <ComponentGroupRef Id="BundleFiles" />'
    L '    </Feature>'
    L '  </Package>'
    L '</Wix>'

    [IO.File]::WriteAllText($mode.Wxs, ($sb.ToString() -replace "`r`n","`n" -replace "`n","`r`n"), $utf8Bom)

    $proj = @"
<Project Sdk="WixToolset.Sdk/$WixSdkVersion">
  <!-- GENERATED by New-RevitInstaller.ps1. Build with:  dotnet build -c Release  (needs only the .NET SDK + NuGet access; no Visual Studio). -->
  <PropertyGroup>
    <OutputName>$(X $mode.Project)</OutputName>
    <OutputType>Package</OutputType>
    <InstallerPlatform>x64</InstallerPlatform>
    <!-- ICE61: same-version upgrades are allowed on purpose (rebuilding 1.0.0 replaces 1.0.0).
         ICE91: only raised for the fixed per-user package; it warns about "per machine" copies that this package never makes. -->
    <SuppressIces>$(if ($mode.AllUsers) { 'ICE61' } else { 'ICE61;ICE91' })</SuppressIces>
  </PropertyGroup>
</Project>
"@
    [IO.File]::WriteAllText($mode.Wixproj, ($proj -replace "`r`n","`n" -replace "`n","`r`n"), $utf8Bom)

    $where = if ($mode.AllUsers) { '%ProgramData%\Autodesk\ApplicationPlugins (admin)' } else { '%APPDATA%\Autodesk\ApplicationPlugins (no admin)' }
    Write-Host "Wrote $($mode.Id)\Package.wxs -> $where  (UpgradeCode {$upgradeCode}, Version $version, WiX $WixSdkVersion)"
}

# ---------------------------------------------------------------- remove the Visual Studio projects of earlier versions
foreach ($f in @($legacyVdproj) + @($modes | ForEach-Object { $_.Vdproj })) {
    if (Test-Path $f) { Remove-Item $f -Force; Write-Host "Removed the old Visual Studio installer project '$(Split-Path $f -Leaf)' (its UpgradeCode was kept)." }
}

# ---------------------------------------------------------------- register in the .sln (listed under 'MSI Installer', never built by the solution build)
if (-not $NoSolutionPatch -and $sln) {
    $s = [IO.File]::ReadAllText($sln.FullName)
    $folder = [regex]::Match($s, 'Project\("\{2150E333-8FDC-42A3-9474-1A3956D46DE8\}"\) = "MSI Installer", "MSI Installer", "(\{[0-9A-Fa-f\-]+\})"')
    if (-not $folder.Success) { throw "Solution folder 'MSI Installer' not found in $($sln.Name)" }
    $changed = $false

    # drop every Visual Studio installer project entry (.vdproj) of this add-in
    $oldEntries = [regex]::Matches($s, 'Project\("\{54435603-DBB4-11D2-8724-00A0C9A8B90C\}"\) = "[^"]*", "[^"]*\.vdproj", "(\{[0-9A-Fa-f\-]+\})"\r?\nEndProject\r?\n')
    foreach ($om in $oldEntries) {
        $s = $s.Replace($om.Value, '')
        $s = [regex]::Replace($s, '(?m)^[ \t]*' + [regex]::Escape($om.Groups[1].Value) + '[^\r\n]*\r?\n', '', 'IgnoreCase')
        $changed = $true
        Write-Host "Removed an old .vdproj entry from $($sln.Name)."
    }

    foreach ($mode in $modes) {
        $rel = "$instDirName\$($mode.Id)\$($mode.Project).wixproj"
        if ($s -match [regex]::Escape($rel)) { continue }
        $g = '{' + (NewG) + '}'
        $entry = "Project(`"{B7DD6F7E-DEF8-4E67-B5B7-07EF123DB6F0}`") = `"$($mode.Project)`", `"$rel`", `"$g`"`r`nEndProject`r`n"
        $s = $s -replace '(?m)^Global\r?\n', ($entry + "Global`r`n")
        # ActiveCfg only (no Build.0): the solution build skips the installers; they are built by Build-Installer.ps1 from Release outputs
        $cfg = "`t`t$g.Debug|Any CPU.ActiveCfg = Debug|x64`r`n`t`t$g.Release|Any CPU.ActiveCfg = Release|x64`r`n"
        $s = [regex]::Replace($s, '(GlobalSection\(ProjectConfigurationPlatforms\) = postSolution\r?\n)', { param($m) $m.Value + $cfg })
        $nest = "`t`t$g = $($folder.Groups[1].Value)`r`n"
        $s = [regex]::Replace($s, '(GlobalSection\(NestedProjects\) = preSolution\r?\n)', { param($m) $m.Value + $nest })
        $changed = $true
        Write-Host "Added '$($mode.Project)' to $($sln.Name) (solution folder 'MSI Installer')."
    }
    if ($changed) { [IO.File]::WriteAllText($sln.FullName, $s, $utf8Bom) } else { Write-Host 'Solution already references both installer projects.' }
}

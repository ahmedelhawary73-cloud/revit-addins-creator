<#
.SYNOPSIS
  (Re)generates the WiX installer project of a multi-version Revit add-in and registers it in the .sln.
  ONE MSI whose first screen asks "All users" or "Current user".
  No Visual Studio needed: WiX v5 is an MSBuild SDK that `dotnet build` restores from NuGet.

.DESCRIPTION
  Writes <SolutionRoot>\<Product> INSTALLER\Setup\<Product> - Setup.wixproj + Package.wxs.

  The MSI is a dual-scope package (ALLUSERS=2, MSIINSTALLPERUSER=1 by default):
      All users      needs administrator (UAC)   %ProgramData%\Autodesk\ApplicationPlugins\<Product>.bundle\
      Current user   no administrator (default)  %APPDATA%\Autodesk\ApplicationPlugins\<Product>.bundle\
  Both contain PackageContents.xml, Contents\<Product>-LOGO.ico and Contents\<year>\ (add-in DLLs + <Product>.addin).

  Previous versions:
    - same choice (also installers made by the earlier two-MSI / .vdproj methods): removed automatically, and every file
      left in the bundle's own folders is deleted before the new files are copied;
    - the OTHER choice: setup stops and says what to uninstall (an installer cannot remove a copy of the other scope);
    - log files (%LOCALAPPDATA%\<Vendor>\<Product>\Logs\*.log of the person running setup): deleted unless unticked.

  Silent use:   msiexec /i "<msi>" /qn                                        current user
                msiexec /i "<msi>" /qn ALLUSERS=1 MSIINSTALLPERUSER=""        all users (elevated prompt)
                add KEEPLOGS=1 to keep the log files

  Sources are the *Release* outputs:  <Prefix>.<year>\bin\Release\<tfm>\
  Safe to re-run: the UpgradeCode(s) are read back from the existing Package.wxs. The two installer projects (or .vdproj
  files) of earlier versions of this skill are migrated: their UpgradeCodes are kept and the old projects are removed.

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
$instDir  = Join-Path $SolutionRoot $instDirName
$setupDir = Join-Path $instDir 'Setup'
$wxsPath  = Join-Path $setupDir 'Package.wxs'
$project  = "$product - Setup"
$wixproj  = Join-Path $setupDir "$project.wixproj"
New-Item -ItemType Directory -Force -Path $setupDir | Out-Null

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

# ---------------------------------------------------------------- installer identity
# $upgradeCode = this installer. $related = UpgradeCodes of earlier installers of this add-in, which are removed on install.
$upgradeCode = $null
$related = New-Object System.Collections.Generic.List[string]
function Add-Code([string]$code) {
    if (-not $code) { return }
    $c = $code.ToUpperInvariant()
    if (-not $script:upgradeCode) { $script:upgradeCode = $c }
    elseif ($c -ne $script:upgradeCode -and -not $script:related.Contains($c)) { $script:related.Add($c) }
}
$wxsPattern    = '<Package[^>]*?UpgradeCode="\{?([0-9A-Fa-f\-]{36})\}?"'
$vdprojPattern = '"UpgradeCode" = "8:\{([0-9A-Fa-f\-]+)\}"'
if (Test-Path $wxsPath) {
    $old = [IO.File]::ReadAllText($wxsPath)
    Add-Code ([regex]::Match($old, $wxsPattern).Groups[1].Value)
    [regex]::Matches($old, '<Upgrade Id="\{?([0-9A-Fa-f\-]{36})\}?"') | ForEach-Object { Add-Code $_.Groups[1].Value }
}
# earlier layouts (order matters for a first migration: the All Users code becomes the code of the single installer)
$oldProjectDirs = @((Join-Path $instDir 'AllUsers'), (Join-Path $instDir 'CurrentUser'))
$oldVdprojs = @(
    (Join-Path $instDir "$product - All Users.vdproj"),
    (Join-Path $instDir "$product - Current User.vdproj"),
    (Join-Path $instDir "$instDirName.vdproj")
)
foreach ($d in $oldProjectDirs) {
    $f = Join-Path $d 'Package.wxs'
    if (Test-Path $f) { Add-Code ([regex]::Match([IO.File]::ReadAllText($f), $wxsPattern).Groups[1].Value) }
}
foreach ($f in $oldVdprojs) {
    if (Test-Path $f) { Add-Code ([regex]::Match([IO.File]::ReadAllText($f), $vdprojPattern).Groups[1].Value) }
}
if (-not $upgradeCode) { $upgradeCode = NewG }

# One empty Directory.Build.props/.targets so the add-in's own build settings do not leak into the installer project.
$isolate = '<Project><!-- Intentionally empty: stops MSBuild from inheriting the add-in''s Directory.Build.props for the installer project. --></Project>'
foreach ($n in 'Directory.Build.props','Directory.Build.targets') {
    [IO.File]::WriteAllText((Join-Path $instDir $n), $isolate, $utf8Bom)
}

# ---------------------------------------------------------------- directories / files
# Each directory of the bundle is one component (registry key path HKMU = HKLM for all users, HKCU for the current user).
$script:fileNo = 0
$dirs = New-Object System.Collections.Generic.List[object]    # @{ Id; Name; Parent; Files = list of @{ Id; Name; Source } }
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
                Write-Host "  + $y : extra dependency $($_.Name)"
            }
    }
    Add-File $yd $addinSrc "$product.addin"
}
# Revit years an older version may have installed but this one does not: their folders are cleaned too
$staleYears = @(2019..2027 | Where-Object { $Years -notcontains $_ })

# ---------------------------------------------------------------- WXS text
$regKey = "Software\$vendor\$product\Installer"
$bundleRel = "Autodesk\ApplicationPlugins\$product.bundle"
$sb = New-Object System.Text.StringBuilder
function L([string]$s) { [void]$sb.AppendLine($s) }
$ver = X $version
$pn  = X $product

L '<?xml version="1.0" encoding="utf-8"?>'
L '<!-- GENERATED by build-revit-installer\scripts\New-RevitInstaller.ps1 - do not edit; edit the add-in props / re-run the script. -->'
L '<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">'
L "  <Package Name=`"$pn`" Manufacturer=`"$(X $vendor)`" Version=`"$ver`" UpgradeCode=`"$upgradeCode`""
L '           Scope="perUserOrMachine" InstallerVersion="500" Compressed="yes">'
L "    <SummaryInformation Description=`"$pn $ver installer`" Manufacturer=`"$(X $vendor)`" />"
L '    <MediaTemplate EmbedCab="yes" />'
L '    <MajorUpgrade AllowSameVersionUpgrades="yes" DowngradeErrorMessage="A newer version of [ProductName] is already installed." />'
$n = 0
foreach ($code in $related) {
    $n++
    L "    <Upgrade Id=`"$code`">   <!-- earlier installer of this add-in: removed on install -->"
    L "      <UpgradeVersion Minimum=`"0.0.0`" IncludeMinimum=`"yes`" Property=`"OLDEDITION$($n)FOUND`" />"
    L '    </Upgrade>'
}
L "    <Icon Id=`"AppIcon.ico`" SourceFile=`"..\..\$prefix.SharedProject\Resources\$pn-LOGO.ico`" />"
L '    <Property Id="ARPPRODUCTICON" Value="AppIcon.ico" />'
L "    <Property Id=`"ARPCONTACT`" Value=`"$(X $(if ($email) { $email } else { $vendor }))`" />"
if ($website) {
    L "    <Property Id=`"ARPHELPLINK`" Value=`"$(X $website)`" />"
    L "    <Property Id=`"ARPURLINFOABOUT`" Value=`"$(X $website)`" />"
}
L '    <Property Id="ARPNOMODIFY" Value="1" />'
L ''
L '    <!-- choices of the first screen (silent installs: ALLUSERS / MSIINSTALLPERUSER / KEEPLOGS on the command line) -->'
L '    <Property Id="INSTALLSCOPE" Value="user" Secure="yes" />'
L '    <Property Id="DELETELOGS" Value="1" />'
L '    <Property Id="KEEPLOGS" Secure="yes" />'
L ''
L '    <!-- is a copy present for all users / for this user; is the installed product (maintenance) per-machine or per-user -->'
foreach ($s in @(@{ P = 'FOUNDMACHINE'; Root = 'CommonAppDataFolder' }, @{ P = 'FOUNDUSER'; Root = 'AppDataFolder' })) {
    L "    <Property Id=`"$($s.P)`" Secure=`"yes`">"
    L "      <DirectorySearch Id=`"S_$($s.P)`" Path=`"[$($s.Root)]$(X $bundleRel)`" Depth=`"0`">"
    L "        <FileSearch Id=`"SF_$($s.P)`" Name=`"PackageContents.xml`" />"
    L '      </DirectorySearch>'
    L '    </Property>'
}
foreach ($s in @(@{ P = 'INSTALLEDMACHINE'; Root = 'HKLM' }, @{ P = 'INSTALLEDUSER'; Root = 'HKCU' })) {
    L "    <Property Id=`"$($s.P)`" Secure=`"yes`">"
    L "      <RegistrySearch Id=`"S_$($s.P)`" Root=`"$($s.Root)`" Key=`"$(X $regKey)`" Name=`"BundleDir`" Type=`"raw`" Bitness=`"always64`" />"
    L '    </Property>'
}
L ''
L '    <StandardDirectory Id="CommonAppDataFolder">'
L '      <Directory Id="AutodeskDir" Name="Autodesk">'
L '        <Directory Id="AppPluginsDir" Name="ApplicationPlugins">'
function Write-Tree([string]$parentId, [int]$indent) {
    foreach ($d in ($dirs | Where-Object { $_.Parent -eq $parentId })) {
        $pad = ' ' * $indent
        L "$pad<Directory Id=`"$($d.Id)`" Name=`"$(X $d.Name)`">"
        Write-Tree $d.Id ($indent + 2)
        if ($d.Id -eq 'ContentsDir') { foreach ($y in $staleYears) { L "$pad  <Directory Id=`"Y$y`" Name=`"$y`" />" } }
        L "$pad</Directory>"
    }
}
Write-Tree 'AppPluginsDir' 10
L '        </Directory>'
L '      </Directory>'
L '    </StandardDirectory>'
L '    <!-- current user: same folders under %APPDATA% -->'
L '    <SetDirectory Id="AutodeskDir" Value="[AppDataFolder]Autodesk" Sequence="execute"'
L '                  Condition="NOT (ALLUSERS=1 OR (Installed AND INSTALLEDMACHINE AND NOT INSTALLEDUSER))" />'
L '    <!-- log files of previous versions (RemoveFile ignores the row when the property is not set) -->'
L "    <SetProperty Id=`"OLDLOGSDIR`" Value=`"[LocalAppDataFolder]$(X $vendor)\$pn\Logs\`" After=`"CostFinalize`" Sequence=`"execute`""
L '                 Condition="NOT Installed AND NOT KEEPLOGS=&quot;1&quot;" />'
L ''
L '    <ComponentGroup Id="BundleFiles">'
# the two parent folders (Autodesk\ApplicationPlugins) are removed on uninstall only when empty
L "      <Component Id=`"C_Parents`" Directory=`"AppPluginsDir`" Guid=`"$(Get-StableGuid "$upgradeCode|C_Parents")`">"
L "        <RegistryValue Root=`"HKMU`" Key=`"$(X $regKey)`" Name=`"Parents`" Type=`"integer`" Value=`"1`" KeyPath=`"yes`" />"
L '        <RemoveFolder Id="RM_AppPluginsDir" Directory="AppPluginsDir" On="uninstall" />'
L '        <RemoveFolder Id="RM_AutodeskDir" Directory="AutodeskDir" On="uninstall" />'
L '      </Component>'
foreach ($d in $dirs) {
    L "      <Component Id=`"C_$($d.Id)`" Directory=`"$($d.Id)`" Guid=`"$(Get-StableGuid "$upgradeCode|C_$($d.Id)")`">"
    L "        <RegistryValue Root=`"HKMU`" Key=`"$(X $regKey)`" Name=`"$($d.Id)`" Type=`"integer`" Value=`"1`" KeyPath=`"yes`" />"
    L "        <RemoveFile Id=`"CL_$($d.Id)`" Name=`"*`" On=`"install`" />"
    L "        <RemoveFolder Id=`"RM_$($d.Id)`" Directory=`"$($d.Id)`" On=`"uninstall`" />"
    if ($d.Id -eq 'ContentsDir') {
        foreach ($y in $staleYears) {
            L "        <RemoveFile Id=`"CL_Y$y`" Directory=`"Y$y`" Name=`"*`" On=`"install`" />"
            L "        <RemoveFolder Id=`"RM_Y$y`" Directory=`"Y$y`" On=`"both`" />"
        }
    }
    if ($d.Id -eq 'BundleDir') {
        L '        <RemoveFile Id="CL_OldLogs" Property="OLDLOGSDIR" Name="*.log" On="install" />'
    }
    foreach ($f in $d.Files) {
        L "        <File Id=`"$($f.Id)`" Name=`"$(X $f.Name)`" Source=`"$(X $f.Source)`" />"
    }
    L '      </Component>'
}
L '    </ComponentGroup>'
L ''
L "    <Feature Id=`"Main`" Title=`"$pn`" Level=`"1`" AllowAdvertise=`"no`">"
L '      <ComponentGroupRef Id="BundleFiles" />'
L '    </Feature>'

# ---------------------------------------------------------------- setup stops when a copy of the OTHER scope exists
$help = 'Uninstall it first in Windows Settings &gt; Apps'
$msgMachine = "[ProductName] is already installed for all users. $help (needs administrator). If it is not listed there, delete the folder [CommonAppDataFolder]$(X $bundleRel). Then run setup again."
$msgUser    = "[ProductName] is already installed for the current user. $help. If it is not listed there, delete the folder [AppDataFolder]$(X $bundleRel). Then run setup again."
L ''
# the error message of a custom action is limited to 255 characters, so these are shorter than the texts on the screen
L "    <CustomAction Id=`"StopMachineCopy`" Error=`"[ProductName] is already installed for all users. Remove it first (Settings &gt; Apps, or delete the folder [CommonAppDataFolder]$(X $bundleRel)).`" />"
L "    <CustomAction Id=`"StopUserCopy`" Error=`"[ProductName] is already installed for this user. Remove it first (Settings &gt; Apps, or delete the folder [AppDataFolder]$(X $bundleRel)).`" />"
L '    <InstallExecuteSequence>'
L '      <Custom Action="StopMachineCopy" After="CostFinalize" Condition="NOT Installed AND FOUNDMACHINE AND NOT ALLUSERS=1" />'
L '      <Custom Action="StopUserCopy" After="CostFinalize" Condition="NOT Installed AND FOUNDUSER AND ALLUSERS=1" />'
L '    </InstallExecuteSequence>'
L '    <!-- previous versions must be searched AFTER the scope is chosen, so only in the execute sequence -->'
L '    <InstallUISequence>'
L '      <FindRelatedProducts Suppress="yes" />'
L '      <MigrateFeatureStates Suppress="yes" />'
L '    </InstallUISequence>'

# ---------------------------------------------------------------- user interface
L ''
L '    <UI Id="ScopeUI">'
L '      <TextStyle Id="WixUI_Font_Normal" FaceName="Tahoma" Size="8" />'
L '      <TextStyle Id="WixUI_Font_Bigger" FaceName="Tahoma" Size="12" />'
L '      <TextStyle Id="WixUI_Font_Title" FaceName="Tahoma" Size="9" Bold="yes" />'
L '      <Property Id="DefaultUIFont" Value="WixUI_Font_Normal" />'
L ''
L '      <Dialog Id="ScopeDlg" Width="370" Height="270" Title="[ProductName] Setup">'
L "        <Control Id=`"Title`" Type=`"Text`" X=`"20`" Y=`"14`" Width=`"330`" Height=`"20`" Transparent=`"yes`" NoPrefix=`"yes`" Text=`"{\WixUI_Font_Bigger}Install [ProductName] $ver`" />"
L '        <Control Id="Question" Type="Text" X="20" Y="42" Width="330" Height="12" Text="Who should this add-in be installed for?" />'
L '        <Control Id="Scope" Type="RadioButtonGroup" X="20" Y="58" Width="330" Height="38" Property="INSTALLSCOPE">'
L '          <RadioButtonGroup Property="INSTALLSCOPE">'
L '            <RadioButton Value="all" X="0" Y="0" Width="325" Height="16" Text="&amp;All users of this PC (needs administrator permission)" />'
L '            <RadioButton Value="user" X="0" Y="19" Width="325" Height="16" Text="&amp;Current user only (no administrator permission)" />'
L '          </RadioButtonGroup>'
L '        </Control>'
$isAll = 'INSTALLSCOPE=&quot;all&quot;'
$isUser = 'INSTALLSCOPE&lt;&gt;&quot;all&quot;'
L "        <Control Id=`"PathAll`" Type=`"Text`" X=`"20`" Y=`"102`" Width=`"330`" Height=`"24`" NoPrefix=`"yes`" Hidden=`"yes`" ShowCondition=`"$isAll`" HideCondition=`"$isUser`" Text=`"Installs to: %ProgramData%\$(X $bundleRel)`" />"
L "        <Control Id=`"PathUser`" Type=`"Text`" X=`"20`" Y=`"102`" Width=`"330`" Height=`"24`" NoPrefix=`"yes`" ShowCondition=`"$isUser`" HideCondition=`"$isAll`" Text=`"Installs to: %APPDATA%\$(X $bundleRel)`" />"
L '        <Control Id="Line1" Type="Line" X="20" Y="131" Width="330" Height="1" />'
L '        <Control Id="Removes" Type="Text" X="20" Y="138" Width="330" Height="12" Text="Setup removes the files of previous versions first." />'
L '        <Control Id="Logs" Type="CheckBox" X="20" Y="154" Width="330" Height="14" Property="DELETELOGS" CheckBoxValue="1" Text="Also delete my &amp;log files from previous versions" />'
$blockAll  = "$isAll AND FOUNDUSER"
$blockUser = "$isUser AND FOUNDMACHINE"
L "        <Control Id=`"WarnUser`" Type=`"Text`" X=`"20`" Y=`"176`" Width=`"330`" Height=`"54`" Hidden=`"yes`" ShowCondition=`"$blockAll`" HideCondition=`"NOT ($blockAll)`" Text=`"{\WixUI_Font_Title}$msgUser`" />"
L "        <Control Id=`"WarnMachine`" Type=`"Text`" X=`"20`" Y=`"176`" Width=`"330`" Height=`"54`" Hidden=`"yes`" ShowCondition=`"$blockUser`" HideCondition=`"NOT ($blockUser)`" Text=`"{\WixUI_Font_Title}$msgMachine`" />"
L '        <Control Id="BottomLine" Type="Line" X="0" Y="234" Width="370" Height="1" />'
function Write-InstallButton([string]$id, [string]$extra, [string]$show, [string]$hide, [string]$found, [string[]]$scopeProps) {
    L "        <Control Id=`"$id`" Type=`"PushButton`"$extra X=`"236`" Y=`"243`" Width=`"56`" Height=`"17`" Text=`"&amp;Install`" ShowCondition=`"$show`" HideCondition=`"$hide`" DisableCondition=`"$found`" EnableCondition=`"NOT $found`">"
    L '          <Publish Property="KEEPLOGS" Value="0" Condition="DELETELOGS" />'
    L '          <Publish Property="KEEPLOGS" Value="1" Condition="NOT DELETELOGS" />'
    L '          <Publish Property="WIXUI_EXITDIALOGOPTIONALTEXT" Value="Files of previous versions were removed. Old log files were deleted. Start Revit to use the add-in." Condition="DELETELOGS" />'
    L '          <Publish Property="WIXUI_EXITDIALOGOPTIONALTEXT" Value="Files of previous versions were removed. Log files were kept. Start Revit to use the add-in." Condition="NOT DELETELOGS" />'
    foreach ($p in $scopeProps) { L "          $p" }
    L '          <Publish Event="EndDialog" Value="Return" />'
    L '        </Control>'
}
Write-InstallButton 'InstallAll'  ' ElevationShield="yes" Hidden="yes"' $isAll $isUser 'FOUNDUSER' @('<Publish Property="MSIINSTALLPERUSER" Value="{}" />', '<Publish Property="ALLUSERS" Value="1" />')
Write-InstallButton 'InstallUser' ' Default="yes"' $isUser $isAll 'FOUNDMACHINE' @('<Publish Property="ALLUSERS" Value="2" />', '<Publish Property="MSIINSTALLPERUSER" Value="1" />')
L '        <Control Id="Cancel" Type="PushButton" X="304" Y="243" Width="56" Height="17" Cancel="yes" Text="Cancel">'
L '          <Publish Event="SpawnDialog" Value="CancelDlg" />'
L '        </Control>'
L '      </Dialog>'
L ''
foreach ($dlg in 'CancelDlg','ErrorDlg','FatalError','FilesInUse','MsiRMFilesInUse','PrepareDlg','ProgressDlg','ResumeDlg','UserExit','ExitDialog','MaintenanceWelcomeDlg','MaintenanceTypeDlg','VerifyReadyDlg') {
    L "      <DialogRef Id=`"$dlg`" />"
}
L '      <Publish Dialog="ExitDialog" Control="Finish" Event="EndDialog" Value="Return" Order="999" />'
L '      <Publish Dialog="MaintenanceWelcomeDlg" Control="Next" Event="NewDialog" Value="MaintenanceTypeDlg" />'
L '      <Publish Dialog="MaintenanceTypeDlg" Control="RepairButton" Event="NewDialog" Value="VerifyReadyDlg" />'
L '      <Publish Dialog="MaintenanceTypeDlg" Control="RemoveButton" Event="NewDialog" Value="VerifyReadyDlg" />'
L '      <Publish Dialog="MaintenanceTypeDlg" Control="Back" Event="NewDialog" Value="MaintenanceWelcomeDlg" />'
L '      <Publish Dialog="VerifyReadyDlg" Control="Back" Event="NewDialog" Value="MaintenanceTypeDlg" />'
L '      <InstallUISequence>'
L '        <Show Dialog="ScopeDlg" Before="ProgressDlg" Condition="NOT Installed" />'
L '      </InstallUISequence>'
L '    </UI>'
L '    <UIRef Id="WixUI_Common" />'
L '  </Package>'
L '</Wix>'

[IO.File]::WriteAllText($wxsPath, ($sb.ToString() -replace "`r`n","`n" -replace "`n","`r`n"), $utf8Bom)

$proj = @"
<Project Sdk="WixToolset.Sdk/$WixSdkVersion">
  <!-- GENERATED by New-RevitInstaller.ps1. Build with:  dotnet build -c Release  (needs only the .NET SDK + NuGet access; no Visual Studio). -->
  <PropertyGroup>
    <OutputName>$(X $project)</OutputName>
    <OutputType>Package</OutputType>
    <InstallerPlatform>x64</InstallerPlatform>
    <!-- ICE61: same-version upgrades are allowed on purpose (rebuilding 1.0.0 replaces 1.0.0).
         ICE105: the package serves both scopes; for the current user the folder is moved to %APPDATA% (SetDirectory). -->
    <SuppressIces>ICE61;ICE105</SuppressIces>
    <!-- WIX1008: FindRelatedProducts is removed from the UI sequence on purpose (it must run after the scope is chosen). -->
    <SuppressSpecificWarnings>1008</SuppressSpecificWarnings>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="WixToolset.UI.wixext" Version="$WixSdkVersion" />
  </ItemGroup>
</Project>
"@
[IO.File]::WriteAllText($wixproj, ($proj -replace "`r`n","`n" -replace "`n","`r`n"), $utf8Bom)
Write-Host "Wrote Setup\Package.wxs  (UpgradeCode {$upgradeCode}, Version $version, WiX $WixSdkVersion)"
foreach ($code in $related) { Write-Host "  also removes installs of the earlier installer {$code}" }

# ---------------------------------------------------------------- remove the installer projects of earlier versions
foreach ($f in $oldVdprojs) {
    if (Test-Path $f) { Remove-Item $f -Force; Write-Host "Removed the old Visual Studio installer project '$(Split-Path $f -Leaf)' (its UpgradeCode was kept)." }
}
foreach ($d in $oldProjectDirs) {
    if (-not (Test-Path $d)) { continue }
    # only delete what this skill generated; anything else in there is the user's
    $foreign = @(Get-ChildItem $d -Force | Where-Object { $_.Name -notin 'bin','obj','Package.wxs','build.log' -and $_.Extension -ne '.wixproj' })
    if ($foreign.Count) { Write-Warning "Left '$d' in place: it holds files this skill did not create ($($foreign.Name -join ', ')). Delete it by hand when you no longer need them." }
    else { Remove-Item $d -Recurse -Force; Write-Host "Removed the old installer project folder '$(Split-Path $d -Leaf)' (its UpgradeCode was kept)." }
}

# ---------------------------------------------------------------- register in the .sln (listed under 'MSI Installer', never built by the solution build)
if (-not $NoSolutionPatch -and $sln) {
    $s = [IO.File]::ReadAllText($sln.FullName)
    $folder = [regex]::Match($s, 'Project\("\{2150E333-8FDC-42A3-9474-1A3956D46DE8\}"\) = "MSI Installer", "MSI Installer", "(\{[0-9A-Fa-f\-]+\})"')
    if (-not $folder.Success) { throw "Solution folder 'MSI Installer' not found in $($sln.Name)" }
    $changed = $false

    # drop the entries of earlier installer projects: every .vdproj, and the two per-scope .wixproj
    $oldRx = @(
        'Project\("\{54435603-DBB4-11D2-8724-00A0C9A8B90C\}"\) = "[^"]*", "[^"]*\.vdproj", "(\{[0-9A-Fa-f\-]+\})"\r?\nEndProject\r?\n',
        'Project\("\{B7DD6F7E-DEF8-4E67-B5B7-07EF123DB6F0\}"\) = "[^"]*", "[^"]*INSTALLER\\(?:AllUsers|CurrentUser)\\[^"]*\.wixproj", "(\{[0-9A-Fa-f\-]+\})"\r?\nEndProject\r?\n'
    )
    foreach ($rx in $oldRx) {
        foreach ($om in [regex]::Matches($s, $rx)) {
            $s = $s.Replace($om.Value, '')
            $s = [regex]::Replace($s, '(?m)^[ \t]*' + [regex]::Escape($om.Groups[1].Value) + '[^\r\n]*\r?\n', '', 'IgnoreCase')
            $changed = $true
            Write-Host "Removed an old installer entry from $($sln.Name)."
        }
    }

    $rel = "$instDirName\Setup\$project.wixproj"
    if ($s -notmatch [regex]::Escape($rel)) {
        $g = '{' + (NewG) + '}'
        $entry = "Project(`"{B7DD6F7E-DEF8-4E67-B5B7-07EF123DB6F0}`") = `"$project`", `"$rel`", `"$g`"`r`nEndProject`r`n"
        $s = $s -replace '(?m)^Global\r?\n', ($entry + "Global`r`n")
        # ActiveCfg only (no Build.0): the solution build skips the installer; it is built by Build-Installer.ps1 from Release outputs
        $cfg = "`t`t$g.Debug|Any CPU.ActiveCfg = Debug|x64`r`n`t`t$g.Release|Any CPU.ActiveCfg = Release|x64`r`n"
        $s = [regex]::Replace($s, '(GlobalSection\(ProjectConfigurationPlatforms\) = postSolution\r?\n)', { param($m) $m.Value + $cfg })
        $nest = "`t`t$g = $($folder.Groups[1].Value)`r`n"
        $s = [regex]::Replace($s, '(GlobalSection\(NestedProjects\) = preSolution\r?\n)', { param($m) $m.Value + $nest })
        $changed = $true
        Write-Host "Added '$project' to $($sln.Name) (solution folder 'MSI Installer')."
    }
    if ($changed) { [IO.File]::WriteAllText($sln.FullName, $s, $utf8Bom) } else { Write-Host 'Solution already references the installer project.' }
}

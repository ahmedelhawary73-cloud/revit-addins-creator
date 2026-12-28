<#
.SYNOPSIS
  Scaffolds a complete multi-version Revit add-in solution (Revit 2019 -> 2027) + an MSI installer project.

.DESCRIPTION
  Creates   <OutputRoot>\<ProductName>\   (default OutputRoot = <Creator>\OutPut) containing:
    <ProductName>.sln, Directory.Build.props/.targets, README.md, .gitignore
    <Prefix>.SharedProject\   shared project - ALL code (ExtApp, CommandBase, Logger, RevitTx, UI, themes, MultiMethod)
    <Prefix>.<year>           one csproj per Revit year (no classes, no XAML)
    <ProductName> INSTALLER\  the WiX installer project (one MSI: all users or current user; no Visual Studio needed);
                              Build-Installer.ps1 puts the finished MSI into "Final Installers"
  Revit API/UI DLLs are referenced (Private=False) from <Creator>\Revit Api References\<NN>\.

  Every generated add-in has: a log file (%LOCALAPPDATA%\<Vendor>\<Product>\Logs), commands that log and
  report errors (CommandBase), and RevitTx so each command is ONE Ctrl+Z.

.PARAMETER ProductName   Add-in name. Becomes the output sub-folder, bundle name, MSI product name, ribbon panel.
.PARAMETER Vendor        Company / author name (manufacturer, log folder). REQUIRED - ask the user.
.PARAMETER TabName       Ribbon tab for the add-in's panel (default 'Add-Ins', Revit's own tab). Ask the user. 'Analyze' or any custom
                         name also works; an existing tab is reused, a missing custom tab is created.
.PARAMETER VendorId      Autodesk VendorId, up to 4 letters recommended (default: first 4 letters of Vendor).
.PARAMETER ContactEmail  Support e-mail (PackageContents, installer). Optional.
.PARAMETER Website       Support URL (PackageContents, installer). Optional.
.PARAMETER UiType        None | Window (modal) | Modeless | Dockable   (default Window)
.PARAMETER Theme         Auto (light + dark, follows Revit/Windows) | Light | Dark   (default Auto)
.PARAMETER Version       Add-in version (default 1.0.0).
.PARAMETER AssemblyName  Output DLL name, identical for every Revit year (default: PascalCase ProductName).
.PARAMETER RootNamespace Root namespace (default: PascalCase ProductName).
.PARAMETER OutputRoot    Parent folder for new add-ins (default <Creator>\OutPut).
.PARAMETER RevitRefsDir  Folder with the 19..27 sub-folders of Revit DLLs (default <Creator>\Revit Api References).
.PARAMETER Years         Revit years to include (default: every year that has RevitAPI.dll + RevitAPIUI.dll in the references).
.PARAMETER SkipInstaller Do not generate the installer projects.
.PARAMETER Build         Build Debug + Release for every year after scaffolding (no deploy to Revit).
.PARAMETER Force         Allow writing into an existing, non-empty target folder.

.EXAMPLE
  .\New-RevitAddin.ps1 -ProductName "Sheet Tools" -Vendor "Acme BIM" -ContactEmail support@acme.example -UiType Dockable -Theme Auto -Build
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProductName,
    [Parameter(Mandatory)][string]$Vendor,
    [string]$TabName = 'Add-Ins',
    [string]$VendorId,
    [string]$ContactEmail = '',
    [string]$Website = '',
    [ValidateSet('None','Window','Modeless','Dockable')][string]$UiType = 'Window',
    [ValidateSet('Auto','Light','Dark')][string]$Theme = 'Auto',
    [string]$Version = '1.0.0',
    [string]$AssemblyName,
    [string]$RootNamespace,
    [string]$OutputRoot,
    [string]$RevitRefsDir,
    [string[]]$Years,
    [switch]$SkipInstaller,
    [switch]$Build,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
if ($Years) { $Years = @($Years | ForEach-Object { "$_" -split '[,;\s]+' } | Where-Object { $_ } | ForEach-Object { [int]$_ }) }   # accepts 2024,2025 / "2024,2025" / 2024 2025
Set-StrictMode -Version 2

# ---------------------------------------------------------------- paths
$skillRoot   = Split-Path $PSScriptRoot -Parent                                  # ...\skills\create-revit-addin
$creatorRoot = (Resolve-Path (Join-Path $skillRoot '..\..\..')).Path             # Revit Add-Ins Creator
$tplDir      = Join-Path $skillRoot 'templates'
if (-not $OutputRoot)   { $OutputRoot   = Join-Path $creatorRoot 'OutPut' }
if (-not $RevitRefsDir) { $RevitRefsDir = Join-Path $creatorRoot 'Revit Api References' }

# ---------------------------------------------------------------- validation
$ProductName = $ProductName.Trim(); $Vendor = $Vendor.Trim()
if ($ProductName -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.\-]*$') { throw "ProductName '$ProductName' may only contain letters, digits, space, '_', '-' and '.'" }
if ($Vendor   -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.\-]*$')    { throw "Vendor '$Vendor' may only contain letters, digits, space, '_', '-' and '.'" }
# ribbon tab: the API can add panels only to Add-Ins, Analyze and custom tabs - not to Revit's other built-in tabs
$TabName = $TabName.Trim()
if (-not $TabName -or ($TabName -replace '[ \-]', '') -eq 'addins') { $TabName = 'Add-Ins' }
elseif ($TabName -eq 'analyze') { $TabName = 'Analyze' }
if ($TabName -notmatch '^[^"\\<>\r\n\t]{1,64}$') { throw "TabName '$TabName' may not contain quotes, backslashes or < >, and is limited to 64 characters" }
$reservedTabs = 'File','Architecture','Structure','Steel','Precast','Systems','Insert','Annotate','Massing & Site','Massing and Site','Collaborate','View','Manage','Modify'
if ($reservedTabs -contains $TabName) { throw "'$TabName' is a built-in Revit tab: the Revit API cannot add panels to it. Use 'Add-Ins', 'Analyze' or a custom tab name." }
if (-not $VendorId) { $VendorId = (($Vendor -replace '[^A-Za-z0-9]','').ToUpperInvariant()); if ($VendorId.Length -gt 4) { $VendorId = $VendorId.Substring(0,4) } }
if ($VendorId -notmatch '^[A-Za-z0-9]{1,16}$')               { throw "VendorId '$VendorId' must be alphanumeric" }
if ($Version  -notmatch '^\d+\.\d+\.\d+(\.\d+)?$')           { throw "Version '$Version' must look like 1.0.0" }
if ($ContactEmail -and $ContactEmail -notmatch '^[^@\s<>&"]+@[^@\s<>&"]+\.[^@\s<>&"]+$') { throw "ContactEmail '$ContactEmail' is not a valid e-mail address" }
if ($Website -and $Website -notmatch '^https?://[^\s<>"]+$') { throw "Website '$Website' must start with http:// or https://" }

$pascal = (($ProductName -split '[^A-Za-z0-9]+') | Where-Object { $_ } | ForEach-Object { $_.Substring(0,1).ToUpperInvariant() + $_.Substring(1) }) -join ''
if ($pascal -match '^\d') { $pascal = '_' + $pascal }
if (-not $AssemblyName)  { $AssemblyName  = $pascal }
if (-not $RootNamespace) { $RootNamespace = $pascal }
$prefix = "$pascal.Revit"

$dest = Join-Path $OutputRoot $ProductName
# PROGRESS.md is the agents' record, written before scaffolding: it does not make the folder 'used' and is never overwritten
if ((Test-Path $dest) -and (Get-ChildItem $dest -Force | Where-Object { $_.Name -ne 'PROGRESS.md' } | Select-Object -First 1) -and -not $Force) {
    throw "Target folder '$dest' already exists and is not empty. Pick another name or pass -Force."
}
if ($dest -like "$($RevitRefsDir)*") { throw 'Target folder must not be inside the Revit Api References folder.' }

# ---------------------------------------------------------------- pre-flight
Write-Host '== Pre-flight ==' -ForegroundColor Cyan
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'The .NET SDK was not found. Run .\tools\Test-Prerequisites.ps1 for the fix.' }
$sdks = & dotnet --list-sdks
if (-not ($sdks | Where-Object { $_ -match '^(1\d)\.' })) { throw "A .NET SDK >= 10 is required (needed for net10.0-windows). Installed:`n$sdks" }
$sdks | ForEach-Object { Write-Host "  SDK $_" }

if (-not (Test-Path $RevitRefsDir)) {
    throw "Revit references folder not found: '$RevitRefsDir'. Run .claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1 (copies the DLLs from your installed Revit versions) or pass -RevitRefsDir."
}
function Has-Refs([int]$y) {
    $yy = '{0:00}' -f ($y - 2000)
    (Test-Path (Join-Path $RevitRefsDir "$yy\RevitAPI.dll")) -and (Test-Path (Join-Path $RevitRefsDir "$yy\RevitAPIUI.dll"))
}
if (-not $Years) { $Years = @(2019..2027 | Where-Object { Has-Refs $_ }) }
if (-not $Years -or $Years.Count -eq 0) { throw "No Revit reference DLLs found under '$RevitRefsDir'. Run Get-RevitReferences.ps1 first." }
$Years = @($Years | Sort-Object)
$missing = @($Years | Where-Object { -not (Has-Refs $_) })
if ($missing) { throw "Missing RevitAPI.dll / RevitAPIUI.dll for: $($missing -join ', ') under '$RevitRefsDir'" }
Write-Host "  Revit references OK for: $($Years -join ', ')   ($RevitRefsDir)"
$yearRange = if ($Years.Count -eq 1) { "$($Years[0])" } else { "$($Years[0]) - $($Years[-1])" }

# ---------------------------------------------------------------- helpers
$utf8 = New-Object System.Text.UTF8Encoding($false)
$utf8Bom = New-Object System.Text.UTF8Encoding($true)
function NewGuid { [guid]::NewGuid().ToString().ToUpperInvariant() }
function Xml([string]$s) { [System.Security.SecurityElement]::Escape($s) }

# portable reference path: relative to the generated add-in folder when possible
$rvtDirValue = $RevitRefsDir
try {
    $rel = [Uri]::UnescapeDataString((New-Object Uri(($dest.TrimEnd('\') + '\'))).MakeRelativeUri((New-Object Uri(($RevitRefsDir.TrimEnd('\') + '\')))).ToString())
    if ($rel -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*:') { $rvtDirValue = '$(MSBuildThisFileDirectory)' + ($rel.TrimEnd('/') -replace '/','\') }
} catch { }

$sharedGuid  = '{' + (NewGuid) + '}'
$addinGuid   = NewGuid
$productCode = NewGuid
$paneGuid    = (NewGuid).ToLowerInvariant()

$vendorDescription = $Vendor
if ($Website)         { $vendorDescription += ', ' + $Website }
elseif ($ContactEmail) { $vendorDescription += ', ' + $ContactEmail }
$contact = if ($ContactEmail -and $Website) { "$ContactEmail, $Website" } elseif ($ContactEmail) { $ContactEmail } elseif ($Website) { $Website } else { '-' }

$tokens = @{
    PRODUCT            = $ProductName
    ASSEMBLY           = $AssemblyName
    NAMESPACE          = $RootNamespace
    VENDOR             = $Vendor
    TABNAME            = $TabName
    TABNAME_XML        = (Xml $TabName)
    VENDORID           = $VendorId
    VENDOR_DESCRIPTION = (Xml $vendorDescription)
    VERSION            = $Version
    EMAIL              = (Xml $ContactEmail)
    WEBSITE            = (Xml $Website)
    CONTACT            = (Xml $contact)
    UITYPE             = $UiType
    THEME              = $Theme
    PREFIX             = $prefix
    SHARED_GUID        = $sharedGuid
    ADDIN_GUID         = $addinGuid
    PRODUCT_CODE       = $productCode
    PANE_GUID          = $paneGuid
    RVT_DIR            = $rvtDirValue
    YEAR_RANGE         = $yearRange
}

function Expand-Tokens([string]$text, [hashtable]$extra) {
    $map = @{}; $tokens.GetEnumerator() | ForEach-Object { $map[$_.Key] = $_.Value }
    if ($extra) { $extra.GetEnumerator() | ForEach-Object { $map[$_.Key] = $_.Value } }
    return [regex]::Replace($text, '__([A-Z0-9_]+?)__', {
        param($m)
        $k = $m.Groups[1].Value
        if ($map.ContainsKey($k)) { return [string]$map[$k] } else { return $m.Value }
    })
}

function Write-File([string]$path, [string]$text, [switch]$Bom, [switch]$Crlf) {
    $dir = Split-Path $path -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if ($Crlf) { $text = ($text -replace "`r`n","`n") -replace "`n","`r`n" }
    $enc = if ($Bom) { $utf8Bom } else { $utf8 }
    [IO.File]::WriteAllText($path, $text, $enc)
}

function From-Template([string]$tplName, [string]$target, [hashtable]$extra, [switch]$Crlf) {
    $raw = [IO.File]::ReadAllText((Join-Path $tplDir $tplName))
    Write-File $target (Expand-Tokens $raw $extra) -Crlf:$Crlf
}

function Get-Tfm([int]$year) {
    if ($year -le 2024) { 'net48' } elseif ($year -le 2026) { 'net8.0-windows' } else { 'net10.0-windows' }
}

# ---------------------------------------------------------------- 1. root files
Write-Host "== Creating $dest ==" -ForegroundColor Cyan
Write-Host "  UI: $UiType   Theme: $Theme   Vendor: $Vendor ($VendorId)   Ribbon tab: $TabName"
New-Item -ItemType Directory -Path $dest -Force | Out-Null
From-Template 'Directory.Build.props.tmpl'   (Join-Path $dest 'Directory.Build.props')
From-Template 'Directory.Build.targets.tmpl' (Join-Path $dest 'Directory.Build.targets')
From-Template 'README.md.tmpl'               (Join-Path $dest 'README.md')
if (-not (Test-Path (Join-Path $dest 'PROGRESS.md'))) { From-Template 'PROGRESS.md.tmpl' (Join-Path $dest 'PROGRESS.md') }
From-Template 'gitignore.tmpl'               (Join-Path $dest '.gitignore')

# ---------------------------------------------------------------- 2. shared project
$sh = Join-Path $dest "$prefix.SharedProject"
From-Template 'shproj.tmpl'             (Join-Path $sh "$prefix.SharedProject.shproj")
From-Template 'addin.tmpl'              (Join-Path $sh "app\$ProductName.addin")
From-Template 'MultiMethod.cs.tmpl'     (Join-Path $sh 'Revit\MultiMethod.cs')
From-Template 'CommandBase.cs.tmpl'     (Join-Path $sh 'app\CommandBase.cs')
From-Template 'RibbonBuilder.cs.tmpl'   (Join-Path $sh 'app\RibbonBuilder.cs')   # reuses an existing ribbon tab / panel
From-Template 'Logger.cs.tmpl'          (Join-Path $sh 'Core\Logger.cs')
From-Template 'RevitTx.cs.tmpl'         (Join-Path $sh 'Core\RevitTx.cs')
From-Template 'SvgRenderer.cs.tmpl'     (Join-Path $sh 'Core\SvgRenderer.cs')    # ribbon icons are SVG designs, drawn at startup
From-Template 'SvgIcon.cs.tmpl'         (Join-Path $sh 'Core\SvgIcon.cs')
From-Template 'EmbeddedAssemblies.cs.tmpl' (Join-Path $sh 'Core\EmbeddedAssemblies.cs')   # the add-in ships as one DLL
From-Template 'EmbeddedFiles.cs.tmpl'      (Join-Path $sh 'Core\EmbeddedFiles.cs')
New-Item -ItemType Directory -Force -Path (Join-Path $sh 'Embedded resource'), (Join-Path $sh 'Resources') | Out-Null
Write-File (Join-Path $sh 'Embedded resource\.gitkeep') ''

$hasUi = $UiType -ne 'None'
$extraMembers = ''; $paneReg = ''; $buttons = ''
switch ($UiType) {
    'None' {
        From-Template 'HelloCommand.None.cs.tmpl' (Join-Path $sh 'app\HelloCommand.cs')
    }
    'Window' {
        From-Template 'HelloCommand.Window.cs.tmpl' (Join-Path $sh 'app\HelloCommand.cs')
        From-Template 'RevitActionHandler.cs.tmpl' (Join-Path $sh 'Core\RevitActionHandler.cs')   # MainWindow shares its constructor with the modeless variant
        From-Template 'MainWindow.xaml.tmpl'    (Join-Path $sh 'UI\MainWindow.xaml')
        From-Template 'MainWindow.xaml.cs.tmpl' (Join-Path $sh 'UI\MainWindow.xaml.cs')
    }
    'Modeless' {
        From-Template 'HelloCommand.Modeless.cs.tmpl' (Join-Path $sh 'app\HelloCommand.cs')
        From-Template 'MainWindow.xaml.tmpl'    (Join-Path $sh 'UI\MainWindow.xaml')
        From-Template 'MainWindow.xaml.cs.tmpl' (Join-Path $sh 'UI\MainWindow.xaml.cs')
        From-Template 'RevitActionHandler.cs.tmpl' (Join-Path $sh 'Core\RevitActionHandler.cs')
    }
    'Dockable' {
        From-Template 'ShowPanelCommand.cs.tmpl' (Join-Path $sh 'app\ShowPanelCommand.cs')
        From-Template 'PaneProvider.cs.tmpl'     (Join-Path $sh 'UI\PaneProvider.cs')
        From-Template 'PanelHostWindow.cs.tmpl'  (Join-Path $sh 'UI\PanelHostWindow.cs')
        From-Template 'MainPanel.xaml.tmpl'      (Join-Path $sh 'UI\MainPanel.xaml')
        From-Template 'MainPanel.xaml.cs.tmpl'   (Join-Path $sh 'UI\MainPanel.xaml.cs')
        From-Template 'RevitActionHandler.cs.tmpl' (Join-Path $sh 'Core\RevitActionHandler.cs')
        $extraMembers = "`r`n        /// <summary>Runs Revit API code on behalf of the dockable panel (ExternalEvent).</summary>`r`n        public static RevitActionHandler ActionHandler { get; private set; }`r`n"
        $paneReg = @"

                // Dockable panel: can only be registered while Revit starts (and only once per session).
                // ShowPanelCommand falls back to a normal window when this did not happen (Add-In Manager).
                ActionHandler = RevitActionHandler.Create();
                var panelContent = new MainPanel(ActionHandler);
                try { application.RegisterDockablePane(PaneIds.MainPane, ProductName, new PaneProvider(panelContent)); }
                catch (Exception ex) { Logger.Warn("The dockable pane was not registered: " + ex.Message); }

"@
    }
}
if ($hasUi) {
    From-Template 'ThemeManager.cs.tmpl' (Join-Path $sh 'UI\Themes\ThemeManager.cs')
    From-Template 'Light.xaml.tmpl'      (Join-Path $sh 'UI\Themes\Light.xaml')
    From-Template 'Dark.xaml.tmpl'       (Join-Path $sh 'UI\Themes\Dark.xaml')
    From-Template 'Styles.xaml.tmpl'     (Join-Path $sh 'UI\Themes\Styles.xaml')
}
if ($UiType -eq 'Dockable') {
    $buttons = @"
                AddButton(panel, new PushButtonData(
                    "ShowPanelCommand", "Show\nPanel", AssemblyPath, typeof(ShowPanelCommand).FullName)
                {
                    ToolTip = "Show or hide the " + ProductName + " panel"
                }, "main");
"@
} else {
    $buttons = @"
                AddButton(panel, new PushButtonData(
                    "HelloCommand", "Hello", AssemblyPath, typeof(HelloCommand).FullName)
                {
                    ToolTip = "Show " + ProductName + " information for Revit " + MultiMethod.RevitYear
                }, "main");
"@
}
# UI add-ins expose ONE command that opens the whole UI (the "Open log" button lives inside the UI).
# Only add-ins without UI get a separate Open Log command + ribbon button.
$openLogButton = ''
if ($UiType -eq 'None') {
    From-Template 'OpenLogCommand.cs.tmpl' (Join-Path $sh 'app\OpenLogCommand.cs')
    $openLogButton = @"
                AddButton(panel, new PushButtonData(
                    "OpenLogCommand", "Open\nLog", AssemblyPath, typeof(OpenLogCommand).FullName)
                {
                    ToolTip = "Open the folder with the " + ProductName + " log files"
                }, "open-log");
"@
}
From-Template 'ExtApp.cs.tmpl' (Join-Path $sh 'app\ExtApp.cs') @{ EXTRA_MEMBERS = $extraMembers; PANE_REGISTRATION = $paneReg; BUTTONS = $buttons; OPENLOG_BUTTON = $openLogButton }

# minimal projitems; Sync-SharedProject.ps1 fills it in below
Write-File (Join-Path $sh "$prefix.SharedProject.projitems") @"
<?xml version="1.0" encoding="utf-8"?>
<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <PropertyGroup>
    <HasSharedItems>true</HasSharedItems>
    <SharedGUID>$sharedGuid</SharedGUID>
  </PropertyGroup>
  <PropertyGroup Label="Configuration">
    <Import_RootNamespace>$RootNamespace</Import_RootNamespace>
  </PropertyGroup>
</Project>
"@

# PackageContents.xml : one <Components> block per year
$companyAttrs = "Name=`"$(Xml $Vendor)`""
if ($Website)      { $companyAttrs += " Url=`"$(Xml $Website)`"" }
if ($ContactEmail) { $companyAttrs += " Email=`"$(Xml $ContactEmail)`"" }
$pc = New-Object System.Text.StringBuilder
[void]$pc.AppendLine('<?xml version="1.0" encoding="utf-8"?>')
[void]$pc.AppendLine('<ApplicationPackage')
[void]$pc.AppendLine('    SchemaVersion="1.0"')
[void]$pc.AppendLine("    AppVersion=`"$Version`"")
[void]$pc.AppendLine("    ProductCode=`"$productCode`"")
[void]$pc.AppendLine("    Name=`"$ProductName`"")
[void]$pc.AppendLine("    Description=`"$ProductName Revit Add-in`"")
[void]$pc.AppendLine("    Icon=`"./Contents/$ProductName-LOGO.ico`">")
[void]$pc.AppendLine('')
[void]$pc.AppendLine("  <CompanyDetails $companyAttrs />")
foreach ($y in $Years) {
    [void]$pc.AppendLine('')
    [void]$pc.AppendLine("  <!-- Revit $y -->")
    [void]$pc.AppendLine("  <Components Description=`"$ProductName for Revit $y`">")
    [void]$pc.AppendLine('    <RuntimeRequirements OS="Win64" Platform="Revit"')
    [void]$pc.AppendLine("                         SeriesMin=`"R$y`" SeriesMax=`"R$y`" />")
    [void]$pc.AppendLine("    <ComponentEntry AppName=`"$ProductName`"")
    [void]$pc.AppendLine("                    Version=`"$Version`"")
    [void]$pc.AppendLine("                    ModuleName=`"./Contents/$y/$ProductName.addin`"")
    [void]$pc.AppendLine("                    AppDescription=`"$ProductName Revit Add-in`"")
    [void]$pc.AppendLine('                    LoadOnRevitStartup="True"')
    [void]$pc.AppendLine('                    LoadOnCommandInvocation="False" />')
    [void]$pc.AppendLine('  </Components>')
}
[void]$pc.AppendLine('</ApplicationPackage>')
Write-File (Join-Path $sh 'app\PackageContents.xml') $pc.ToString()

# icons: SVG designs (the ribbon draws them at startup - no PNG/ICO files for buttons). The two placeholders below are
# meant to be replaced by real artwork: edit Resources\Icons\*.svg (flat shapes only, see core\SvgRenderer.cs).
$palette = @('#1F6FEB','#2DA44E','#BF3989','#D29922','#8250DF','#0E8A8A')
$color = $palette[[math]::Abs($ProductName.GetHashCode()) % $palette.Count]
$iconDir = Join-Path $sh 'Resources\Icons'
New-Item -ItemType Directory -Force -Path $iconDir | Out-Null
Write-File (Join-Path $iconDir 'main.svg') @"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">
  <!-- Placeholder ribbon icon of "$(Xml $ProductName)" - replace with your own design (32 x 32 grid, flat shapes). -->
  <rect x="2" y="2" width="28" height="28" rx="6" fill="$color"/>
  <path d="M9 17 L14 22 L23 11" fill="none" stroke="#FFFFFF" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
"@
if ($UiType -eq 'None') {
    Write-File (Join-Path $iconDir 'open-log.svg') @"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">
  <!-- Ribbon icon of the Open Log button: a page with text lines. -->
  <path d="M8 3 H20 L26 9 V29 H8 Z" fill="#F3F4F6" stroke="#4B5563" stroke-width="2" stroke-linejoin="round"/>
  <path d="M12 15 H22 M12 20 H22 M12 25 H18" fill="none" stroke="#4B5563" stroke-width="1.8" stroke-linecap="round"/>
</svg>
"@
}
# the bundle / Add-Remove-Programs logo (.ico, required by Autodesk and Windows Installer) is drawn from the same main.svg
try {
    & (Join-Path $PSScriptRoot 'New-IconFromSvg.ps1') -Svg (Join-Path $iconDir 'main.svg') -Ico (Join-Path $sh "Resources\$ProductName-LOGO.ico")
} catch { Write-Warning "Could not draw the logo .ico from main.svg: $($_.Exception.Message). Run New-IconFromSvg.ps1 manually after fixing the SVG." }

# ---------------------------------------------------------------- 3. version projects
$packagesByTfm = @{
    'net8.0-windows'  = @('System.Drawing.Common|9.0.9', 'System.Management|8.0.0')
    'net10.0-windows' = @('System.Management|10.0.0')   # System.Drawing.Common is part of the net10 WindowsDesktop framework (NU1510 if referenced)
}
foreach ($y in $Years) {
    $yy  = '{0:00}' -f ($y - 2000)
    $tfm = Get-Tfm $y
    $refs = @()
    foreach ($name in 'RevitAPI','RevitAPIUI','AdWindows','UIFramework') {
        if (Test-Path (Join-Path $RevitRefsDir "$yy\$name.dll")) {
            $refs += "    <Reference Include=`"$name`">`n      <HintPath>`$(RvtDllDir)\$yy\$name.dll</HintPath>`n      <Private>False</Private>`n    </Reference>"
        }
    }
    $extra = @{ YEAR = "$y"; YY = $yy; TFM = $tfm; REFS = ($refs -join "`n") }
    if ($tfm -eq 'net48') {
        $tpl = 'csproj.net48.tmpl'
    } else {
        $tpl = 'csproj.modern.tmpl'
        $extra.PACKAGES = (($packagesByTfm[$tfm] | ForEach-Object { $n,$v = $_ -split '\|'; "    <PackageReference Include=`"$n`" Version=`"$v`" />" }) -join "`n")
    }
    From-Template $tpl (Join-Path $dest "$prefix.$y\$prefix.$y.csproj") $extra
    Write-Host "  $prefix.$y  ($tfm)"
}

# ---------------------------------------------------------------- 4. sync projitems
& (Join-Path $PSScriptRoot 'Sync-SharedProject.ps1') -SolutionRoot $dest

# ---------------------------------------------------------------- 5. solution file
$T_SHARED = '{D954291E-2A0B-460D-934E-DC6B0785DB48}'
$T_CSPROJ = '{9A19103F-16F7-4668-BE54-9A1E7A4F7556}'
$T_FOLDER = '{2150E333-8FDC-42A3-9474-1A3956D46DE8}'
$mvFolderGuid  = '{' + (NewGuid) + '}'
$msiFolderGuid = '{' + (NewGuid) + '}'
$projGuids = @{}; foreach ($y in $Years) { $projGuids[$y] = '{' + (NewGuid) + '}' }

$s = New-Object System.Text.StringBuilder
[void]$s.AppendLine('')
[void]$s.AppendLine('Microsoft Visual Studio Solution File, Format Version 12.00')
[void]$s.AppendLine('# Visual Studio Version 17')
[void]$s.AppendLine('VisualStudioVersion = 17.0.31903.59')
[void]$s.AppendLine('MinimumVisualStudioVersion = 10.0.40219.1')
[void]$s.AppendLine("Project(`"$T_FOLDER`") = `"MV Folders`", `"MV Folders`", `"$mvFolderGuid`"")
[void]$s.AppendLine('EndProject')
[void]$s.AppendLine("Project(`"$T_FOLDER`") = `"MSI Installer`", `"MSI Installer`", `"$msiFolderGuid`"")
[void]$s.AppendLine('EndProject')
[void]$s.AppendLine("Project(`"$T_SHARED`") = `"$prefix.SharedProject`", `"$prefix.SharedProject\$prefix.SharedProject.shproj`", `"$sharedGuid`"")
[void]$s.AppendLine('EndProject')
foreach ($y in $Years) {
    [void]$s.AppendLine("Project(`"$T_CSPROJ`") = `"$prefix.$y`", `"$prefix.$y\$prefix.$y.csproj`", `"$($projGuids[$y])`"")
    [void]$s.AppendLine('EndProject')
}
[void]$s.AppendLine('Global')
[void]$s.AppendLine("`tGlobalSection(SharedMSBuildProjectFiles) = preSolution")
[void]$s.AppendLine("`t`t$prefix.SharedProject\$prefix.SharedProject.projitems*$($sharedGuid.ToLowerInvariant())*SharedItemsImports = 13")
foreach ($y in $Years) {
    [void]$s.AppendLine("`t`t$prefix.SharedProject\$prefix.SharedProject.projitems*$($projGuids[$y].ToLowerInvariant())*SharedItemsImports = 5")
}
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine("`tGlobalSection(SolutionConfigurationPlatforms) = preSolution")
[void]$s.AppendLine("`t`tDebug|Any CPU = Debug|Any CPU")
[void]$s.AppendLine("`t`tRelease|Any CPU = Release|Any CPU")
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine("`tGlobalSection(ProjectConfigurationPlatforms) = postSolution")
foreach ($y in $Years) {
    $g = $projGuids[$y]
    foreach ($c in 'Debug','Release') {
        [void]$s.AppendLine("`t`t$g.$c|Any CPU.ActiveCfg = $c|Any CPU")
        [void]$s.AppendLine("`t`t$g.$c|Any CPU.Build.0 = $c|Any CPU")
    }
}
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine("`tGlobalSection(SolutionProperties) = preSolution")
[void]$s.AppendLine("`t`tHideSolutionNode = FALSE")
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine("`tGlobalSection(NestedProjects) = preSolution")
foreach ($y in $Years) { [void]$s.AppendLine("`t`t$($projGuids[$y]) = $mvFolderGuid") }
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine("`tGlobalSection(ExtensibilityGlobals) = postSolution")
[void]$s.AppendLine("`t`tSolutionGuid = {$(NewGuid)}")
[void]$s.AppendLine("`tEndGlobalSection")
[void]$s.AppendLine('EndGlobal')
Write-File (Join-Path $dest "$ProductName.sln") $s.ToString() -Bom -Crlf
Write-Host "  $ProductName.sln"

# ---------------------------------------------------------------- 6. conventions + optional build
& (Join-Path $PSScriptRoot 'Test-AddinConventions.ps1') -SolutionRoot $dest
if ($LASTEXITCODE -ne 0) { throw 'Convention check failed on the freshly generated add-in.' }

if ($Build) {
    Write-Host '== Building all versions (no deploy) ==' -ForegroundColor Cyan
    & (Join-Path $PSScriptRoot 'Build-AllVersions.ps1') -SolutionRoot $dest -Years $Years -CheckSymbols
    if ($LASTEXITCODE -ne 0) { throw 'Build failed - see output above.' }
}

# ---------------------------------------------------------------- 7. installer project
if (-not $SkipInstaller) {
    Write-Host '== Generating the installer project ==' -ForegroundColor Cyan
    $inst = Join-Path $skillRoot '..\build-revit-installer\scripts\New-RevitInstaller.ps1'
    & $inst -SolutionRoot $dest -Years $Years
}

Write-Host ''
Write-Host "DONE: $dest" -ForegroundColor Green

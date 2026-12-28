<#
.SYNOPSIS
  Renders a window / panel XAML of a built add-in to PNG images (light and dark), outside Revit.

.DESCRIPTION
  Loads the add-in DLL, parses the XAML (x:Class and event handlers are stripped so no code-behind or Revit is
  needed), applies the add-in's own ThemeManager (Light and Dark) and saves <name>-Light.png / <name>-Dark.png.
  Use it to compare the REAL layout with the UI preview the user approved, and to show the user the result.

  Limits: controls that are filled by code-behind or by Revit data (status text, lists, drawings) are empty;
  set them yourself in a copy of this script if they matter. It does not start Revit.

.PARAMETER Dll     A built add-in DLL (any year built for .NET Framework, e.g. <Prefix>.2019\bin\Debug\net48\<Assembly>.dll).
.PARAMETER Xaml    The window / UserControl XAML file in the shared project (e.g. ...\UI\MainWindow.xaml).
.PARAMETER OutDir  Output folder (default: %TEMP%\xaml-render).
.PARAMETER Width   Content width in pixels (default 380). The height follows the content.

.EXAMPLE
  .\Render-Xaml.ps1 -Dll "OutPut\My Addin\MyAddin.Revit.2019\bin\Debug\net48\MyAddin.dll" -Xaml "OutPut\My Addin\MyAddin.Revit.SharedProject\UI\MainWindow.xaml"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Dll,
    [Parameter(Mandatory)][string]$Xaml,
    [string]$OutDir = (Join-Path $env:TEMP 'xaml-render'),
    [int]$Width = 380
)

# WPF needs an STA thread: relaunch once if necessary
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    & powershell.exe -NoProfile -STA -File $PSCommandPath -Dll $Dll -Xaml $Xaml -OutDir $OutDir -Width $Width
    exit $LASTEXITCODE
}

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Dll = (Resolve-Path $Dll).Path
$Xaml = (Resolve-Path $Xaml).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$asm = [Reflection.Assembly]::LoadFrom($Dll)
# Some add-in types reference RevitAPI*.dll, which cannot load outside Revit: keep the types that did load.
try { $types = $asm.GetTypes() }
catch [Reflection.ReflectionTypeLoadException] { $types = $_.Exception.Types | Where-Object { $_ } }
$tm = $types | Where-Object { $_.Name -eq 'ThemeManager' } | Select-Object -First 1
# third-party DLLs are embedded in the add-in DLL: let it load them (XAML may use their controls)
$emb = $types | Where-Object { $_.Name -eq 'EmbeddedAssemblies' } | Select-Object -First 1
if ($emb) { $emb.GetMethod('Register').Invoke($null, $null) }
$modeT = $types | Where-Object { $_.Name -eq 'ThemeMode' } | Select-Object -First 1

$text = [IO.File]::ReadAllText($Xaml)
$text = $text -replace 'x:Class="[^"]*"', '' -replace '\s(Click|Checked|Unchecked|TextChanged|ValueChanged|SelectionChanged|Loaded|MouseDown|PreviewMouseDown|KeyDown)="[^"]*"', ''
$name = [IO.Path]::GetFileNameWithoutExtension($Xaml)

$modes = if ($tm -and $modeT) { @('Light', 'Dark') } else { @('Light') }
if (-not $tm) { Write-Warning 'No ThemeManager in the DLL: rendering without a theme.' }

foreach ($mode in $modes) {
    if ($tm) { $tm.GetProperty('Mode').SetValue($null, [Enum]::Parse($modeT, $mode)) }

    $root = [Windows.Markup.XamlReader]::Parse($text)
    $content = $root
    if ($root -is [Windows.Window]) { $content = $root.Content; $root.Content = $null }

    $border = New-Object Windows.Controls.Border
    $border.Child = $content
    if ($tm) {
        $border.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'Theme.Background')
        $tm.GetMethod('Apply').Invoke($null, @(, $border.PSObject.BaseObject))
    } else {
        $border.Background = [Windows.Media.Brushes]::White
    }

    $border.Measure([Windows.Size]::new($Width, [double]::PositiveInfinity))
    $height = [int][Math]::Ceiling($border.DesiredSize.Height) + 4
    $border.Measure([Windows.Size]::new($Width, $height))
    $border.Arrange([Windows.Rect]::new(0, 0, $Width, $height))
    $border.UpdateLayout()

    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap $Width, $height, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($border)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $png = Join-Path $OutDir "$name-$mode.png"
    $fs = [IO.File]::Create($png)
    $enc.Save($fs)
    $fs.Close()
    Write-Host "Rendered $mode ($Width x $height): $png"
}

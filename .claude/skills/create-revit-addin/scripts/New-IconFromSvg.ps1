<#
.SYNOPSIS
  Draws an SVG icon design into a multi-size .ico (16 - 256 px) - so the bundle / installer logo comes from the same SVG
  as the ribbon icons. No image editor and no extra tools: it compiles the add-in's own SvgRenderer template (WPF).

.DESCRIPTION
  Ribbon icons of every add-in are SVG designs (Resources\Icons\*.svg). Autodesk's PackageContents.xml and the MSI's
  Add/Remove Programs entry need a real .ico file; this script produces it from the main SVG, so there is ONE design source.

.PARAMETER Svg  Path of the .svg file (supported subset: see templates\SvgRenderer.cs.tmpl).
.PARAMETER Ico  Path of the .ico to write.

.EXAMPLE
  .\New-IconFromSvg.ps1 -Svg "OutPut\My Addin\MyAddin.Revit.SharedProject\Resources\Icons\main.svg" -Ico "OutPut\My Addin\MyAddin.Revit.SharedProject\Resources\My Addin-LOGO.ico"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Svg,
    [Parameter(Mandatory)][string]$Ico
)

$ErrorActionPreference = 'Stop'
$Svg = (Resolve-Path $Svg).Path
$Ico = [IO.Path]::GetFullPath($Ico)
$tmpl = Join-Path $PSScriptRoot '..\templates\SvgRenderer.cs.tmpl'
$renderer = [IO.File]::ReadAllText($tmpl).Replace('__NAMESPACE__', 'SvgIcoTool')

$tool = @'
namespace SvgIcoTool
{
    public static class SvgToIco
    {
        private static readonly int[] Sizes = new int[] { 16, 24, 32, 48, 64, 128, 256 };

        public static void Convert(string svgText, string icoPath)
        {
            System.Exception error = null;
            var thread = new System.Threading.Thread(delegate ()
            {
                try { Write(svgText, icoPath); }
                catch (System.Exception ex) { error = ex; }
            });
            thread.SetApartmentState(System.Threading.ApartmentState.STA);   // WPF drawing needs an STA thread
            thread.Start();
            thread.Join();
            if (error != null) throw new System.InvalidOperationException(error.Message, error);
        }

        private static void Write(string svgText, string icoPath)
        {
            var pngs = new System.Collections.Generic.List<byte[]>();
            foreach (int size in Sizes)
            {
                System.Windows.Media.Imaging.BitmapSource bmp = SvgRenderer.Render(svgText, size);
                var enc = new System.Windows.Media.Imaging.PngBitmapEncoder();
                enc.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(bmp));
                using (var ms = new System.IO.MemoryStream()) { enc.Save(ms); pngs.Add(ms.ToArray()); }
            }
            using (var fs = System.IO.File.Create(icoPath))
            using (var w = new System.IO.BinaryWriter(fs))
            {
                w.Write((ushort)0); w.Write((ushort)1); w.Write((ushort)Sizes.Length);          // ICONDIR
                int offset = 6 + 16 * Sizes.Length;
                for (int i = 0; i < Sizes.Length; i++)
                {
                    byte dim = (byte)(Sizes[i] >= 256 ? 0 : Sizes[i]);
                    w.Write(dim); w.Write(dim); w.Write((byte)0); w.Write((byte)0);              // width, height, palette, reserved
                    w.Write((ushort)1); w.Write((ushort)32);                                      // planes, bpp
                    w.Write((uint)pngs[i].Length); w.Write((uint)offset);
                    offset += pngs[i].Length;
                }
                foreach (byte[] png in pngs) w.Write(png);
            }
        }
    }
}
'@

if (-not ('SvgIcoTool.SvgToIco' -as [type])) {
    Add-Type -TypeDefinition ($renderer + "`r`n" + $tool) -ReferencedAssemblies 'PresentationCore', 'WindowsBase', 'System.Xaml', 'System.Xml', 'System.Xml.Linq'
}
New-Item -ItemType Directory -Force -Path (Split-Path $Ico -Parent) | Out-Null
[SvgIcoTool.SvgToIco]::Convert([IO.File]::ReadAllText($Svg), $Ico)
Write-Host "Icon written: $Ico  (from $(Split-Path $Svg -Leaf), 16-256 px)"

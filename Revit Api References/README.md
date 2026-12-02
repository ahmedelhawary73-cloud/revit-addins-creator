# Revit Api References

The Creator references the Revit API and Revit UI **only** from this folder: one sub-folder per Revit year, `19` … `27`.

```
Revit Api References\
  19\  RevitAPI.dll  RevitAPIUI.dll  [AdWindows.dll  UIFramework.dll]
  20\  ...
  27\  RevitAPI.dll  RevitAPIUI.dll
```

`RevitAPI.dll` and `RevitAPIUI.dll` are required for every year you want to support; `AdWindows.dll` / `UIFramework.dll` are optional (not shipped for 2026/2027 here).

These files are Autodesk's property and stay under Autodesk's license terms (the repository's MIT license does not cover them). They are tracked in this repository. To refresh them or add a year from the Revit versions installed on your machine:

```powershell
.\.claude\skills\create-revit-addin\scripts\Get-RevitReferences.ps1
```

It copies the DLLs from your installed `C:\Program Files\Autodesk\Revit 20xx` folders. Revit years you don't have installed are simply skipped - new add-ins then target only the years that are available.

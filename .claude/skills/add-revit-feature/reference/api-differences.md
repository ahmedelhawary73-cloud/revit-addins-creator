# Revit API differences 2019 → 2027 (cheat sheet)

Status legend: **verified** = compiles in this repo's template on the stated years; **known** = from Autodesk release notes / experience - confirm by compiling all nine projects before relying on it. Compiling is authoritative; if a boundary is off by a year, move the `#if`.

| Area | Older API | Newer API | Boundary | Status |
|---|---|---|---|---|
| ElementId value | `id.IntegerValue` (int) | `id.Value` (long) | `R2024_OR_GREATER` | verified (`MultiMethod.GetIdValue`) |
| ElementId ctor | `new ElementId(int)` | `new ElementId(long)` | `R2024_OR_GREATER` (int ctor removed in 2025) | verified (`MultiMethod.NewElementId`) |
| Length units | `UnitUtils.Convert…(v, DisplayUnitType.DUT_MILLIMETERS)` | `UnitUtils.Convert…(v, UnitTypeId.Millimeters)` | `R2021_OR_GREATER` | verified (`FeetToMm`/`MmToFeet`) |
| Parameter data type | `Definition.ParameterType == ParameterType.Text` | `Definition.GetDataType() == SpecTypeId.String.Text` | `R2022_OR_GREATER` | verified (`IsTextParameter`, `IsLengthParameter`) |
| Parameter group | `BuiltInParameterGroup` / `Definition.ParameterGroup` | `GroupTypeId` / `Definition.GetGroupTypeId()` | 2024 introduces, older removed later | known |
| Runtime | .NET Framework 4.8 | .NET 8 (2025, 2026), .NET 10 (2027) | `NETFRAMEWORK`, `NET8_0_OR_GREATER`, `NET10_0_OR_GREATER` | verified |
| Ribbon internals | `AdWindows`, `UIFramework` available | not shipped for 2026/2027 | `R2025_OR_LESS` | verified (folders) |
| Revit UI theme | no theme API (light only) | `UIThemeManager.CurrentTheme == UITheme.Dark` | `R2024_OR_GREATER` | verified (compiles 2024-2027; `MultiMethod.IsRevitDarkTheme`) - behaviour inside Revit not tested |
| Main window handle | `UIApplication.MainWindowHandle` | same | all years in this template | verified (template compiles 2019-2027) |

## Adding a wrapper (recipe)

1. Write the call for the newest API in a `MultiMethod` method with a neutral signature.
2. Put the oldest working call in `#else`.
3. Build all nine (`Build-AllVersions.ps1`). A failing year tells you where the boundary is - add an `#elif`/move the symbol.
4. Never leave a raw `#if` outside `MultiMethod`.

## Symbols available (generated from `<RevitYear>`)

`R2019 … R2027` (exact year) · `R2019_OR_GREATER … R2027_OR_GREATER` · `R2019_OR_LESS … R2027_OR_LESS` · framework: `NETFRAMEWORK`, `NET48`, `NET8_0`, `NET8_0_OR_GREATER`, `NET10_0`, `NET10_0_OR_GREATER`.

Check what a project actually gets: `dotnet msbuild <csproj> -getProperty:DefineConstants`.

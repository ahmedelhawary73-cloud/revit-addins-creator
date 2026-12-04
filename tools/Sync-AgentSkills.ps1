<#
.SYNOPSIS
  Mirrors .claude\skills to .agents\skills so tools that discover skills in .agents\skills (OpenAI Codex, Google Antigravity,
  OpenCode) load them natively. The copy is git-ignored: .claude\skills stays the single source of truth.

.DESCRIPTION
  Not needed for Claude Code (reads .claude\skills) or for any tool you point at AGENTS.md (it tells the agent which
  SKILL.md files to read). Re-run after the skills change. The scripts inside the mirror work unchanged
  (they locate the repository root relative to their own folder).

.EXAMPLE
  .\tools\Sync-AgentSkills.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$src = Join-Path $root '.claude\skills'
$dst = Join-Path $root '.agents\skills'
if (-not (Test-Path $src)) { throw "Source not found: $src" }

New-Item -ItemType Directory -Force -Path $dst | Out-Null
robocopy $src $dst /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed (exit $LASTEXITCODE)" }

$skills = @(Get-ChildItem $dst -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'SKILL.md') })
Write-Host "Mirrored $($skills.Count) skills to $dst :" -ForegroundColor Green
$skills | ForEach-Object { Write-Host "  $($_.Name)" }
Write-Host 'The copy is git-ignored. Edit .claude\skills only, then run this script again.'

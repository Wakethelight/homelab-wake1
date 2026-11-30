<#
.SYNOPSIS
  The checks to run before every commit: terraform fmt, actionlint, and a list of the
  top-level folders that changed, so nothing (for example .github) is left out of git add.

.EXAMPLE
  .\scripts\Invoke-LabChecks.ps1             # format Terraform, lint workflows, show what to stage
  .\scripts\Invoke-LabChecks.ps1 -Validate   # also run terraform validate in every env (no backend)
  .\scripts\Invoke-LabChecks.ps1 -CheckOnly  # rewrite nothing; fail if formatting is needed (what CI does)

.NOTES
  Windows PowerShell 5.1 compatible. Run from anywhere inside the cloned repo.
  It never stages or commits anything. It only tells you which paths changed.
#>
[CmdletBinding()]
param(
  [switch]$Validate,
  [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'

$root = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0 -or -not $root) { throw 'Run this from inside the cloned repo.' }
Set-Location $root

$failed = $false

# ---- 1. terraform fmt (same flags as CI, but CI only checks; this one can fix) --------------------
Write-Host '== terraform fmt -recursive terraform'
if ($CheckOnly) {
  terraform fmt -check -recursive terraform
  if ($LASTEXITCODE -ne 0) {
    $failed = $true
    Write-Host 'Formatting needed. Run again without -CheckOnly.' -ForegroundColor Red
  }
} else {
  terraform fmt -recursive terraform   # prints the names of files it rewrote
  if ($LASTEXITCODE -ne 0) { throw 'terraform fmt failed. Usually a syntax error in the file it names.' }
  terraform fmt -check -recursive terraform
  if ($LASTEXITCODE -ne 0) { throw 'terraform fmt -check still fails after formatting.' }
  Write-Host 'Formatting is clean.'
}

# ---- 2. actionlint ----------------------------------------------------------------------------------
Write-Host ''
Write-Host '== actionlint'
if (Get-Command actionlint -ErrorAction SilentlyContinue) {
  actionlint
  if ($LASTEXITCODE -ne 0) { $failed = $true } else { Write-Host 'Workflows are clean.' }
} else {
  $failed = $true
  Write-Host 'actionlint is not on PATH. Install it before committing workflow changes.' -ForegroundColor Yellow
}

# ---- 3. terraform validate (optional, needs no backend) -------------------------------------------
if ($Validate) {
  foreach ($envName in @('guardrails', 'lab-core', 'lab-ephemeral')) {
    Write-Host ''
    Write-Host "== terraform validate: $envName"
    terraform "-chdir=terraform/envs/$envName" init -backend=false -input=false | Out-Null
    if ($LASTEXITCODE -ne 0) { $failed = $true; Write-Host "init failed in $envName" -ForegroundColor Red; continue }
    terraform "-chdir=terraform/envs/$envName" validate
    if ($LASTEXITCODE -ne 0) { $failed = $true }
  }
}

# ---- 4. What changed, by top-level folder ------------------------------------------------------------
Write-Host ''
Write-Host '== git status'
$lines = @(git status --porcelain)
if ($lines.Count -eq 0) {
  Write-Host 'Nothing changed.'
} else {
  $lines | ForEach-Object { Write-Host $_ }
  $tops = $lines | ForEach-Object { ($_.Substring(3) -split '/' | Select-Object -First 1) } | Sort-Object -Unique
  Write-Host ''
  Write-Host 'Top-level paths with changes (stage the ones that belong in this commit):'
  Write-Host ('  git add ' + ($tops -join ' '))
}

if ($failed) {
  Write-Host ''
  Write-Host 'One or more checks failed. Fix them before committing.' -ForegroundColor Red
  exit 1
}

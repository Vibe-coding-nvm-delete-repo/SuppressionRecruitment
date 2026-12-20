# Self-contained installer: copies Suppression Recruitment into local WoW Classic Era / Hardcore / Forever AddOns folders.
param(
  [string]$WowRoot = "C:\Program Files (x86)\World of Warcraft",
  [string[]]$Flavors = @("_classic_era_", "_forever_", "_classic_beta_")
)
$ErrorActionPreference = "Stop"
$src = Join-Path $PSScriptRoot "SuppressionRecruitment"
if (-not (Test-Path (Join-Path $src "SuppressionRecruitment.toc"))) {
  throw "SuppressionRecruitment.toc not found under $src"
}
$installed = 0
foreach ($flavor in $Flavors) {
  $addonsDir = Join-Path $WowRoot "$flavor\Interface\AddOns"
  if (Test-Path $addonsDir) {
    $legacyDest = Join-Path $addonsDir "BegBuddy"
    if (Test-Path $legacyDest) {
      Write-Warning "Legacy BegBuddy folder found at $legacyDest. Remove it manually once migrated so both addons do not load together."
    }
    $dest = Join-Path $addonsDir "SuppressionRecruitment"
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -Path (Join-Path $src "*") -Destination $dest -Recurse -Force
    Write-Host "Installed Suppression Recruitment -> $dest"
    $installed++
  }
}
if ($installed -eq 0) {
  Write-Warning "No WoW AddOns folders found under $WowRoot. Pass -WowRoot <path>."
}

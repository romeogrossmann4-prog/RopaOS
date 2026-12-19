# RopaOS prototype build wrapper for Windows PowerShell.
# Calls scripts/build-prototype.sh inside WSL2 Ubuntu as root.
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$wroot = (& wsl.exe -d Ubuntu -- wslpath -a "$root").Trim()
if (-not $wroot) { Write-Error "Could not resolve the WSL path of the project."; exit 1 }
& wsl.exe -d Ubuntu -u root -- bash -lc "cd '$wroot' && ./scripts/build-prototype.sh"
if ($LASTEXITCODE -ne 0) { Write-Host "BUILD FAILED"; exit $LASTEXITCODE }
Write-Host "BUILD OK: build\out\RopaOS.iso"

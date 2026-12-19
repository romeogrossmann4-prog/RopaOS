# RopaOS prototype build wrapper for Windows PowerShell.
# Calls scripts/build-prototype.sh inside WSL2 Ubuntu as root.
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
# Pass a forward-slash Windows path to wslpath (backslashes can be lost in transit).
$win = $root -replace '\\', '/'
$wroot = (& wsl.exe -d Ubuntu -- wslpath -a $win 2>$null | Select-Object -First 1)
if (-not $wroot) { Write-Error "Could not resolve the WSL path of the project."; exit 1 }
$wroot = $wroot.Trim()
& wsl.exe -d Ubuntu -u root -- bash -lc "cd '$wroot' && ./scripts/build-prototype.sh"
if ($LASTEXITCODE -ne 0) { Write-Host "BUILD FAILED"; exit $LASTEXITCODE }
Write-Host "BUILD OK: build\out\RopaOS.iso"

# RopaOS automated QEMU/OVMF boot test wrapper for Windows PowerShell.
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$wroot = (& wsl.exe -d Ubuntu -- wslpath -a "$root").Trim()
if (-not $wroot) { Write-Error "Could not resolve the WSL path of the project."; exit 1 }
& wsl.exe -d Ubuntu -u root -- bash -lc "cd '$wroot' && ./scripts/test-boot.sh"
exit $LASTEXITCODE

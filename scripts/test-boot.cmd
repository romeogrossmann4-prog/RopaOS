@echo off
rem RopaOS automated QEMU/OVMF boot test wrapper for Windows CMD.
setlocal
set "ROOT=%~dp0.."
for %%i in ("%ROOT%") do set "ROOT=%%~fi"
set "ROOTFWD=%ROOT:\=/%"
if defined WSLENV (set "WSLENV=ROPAOS_BUILD_CACHE/p:ROPAOS_QEMU_MEM:ROPAOS_QEMU_SMP:ROPAOS_TEST_TIMEOUT:ROPAOS_TEST_ATTEMPTS:%WSLENV%") else (set "WSLENV=ROPAOS_BUILD_CACHE/p:ROPAOS_QEMU_MEM:ROPAOS_QEMU_SMP:ROPAOS_TEST_TIMEOUT:ROPAOS_TEST_ATTEMPTS")
set "WROOT="
for /f "usebackq delims=" %%i in (`wsl.exe -d Ubuntu -- wslpath -a "%ROOTFWD%" 2^>nul`) do set "WROOT=%%i"
if "%WROOT%"=="" (
    echo ERROR: could not resolve the WSL path of the project.
    exit /b 1
)
wsl.exe -d Ubuntu -u root -- bash -lc "cd '%WROOT%' && ./scripts/test-boot.sh"
if errorlevel 1 (
    echo BOOT TEST FAILED
    exit /b 1
)
exit /b 0

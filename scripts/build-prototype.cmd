@echo off
rem RopaOS prototype build wrapper for Windows CMD.
rem Calls scripts/build-prototype.sh inside WSL2 Ubuntu as root.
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
wsl.exe -d Ubuntu -u root -- bash -lc "cd '%WROOT%' && ./scripts/build-prototype.sh"
if errorlevel 1 (
    echo BUILD FAILED
    exit /b 1
)
echo BUILD OK: build\out\RopaOS.iso
exit /b 0

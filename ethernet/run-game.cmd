@echo off
setlocal
REM Launch ANY Vulkan / DXVK / vkd3d Windows game routed to your iPad over direct Ethernet.
REM Usage: run-game.cmd "C:\path\to\game.exe" [args...]
REM   Uses ethernet\host.txt if present, or prompts for the iPad's Ethernet IP.

set "GAME=%~1"
if "%GAME%"=="" (
    echo Usage: %~nx0 "C:\path\to\game.exe" [args...]
    exit /b 1
)
shift

set "IPAD_IP="
if exist "%~dp0host.txt" set /p IPAD_IP=<"%~dp0host.txt"
if "%IPAD_IP%"=="" set /p IPAD_IP=Enter iPad Ethernet IP (shown in PocketGPU app): 
if "%IPAD_IP%"=="" (
    echo ERROR: No iPad IP provided.
    exit /b 1
)
echo %IPAD_IP%> "%~dp0host.txt"

set "PORT=50060"
set "ICD_DIR=%~dp0..\vkbuild"
if not exist "%ICD_DIR%\iphone_icd.json" (
    echo ERROR: %ICD_DIR%\iphone_icd.json not found.
    echo Extract pocketgpu-win-icd into "%ICD_DIR%" first.
    exit /b 1
)

REM Route Vulkan loader exclusively to PocketGPU ICD (both 64-bit and 32-bit games).
set "VK_ICD_FILENAMES=%ICD_DIR%\iphone_icd.json;%ICD_DIR%\x86\iphone_icd.json"
set "VK_DRIVER_FILES=%ICD_DIR%\iphone_icd.json;%ICD_DIR%\x86\iphone_icd.json"
set "IPHONE_VK=%IPAD_IP%:%PORT%"
set "IPHONE_VK_LOG=1"

echo Routing Vulkan to %IPHONE_VK%
echo Launching: "%GAME%" %1 %2 %3 %4 %5 %6 %7 %8 %9
start "" "%GAME%" %1 %2 %3 %4 %5 %6 %7 %8 %9

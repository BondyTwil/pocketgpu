@echo off
setlocal
REM Direct Ethernet launcher helper for PocketGPU (Windows PC -> iPad over Ethernet).
REM Usage: connect.cmd <ipad-ethernet-ip> [port]

set "IPAD_IP=%~1"
set "IPAD_PORT=%~2"
if "%IPAD_PORT%"=="" set "IPAD_PORT=50060"

if "%IPAD_IP%"=="" (
    if exist "%~dp0host.txt" (
        set /p IPAD_IP=<"%~dp0host.txt"
    )
)

if "%IPAD_IP%"=="" (
    set /p IPAD_IP=Enter iPad Ethernet IP (shown in PocketGPU app): 
)

if "%IPAD_IP%"=="" (
    echo ERROR: No iPad IP provided.
    exit /b 1
)

echo %IPAD_IP%> "%~dp0host.txt"
set "IPHONE_VK=%IPAD_IP%:%IPAD_PORT%"
echo Target set to %IPHONE_VK%

powershell -NoProfile -Command "$t = New-Object Net.Sockets.TcpClient; try { $t.Connect('%IPAD_IP%', %IPAD_PORT%); $t.Close(); Write-Host 'OK: Reached iPad RPC server at %IPHONE_VK%' -ForegroundColor Green } catch { Write-Host 'FAIL: Cannot reach %IPHONE_VK%. Check Ethernet cable, IP, and iOS Local Network permission.' -ForegroundColor Red; exit 1 }"
if errorlevel 1 exit /b 1

if exist "%~dp0..\vkbuild\vklist.exe" (
    "%~dp0..\vkbuild\vklist.exe"
) else (
    echo Run this with your Vulkan/DXVK/vkd3d app in this shell:
    echo   set IPHONE_VK=%IPHONE_VK%
)

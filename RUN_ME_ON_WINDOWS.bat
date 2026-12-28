@echo off
setlocal enabledelayedexpansion

echo ========================================================
echo  Mafia: DE iOS Port - Asset Optimizer Launcher
echo ========================================================
echo.

set "SRC_DIR=%~dp0tools\asset_optimizer"
set "DST_DIR=F:\Mafia_Port_Tools\tools\asset_optimizer"
set "GAME_DIR=F:\Mafia Definitive Edition"
set "OUT_DIR=F:\Mafia_iOS_GameData"

if not exist "%DST_DIR%" (
    mkdir "%DST_DIR%"
)

if exist "%SRC_DIR%\optimize_sds.py" (
    echo [1/3] Copying optimize_sds.py to %DST_DIR%...
    copy /Y "%SRC_DIR%\optimize_sds.py" "%DST_DIR%\optimize_sds.py" >nul
) else (
    echo [ERROR] optimize_sds.py not found in %SRC_DIR%
    pause
    exit /b 1
)

if exist "%SRC_DIR%\astcenc.exe" (
    echo [2/3] Copying astcenc.exe to %DST_DIR%...
    copy /Y "%SRC_DIR%\astcenc.exe" "%DST_DIR%\astcenc.exe" >nul
) else if exist "%~dp0astcenc.exe" (
    echo [2/3] Copying astcenc.exe from package root to %DST_DIR%...
    copy /Y "%~dp0astcenc.exe" "%DST_DIR%\astcenc.exe" >nul
) else (
    echo [WARN] astcenc.exe not found in package. Keeping existing copy if present.
)

if not exist "%OUT_DIR%" (
    mkdir "%OUT_DIR%"
)

echo [3/3] Running optimize_sds.py:
echo       Source: %GAME_DIR%
echo       Output: %OUT_DIR%
echo.

python "%DST_DIR%\optimize_sds.py" --src "%GAME_DIR%" --dst "%OUT_DIR%"
set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" (
    echo [ERROR] optimize_sds.py exited with code %RC%.
) else (
    echo [DONE] Asset optimization completed successfully.
)

pause
exit /b %RC%
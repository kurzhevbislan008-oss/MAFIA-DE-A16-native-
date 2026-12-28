@echo off
setlocal enabledelayedexpansion

echo ============================================================================
echo  Mafia: Definitive Edition - Windows Static Recompiler (x86_64 -> ARM64 iOS)
echo ============================================================================

set "GAME_EXE=F:\Mafia Definitive Edition\mafiadefinitiveedition.exe"
set "OUT_DIR=%~dp0..\..\prebuilt"
set "OUT_OBJ=%OUT_DIR%\game_lifted_arm64.o"
set "OUT_LIB=%OUT_DIR%\game_lifted_arm64.a"
set "MIN_BYTES=31457280"

if not exist "%GAME_EXE%" (
    echo [ERROR] Source executable not found: "%GAME_EXE%"
    exit /b 1
)

if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

echo [1/3] Running static lift via Python (Remill + LLVM)...
python "%~dp0lift_on_windows.py" --exe "%GAME_EXE%" --output-obj "%OUT_OBJ%"
if errorlevel 1 (
    echo [ERROR] Static lifting failed.
    exit /b 1
)

echo [2/3] Archiving object into "%OUT_LIB%"...
where llvm-ar >nul 2>nul
if %errorlevel%==0 (
    llvm-ar rcs "%OUT_LIB%" "%OUT_OBJ%"
) else (
    echo [WARN] llvm-ar not found; keeping "%OUT_OBJ%".
)

echo [3/3] Verifying output size (> 30 MB)...
for %%F in ("%OUT_OBJ%") do set "FILE_SIZE=%%~zF"
echo Output size: %FILE_SIZE% bytes
if %FILE_SIZE% LSS %MIN_BYTES% (
    echo [ERROR] Output file is unexpectedly small (< 30 MB). Check Remill/LLVM logs.
    exit /b 1
)

echo [SUCCESS] Static lifting complete: "%OUT_OBJ%"
exit /b 0

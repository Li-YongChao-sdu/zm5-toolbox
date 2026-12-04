@echo off
REM ============================================================
REM  zm5 - launch the Android release build on the project emulator
REM
REM  Double-click this, or run run.ps1 directly.
REM  ASCII-only on purpose: cmd.exe on a GBK console mangles UTF-8 without BOM.
REM ============================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run.ps1" %*
if errorlevel 1 (
    echo.
    echo Launch failed - see the message above.
    REM Hold the window only when double-clicked. Set ZM5_NOPAUSE to run this
    REM from a script/CI, otherwise `pause` waits forever for a keypress
    REM and looks like a hang.
    if not defined ZM5_NOPAUSE pause
    exit /b 1
)

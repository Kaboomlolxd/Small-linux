@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\record-workbench.ps1" %*
echo.
pause

@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0record-terminal.ps1"
exit /b %errorlevel%

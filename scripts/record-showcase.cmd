@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0record-showcase.ps1" -TerminalOnly %*
exit /b %errorlevel%

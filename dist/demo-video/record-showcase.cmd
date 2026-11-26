@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\..\scripts\record-showcase.ps1" -TerminalOnly
exit /b %errorlevel%

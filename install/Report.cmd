@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install\report.ps1" %*
pause

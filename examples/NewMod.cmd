@echo off
if "%~1"=="" (
    set /p MODID=Mod id, for example MyStashTools:
) else (
    set MODID=%~1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0new-mod.ps1" -Id "%MODID%" %2 %3 %4 %5 %6
pause

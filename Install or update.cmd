@echo off
title Grand Theft Oxygen by The GTO Team: install or update
if not exist "%~dp0setup\all.ps1" goto zipped
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup\all.ps1" install %1
echo.
pause
exit /b
:zipped
echo.
echo   Right-click the zip and choose Extract All first. Then start this from the new folder.
echo.
pause

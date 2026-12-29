@echo off
title Grand Theft Oxygen by The GTO Team: use my own backdrop
if not exist "%~dp0setup\gto.ps1" goto zipped
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup\gto.ps1" backdrop %1
echo.
pause
exit /b
:zipped
echo.
echo   Right-click the zip and choose Extract All first. Then start this from the new folder.
echo.
pause

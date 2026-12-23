@echo off
title scrcpy OBS direct check
powershell -ExecutionPolicy Bypass -File "%~dp0scrcpy-obs-direct.ps1" -CheckOnly
pause

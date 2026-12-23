@echo off
title scrcpy OBS direct wireless
powershell -ExecutionPolicy Bypass -File "%~dp0scrcpy-obs-direct.ps1" -Connection wireless
pause

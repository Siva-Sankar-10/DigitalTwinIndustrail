@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-TwinGuardPhoneLab.ps1"
if errorlevel 1 pause

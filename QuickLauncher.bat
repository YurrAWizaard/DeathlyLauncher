@echo off
REM Double-click launcher for QuickLauncher.ps1
REM Bypasses execution policy just for this process, does not change system-wide policy.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0QuickLauncher.ps1" %*
pause

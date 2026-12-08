@echo off
REM Fallback for DeathlyLauncher.exe, which starts the GUI with no window at all.
REM A .bat always opens a terminal, so this hands the GUI to a windowless console
REM host (conhost --headless) and closes straight away.
start "" "%WINDIR%\System32\conhost.exe" --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0DeathlyLauncher.ps1"
exit

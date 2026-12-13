@echo off
setlocal
set "AHK="
for %%P in (AutoHotkey.exe) do if not defined AHK set "AHK=%%~$PATH:P"
if not defined AHK if exist "%ProgramFiles%\AutoHotkey\v2\AutoHotkey.exe" set "AHK=%ProgramFiles%\AutoHotkey\v2\AutoHotkey.exe"
if not defined AHK if exist "%LOCALAPPDATA%\Programs\AutoHotkey\v2\AutoHotkey.exe" set "AHK=%LOCALAPPDATA%\Programs\AutoHotkey\v2\AutoHotkey.exe"
if not defined AHK (
    echo [check] AutoHotkey v2 not found.
    exit /b 3
)
"%AHK%" "%~dp0Classifications.ahk" %*
exit /b %ERRORLEVEL%

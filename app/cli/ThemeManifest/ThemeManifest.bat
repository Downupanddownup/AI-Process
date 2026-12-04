@echo off
setlocal

rem ThemeManifest: read-only file-relation manifest for one theme.
rem Usage: ThemeManifest.bat --theme <path> [--out dir]
rem Result: <dir>\manifest.md, default %TEMP%\AIProcess-Manifest
rem The result file is the only source of truth; exit code is advisory (0 ok / 1 error).

set "AHK="
for %%P in (AutoHotkey.exe) do if not defined AHK set "AHK=%%~$PATH:P"

if not defined AHK (
    for /f "tokens=2,*" %%A in ('reg query "HKLM\SOFTWARE\AutoHotkey" /v InstallDir 2^>nul') do (
        if exist "%%B\v2\AutoHotkey.exe" set "AHK=%%B\v2\AutoHotkey.exe"
    )
)
if not defined AHK (
    for /f "tokens=2,*" %%A in ('reg query "HKCU\SOFTWARE\AutoHotkey" /v InstallDir 2^>nul') do (
        if exist "%%B\v2\AutoHotkey.exe" set "AHK=%%B\v2\AutoHotkey.exe"
    )
)
if not defined AHK if exist "%ProgramFiles%\AutoHotkey\v2\AutoHotkey.exe" set "AHK=%ProgramFiles%\AutoHotkey\v2\AutoHotkey.exe"
if not defined AHK if exist "%LOCALAPPDATA%\Programs\AutoHotkey\v2\AutoHotkey.exe" set "AHK=%LOCALAPPDATA%\Programs\AutoHotkey\v2\AutoHotkey.exe"

if not defined AHK (
    echo [query] AutoHotkey v2 not found. Install it first, or run ThemeManifest.ahk with your own AutoHotkey.exe.
    exit /b 3
)

"%AHK%" /ErrorStdOut "%~dp0ThemeManifest.ahk" %*
exit /b %ERRORLEVEL%

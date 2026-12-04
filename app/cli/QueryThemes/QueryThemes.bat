@echo off
setlocal

rem QueryThemes: read-only theme attribute cards for AI callers.
rem Usage: QueryThemes.bat --repo <path> | --all [--archived none|only|all]
rem                              [--keyword word] [--out dir]
rem Result: <dir>\themes.json + <dir>\themes.md, default %TEMP%\AIProcess-Themes
rem The result files are the only source of truth; exit code is advisory (0 ok / 1 error).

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
    echo [query] AutoHotkey v2 not found. Install it first, or run QueryThemes.ahk with your own AutoHotkey.exe.
    exit /b 3
)

"%AHK%" /ErrorStdOut "%~dp0QueryThemes.ahk" %*
exit /b %ERRORLEVEL%

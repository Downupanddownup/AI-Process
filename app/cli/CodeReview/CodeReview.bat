@echo off
setlocal
pushd "%~dp0..\..\.."
set "PYTHONDONTWRITEBYTECODE=1"
set "PYTHONIOENCODING=utf-8"
python -m app.code_review.cli %*
set "CODE=%ERRORLEVEL%"
popd
exit /b %CODE%

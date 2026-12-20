@echo off
setlocal
pushd "%~dp0..\..\.."
python -m app.code_review.cli export-facts %*
set "CODE=%ERRORLEVEL%"
popd
exit /b %CODE%

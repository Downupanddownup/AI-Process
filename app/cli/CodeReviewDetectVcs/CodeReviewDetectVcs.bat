@echo off
setlocal
pushd "%~dp0..\..\.."
python -m app.code_review.cli detect-vcs %*
set "CODE=%ERRORLEVEL%"
popd
exit /b %CODE%

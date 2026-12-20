@echo off
setlocal
pushd "%~dp0..\..\.."
python -m app.code_review.cli validate-report %*
set "CODE=%ERRORLEVEL%"
popd
exit /b %CODE%

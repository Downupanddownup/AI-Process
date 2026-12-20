@echo off
setlocal
pushd "%~dp0..\..\.."
python -m app.code_review.cli open-report %*
set "CODE=%ERRORLEVEL%"
popd
exit /b %CODE%

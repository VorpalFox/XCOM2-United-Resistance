@powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\remote_test.ps1" %*
@exit /b %ERRORLEVEL%

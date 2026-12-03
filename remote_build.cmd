@powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\remote_build.ps1" %*
@exit /b %ERRORLEVEL%

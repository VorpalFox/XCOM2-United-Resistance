@echo off
rem Usage: build.cmd [default|debug]
setlocal
set CONFIG=%1
if "%CONFIG%"=="" set CONFIG=default
set SDK=C:\Program Files (x86)\Steam\steamapps\common\XCOM 2 War of the Chosen SDK
set GAME=C:\Program Files (x86)\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen
powershell.exe -NonInteractive -ExecutionPolicy Bypass -File "%~dp0tools\write_build_info.ps1" -Root "%~dp0."
if errorlevel 1 exit /b 1
powershell.exe -NonInteractive -ExecutionPolicy Bypass -File "%~dp0.scripts\build.ps1" -srcDirectory "%~dp0." -sdkPath "%SDK%" -gamePath "%GAME%" -config "%CONFIG%"
exit /b %ERRORLEVEL%

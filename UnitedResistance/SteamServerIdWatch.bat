@echo off
rem United Resistance (#108): starts SteamServerIdWatch.ps1 hidden (see there). Arguments passed on (-WithGame).
start "" powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0SteamServerIdWatch.ps1" %*

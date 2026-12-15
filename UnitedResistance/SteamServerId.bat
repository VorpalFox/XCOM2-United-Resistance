@echo off
rem United Resistance (#108): while hosting a co-op session in Steam mode, copies the game's Steam game server id
rem to the clipboard: the id the other players type to join (the mod itself cannot read it).
powershell -NoProfile -ExecutionPolicy Bypass -Command "$log = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log'; $m = Select-String -Path $log -Pattern 'Steam game server UID: (\d+)' | Select-Object -Last 1; if (-not $m) { Write-Host 'No Steam game server yet: host a co-op session in Steam mode first, then run this again.'; exit 1 }; $id = $m.Matches[0].Groups[1].Value; Set-Clipboard -Value $id; Write-Host ('Steam id to join copied to the clipboard: ' + $id)"
pause

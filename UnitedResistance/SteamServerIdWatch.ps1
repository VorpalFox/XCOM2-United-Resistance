# United Resistance (#108): SteamServerId.bat without the manual step. Follows the game's Launch.log and copies each new
# Steam game server id to the clipboard as soon as the game logs it (a co-op session hosted in Steam mode); the mod
# takes it from there and puts it in the session's lobby. Reads the log only: never touches the game.
#   -WithGame   started with the game (Steam launch options): exits once the game has started and closed again.
#               Without it (Windows Startup folder): runs until the session ends, idle while no game runs.
param([switch]$WithGame)

$log = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\XCOM2 War of the Chosen\XComGame\Logs\Launch.log'
$pattern = 'Steam game server UID: (\d+)'
$position = 0L
$lastId = ''
$sawGame = $false

while ($true) {
    $game = Get-Process XCom2 -ErrorAction SilentlyContinue
    if ($game) { $sawGame = $true }
    elseif ($sawGame -and $WithGame) { exit 0 }
    elseif ($WithGame -and -not $sawGame) { Start-Sleep -Seconds 2; continue }
    if ($game -and (Test-Path $log)) {
        try {
            # The game keeps the log open: read it shared, only what was added since the last look (a new game run
            # starts a new log: shorter than where we were, read from its start).
            $stream = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite')
            try {
                if ($stream.Length -lt $position) { $position = 0L }
                $stream.Seek($position, 'Begin') | Out-Null
                $reader = New-Object IO.StreamReader($stream)
                $text = $reader.ReadToEnd()
                $position = $stream.Position
            }
            finally { $stream.Dispose() }
            foreach ($m in [regex]::Matches($text, $pattern)) {
                $id = $m.Groups[1].Value
                if ($id -ne $lastId) {
                    $lastId = $id
                    Set-Clipboard -Value $id
                }
            }
        }
        catch { }
    }
    Start-Sleep -Seconds 2
}

$ErrorActionPreference = "Stop"

$serverRoot = $PSScriptRoot
$serverExe = Join-Path $serverRoot "srcds.exe"
$restartFlag = Join-Path $serverRoot "garrysmod\data\myrp\throne_restart.txt"

if (!(Test-Path $serverExe)) {
    Write-Host "ERROR: srcds.exe not found: $serverExe" -ForegroundColor Red
    exit 1
}

$arguments = @(
    "-console",
    "-game", "garrysmod",
    "-port", "27015",
    "+maxplayers", "16",
    "+map", "rp_industrial17_exceed",
    "+gamemode", "myrp",
    "-condebug"
)

# Remove an old flag before starting a fresh server process.
if (Test-Path $restartFlag) {
    Remove-Item $restartFlag -Force -ErrorAction SilentlyContinue
}

while ($true) {
    Write-Host ""
    Write-Host "========================================="
    Write-Host "Starting MYRP dedicated server..."
    Write-Host "Map: rp_industrial17_exceed"
    Write-Host "========================================="
    Write-Host ""

    $server = Start-Process `
        -FilePath $serverExe `
        -ArgumentList $arguments `
        -WorkingDirectory $serverRoot `
        -NoNewWindow `
        -PassThru

    if (!$server) {
        Write-Host "ERROR: Failed to start srcds.exe." -ForegroundColor Red
        exit 1
    }

    Write-Host "SRCDS process started. PID: $($server.Id)" -ForegroundColor Green

    $restartRequested = $false

    while ($true) {
        $server.Refresh()

        if ($server.HasExited) {
            break
        }

        if (Test-Path $restartFlag) {
            $restartRequested = $true

            Write-Host ""
            Write-Host "========================================="
            Write-Host "THRONE VICTORY RESTART REQUEST DETECTED!"
            Write-Host "Stopping SRCDS process PID $($server.Id)..."
            Write-Host "========================================="

            Remove-Item $restartFlag -Force -ErrorAction SilentlyContinue

            try {
                Stop-Process -Id $server.Id -Force -ErrorAction Stop
                $server.WaitForExit()
            }
            catch {
                Write-Host "Process stop notice: $($_.Exception.Message)" -ForegroundColor Yellow
            }

            break
        }

        Start-Sleep -Milliseconds 250
    }

    $server.Refresh()

    # Catch the rare case where the process exited just after flag creation.
    if (!$restartRequested -and (Test-Path $restartFlag)) {
        $restartRequested = $true
        Remove-Item $restartFlag -Force -ErrorAction SilentlyContinue
    }

    if (!$restartRequested) {
        Write-Host ""
        Write-Host "SRCDS stopped without a throne restart request."
        Write-Host "Supervisor will exit; no automatic restart."
        break
    }

    Write-Host ""
    Write-Host "Victory restart accepted. New match in 8 seconds..." -ForegroundColor Cyan
    Start-Sleep -Seconds 8
}
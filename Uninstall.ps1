<#
.SYNOPSIS
    Uninstalls the Windows Hello Face Priority service.

.DESCRIPTION
    Stops and removes both scheduled tasks created by Install.ps1.
    Also re-enables the fingerprint sensor so the device returns to
    its normal state.

.NOTES
    MUST be run as Administrator.
#>

#Requires -RunAsAdministrator

$ScriptDir = $PSScriptRoot

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Windows Hello Face Priority -- Uninstaller" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

# --- Stop and Remove Tasks ---------------------------------------------------
foreach ($taskName in @('WHFacePriority-Monitor', 'WHFacePriority-Shutdown')) {
    Write-Host "Removing task: $taskName..." -ForegroundColor Yellow

    $task = Get-ScheduledTask -TaskPath '\WHFacePriority\' -TaskName $taskName -ErrorAction SilentlyContinue
    if ($task) {
        if ($task.State -eq 'Running') {
            Stop-ScheduledTask -TaskPath '\WHFacePriority\' -TaskName $taskName -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 500
        }
        Unregister-ScheduledTask -TaskPath '\WHFacePriority\' -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Host "[OK] $taskName removed." -ForegroundColor Green
    } else {
        Write-Host "[--] $taskName not found (already removed?)." -ForegroundColor DarkGray
    }
}

# --- Remove the task folder if empty -----------------------------------------
$remaining = Get-ScheduledTask -TaskPath '\WHFacePriority\' -ErrorAction SilentlyContinue
if (-not $remaining) {
    try {
        $scheduler = New-Object -ComObject 'Schedule.Service'
        $scheduler.Connect()
        $root = $scheduler.GetFolder('\')
        $root.DeleteFolder('WHFacePriority', 0)
        Write-Host "[OK] Task Scheduler folder '\WHFacePriority\' removed." -ForegroundColor Green
    } catch {
        # Non-fatal -- Windows may clean it up automatically
    }
}

# --- Re-enable Fingerprint Sensor --------------------------------------------
Write-Host ""
Write-Host "Re-enabling fingerprint sensor..." -ForegroundColor Yellow

$fingerprintHWID = 'USB\VID_27C6&PID_521D'   # fallback default

$configPath = Join-Path $ScriptDir 'config.ini'
if (Test-Path $configPath) {
    $section = ''
    foreach ($raw in (Get-Content $configPath -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        $line = $raw.Trim()
        if ($line -match '^\[(.+)\]$') { $section = $matches[1].Trim() }
        elseif ($section -eq 'Devices' -and $line -match '^FingerprintHWID\s*=\s*(.+)$') {
            $fingerprintHWID = $matches[1].Trim()
            break
        }
    }
}

$devices = @(
    Get-PnpDevice -ErrorAction SilentlyContinue |
        Where-Object { $_.HardwareID -and ($_.HardwareID -like "*$fingerprintHWID*") }
)

if ($devices.Count -gt 0) {
    $devices | Enable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "[OK] Fingerprint sensor enabled [$fingerprintHWID]." -ForegroundColor Green
} else {
    Write-Host "[--] Fingerprint sensor not found -- nothing to enable." -ForegroundColor DarkGray
}

# --- Summary -----------------------------------------------------------------
Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Uninstall complete." -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Script files in $ScriptDir have NOT been deleted." -ForegroundColor DarkGray
Write-Host "  You can re-install at any time by running Install.ps1." -ForegroundColor DarkGray
Write-Host ""

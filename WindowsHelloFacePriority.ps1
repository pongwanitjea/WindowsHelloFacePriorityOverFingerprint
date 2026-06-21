<#
.SYNOPSIS
    Windows Hello Face Priority -- Monitoring Daemon

.DESCRIPTION
    Runs as a SYSTEM-level background service via Windows Task Scheduler.

    Behaviour:
      Face camera plugged in   -> fingerprint sensor disabled
      Face camera unplugged    -> fingerprint sensor enabled
      System shutdown/restart  -> fingerprint sensor enabled (for ASUS
                                  firmware auto-login at next power-on)

    Configuration is read from config.ini in the same directory.
    All events are written to WHFacePriority.log (or LogFile in config).

.NOTES
    Uses simple state-change polling (Get-PnpDevice every PollInterval seconds).
    WMI push events (Register-WmiEvent / Wait-Event) are NOT used for device
    monitoring because they do not fire reliably in non-interactive SYSTEM
    scheduled task sessions. Polling is robust in all session types.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'SilentlyContinue'

# --- Paths -------------------------------------------------------------------
$ScriptDir  = $PSScriptRoot
$ConfigPath = Join-Path $ScriptDir 'config.ini'

# --- INI Parser --------------------------------------------------------------
function Read-IniFile {
    param([string]$Path)
    $ini = [ordered]@{}
    if (-not (Test-Path $Path)) { return $ini }
    $section = ''
    foreach ($raw in (Get-Content $Path -Encoding UTF8 -ErrorAction Stop)) {
        $line = $raw.Trim()
        if ($line -match '^\s*[;#]' -or $line -eq '') { continue }
        if ($line -match '^\[(.+)\]$') {
            $section = $matches[1].Trim()
            if (-not $ini.Contains($section)) { $ini[$section] = [ordered]@{} }
        } elseif ($section -and $line -match '^([^=]+)=(.*)$') {
            $ini[$section][$matches[1].Trim()] = $matches[2].Trim()
        }
    }
    return $ini
}

# --- Load Config -------------------------------------------------------------
$Config = Read-IniFile $ConfigPath

$FingerprintHWID  = $Config['Devices']['FingerprintHWID']
$FaceHWID         = $Config['Devices']['FaceHWID']

$PollInterval = [int]($Config['Settings']['PollInterval'] -as [int])
if ($PollInterval -le 0) { $PollInterval = 10 }

$HeartbeatMinutes = [int]($Config['Settings']['HeartbeatMinutes'] -as [int])
if ($HeartbeatMinutes -lt 0) { $HeartbeatMinutes = 60 }

$MaxLogSizeKB = [int]($Config['Settings']['MaxLogSizeKB'] -as [int])
if ($MaxLogSizeKB -le 0) { $MaxLogSizeKB = 10 }

$LogFile = $Config['Settings']['LogFile']
if ([string]::IsNullOrWhiteSpace($LogFile)) {
    $LogFile = Join-Path $ScriptDir 'WHFacePriority.log'
}

# --- Logging -----------------------------------------------------------------
function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('INFO','WARN','ERROR')][string]$Level = 'INFO'
    )
    $entry = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$Level] $Message"
    Add-Content -Path $LogFile -Value $entry -Encoding UTF8 -ErrorAction SilentlyContinue
    Write-Host $entry
}

function Invoke-LogRotation {
    try {
        if (Test-Path $LogFile) {
            $sizeKB = (Get-Item $LogFile -ErrorAction Stop).Length / 1KB
            if ($sizeKB -gt $MaxLogSizeKB) {
                $kept = Get-Content $LogFile -Tail 50 -ErrorAction Stop
                Set-Content $LogFile -Value $kept -Encoding UTF8 -ErrorAction Stop
                Write-Log "Log rotated (was $([math]::Round($sizeKB,1)) KB, kept last 50 lines)"
            }
        }
    } catch { }
}

# --- Device Helpers ----------------------------------------------------------
function Test-FaceCameraPresent {
    $devices = @(
        Get-PnpDevice -ErrorAction SilentlyContinue |
            Where-Object { $_.HardwareID -and ($_.HardwareID -like "*$FaceHWID*") -and $_.Status -eq 'OK' }
    )
    return $devices.Count -gt 0
}

function Enable-FingerprintSensor {
    $devices = @(
        Get-PnpDevice -ErrorAction SilentlyContinue |
            Where-Object { $_.HardwareID -and ($_.HardwareID -like "*$FingerprintHWID*") }
    )
    if ($devices.Count -gt 0) {
        $devices | Enable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
        Write-Log "Fingerprint sensor ENABLED  [$FingerprintHWID]"
    } else {
        Write-Log "Fingerprint sensor not found -- enable skipped [$FingerprintHWID]" 'WARN'
    }
}

function Disable-FingerprintSensor {
    $devices = @(
        Get-PnpDevice -ErrorAction SilentlyContinue |
            Where-Object { $_.HardwareID -and ($_.HardwareID -like "*$FingerprintHWID*") }
    )
    if ($devices.Count -gt 0) {
        $devices | Disable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
        Write-Log "Fingerprint sensor DISABLED [$FingerprintHWID]"
    } else {
        Write-Log "Fingerprint sensor not found -- disable skipped [$FingerprintHWID]" 'WARN'
    }
}

# --- Startup Banner ----------------------------------------------------------
Invoke-LogRotation

Write-Log "=================================================================="
Write-Log "Windows Hello Face Priority Monitor v1.2 starting"
Write-Log "  Script dir       : $ScriptDir"
Write-Log "  Config file      : $ConfigPath"
Write-Log "  Fingerprint HWID : $FingerprintHWID"
Write-Log "  Face Camera HWID : $FaceHWID"
Write-Log "  Poll interval    : ${PollInterval}s"
Write-Log "  Log file         : $LogFile"
Write-Log "  Max log size     : ${MaxLogSizeKB} KB"
Write-Log "  Heartbeat        : every ${HeartbeatMinutes} min"
Write-Log "=================================================================="

# --- Apply Initial State -----------------------------------------------------
$lastFacePresent = Test-FaceCameraPresent

if ($lastFacePresent) {
    Write-Log "Startup: face camera is PRESENT -- disabling fingerprint"
    Disable-FingerprintSensor
} else {
    Write-Log "Startup: face camera is ABSENT  -- enabling fingerprint"
    Enable-FingerprintSensor
}

# --- Shutdown WMI Event (non-blocking, checked each poll tick) ---------------
# This supplements the dedicated WHFacePriority-Shutdown scheduled task.
# Register without -Action so we can poll it with Get-Event (non-blocking).
$null = Register-WmiEvent -SourceIdentifier 'WHF_Shutdown' `
    -Query "SELECT * FROM Win32_ComputerShutdownEvent" `
    -ErrorAction SilentlyContinue

Write-Log "Shutdown WMI watcher registered (WHF_Shutdown)."
Write-Log "Polling every ${PollInterval}s for face camera state changes..."

# --- Polling Loop ------------------------------------------------------------
try {
    $heartbeatSeconds = if ($HeartbeatMinutes -gt 0) { $HeartbeatMinutes * 60 } else { 0 }
    $secondsElapsed   = 0

    while ($true) {
        Start-Sleep -Seconds $PollInterval
        $secondsElapsed += $PollInterval

        # Check for shutdown event (non-blocking)
        $shutdownEvt = Get-Event -SourceIdentifier 'WHF_Shutdown' -ErrorAction SilentlyContinue
        if ($shutdownEvt) {
            Write-Log "EVENT: System shutdown/restart detected -> enabling fingerprint"
            Enable-FingerprintSensor
            Remove-Event -SourceIdentifier 'WHF_Shutdown' -ErrorAction SilentlyContinue
        }

        # Poll face camera state and react to changes
        $facePresent = Test-FaceCameraPresent

        if ($facePresent -and -not $lastFacePresent) {
            Write-Log "CHANGE: Face camera ARRIVED -> disabling fingerprint"
            Disable-FingerprintSensor
        } elseif (-not $facePresent -and $lastFacePresent) {
            Write-Log "CHANGE: Face camera REMOVED -> enabling fingerprint"
            Enable-FingerprintSensor
        }

        $lastFacePresent = $facePresent

        # Periodic heartbeat
        if ($heartbeatSeconds -gt 0 -and ($secondsElapsed % $heartbeatSeconds) -lt $PollInterval) {
            Invoke-LogRotation
            Write-Log "Heartbeat -- face camera present: $facePresent"
        }
    }
} finally {
    Write-Log "Monitor stopping -- enabling fingerprint as safety measure" 'WARN'
    Enable-FingerprintSensor
    Unregister-Event -SourceIdentifier 'WHF_Shutdown' -ErrorAction SilentlyContinue
    Write-Log "Monitor stopped."
}

<#
.SYNOPSIS
    Enables the fingerprint sensor unconditionally.

.DESCRIPTION
    Called by the WHFacePriority-Shutdown scheduled task when Windows
    detects a shutdown or restart event (Event ID 1074).

    This acts as a safety backup for the WMI-based shutdown handler in
    the main daemon: if the daemon's Win32_ComputerShutdownEvent fires
    too late or not at all, this script guarantees the fingerprint sensor
    is enabled so ASUS firmware can scan it at the power button during
    the next boot sequence.

.NOTES
    Run automatically by Task Scheduler as SYSTEM.
#>

$ScriptDir  = $PSScriptRoot
$ConfigPath = Join-Path $ScriptDir 'config.ini'

# --- INI Parser (self-contained -- no dependency on main script) -------------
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
$Config          = Read-IniFile $ConfigPath
$FingerprintHWID = $Config['Devices']['FingerprintHWID']

$LogFile = $Config['Settings']['LogFile']
if ([string]::IsNullOrWhiteSpace($LogFile)) {
    $LogFile = Join-Path $ScriptDir 'WHFacePriority.log'
}

# --- Enable Fingerprint ------------------------------------------------------
$ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
Add-Content $LogFile "[$ts] [INFO] EnableFingerprint.ps1: shutdown event trigger fired -- enabling fingerprint [$FingerprintHWID]" -Encoding UTF8 -ErrorAction SilentlyContinue

$devices = @(
    Get-PnpDevice -ErrorAction SilentlyContinue |
        Where-Object { $_.HardwareID -and ($_.HardwareID -like "*$FingerprintHWID*") }
)

if ($devices.Count -gt 0) {
    $devices | Enable-PnpDevice -Confirm:$false -ErrorAction SilentlyContinue
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    Add-Content $LogFile "[$ts] [INFO] EnableFingerprint.ps1: fingerprint sensor ENABLED successfully" -Encoding UTF8 -ErrorAction SilentlyContinue
} else {
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    Add-Content $LogFile "[$ts] [WARN] EnableFingerprint.ps1: fingerprint device not found [$FingerprintHWID]" -Encoding UTF8 -ErrorAction SilentlyContinue
}

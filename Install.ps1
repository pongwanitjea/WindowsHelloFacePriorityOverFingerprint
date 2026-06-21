<#
.SYNOPSIS
    Installs the Windows Hello Face Priority service.

.DESCRIPTION
    Creates two Windows Scheduled Tasks running as SYSTEM (no UAC prompts):

      WHFacePriority-Monitor   - Starts at boot, runs the monitoring daemon.
                                 Disables/enables fingerprint on face camera
                                 plug/unplug events. Auto-restarts on failure.

      WHFacePriority-Shutdown  - Triggered by Windows shutdown/restart event
                                 (Event ID 1074). Enables the fingerprint sensor
                                 as a backup safety measure for ASUS firmware
                                 auto-login at the next power-on.

.NOTES
    MUST be run as Administrator (one time only).
    After installation, no further admin interaction is required.
#>

#Requires -RunAsAdministrator

$ScriptDir   = $PSScriptRoot
$MonitorPs1  = Join-Path $ScriptDir 'WindowsHelloFacePriority.ps1'
$ShutdownPs1 = Join-Path $ScriptDir 'EnableFingerprint.ps1'

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Windows Hello Face Priority -- Installer" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""

# --- Preflight Checks --------------------------------------------------------
foreach ($file in @($MonitorPs1, $ShutdownPs1, (Join-Path $ScriptDir 'config.ini'))) {
    if (-not (Test-Path $file)) {
        Write-Host "[ERROR] Required file not found: $file" -ForegroundColor Red
        Write-Host "        Make sure all files are in the same directory." -ForegroundColor Red
        exit 1
    }
}
Write-Host "[OK] All required files found." -ForegroundColor Green

# --- Task 1: WHFacePriority-Monitor ------------------------------------------
# Using schtasks /XML (same as Task 2) for full control and no cmdlet
# parameter compatibility issues across different Windows/PS versions.
Write-Host ""
Write-Host "Creating WHFacePriority-Monitor task..." -ForegroundColor Yellow

$monitorXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>WHFacePriority: monitors face camera USB events and toggles fingerprint sensor. Runs as SYSTEM at boot.</Description>
    <Author>WHFacePriority Installer</Author>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Delay>PT30S</Delay>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <Enabled>true</Enabled>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>10</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>-NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$MonitorPs1"</Arguments>
    </Exec>
  </Actions>
</Task>
"@

$tempMonitorXml = Join-Path $env:TEMP 'WHFacePriority-Monitor.xml'
$monitorXml | Set-Content $tempMonitorXml -Encoding Unicode -Force

schtasks.exe /Create /TN '\WHFacePriority\WHFacePriority-Monitor' /XML $tempMonitorXml /F | Out-Null
Remove-Item $tempMonitorXml -Force -ErrorAction SilentlyContinue

if ($LASTEXITCODE -eq 0) {
    Write-Host "[OK] WHFacePriority-Monitor created." -ForegroundColor Green
} else {
    Write-Host "[ERROR] Monitor task creation failed (exit code $LASTEXITCODE)." -ForegroundColor Red
    exit 1
}


# --- Task 2: WHFacePriority-Shutdown -----------------------------------------
# New-ScheduledTaskTrigger has no AtShutdown option, so we use schtasks /XML.
# Trigger: System event log, Provider USER32, Event ID 1074 (shutdown initiated).
Write-Host ""
Write-Host "Creating WHFacePriority-Shutdown task..." -ForegroundColor Yellow

$shutdownXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>WHFacePriority: re-enables fingerprint sensor before shutdown so ASUS firmware can use it at next boot.</Description>
    <Author>WHFacePriority Installer</Author>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='USER32'] and (EventID=1074)]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <Enabled>true</Enabled>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>-NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$ShutdownPs1"</Arguments>
    </Exec>
  </Actions>
</Task>
"@

$tempXml = Join-Path $env:TEMP 'WHFacePriority-Shutdown.xml'
$shutdownXml | Set-Content $tempXml -Encoding Unicode -Force

schtasks.exe /Create /TN '\WHFacePriority\WHFacePriority-Shutdown' /XML $tempXml /F | Out-Null
Remove-Item $tempXml -Force -ErrorAction SilentlyContinue

if ($LASTEXITCODE -eq 0) {
    Write-Host "[OK] WHFacePriority-Shutdown created." -ForegroundColor Green
} else {
    Write-Host "[WARN] Shutdown task exit code: $LASTEXITCODE (monitor task still works -- shutdown task is a backup)" -ForegroundColor Yellow
}

# --- Start Monitor Now -------------------------------------------------------
Write-Host ""
Write-Host "Starting WHFacePriority-Monitor now..." -ForegroundColor Yellow
Start-ScheduledTask -TaskPath '\WHFacePriority\' -TaskName 'WHFacePriority-Monitor' -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3

$task = Get-ScheduledTask -TaskPath '\WHFacePriority\' -TaskName 'WHFacePriority-Monitor' -ErrorAction SilentlyContinue
if ($task -and $task.State -eq 'Running') {
    Write-Host "[OK] Monitor task is running." -ForegroundColor Green
} else {
    Write-Host "[INFO] Monitor task state: $($task.State)" -ForegroundColor Cyan
}

# --- Summary -----------------------------------------------------------------
$logFile = Join-Path $ScriptDir 'WHFacePriority.log'
$cfgLog  = ''
if (Test-Path (Join-Path $ScriptDir 'config.ini')) {
    $section = ''
    foreach ($raw in (Get-Content (Join-Path $ScriptDir 'config.ini') -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        $line = $raw.Trim()
        if ($line -match '^\[(.+)\]$') { $section = $matches[1].Trim() }
        elseif ($section -eq 'Settings' -and $line -match '^LogFile\s*=\s*(.+)$') {
            $cfgLog = $matches[1].Trim()
            break
        }
    }
}
if (-not [string]::IsNullOrWhiteSpace($cfgLog)) { $logFile = $cfgLog }

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Installation complete!" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Tasks created in Task Scheduler under: \WHFacePriority\" -ForegroundColor White
Write-Host "    WHFacePriority-Monitor   -- starts at every boot (running now)" -ForegroundColor White
Write-Host "    WHFacePriority-Shutdown  -- fires on shutdown/restart (Event 1074)" -ForegroundColor White
Write-Host ""
Write-Host "  Log file:" -ForegroundColor White
Write-Host "    $logFile" -ForegroundColor Cyan
Write-Host ""
Write-Host "  To uninstall, run Uninstall.ps1 as Administrator." -ForegroundColor DarkGray
Write-Host ""

$files = @(
    'WindowsHelloFacePriority.ps1',
    'EnableFingerprint.ps1',
    'Install.ps1',
    'Uninstall.ps1'
)

foreach ($f in $files) {
    $path = Join-Path $PSScriptRoot $f
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
    if ($errors.Count -gt 0) {
        Write-Host "FAIL: $f" -ForegroundColor Red
        $errors | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    } else {
        Write-Host "OK:   $f" -ForegroundColor Green
    }
}

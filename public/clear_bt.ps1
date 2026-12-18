
# ==============================================================================
# 4. RESTART THE PC ONCE
# ==============================================================================
$RebootFlagPath = "HKLM:\SOFTWARE\CustomSystemConfig"
$RebootFlagName = "InitialRebootCompleted"

if (-not (Test-Path $RebootFlagPath)) {
    New-Item -Path $RebootFlagPath -Force | Out-Null
}

$AlreadyRebooted = Get-ItemProperty -Path $RebootFlagPath -Name $RebootFlagName -ErrorAction SilentlyContinue

if ($null -eq $AlreadyRebooted) {
    # Create the flag BEFORE restarting so it never runs a second time
    Set-ItemProperty -Path $RebootFlagPath -Name $RebootFlagName -Value 1 -Type DWord
    
    Write-Host "`nAll settings applied! Restarting PC in 10 seconds..." -ForegroundColor Green
    Start-Sleep -Seconds 10
    Restart-Computer -Force
} else {
    Write-Host "`nAll settings applied! Initial restart was already completed previously." -ForegroundColor Cyan
}



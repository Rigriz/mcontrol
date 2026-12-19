
# ==============================================================================
# 4. CHECK FOR PENDING UPDATES AND TRIGGER "UPDATE AND RESTART"
# ==============================================================================
$PendingUpdatePath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"

# Test-Path returns $true if Windows is showing "Update and restart" / "Update and shut down"
if (Test-Path $PendingUpdatePath) {
    Write-Host "`nPending Windows updates detected! Initiating 'Update and restart' in 10 seconds..." -ForegroundColor Green
    Start-Sleep -Seconds 10
    
    # Standard Restart-Computer automatically applies staged updates during reboot
    Restart-Computer -Force
} else {
    Write-Host "`nNo pending Windows updates require a restart." -ForegroundColor Cyan
}


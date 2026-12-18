
#Requires -RunAsAdministrator

Write-Host "Starting full Windows 11 & Driver update (Sleep Disabled)..." -ForegroundColor Cyan

# ==============================================================================
# 1. PREVENT SYSTEM FROM SLEEPING DURING DOWNLOAD & INSTALL
# ==============================================================================
Write-Host "1. Preventing system sleep and display timeout..." -ForegroundColor Yellow

# Use Windows Kernel API (SetThreadExecutionState) to keep system awake while script runs
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class SleepBlocker {
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);
}
"@
# ES_CONTINUOUS (0x80000000) | ES_SYSTEM_REQUIRED (0x00000001) | ES_DISPLAY_REQUIRED (0x00000002)
[SleepBlocker]::SetThreadExecutionState(0x80000000 -bor 0x00000001 -bor 0x00000002) | Out-Null

# Also set active power scheme AC standby/hibernate timeouts to 0 (Never)
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0


# ==============================================================================
# 2. ENSURE PSWINDOWSUPDATE MODULE IS INSTALLED & UPDATED
# ==============================================================================
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
}

if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    Install-Module -Name PSWindowsUpdate -Force -Confirm:$false
}

Import-Module PSWindowsUpdate


# ==============================================================================
# 3. ENABLE OPTIONAL / DRIVER UPDATES & TRIGGER WINDOWS UPDATE SCAN
# ==============================================================================
Write-Host "2. Enabling Microsoft Update & Optional Driver downloads..." -ForegroundColor Yellow

# Ensure Windows Update is not blocking driver downloads via policy
$WUPolicyPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
if (Test-Path $WUPolicyPath) {
    Remove-ItemProperty -Path $WUPolicyPath -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue
}

# Register Microsoft Update Service (required for Optional Drivers & extra updates)
$MUServiceID = "7971f918-a847-4430-9279-4a52d1efe18d"
Add-WUServiceManager -ServiceID $MUServiceID -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

# Trigger native Windows Update scan (UsoClient) to populate "Download & install" items
Start-Process -FilePath "UsoClient.exe" -ArgumentList "StartInteractiveScan" -NoNewWindow -Wait -ErrorAction SilentlyContinue


# ==============================================================================
# 4. DOWNLOAD 100% OF ALL UPDATES & OPTIONAL DRIVERS FIRST
# ==============================================================================
Write-Host "3. Scanning and downloading 100% of all updates (including Optional & Drivers)..." -ForegroundColor Cyan

# -ServiceID $MUServiceID : Pulls Windows updates + Optional Drivers + Preview updates
# -WithHidden             : Includes updates marked as optional/hidden in the UI
# -Download               : Forces 100% download before attempting any installation
$Updates = Get-WindowsUpdate -ServiceID $MUServiceID -WithHidden -AcceptAll -Download -Verbose

if ($Updates.Count -eq 0) {
    Write-Host "`nNo pending updates or drivers found. System is up to date!" -ForegroundColor Green
} else {
    Write-Host "`nDownloaded $($Updates.Count) update(s). Installing everything now..." -ForegroundColor Yellow
    
    # ==========================================================================
    # 5. INSTALL ALL DOWNLOADED UPDATES WITHOUT REBOOTING EARLY
    # ==========================================================================
    Install-WindowsUpdate -ServiceID $MUServiceID -WithHidden -AcceptAll -Install -IgnoreReboot -Verbose
}


# ==============================================================================
# 6. RESTORE SLEEP EXECUTION STATE & RESTART ONLY AFTER EVERYTHING IS DONE
# ==============================================================================
# Release the thread execution lock
[SleepBlocker]::SetThreadExecutionState(0x80000000) | Out-Null

if (Get-WURebootStatus -Silent) {
    Write-Host "`nAll downloads and installations complete! Restarting PC in 15 seconds..." -ForegroundColor Green
    Start-Sleep -Seconds 15
    Restart-Computer -Force
} else {
    Write-Host "`nAll updates installed successfully! No restart required." -ForegroundColor Green
}
#Requires -RunAsAdministrator

Write-Host "Starting automated Windows 11 and Driver update process..." -ForegroundColor Cyan

# ==============================================================================
# 1. ENSURE NUGET & PSWINDOWSUPDATE MODULE ARE INSTALLED
# ==============================================================================
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
    Write-Host "Installing NuGet package provider..." -ForegroundColor Yellow
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
}

if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
    Write-Host "Installing PSWindowsUpdate module..." -ForegroundColor Yellow
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    Install-Module -Name PSWindowsUpdate -Force -Confirm:$false
}

Import-Module PSWindowsUpdate

# ==============================================================================
# 2. ENABLE MICROSOFT UPDATE (FOR DRIVERS & OPTIONAL UPDATES)
# ==============================================================================
Write-Host "Enabling Microsoft Update service to include driver updates..." -ForegroundColor Yellow
Add-WUServiceManager -MicrosoftUpdate -Confirm:$false -ErrorAction SilentlyContinue | Out-Null

# ==============================================================================
# 3. SCAN, DOWNLOAD 100%, INSTALL ALL UPDATES & DRIVERS, AND AUTO-REBOOT
# ==============================================================================
Write-Host "Scanning for all available Windows 11 updates and drivers..." -ForegroundColor Cyan
Write-Host "This will download 100%, install everything, and reboot automatically if required." -ForegroundColor Gray

# -MicrosoftUpdate : Searches Windows Update + Microsoft Update (drivers, .NET, etc.)
# -AcceptAll       : Accepts all EULAs and selects every available update/driver
# -Download        : Downloads 100% of the update payloads before installing
# -Install         : Installs all downloaded updates and drivers
# -AutoReboot      : Automatically restarts the PC if any update or driver requires it
# -Verbose         : Displays real-time download and installation progress
Install-WindowsUpdate -MicrosoftUpdate -AcceptAll -Download -Install -AutoReboot -Verbose

# ==============================================================================
# 4. DOUBLE-CHECK REBOOT STATUS (FALLBACK)
# ==============================================================================
if (Get-WURebootStatus -Silent) {
    Write-Host "`nUpdates require a system restart. Rebooting in 10 seconds..." -ForegroundColor Yellow
    Start-Sleep -Seconds 10
    Restart-Computer -Force
} else {
    Write-Host "`nSystem is completely up to date and no restart is required!" -ForegroundColor Green
}

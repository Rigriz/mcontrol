
param(
    [switch]$ConfirmCleanup
)

$ErrorActionPreference = 'Stop'

# ==============================================================================
# 1. PREVENT SLEEP & ALLOW DOWNLOADS OVER METERED CONNECTIONS
# ==============================================================================
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 0

# Allow Windows Update to download everything even if Ethernet/Wi-Fi is marked as Metered
$WUPolicyPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
if (-not (Test-Path $WUPolicyPath)) { New-Item -Path $WUPolicyPath -Force | Out-Null }
Set-ItemProperty -Path $WUPolicyPath -Name "AllowAutoWindowsUpdateDownloadOverMeteredNetwork" -Value 1 -Type DWord
Remove-ItemProperty -Path $WUPolicyPath -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue

# Disable automatic forced reboot so "Update and restart" / "Update and shut down" shows in Start Menu
$WUAUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
if (-not (Test-Path $WUAUPath)) { New-Item -Path $WUAUPath -Force | Out-Null }
Set-ItemProperty -Path $WUAUPath -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord
Set-ItemProperty -Path $WUAUPath -Name "AUOptions" -Value 4 -Type DWord

# Enable Windows Update setting: "Download updates over metered connections" for current/default user
$UXSettings = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
if (-not (Test-Path $UXSettings)) { New-Item -Path $UXSettings -Force | Out-Null }
Set-ItemProperty -Path $UXSettings -Name "AllowAutoWindowsUpdateDownloadOverMeteredNetwork" -Value 1 -Type DWord

# ==============================================================================
# 2. CREATE LOCAL SYSTEM WORKER SCRIPT (BYPASSES WINRM BLOCKS)
# ==============================================================================
$WorkDir = "C:\ProgramData\Win11AutoUpdate"
if (-not (Test-Path $WorkDir)) { New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null }
$WorkerScript = "$WorkDir\RunUpdate.ps1"

$WorkerContent = @'
Start-Transcript -Path "C:\ProgramData\Win11AutoUpdate\UpdateLog.txt" -Force

# Keep PC awake during entire download & staging process
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class SleepBlocker {
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);
}
"@
[SleepBlocker]::SetThreadExecutionState(0x80000000 -bor 0x00000001 -bor 0x00000002) | Out-Null

# A. Force Microsoft Defender Antivirus / Antimalware Platform & Intelligence Update
Write-Output "1. Updating Microsoft Defender Antivirus & Antimalware Platform..."
$DefenderCmd = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
if (Test-Path $DefenderCmd) {
    Start-Process -FilePath $DefenderCmd -ArgumentList "-SignatureUpdate" -NoNewWindow -Wait -ErrorAction SilentlyContinue
}
Update-MpSignature -ErrorAction SilentlyContinue

# B. Trigger native Windows 11 Settings UI engine ('Download & install' button items)
Write-Output "2. Triggering native UsoClient Scan, Download, and Install..."
Start-Process "UsoClient.exe" -ArgumentList "StartInteractiveScan" -NoNewWindow -Wait -ErrorAction SilentlyContinue
Start-Sleep -Seconds 5
Start-Process "UsoClient.exe" -ArgumentList "StartDownload" -NoNewWindow -Wait -ErrorAction SilentlyContinue
Start-Sleep -Seconds 5
Start-Process "UsoClient.exe" -ArgumentList "StartInstall" -NoNewWindow -Wait -ErrorAction SilentlyContinue

# C. Enable Microsoft Update Service (required for HP Inc., Intel, and Optional Drivers)
$ServiceManager = New-Object -ComObject Microsoft.Update.ServiceManager
try { $ServiceManager.AddService2("7971f918-a847-4430-9279-4a52d1efe18d", 7, "") | Out-Null } catch {}

$Session = New-Object -ComObject Microsoft.Update.Session
$Searcher = $Session.CreateUpdateSearcher()
$Searcher.IncludePotentiallySupersededUpdates = $false

# D. Search BOTH Software Updates AND Hardware Drivers (HP Inc. System/Software, Intel, etc.)
Write-Output "3. Searching for all Software updates and HP/Intel Hardware Drivers..."
$AllUpdates = New-Object -ComObject Microsoft.Update.UpdateColl

$Queries = @(
    "IsInstalled=0 and Type='Software'",
    "IsInstalled=0 and Type='Driver'"
)

foreach ($Query in $Queries) {
    try {
        $Result = $Searcher.Search($Query)
        foreach ($Update in $Result.Updates) {
            # Unhide any optional/driver update sitting behind "Download & install"
            if ($Update.IsHidden) {
                try { $Update.IsHidden = $false } catch {}
            }
            if (-not $Update.EulaAccepted) {
                $Update.AcceptEula()
            }
            $AllUpdates.Add($Update) | Out-Null
            Write-Output "   Queued: $($Update.Title)"
        }
    } catch {
        Write-Output "   Search note ($Query): $($_.Exception.Message)"
    }
}

# E. Download 100% of all queued updates and drivers
if ($AllUpdates.Count -gt 0) {
    Write-Output "4. Downloading 100% of $($AllUpdates.Count) update(s)/driver(s)..."
    $Downloader = $Session.CreateUpdateDownloader()
    $Downloader.Updates = $AllUpdates
    $Downloader.Priority = 3 # High Priority
    $DownloadResult = $Downloader.Download()
    Write-Output "   Download Result Code: $($DownloadResult.ResultCode)"

    # F. Install / Stage 100% of downloaded updates without auto-rebooting
    $UpdatesToInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $AllUpdates) {
        if ($Update.IsDownloaded) {
            $UpdatesToInstall.Add($Update) | Out-Null
        }
    }

    if ($UpdatesToInstall.Count -gt 0) {
        Write-Output "5. Installing/Staging $($UpdatesToInstall.Count) downloaded item(s)..."
        $Installer = $Session.CreateUpdateInstaller()
        $Installer.Updates = $UpdatesToInstall
        $InstallResult = $Installer.Install()
        Write-Output "   Install Result Code: $($InstallResult.ResultCode)"
    }
} else {
    Write-Output "4. No pending COM Software or Driver updates found."
}

# Refresh Windows Update UI & Start Menu Power Options so "Update and restart" appears
Start-Process "UsoClient.exe" -ArgumentList "RefreshSettings" -NoNewWindow -ErrorAction SilentlyContinue

# Release sleep lock (NO Restart-Computer called)
[SleepBlocker]::SetThreadExecutionState(0x80000000) | Out-Null

$SystemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
if ($SystemInfo.RebootRequired) {
    Write-Output "DONE: All updates & HP/Intel drivers downloaded and staged. Start Menu now shows 'Update and restart' / 'Update and shut down'."
} else {
    Write-Output "DONE: All updates & drivers installed. No restart required."
}

Stop-Transcript
Unregister-ScheduledTask -TaskName "Win11AutoUpdate" -Confirm:$false -ErrorAction SilentlyContinue
'@

Set-Content -Path $WorkerScript -Value $WorkerContent -Encoding UTF8 -Force

# ==============================================================================
# 3. RUN IMMEDIATELY AS NT AUTHORITY\SYSTEM VIA SCHEDULED TASK
# ==============================================================================
$TaskName = "Win11AutoUpdate"
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
$Action    = New-ScheduledTaskAction -Execute "PowerShell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$WorkerScript`""
$Principal = New-ScheduledTaskPrincipal -UserId "NT AUTHORITY\SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Principal $Principal -Settings $Settings -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Output "SUCCESS: Metered-connection bypass enabled. Downloading & staging all Windows 11, Defender, HP, and Intel driver updates with 'Update and restart' ready on shutdown."
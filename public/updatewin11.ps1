param(
    [switch]$ConfirmCleanup
)

$ErrorActionPreference = 'Stop'

# ==============================================================================
# 1. PREVENT SLEEP & SET ALL NETWORK CONNECTIONS TO UNMETERED
# ==============================================================================
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 0

$MediaCostPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\NetworkList\DefaultMediaCost"
if (Test-Path $MediaCostPath) {
    Set-ItemProperty -Path $MediaCostPath -Name "Default" -Value 1 -Type DWord -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $MediaCostPath -Name "Ethernet" -Value 1 -Type DWord -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $MediaCostPath -Name "WiFi" -Value 1 -Type DWord -ErrorAction SilentlyContinue
}

$WUPolicyPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
if (-not (Test-Path $WUPolicyPath)) { New-Item -Path $WUPolicyPath -Force | Out-Null }
Set-ItemProperty -Path $WUPolicyPath -Name "AllowAutoWindowsUpdateDownloadOverMeteredNetwork" -Value 1 -Type DWord
Remove-ItemProperty -Path $WUPolicyPath -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue

$UXSettings = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
if (-not (Test-Path $UXSettings)) { New-Item -Path $UXSettings -Force | Out-Null }
Set-ItemProperty -Path $UXSettings -Name "AllowAutoWindowsUpdateDownloadOverMeteredNetwork" -Value 1 -Type DWord

$WUAUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
if (-not (Test-Path $WUAUPath)) { New-Item -Path $WUAUPath -Force | Out-Null }
Set-ItemProperty -Path $WUAUPath -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord
Set-ItemProperty -Path $WUAUPath -Name "AUOptions" -Value 4 -Type DWord

# ==============================================================================
# 2. CREATE LOCAL SYSTEM WORKER SCRIPT
# ==============================================================================
$WorkDir = "C:\ProgramData\Win11AutoUpdate"
if (-not (Test-Path $WorkDir)) { New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null }
$WorkerScript = "$WorkDir\RunUpdate.ps1"

$WorkerContent = @'
Start-Transcript -Path "C:\ProgramData\Win11AutoUpdate\UpdateLog.txt" -Force

# Keep PC awake during entire download & staging phase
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

# B. Register Microsoft Update Service (required for Optional Drivers & extra Windows updates)
$ServiceManager = New-Object -ComObject Microsoft.Update.ServiceManager
try { $ServiceManager.AddService2("7971f918-a847-4430-9279-4a52d1efe18d", 7, "") | Out-Null } catch {}

$Session = New-Object -ComObject Microsoft.Update.Session
$Searcher = $Session.CreateUpdateSearcher()
$Searcher.IncludePotentiallySupersededUpdates = $false

# Explicitly search Windows Update + Microsoft Update across ALL categories including BrowseOnly=1 (Optional Updates)
Write-Output "2. Searching ALL updates including Optional Windows Updates & Optional Drivers (BrowseOnly=1)..."
$AllUpdates = New-Object -ComObject Microsoft.Update.UpdateColl
$SeenIDs = @{}

$Queries = @(
    "IsInstalled=0 and Type='Software'",
    "IsInstalled=0 and Type='Driver'",
    "IsInstalled=0 and BrowseOnly=1",
    "IsInstalled=0 and Type='Driver' and BrowseOnly=1",
    "IsInstalled=0 and IsHidden=1"
)

foreach ($Query in $Queries) {
    try {
        # ServerSelection = 3 (ssOthers / Microsoft Update) ensures optional third-party HP/Intel drivers are returned
        $Searcher.ServerSelection = 3
        $Result = $Searcher.Search($Query)
        foreach ($Update in $Result.Updates) {
            $UpdateID = $Update.Identity.UpdateID
            if (-not $SeenIDs.ContainsKey($UpdateID)) {
                $SeenIDs[$UpdateID] = $true
                if ($Update.IsHidden) {
                    try { $Update.IsHidden = $false } catch {}
                }
                if (-not $Update.EulaAccepted) {
                    $Update.AcceptEula()
                }
                $AllUpdates.Add($Update) | Out-Null
                Write-Output "   Queued [$($Update.Type) | BrowseOnly=$($Update.BrowseOnly)]: $($Update.Title)"
            }
        }
    } catch {
        Write-Output "   Search note ($Query): $($_.Exception.Message)"
    }
}

# C. Download 100% of all queued updates & optional drivers
if ($AllUpdates.Count -gt 0) {
    Write-Output "3. Downloading 100% of $($AllUpdates.Count) item(s)..."
    $Downloader = $Session.CreateUpdateDownloader()
    $Downloader.Updates = $AllUpdates
    $Downloader.Priority = 3 # High Priority
    $DownloadResult = $Downloader.Download()
    Write-Output "   Download Result Code: $($DownloadResult.ResultCode)"

    # D. Install / Stage 100% of downloaded updates & optional drivers
    $UpdatesToInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $AllUpdates) {
        if ($Update.IsDownloaded) {
            $UpdatesToInstall.Add($Update) | Out-Null
        }
    }

    if ($UpdatesToInstall.Count -gt 0) {
        Write-Output "4. Installing/Staging $($UpdatesToInstall.Count) downloaded item(s)..."
        $Installer = $Session.CreateUpdateInstaller()
        $Installer.Updates = $UpdatesToInstall
        $InstallResult = $Installer.Install()
        Write-Output "   Install Result Code: $($InstallResult.ResultCode)"
    }
} else {
    Write-Output "3. No pending COM updates or optional drivers found."
}

# E. Trigger Windows 11 Settings UI Engine to finalize any remaining UI-queued Optional Updates
Write-Output "5. Syncing Windows 11 Settings UI engine..."
Start-Process "UsoClient.exe" -ArgumentList "StartInteractiveScan" -NoNewWindow -Wait -ErrorAction SilentlyContinue
Start-Sleep -Seconds 5
Start-Process "UsoClient.exe" -ArgumentList "StartDownload" -NoNewWindow -Wait -ErrorAction SilentlyContinue
Start-Sleep -Seconds 5
Start-Process "UsoClient.exe" -ArgumentList "StartInstall" -NoNewWindow -Wait -ErrorAction SilentlyContinue
Start-Process "UsoClient.exe" -ArgumentList "RefreshSettings" -NoNewWindow -Wait -ErrorAction SilentlyContinue

# Release sleep lock
[SleepBlocker]::SetThreadExecutionState(0x80000000) | Out-Null

$SystemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
$PendingReboot = $SystemInfo.RebootRequired -or (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")

Stop-Transcript
Unregister-ScheduledTask -TaskName "Win11AutoUpdate" -Confirm:$false -ErrorAction SilentlyContinue

# F. Trigger Windows 11's official "Update and restart" sequence once all downloads & staging finish
if ($PendingReboot) {
    Start-Sleep -Seconds 10
    Start-Process "UsoClient.exe" -ArgumentList "RestartDevice" -NoNewWindow -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 15
    shutdown.exe /r /t 5 /c "Applying Windows 11, Optional Updates, and Driver updates..."
}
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

Write-Output "SUCCESS: Scanning, downloading, and installing all main + Optional Windows & Driver updates (BrowseOnly=1 included), followed by 'Update and restart'."

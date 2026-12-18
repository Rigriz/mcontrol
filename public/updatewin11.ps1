param(
    [switch]$ConfirmCleanup
)

$ErrorActionPreference = 'Stop'

# 1. Disable sleep & display timeout so downloads never interrupt
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 0

# 2. Trigger Windows 11 Settings UI engine ('Download & install' optional/feature items)
Start-Process "UsoClient.exe" -ArgumentList "StartInteractiveScan" -NoNewWindow
Start-Sleep -Seconds 5
Start-Process "UsoClient.exe" -ArgumentList "StartDownload" -NoNewWindow
Start-Process "UsoClient.exe" -ArgumentList "StartInstall" -NoNewWindow

# 3. Create local worker script to bypass WinRM restrictions on Windows Update API
$WorkDir = "C:\ProgramData\Win11AutoUpdate"
if (-not (Test-Path $WorkDir)) { New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null }
$WorkerScript = "$WorkDir\RunUpdate.ps1"

$WorkerContent = @'
Start-Transcript -Path "C:\ProgramData\Win11AutoUpdate\UpdateLog.txt" -Force

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class SleepBlocker {
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);
}
"@
[SleepBlocker]::SetThreadExecutionState(0x80000000 -bor 0x00000001 -bor 0x00000002) | Out-Null

# Enable Microsoft Update (pulls Optional Drivers & extra Windows 11 updates)
$ServiceManager = New-Object -ComObject Microsoft.Update.ServiceManager
try { $ServiceManager.AddService2("7971f918-a847-4430-9279-4a52d1efe18d", 7, "") | Out-Null } catch {}

# Search, Accept EULAs, Download 100%, and Install everything
$Session = New-Object -ComObject Microsoft.Update.Session
$Searcher = $Session.CreateUpdateSearcher()
$SearchResult = $Searcher.Search("IsInstalled=0 and IsHidden=0")

if ($SearchResult.Updates.Count -gt 0) {
    $UpdatesToDownload = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $SearchResult.Updates) {
        Write-Output "Queued: $($Update.Title)"
        if (-not $Update.EulaAccepted) { $Update.AcceptEula() }
        $UpdatesToDownload.Add($Update) | Out-Null
    }

    Write-Output "Downloading 100% of updates and drivers..."
    $Downloader = $Session.CreateUpdateDownloader()
    $Downloader.Updates = $UpdatesToDownload
    $Downloader.Download() | Out-Null

    $UpdatesToInstall = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($Update in $SearchResult.Updates) {
        if ($Update.IsDownloaded) { $UpdatesToInstall.Add($Update) | Out-Null }
    }

    if ($UpdatesToInstall.Count -gt 0) {
        Write-Output "Installing $($UpdatesToInstall.Count) updates..."
        $Installer = $Session.CreateUpdateInstaller()
        $Installer.Updates = $UpdatesToInstall
        $Installer.Install() | Out-Null
    }
}

[SleepBlocker]::SetThreadExecutionState(0x80000000) | Out-Null

$SystemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
$PendingReboot = $SystemInfo.RebootRequired -or (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")

Stop-Transcript
Unregister-ScheduledTask -TaskName "Win11AutoUpdate" -Confirm:$false -ErrorAction SilentlyContinue

if ($PendingReboot) {
    Start-Sleep -Seconds 10
    Restart-Computer -Force
}
'@

Set-Content -Path $WorkerScript -Value $WorkerContent -Encoding UTF8 -Force

# 4. Run immediately as NT AUTHORITY\SYSTEM via Scheduled Task
$TaskName = "Win11AutoUpdate"
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
$Action = New-ScheduledTaskAction -Execute "PowerShell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$WorkerScript`""
$Principal = New-ScheduledTaskPrincipal -UserId "NT AUTHORITY\SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Principal $Principal -Settings $Settings -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Output "SUCCESS: Windows 11 & Driver update started in background (Sleep disabled, auto-reboot enabled)."

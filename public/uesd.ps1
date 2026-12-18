
#Requires -RunAsAdministrator

Write-Host "Applying system configurations..." -ForegroundColor Cyan

# ==============================================================================
# 1. SET KEYBOARD & LANGUAGE ONLY TO ENGLISH (UNITED STATES)
# ==============================================================================
Write-Host "1. Setting language strictly to English (United States)..." -ForegroundColor Yellow

Set-WinSystemLocale -SystemLocale "en-US"
Set-WinUILanguageOverride -Language "en-US"

# Overwrite the user language list so ONLY en-US (US QWERTY keyboard) exists
$LangList = New-WinUserLanguageList -Language "en-US"
$LangList[0].InputMethodTips.Clear()
$LangList[0].InputMethodTips.Add("0409:00000409") # 0409:00000409 = US English Keyboard
Set-WinUserLanguageList -LanguageList $LangList -Force


# ==============================================================================
# 2. ENABLE DO NOT DISTURB & DISABLE ALL POP-UP (TOAST) NOTIFICATIONS
# ==============================================================================
Write-Host "2. Enabling Do Not Disturb and disabling all pop-up notifications..." -ForegroundColor Yellow

# Disable Toast Notifications for Current User
$PushNotifPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications"
if (-not (Test-Path $PushNotifPath)) { New-Item -Path $PushNotifPath -Force | Out-Null }
Set-ItemProperty -Path $PushNotifPath -Name "ToastEnabled" -Value 0 -Type DWord

# Enable Quiet Hours / Do Not Disturb (Windows 10/11)
$QuietHoursPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings"
if (-not (Test-Path $QuietHoursPath)) { New-Item -Path $QuietHoursPath -Force | Out-Null }
Set-ItemProperty -Path $QuietHoursPath -Name "NOC_GLOBAL_SETTING_TOASTS_ENABLED" -Value 0 -Type DWord
Set-ItemProperty -Path $QuietHoursPath -Name "NOC_GLOBAL_SETTING_ALLOW_CRITICAL_TOASTS_ABOVE_LOCK" -Value 0 -Type DWord

# Disable Windows 11 Do Not Disturb / Focus Assist Priority Mode (2 = Alarms Only / Full DND)
$CloudStorePath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\CloudStore\Store\DefaultAccount\Current\default`$windows.data.notifications.quiethourssettings\windows.data.notifications.quiethourssettings"
if (Test-Path $CloudStorePath) {
    # Disables automatic rules so DND stays locked
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings" -Name "NOC_GLOBAL_SETTING_SUPPRESS_TOASTS_WHILE_DUPLICATING" -Value 1 -Type DWord -ErrorAction SilentlyContinue
}

# System-wide Policy to block all toast notifications
$ExplorerPolicyPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer"
if (-not (Test-Path $ExplorerPolicyPath)) { New-Item -Path $ExplorerPolicyPath -Force | Out-Null }
Set-ItemProperty -Path $ExplorerPolicyPath -Name "DisableNotificationCenter" -Value 1 -Type DWord


# ==============================================================================
# 3. DISABLE ALL STARTUP APPS (MATCHING TASK MANAGER -> STARTUP APPS)
# ==============================================================================
Write-Host "3. Disabling all Task Manager Startup Apps..." -ForegroundColor Yellow

# Byte array used by Windows Task Manager to mark an app as "Disabled"
# (03 00 00 00 followed by 8 zero bytes)
$DisabledBytes = [byte[]](0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00)

# Helper function to disable entries in StartupApproved registry paths
function Disable-StartupApprovedEntries {
    param (
        [string]$RunPath,
        [string]$ApprovedPath
    )

    if (-not (Test-Path $ApprovedPath)) {
        New-Item -Path $ApprovedPath -Force | Out-Null
    }

    # First, mark every existing entry inside StartupApproved as Disabled
    $existingApproved = Get-Item -Path $ApprovedPath -ErrorAction SilentlyContinue
    if ($existingApproved) {
        foreach ($prop in $existingApproved.Property) {
            Set-ItemProperty -Path $ApprovedPath -Name $prop -Value $DisabledBytes -Type Binary
            Write-Host "   Disabled (Approved): $prop" -ForegroundColor DarkGray
        }
    }

    # Second, ensure every app listed in the Run key has a corresponding Disabled entry in StartupApproved
    $runKey = Get-Item -Path $RunPath -ErrorAction SilentlyContinue
    if ($runKey) {
        foreach ($prop in $runKey.Property) {
            Set-ItemProperty -Path $ApprovedPath -Name $prop -Value $DisabledBytes -Type Binary
            Write-Host "   Disabled (Run):      $prop" -ForegroundColor DarkGray
        }
    }
}

# A. Disable Standard Registry Startup Apps (Current User & Local Machine, 64-bit & 32-bit)
Disable-StartupApprovedEntries `
    -RunPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" `
    -ApprovedPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"

Disable-StartupApprovedEntries `
    -RunPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" `
    -ApprovedPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"

Disable-StartupApprovedEntries `
    -RunPath "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run" `
    -ApprovedPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"

# B. Disable Startup Folder Shortcuts (User & All Users)
$StartupFolderApprovedUser = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
$StartupFolderApprovedAll  = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"

if (-not (Test-Path $StartupFolderApprovedUser)) { New-Item -Path $StartupFolderApprovedUser -Force | Out-Null }
if (-not (Test-Path $StartupFolderApprovedAll))  { New-Item -Path $StartupFolderApprovedAll -Force | Out-Null }

$UserStartupFiles = Get-ChildItem -Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup" -File -ErrorAction SilentlyContinue
foreach ($file in $UserStartupFiles) {
    if ($file.Name -ne "desktop.ini") {
        Set-ItemProperty -Path $StartupFolderApprovedUser -Name $file.Name -Value $DisabledBytes -Type Binary
        Write-Host "   Disabled (User Folder): $($file.Name)" -ForegroundColor DarkGray
    }
}

$AllUsersStartupFiles = Get-ChildItem -Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup" -File -ErrorAction SilentlyContinue
foreach ($file in $AllUsersStartupFiles) {
    if ($file.Name -ne "desktop.ini") {
        Set-ItemProperty -Path $StartupFolderApprovedAll -Name $file.Name -Value $DisabledBytes -Type Binary
        Write-Host "   Disabled (Common Folder): $($file.Name)" -ForegroundColor DarkGray
    }
}

# C. Disable Microsoft Store / UWP AppX Startup Tasks (e.g., Cortana, Teams, OneDrive UWP, Spotify, etc.)
$PackageBasePath = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData"
if (Test-Path $PackageBasePath) {
    $StartupTasks = Get-ChildItem -Path $PackageBasePath -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq "StartupId" -or $_.PSParentPath -like "*StartupTask*" }
    
    # Target all subkeys under SystemAppData that contain a 'State' property (used by UWP Startup tasks)
    $AllSubKeys = Get-ChildItem -Path $PackageBasePath -Recurse -ErrorAction SilentlyContinue
    foreach ($key in $AllSubKeys) {
        $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
        if ($null -ne $props.State) {
            # State = 1 means Disabled by User in Task Manager (State = 2 means Enabled)
            Set-ItemProperty -Path $key.PSPath -Name "State" -Value 1 -Type DWord
            Write-Host "   Disabled (UWP App):  $($key.PSChildName)" -ForegroundColor DarkGray
        }
    }
}

Write-Host "`nAll settings applied! Please sign out or restart your PC for all changes to take full effect." -ForegroundColor Green

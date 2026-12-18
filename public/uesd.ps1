# Set system keyboard language settings to English (United States)
Set-WinSystemLocale en-US
Set-WinUserLanguageList -Language en-US -Force

# Enable Do Not Disturb
Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;
public class DoNotDisturb {
    [DllImport("kernel32.dll", CharSet=CharSet.Auto)]
    public static extern bool AreNotificationsEnabled();
    [DllImport("kernel32.dll", CharSet=CharSet.Auto)]
    public static extern bool EnableNotifications();
}
"@
[DoNotDisturb]::EnableNotifications()

# Disable all pop-up notifications
$notificationServices = Get-Service -Name *Notification*
foreach ($service in $notificationServices) {
    Stop-Service -Name $service.Name -Force
    Set-Service -Name $service.Name -StartupType Disabled
}

# Disable all apps from starting up
Get-StartApps | Disable-StartApp

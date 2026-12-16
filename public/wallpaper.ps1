
#Requires -RunAsAdministrator

Write-Host "Stopping Rainmeter and Wallpaper processes..." -ForegroundColor Cyan
$ProcessesToStop = @(
    "Rainmeter",
    "Lively",
    "Lively.UI.WinUI",
    "Lively.PlayerCefSharp",
    "Lively.PlayerWebView2",
    "wallpaper32",
    "wallpaper64",
    "Sucrose.Backgroundog",
    "WinDynamicDesktop"
)

foreach ($Proc in $ProcessesToStop) {
    Get-Process -Name $Proc -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

# Target applications to uninstall
$TargetApps = @(
    "Rainmeter",
    "Lively Wallpaper",
    "Wallpaper Engine",
    "Sucrose Wallpaper Engine",
    "WinDynamicDesktop"
)

Write-Host "Searching for installed desktop customization apps..." -ForegroundColor Cyan

# 1. Uninstall traditional Win32 / NSIS / MSI programs via Registry
$UninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

foreach ($Path in $UninstallPaths) {
    $Installed = Get-ItemProperty $Path -ErrorAction SilentlyContinue | Where-Object {
        $DisplayName = $_.DisplayName
        $DisplayName -and ($TargetApps | Where-Object { $DisplayName -like "*$_*" })
    }

    foreach ($App in $Installed) {
        Write-Host "Uninstalling $($App.DisplayName)..." -ForegroundColor Yellow
        $UninstallString = $App.QuietUninstallString
        if (-not $UninstallString) {
            $UninstallString = $App.UninstallString
        }

        if ($UninstallString) {
            if ($UninstallString -match "msiexec\.exe") {
                $Guid = [regex]::Match($UninstallString, "\{[A-F0-9-]+\}").Value
                if ($Guid) {
                    Start-Process "msiexec.exe" -ArgumentList "/x $Guid /qn /norestart" -Wait
                }
            } else {
                # Handle NSIS/Inno Setup installers (Rainmeter, Lively, etc.)
                $ExePath = $UninstallString -replace '"', ''
                if ($ExePath -match "^(.*?\.exe)\s*(.*)$") {
                    $File = $Matches[1]
                    $Args = $Matches[2]
                    if ($Args -notmatch "/S|/SILENT|/VERYSILENT") {
                        $Args = "$Args /S".Trim()
                    }
                    Start-Process -FilePath $File -ArgumentList $Args -Wait -ErrorAction SilentlyContinue
                }
            }
        }
    }
}

# 2. Uninstall Microsoft Store / MSIX versions (e.g., Lively Wallpaper, WinDynamicDesktop)
$AppxTargets = @("*LivelyWallpaper*", "*Rainmeter*", "*WinDynamicDesktop*", "*Sucrose*")
foreach ($Pattern in $AppxTargets) {
    Get-AppxPackage -AllUsers -Name $Pattern -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
    Get-AppxPackage -Name $Pattern -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue
}

# 3. Clean up leftover Rainmeter & Lively user folders
Write-Host "Cleaning up leftover configuration folders..." -ForegroundColor Cyan
$LeftoverFolders = @(
    "$env:APPDATA\Rainmeter",
    "$env:LOCALAPPDATA\Lively Wallpaper",
    "$env:ProgramFiles\Rainmeter",
    "${env:ProgramFiles(x86)}\Rainmeter",
    "$env:ProgramFiles\Lively Wallpaper"
)

foreach ($Folder in $LeftoverFolders) {
    if (Test-Path $Folder) {
        Remove-Item -Path $Folder -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 4. Reset Wallpaper to Default Windows 11 Bloom Wallpaper
Write-Host "Resetting wallpaper to Windows 11 default..." -ForegroundColor Cyan

$DefaultWin11Wallpaper = "C:\Windows\Web\Wallpaper\Windows\img0.jpg"

if (Test-Path $DefaultWin11Wallpaper) {
    # Remove any transcoded cached wallpapers so Windows doesn't revert
    $TranscodedPath = "$env:APPDATA\Microsoft\Windows\Themes\TranscodedWallpaper"
    $CachedFilesPath = "$env:APPDATA\Microsoft\Windows\Themes\CachedFiles"
    
    if (Test-Path $TranscodedPath) { Remove-Item $TranscodedPath -Force -ErrorAction SilentlyContinue }
    if (Test-Path $CachedFilesPath) { Remove-Item $CachedFilesPath -Recurse -Force -ErrorAction SilentlyContinue }

    # Set registry keys for wallpaper style (Fill = 10, Tile = 0)
    Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name Wallpaper -Value $DefaultWin11Wallpaper
    Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name WallpaperStyle -Value "10"
    Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name TileWallpaper -Value "0"

    # Use Windows User32 API to apply the wallpaper immediately without restarting
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class Wallpaper {
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
}
"@
    [Wallpaper]::SystemParametersInfo(20, 0, $DefaultWin11Wallpaper, 3) | Out-Null
    Write-Host "Default Windows 11 wallpaper applied successfully!" -ForegroundColor Green
} else {
    Write-Warning "Default Windows 11 wallpaper not found at $DefaultWin11Wallpaper."
}

Write-Host "Cleanup complete! A quick sign-out or reboot is recommended if any shell extensions remain." -ForegroundColor Green



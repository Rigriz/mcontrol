# install-wingspan.ps1
# Silently locates Wingspan (.msi or .exe) in Downloads and installs it for All Users.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# 1. Verify Administrator privileges
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Output "FAILED: Please run this script with Administrator privileges."
    exit 1
}

# 2. Search Downloads folders for Wingspan (.msi or .exe), picking the newest file
$searchPaths = @(
    "$env:USERPROFILE\Downloads\*Wingspan*.msi",
    "$env:USERPROFILE\Downloads\*Wingspan*.exe",
    "C:\Users\*\Downloads\*Wingspan*.msi",
    "C:\Users\*\Downloads\*Wingspan*.exe"
)

$installer = Get-ChildItem -Path $searchPaths -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (-not $installer) {
    Write-Output "FAILED: No Wingspan (.msi or .exe) installer found in Downloads."
    exit 1
}

Write-Output "Found installer: $($installer.FullName)"
Write-Output "Starting silent installation for all users..."

try {
    if ($installer.Extension -ieq '.msi') {
        # MSI silent all-users installation
        $msiArgs = "/i `"$($installer.FullName)`" ALLUSERS=1 /qn /norestart"
        $process = Start-Process -FilePath "msiexec.exe" -ArgumentList $msiArgs -Wait -PassThru
    }
    else {
        # EXE silent installation (covers Squirrel/Electron and standard wrappers)
        $process = Start-Process -FilePath $installer.FullName -ArgumentList "--silent", "/S", "/ALLUSERS" -Wait -PassThru
    }

    # Exit code 0 = Success, 3010 = Success (reboot required)
    if ($process.ExitCode -eq 0 -or $process.ExitCode -eq 3010) {
        Write-Output "SUCCESS: Wingspan installed cleanly (Exit Code: $($process.ExitCode))."
        exit 0
    }
    else {
        Write-Output "FAILED: Installer exited with code $($process.ExitCode)."
        exit 1
    }
}
catch {
    Write-Output "FAILED: $($_.Exception.Message)"
    exit 1
}

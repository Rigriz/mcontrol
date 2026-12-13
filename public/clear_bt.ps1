param(
    [switch]$ConfirmCleanup
)

$ErrorActionPreference = 'Continue'

$Profile = 'C:\Users\BMSIT'
$Protected = @('Downloads', 'AppData', 'OneDrive')

$DeletedFiles = 0
$DeletedFolders = 0
$SkippedLinks = 0
$Errors = 0

Write-Output "================================"
Write-Output " BMSIT PROFILE CLEANUP"
Write-Output "================================"

# Verify profile
if (-not (Test-Path -LiteralPath $Profile -PathType Container)) {
    Write-Output "FAILED: BMSIT profile not found."
    exit 1
}

# Require administrator privileges
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)

if (-not $principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    Write-Output "FAILED: Administrator privileges required."
    exit 1
}

# Require explicit authorization
if (-not $ConfirmCleanup) {
    Write-Output "FAILED: Cleanup authorization missing."
    exit 1
}

function Remove-ProfileItem {
    param(
        [System.IO.FileSystemInfo]$Item,
        [switch]$KeepShortcuts
    )

    try {
        # Never follow symbolic links or junctions
        if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            $script:SkippedLinks++
            return
        }

        if ($Item.PSIsContainer) {

            $children = @(Get-ChildItem -LiteralPath $Item.FullName `
                -Force -ErrorAction Stop)

            foreach ($child in $children) {
                Remove-ProfileItem -Item $child `
                    -KeepShortcuts:$KeepShortcuts
            }

            # Preserve folders containing desktop shortcuts
            if ($KeepShortcuts) {
                $remaining = @(Get-ChildItem -LiteralPath $Item.FullName `
                    -Force -ErrorAction Stop)

                if ($remaining.Count -gt 0) {
                    return
                }
            }

            Remove-Item -LiteralPath $Item.FullName `
                -Force -ErrorAction Stop

            $script:DeletedFolders++
        }
        else {

            if ($KeepShortcuts -and
                $Item.Extension -in @('.lnk', '.url')) {
                Write-Output "PRESERVED SHORTCUT: $($Item.Name)"
                return
            }

            Remove-Item -LiteralPath $Item.FullName `
                -Force -ErrorAction Stop

            $script:DeletedFiles++
        }
    }
    catch {
        $script:Errors++
        Write-Output "ERROR: $($Item.FullName)"
        Write-Output $_.Exception.Message
    }
}

# Clean profile directories
$items = Get-ChildItem -LiteralPath $Profile `
    -Force -ErrorAction Stop

foreach ($item in $items) {

    # Preserve important profile data
    if ($item.Name -in $Protected -or
        $item.Name -match '^(NTUSER\.DAT|NTUSER\.INI)(\.|$)') {

        Write-Output "PRESERVED: $($item.Name)"
        continue
    }

    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        $SkippedLinks++
        continue
    }

    Write-Output "Cleaning: $($item.Name)"

    if ($item.Name -ieq 'Desktop') {

        # Keep shortcuts and their parent directories
        $children = @(Get-ChildItem -LiteralPath $item.FullName `
            -Force -ErrorAction Stop)

        foreach ($child in $children) {
            Remove-ProfileItem -Item $child -KeepShortcuts
        }
    }
    else {
        Remove-ProfileItem -Item $item
    }
}

# Empty only BMSIT's Recycle Bin
try {
    $account = [Security.Principal.NTAccount]::new(
        "$env:COMPUTERNAME\BMSIT"
    )

    $sid = $account.Translate(
        [Security.Principal.SecurityIdentifier]
    ).Value

    $recycleBin = "C:\`$Recycle.Bin\$sid"

    if (Test-Path -LiteralPath $recycleBin) {

        Get-ChildItem -LiteralPath $recycleBin -Force |
            ForEach-Object {
                try {
                    Remove-Item -LiteralPath $_.FullName `
                        -Recurse -Force -ErrorAction Stop
                }
                catch {
                    $script:Errors++
                    Write-Output "RECYCLE BIN ERROR: $($_.Exception.Message)"
                }
            }

        Write-Output "Recycle Bin cleanup attempted."
    }
}
catch {
    $Errors++
    Write-Output "Recycle Bin warning: $($_.Exception.Message)"
}

# Final report
Write-Output ""
Write-Output "================================"
Write-Output " CLEANUP REPORT"
Write-Output "================================"

Write-Output "Profile: $Profile"
Write-Output "Deleted files: $DeletedFiles"
Write-Output "Deleted folders: $DeletedFolders"
Write-Output "Skipped links: $SkippedLinks"
Write-Output "Errors: $Errors"

Write-Output "Downloads: PRESERVED"
Write-Output "Desktop shortcuts: PRESERVED"
Write-Output "AppData: PRESERVED"
Write-Output "OneDrive: PRESERVED"

if ($Errors -gt 0) {
    Write-Output "RESULT: PARTIAL CLEANUP"
    exit 1
}

Write-Output "RESULT: SUCCESS"
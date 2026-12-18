
param(
    [switch]$ConfirmCleanup
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Profile = 'C:\Users\BMSIT'

# Never delete these folders or their contents.
$Protected = @(
    'Downloads',
    'AppData',
    'OneDrive'
)

# Preserve these folders but clean their contents.
$PreserveFolders = @(
    'Desktop',
    'Documents',
    'Pictures',
    'Videos',
    'Music',
    'Contacts',
    'Favorites',
    'Links',
    'Saved Games',
    'Searches'
)

$DeletedFiles = 0
$DeletedFolders = 0
$SkippedLinks = 0
$PreservedShortcuts = 0
$PreservedDotItems = 0
$Errors = 0

Write-Output '================================'
Write-Output ' BMSIT PROFILE CLEANUP'
Write-Output '================================'

# --------------------------------------------------
# 1. VERIFY PROFILE
# --------------------------------------------------

if (-not (Test-Path -LiteralPath $Profile -PathType Container)) {
    throw "BMSIT profile not found: $Profile"
}

# --------------------------------------------------
# 2. VERIFY ADMINISTRATOR PRIVILEGES
# --------------------------------------------------

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)

if (-not $principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    throw 'Administrator privileges required.'
}

# --------------------------------------------------
# 3. REQUIRE EXPLICIT AUTHORIZATION
# --------------------------------------------------

if (-not $ConfirmCleanup) {
    throw 'Cleanup authorization missing. Run with -ConfirmCleanup.'
}

# --------------------------------------------------
# 4. RECURSIVE CLEANUP FUNCTION
# --------------------------------------------------

function Remove-ProfileItem {

    param(
        [System.IO.FileSystemInfo]$Item,
        [switch]$KeepShortcuts
    )

    try {

        $Item.Refresh()

        # NEVER DELETE DOT-PREFIXED FILES OR FOLDERS.
        if ($Item.Name.StartsWith('.')) {

            $script:PreservedDotItems++

            Write-Output "PRESERVED DOT ITEM: $($Item.FullName)"
            return
        }

        # NEVER FOLLOW JUNCTIONS OR SYMBOLIC LINKS.
        if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {

            $script:SkippedLinks++
            Write-Output "SKIPPED LINK: $($Item.FullName)"
            return
        }

        # DIRECTORY
        if ($Item.PSIsContainer) {

            $children = @(
                Get-ChildItem -LiteralPath $Item.FullName `
                    -Force -ErrorAction Stop
            )

            foreach ($child in $children) {

                Remove-ProfileItem `
                    -Item $child `
                    -KeepShortcuts:$KeepShortcuts
            }

            # Keep folders containing desktop shortcuts.
            if ($KeepShortcuts) {

                $remaining = @(
                    Get-ChildItem -LiteralPath $Item.FullName `
                        -Force -ErrorAction Stop
                )

                if ($remaining.Count -gt 0) {
                    return
                }
            }

            Remove-Item -LiteralPath $Item.FullName `
                -Force -ErrorAction Stop

            $script:DeletedFolders++
        }

        # FILE
        else {

            # Preserve desktop shortcuts.
            if ($KeepShortcuts -and
                $Item.Extension -in @('.lnk', '.url')) {

                $script:PreservedShortcuts++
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

# --------------------------------------------------
# 5. CLEAN CONTENTS BUT PRESERVE FOLDER ITSELF
# --------------------------------------------------

function Clear-PreservedFolder {

    param(
        [string]$FolderName
    )

    $FolderPath = Join-Path $Profile $FolderName

    # Recreate missing standard folders.
    if (-not (Test-Path -LiteralPath $FolderPath)) {

        New-Item -Path $FolderPath `
            -ItemType Directory -Force | Out-Null

        Write-Output "RECREATED FOLDER: $FolderName"
        return
    }

    $folder = Get-Item -LiteralPath $FolderPath -Force

    # Do not operate through junctions.
    if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) {

        Write-Output "SKIPPED LINKED FOLDER: $FolderName"
        $script:SkippedLinks++
        return
    }

    if (-not $folder.PSIsContainer) {

        Write-Output "WARNING: $FolderName is not a directory."
        return
    }

    Write-Output "CLEANING CONTENTS: $FolderName"

    $children = @(
        Get-ChildItem -LiteralPath $FolderPath `
            -Force -ErrorAction Stop
    )

    foreach ($child in $children) {

        if ($FolderName -eq 'Desktop') {

            Remove-ProfileItem -Item $child -KeepShortcuts

        }
        else {

            Remove-ProfileItem -Item $child
        }
    }

    # Parent folder is never deleted.
}

# --------------------------------------------------
# 6. PROCESS PROFILE ROOT
# --------------------------------------------------

Write-Output ''
Write-Output 'Starting profile cleanup...'

$items = @(
    Get-ChildItem -LiteralPath $Profile `
        -Force -ErrorAction Stop
)

foreach ($item in $items) {

    # Preserve Downloads, AppData and OneDrive completely.
    if ($item.Name -in $Protected) {

        Write-Output "FULLY PRESERVED: $($item.Name)"
        continue
    }

    # Preserve ALL dot-prefixed root items.
    if ($item.Name.StartsWith('.')) {

        $PreservedDotItems++
        Write-Output "PRESERVED DOT ITEM: $($item.Name)"
        continue
    }

    # Preserve Windows profile registry files.
    if ($item.Name -match '^(NTUSER\.DAT|NTUSER\.INI)(\.|$)') {

        Write-Output "PRESERVED REGISTRY FILE: $($item.Name)"
        continue
    }

    # Preserve standard folders, clean their contents.
    if ($item.Name -in $PreserveFolders) {

        Clear-PreservedFolder -FolderName $item.Name
        continue
    }

    # Do not follow root-level junctions.
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {

        Write-Output "SKIPPED LINK: $($item.Name)"
        $SkippedLinks++
        continue
    }

    # Remove everything else.
    Write-Output "REMOVING: $($item.Name)"

    Remove-ProfileItem -Item $item
}

# --------------------------------------------------
# 7. RECREATE MISSING STANDARD FOLDERS
# --------------------------------------------------

Write-Output ''
Write-Output 'Checking standard profile folders...'

foreach ($folderName in $PreserveFolders) {

    $folderPath = Join-Path $Profile $folderName

    if (-not (Test-Path -LiteralPath $folderPath)) {

        try {

            New-Item -Path $folderPath `
                -ItemType Directory -Force | Out-Null

            Write-Output "RECREATED: $folderName"

        }
        catch {

            $Errors++
            Write-Output "FAILED TO RECREATE: $folderName"
            Write-Output $_.Exception.Message
        }
    }
}

# --------------------------------------------------
# 8. EMPTY BMSIT RECYCLE BIN
# --------------------------------------------------

Write-Output ''
Write-Output 'Processing BMSIT Recycle Bin...'

try {

    $account = [Security.Principal.NTAccount]::new(
        "$env:COMPUTERNAME\BMSIT"
    )

    $sid = $account.Translate(
        [Security.Principal.SecurityIdentifier]
    ).Value

    $recycleBin = "C:\`$Recycle.Bin\$sid"

    if (Test-Path -LiteralPath $recycleBin) {

        $recycleItems = @(
            Get-ChildItem -LiteralPath $recycleBin `
                -Force -ErrorAction Stop
        )

        foreach ($recycleItem in $recycleItems) {

            Remove-ProfileItem -Item $recycleItem
        }

        Write-Output 'Recycle Bin cleanup attempted.'
    }
    else {

        Write-Output 'BMSIT Recycle Bin is already empty.'
    }

}
catch {

    $Errors++
    Write-Output "RECYCLE BIN WARNING: $($_.Exception.Message)"
}

# --------------------------------------------------
# 9. FINAL REPORT
# --------------------------------------------------

Write-Output ''
Write-Output '================================'
Write-Output ' CLEANUP REPORT'
Write-Output '================================'

Write-Output "Profile: $Profile"
Write-Output "Deleted files: $DeletedFiles"
Write-Output "Deleted folders: $DeletedFolders"
Write-Output "Preserved shortcuts: $PreservedShortcuts"
Write-Output "Preserved dot items: $PreservedDotItems"
Write-Output "Skipped links: $SkippedLinks"
Write-Output "Errors: $Errors"

Write-Output ''
Write-Output 'PROTECTED FOLDERS:'

foreach ($folder in $Protected) {
    Write-Output "$folder : PRESERVED"
}

Write-Output ''
Write-Output 'STANDARD FOLDERS:'

foreach ($folder in $PreserveFolders) {
    Write-Output "$folder : PRESERVED"
}

Write-Output ''
Write-Output 'ALL DOT-PREFIXED ITEMS: PRESERVED'

if ($Errors -gt 0) {

    Write-Output 'RESULT: PARTIAL CLEANUP'
    exit 1
}

Write-Output 'RESULT: SUCCESS'


$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$url = 'http://172.16.17.5:8000/wingspan.exe'
$installer = Join-Path $env:TEMP 'wingspan.exe'

try {
    Write-Output "Downloading wingspan.exe from $url..."
    Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 60

    # Verify it is a real Windows EXE (starts with 'MZ' bytes), not an HTML page
    $bytes = [System.IO.File]::ReadAllBytes($installer)
    if ($bytes.Length -lt 1024 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        throw "Downloaded file is not a valid Windows executable (check URL: $url)."
    }

    Write-Output "Installing Wingspan silently ($([math]::Round($bytes.Length / 1MB, 2)) MB)..."
    $process = Start-Process -FilePath $installer -ArgumentList "--silent", "/S", "/VERYSILENT", "/ALLUSERS" -Wait -PassThru

    if ($process.ExitCode -eq 0 -or $process.ExitCode -eq 3010) {
        Write-Output "SUCCESS: Wingspan installed (Exit Code: $($process.ExitCode))."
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
finally {
    if (Test-Path $installer) {
        Remove-Item $installer -Force -ErrorAction SilentlyContinue
    }
}

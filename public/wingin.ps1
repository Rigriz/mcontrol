$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$url = 'http://172.16.17.5:8000'
$installer = Join-Path $env:TEMP 'wingspan.exe'

try {
    Write-Output "Downloading wingspan.exe from $url..."
    Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 60

    if (-not (Test-Path $installer) -or (Get-Item $installer).Length -eq 0) {
        throw "Downloaded file is missing or empty."
    }

    Write-Output "Installing Wingspan silently..."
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

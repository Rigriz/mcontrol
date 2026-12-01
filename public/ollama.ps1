
# ==========================================
# OLLAMA WINDOWS LAN INSTALLER
# No Login | No Docker | Local AI API
# ==========================================

$ErrorActionPreference = "Stop"
$Port = 11434
$HostAddress = "0.0.0.0:$Port"

Write-Host "`n====================================="
Write-Host "       OLLAMA LAN INSTALLER"
Write-Host "====================================="

# 1. Check Administrator privileges
$Principal = New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)

if (-not $Principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)) {
    Write-Host "ERROR: Run PowerShell as Administrator."
    exit 1
}

# 2. Check Windows architecture
if (-not [Environment]::Is64BitOperatingSystem) {
    throw "64-bit Windows is required."
}

# 3. Install Ollama if missing
$Ollama = Get-Command ollama -ErrorAction SilentlyContinue

if (-not $Ollama) {
    Write-Host "`nInstalling Ollama..."

    irm https://ollama.com/install.ps1 | iex

    # Refresh PATH
    $env:Path = [Environment]::GetEnvironmentVariable(
        "Path", "Machine"
    ) + ";" + [Environment]::GetEnvironmentVariable(
        "Path", "User"
    )

    $Ollama = Get-Command ollama -ErrorAction SilentlyContinue

    if (-not $Ollama) {
        throw "Ollama installation completed but CLI was not found. Reopen PowerShell and retry."
    }
}
else {
    Write-Host "`nOllama already installed."
}

# 4. Configure Ollama to listen on LAN
Write-Host "`nConfiguring LAN API..."

[Environment]::SetEnvironmentVariable(
    "OLLAMA_HOST",
    $HostAddress,
    "Machine"
)

# 5. Configure Windows Firewall
Write-Host "`nConfiguring firewall..."

Get-NetFirewallRule -DisplayName "Ollama LAN API" `
    -ErrorAction SilentlyContinue |
    Remove-NetFirewallRule

New-NetFirewallRule `
    -DisplayName "Ollama LAN API" `
    -Direction Inbound `
    -Protocol TCP `
    -LocalPort $Port `
    -RemoteAddress LocalSubnet `
    -Action Allow `
    -Profile Private `
    -Enabled True | Out-Null

# 6. Stop existing Ollama processes
Write-Host "`nRestarting Ollama..."

Get-Process ollama -ErrorAction SilentlyContinue |
    Stop-Process -Force

Start-Sleep -Seconds 3

# 7. Start Ollama with LAN configuration
$OllamaPath = (Get-Command ollama).Source

$env:OLLAMA_HOST = $HostAddress

Start-Process `
    -FilePath $OllamaPath `
    -ArgumentList "serve" `
    -WindowStyle Hidden

# 8. Wait for API
Write-Host "`nWaiting for Ollama API..."

$Ready = $false

for ($i = 1; $i -le 30; $i++) {
    try {
        $Response = Invoke-RestMethod `
            -Uri "http://127.0.0.1:$Port/api/tags" `
            -TimeoutSec 3

        $Ready = $true
        break
    }
    catch {
        Start-Sleep -Seconds 2
    }
}

if (-not $Ready) {
    throw "Ollama API failed to start. Check Ollama logs and existing services."
}

# 9. Get LAN IP addresses
$IPs = Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object {
        $_.IPAddress -notlike "127.*" -and
        $_.IPAddress -notlike "169.254.*"
    }

# 10. Display installed models
Write-Host "`n====================================="
Write-Host "       INSTALLATION SUCCESS"
Write-Host "====================================="

Write-Host "`nOllama Version:"
ollama --version

Write-Host "`nInstalled Models:"
ollama list

Write-Host "`nLAN IP Addresses:"

foreach ($IP in $IPs) {
    Write-Host "http://$($IP.IPAddress):$Port"
}

Write-Host "`nAPI Endpoint:"
Write-Host "http://YOUR-WINDOWS-IP:$Port/api"

Write-Host "`nAPI Test:"
Write-Host "http://YOUR-WINDOWS-IP:$Port/api/tags"

Write-Host "`nNo login required."
Write-Host "Ollama LAN setup completed!"
Write-Host "====================================="

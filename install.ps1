#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Install Node.js + DeepSeek Harness (dsh) on Windows and register a scheduled
  task that keeps `dsh web` running.

.DESCRIPTION
  - Installs Node.js if missing or older than 22.
  - Installs @deepseek-ai/dsh globally.
  - Creates an install directory with workspace, logs, state and dsh.env.
  - Registers a hidden scheduled task (DSH-Web) that runs watchdog.ps1 at logon.
  - Starts the task and prints the local URL / token hint.

.PARAMETER InstallDir
  Where DSH data and logs live. Default: C:\dsh

.PARAMETER Port
  Local port for dsh web. Default: 3080

.PARAMETER NodeVersion
  Node.js version to install when needed. Default: v24.18.1

.PARAMETER Registry
  npm registry. Default: npmmirror; falls back to registry.npmjs.org.

.EXAMPLE
  .\install.ps1

.EXAMPLE
  .\install.ps1 -InstallDir D:\dsh -Port 3080 -NoStart
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\dsh',
    [int]$Port = 3080,
    [string]$NodeVersion = 'v24.18.1',
    [string]$Registry = 'https://registry.npmmirror.com',
    [switch]$NoAutostart,
    [switch]$NoStart
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) {
    Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss'), $Message) -ForegroundColor Cyan
}

function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

function Get-NodeMajor {
    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node) { return 0 }
    try {
        $v = (& node -v 2>$null).TrimStart('v')
        return [int]($v.Split('.')[0])
    } catch {
        return 0
    }
}

function Install-Node {
    $major = Get-NodeMajor
    if ($major -ge 22) {
        Write-Step "Node.js already installed: $(& node -v)"
        return
    }

    $arch = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
    $msi = Join-Path $env:TEMP "node-$NodeVersion-$arch.msi"
    $urls = @(
        "https://npmmirror.com/mirrors/node/$NodeVersion/node-$NodeVersion-$arch.msi",
        "https://nodejs.org/dist/$NodeVersion/node-$NodeVersion-$arch.msi"
    )

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ok = $false
    foreach ($url in $urls) {
        try {
            Write-Step "Downloading Node.js: $url"
            Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing -TimeoutSec 900
            if ((Get-Item $msi).Length -gt 1000000) { $ok = $true; break }
        } catch {
            Write-Host "  download failed: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    if (-not $ok) { throw 'Could not download Node.js. Install Node.js 22+ manually and rerun.' }

    Write-Step 'Installing Node.js silently (msiexec)'
    $proc = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
    if ($proc.ExitCode -ne 0) { throw "Node.js installer exited with code $($proc.ExitCode)" }
    Refresh-Path
    Write-Step "Node.js: $(& node -v) / npm $(& npm -v)"
}

function Install-Dsh {
    $npm = Get-Command npm -ErrorAction SilentlyContinue
    if (-not $npm) { throw 'npm not found. Reopen PowerShell after installing Node.js.' }

    Write-Step "Installing @deepseek-ai/dsh from $Registry"
    & npm install -g '@deepseek-ai/dsh@latest' --registry=$Registry --no-fund --no-audit
    if ($LASTEXITCODE -ne 0 -and $Registry -ne 'https://registry.npmjs.org') {
        Write-Host '  registry failed, retrying with registry.npmjs.org' -ForegroundColor Yellow
        & npm install -g '@deepseek-ai/dsh@latest' --registry='https://registry.npmjs.org' --no-fund --no-audit
    }
    if ($LASTEXITCODE -ne 0) { throw 'npm install -g @deepseek-ai/dsh failed.' }

    Refresh-Path
    $dsh = Get-Command dsh -ErrorAction SilentlyContinue
    if (-not $dsh) { throw 'dsh command not found after install. Check npm global bin path.' }
    Write-Step "dsh: $($dsh.Source) ($(& dsh --version 2>$null))"
    return $dsh.Source
}

Write-Step "Install directory: $InstallDir"
New-Item -ItemType Directory -Force -Path $InstallDir,
    (Join-Path $InstallDir 'workspace'),
    (Join-Path $InstallDir 'logs'),
    (Join-Path $InstallDir 'state') | Out-Null

Install-Node
$dshPath = Install-Dsh

$envFile = Join-Path $InstallDir 'dsh.env'
if (-not (Test-Path $envFile)) {
    $example = Join-Path $PSScriptRoot 'dsh.env.example'
    if (Test-Path $example) {
        Copy-Item $example $envFile -Force
    } else {
        @'
# Optional environment variables for dsh web.
# DEEPSEEK_API_KEY=sk-xxxxxxxxxxxxxxxx
# NODE_OPTIONS=--max-old-space-size=512
'@ | Set-Content -Path $envFile -Encoding UTF8
    }
}

$watchdog = Join-Path $InstallDir 'watchdog.ps1'
Copy-Item (Join-Path $PSScriptRoot 'watchdog.ps1') $watchdog -Force

if (-not $NoAutostart) {
    $taskName = 'DSH-Web'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -InstallDir "{1}" -Port {2} -DshCommand "{3}"' -f $watchdog, $InstallDir, $Port, $dshPath)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
        -ExecutionTimeLimit (New-TimeSpan -Days 0) -MultipleInstances IgnoreNew

    Write-Step "Registering scheduled task: $taskName"
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
        -Principal $principal -Settings $settings -Force | Out-Null

    if (-not $NoStart) {
        Write-Step "Starting $taskName"
        Start-ScheduledTask -TaskName $taskName
    }
} elseif (-not $NoStart) {
    Write-Step 'NoAutostart: starting watchdog in this session'
    Start-Process powershell.exe -ArgumentList ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -InstallDir "{1}" -Port {2} -DshCommand "{3}"' -f $watchdog, $InstallDir, $Port, $dshPath)
}

if (-not $NoStart) {
    Write-Step "Waiting for http://127.0.0.1:$Port/ ..."
    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 2
        try {
            $r = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/" -UseBasicParsing -TimeoutSec 5
            if ($r.StatusCode -eq 200) { $ready = $true; break }
        } catch { }
    }
    if ($ready) {
        Write-Step 'dsh web is up.'
    } else {
        Write-Host 'dsh web did not answer yet. Check logs:' -ForegroundColor Yellow
        Write-Host "  Get-Content `"$InstallDir\logs\dsh-web.out`" -Tail 80"
        Write-Host "  Get-Content `"$InstallDir\logs\dsh-web.err`" -Tail 80"
    }

    Write-Host ''
    Write-Host 'Next steps:' -ForegroundColor Green
    Write-Host "  1. Read the token URL:  .\show-url.ps1 -InstallDir `"$InstallDir`""
    Write-Host "  2. Tunnel it:           ssh -N -L $Port`:127.0.0.1:$Port <user>@<server>"
    Write-Host '  3. Do NOT expose the port to the public internet.'
}

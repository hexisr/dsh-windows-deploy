#Requires -Version 5.1
<#
.SYNOPSIS
  Keep `dsh web` running on Windows. Started by the DSH-Web scheduled task.

.DESCRIPTION
  Reads KEY=VALUE lines from <InstallDir>\dsh.env, starts `dsh web` in a loop,
  writes the child PID to <InstallDir>\state\dsh.pid and appends output to
  <InstallDir>\logs\dsh-web.out / dsh-web.err.

  This script is intentionally ASCII-only: Windows PowerShell 5.1 may read
  UTF-8 without BOM as ANSI.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\dsh',
    [int]$Port = 3080,
    [string]$DshCommand = ''
)

$ErrorActionPreference = 'Continue'

$logDir = Join-Path $InstallDir 'logs'
$stateDir = Join-Path $InstallDir 'state'
New-Item -ItemType Directory -Force -Path $logDir, $stateDir | Out-Null

$logFile = Join-Path $logDir 'watchdog.log'
$outFile = Join-Path $logDir 'dsh-web.out'
$errFile = Join-Path $logDir 'dsh-web.err'
$pidFile = Join-Path $stateDir 'dsh.pid'
$envFile = Join-Path $InstallDir 'dsh.env'

function Log([string]$Message) {
    $line = '[{0}] {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -Path $logFile -Value $line -Encoding UTF8
    Write-Host $line
}

function Import-DshEnv {
    if (-not (Test-Path $envFile)) { return }
    foreach ($line in Get-Content $envFile -Encoding UTF8) {
        $trim = $line.Trim()
        if (-not $trim -or $trim.StartsWith('#')) { continue }
        $idx = $trim.IndexOf('=')
        if ($idx -lt 1) { continue }
        $name = $trim.Substring(0, $idx).Trim()
        $value = $trim.Substring($idx + 1).Trim()
        if ($name -match '^[A-Za-z_][A-Za-z0-9_]*$') {
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
        }
    }
}

Import-DshEnv

if (-not $DshCommand) {
    $cmd = Get-Command dsh -ErrorAction SilentlyContinue
    if ($cmd) { $DshCommand = $cmd.Source }
}
if (-not $DshCommand -or -not (Test-Path $DshCommand)) {
    Log "ERROR: dsh command not found. Install it with: npm install -g @deepseek-ai/dsh"
    exit 1
}

Log "watchdog starting: dsh=$DshCommand port=$Port install=$InstallDir"

while ($true) {
    $cmdLine = '/c ""{0}" web --no-open --port {1} >> "{2}" 2>> "{3}""' -f $DshCommand, $Port, $outFile, $errFile
    Log "starting dsh web"
    try {
        $proc = Start-Process -FilePath $env:ComSpec -ArgumentList $cmdLine -NoNewWindow -PassThru
        Set-Content -Path $pidFile -Value $proc.Id -Encoding ASCII
        Log "dsh wrapper pid=$($proc.Id)"
        $proc.WaitForExit()
        Log "dsh exited code=$($proc.ExitCode); restarting in 5s"
    } catch {
        Log "launch failed: $($_.Exception.Message); retry in 5s"
    } finally {
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 5
}

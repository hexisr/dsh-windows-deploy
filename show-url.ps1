#Requires -Version 5.1
<#
.SYNOPSIS
  Print the current dsh web URL (including the one-time token) from the log.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\dsh'
)

$logFile = Join-Path $InstallDir 'logs\dsh-web.out'
if (-not (Test-Path $logFile)) {
    Write-Host "Log not found: $logFile" -ForegroundColor Red
    Write-Host 'Start the DSH-Web scheduled task first, or check watchdog.log.'
    exit 1
}

$lines = Get-Content $logFile -Tail 400 -Encoding UTF8
$url = $lines | Select-String -Pattern 'http://127\.0\.0\.1:\d+/\?\S+' -AllMatches |
    ForEach-Object { $_.Matches.Value } | Select-Object -Last 1

if (-not $url) {
    Write-Host 'No token URL found yet. Current log tail:' -ForegroundColor Yellow
    $lines | Select-Object -Last 30
    exit 1
}

Write-Host 'DSH Web URL (token is a password, do not share it):' -ForegroundColor Green
Write-Host $url

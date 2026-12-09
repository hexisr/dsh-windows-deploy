#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Stop and remove the DSH-Web scheduled task.

.PARAMETER InstallDir
  Install directory used by install.ps1. Default: C:\dsh

.PARAMETER Port
  Local port used by dsh web. Default: 3080

.PARAMETER RemoveFiles
  Also delete the install directory (workspace, logs, dsh.env). Off by default.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\dsh',
    [int]$Port = 3080,
    [switch]$RemoveFiles
)

$ErrorActionPreference = 'Continue'
$taskName = 'DSH-Web'

Write-Host "Stopping scheduled task: $taskName"
Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue

$pidFile = Join-Path $InstallDir 'state\dsh.pid'
if (Test-Path $pidFile) {
    $wrapperPid = Get-Content $pidFile -ErrorAction SilentlyContinue
    if ($wrapperPid) {
        Write-Host "Stopping wrapper PID $wrapperPid"
        Stop-Process -Id ([int]$wrapperPid) -Force -ErrorAction SilentlyContinue
    }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
}

# Stop this install's dsh process only (matched by port), not other DSH instances.
$dshProcesses = Get-CimInstance Win32_Process -Filter "Name='node.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*dsh*web*' -and $_.CommandLine -like "*--port $Port*" }
foreach ($p in $dshProcesses) {
    Write-Host "Stopping dsh PID $($p.ProcessId)"
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}

if ($RemoveFiles) {
    Write-Host "Removing $InstallDir"
    Remove-Item $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host 'Done.'

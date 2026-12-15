<#
.SYNOPSIS
    Install the GitHub hosts updater and register a daily scheduled task.

.DESCRIPTION
    Copies update_github_hosts.ps1 to a stable location, creates a launcher
    that records the detected Python path (optional, used to download the IP
    list), registers a daily scheduled task running as SYSTEM, and runs it
    once to apply the hosts entries.

.NOTES
    Run as Administrator.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:ProgramData 'github-hosts-updater'),
    [string]$Time = '09:00',
    [string]$PythonPath = '',
    [string]$TaskName = 'GitHubHostsUpdater',
    [switch]$SkipFirstRun
)

$ErrorActionPreference = 'Stop'

$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw 'Please run this script in an elevated PowerShell (Run as Administrator).' }

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$source = Join-Path $scriptDir 'update_github_hosts.ps1'
if (-not (Test-Path $source)) { throw "update_github_hosts.ps1 not found next to install.ps1" }

New-Item -ItemType Directory -Force $InstallDir | Out-Null
Copy-Item $source (Join-Path $InstallDir 'update_github_hosts.ps1') -Force

# Detect Python (optional; Invoke-WebRequest / curl are used as fallback).
if (-not $PythonPath) {
    foreach ($name in @('python', 'py')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { $PythonPath = $cmd.Source; break }
    }
}

$launcher = Join-Path $InstallDir 'run.cmd'
$cmdLines = @('@echo off')
if ($PythonPath) { $cmdLines += ('set "PYTHON_EXE=' + $PythonPath + '"') }
$cmdLines += ('powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $InstallDir 'update_github_hosts.ps1') + '"')
[IO.File]::WriteAllLines($launcher, $cmdLines, [Text.Encoding]::ASCII)

$taskRun = 'cmd.exe /c "' + $launcher + '"'
$out = & schtasks.exe /Create /SC DAILY /ST $Time /TN $TaskName /TR $taskRun /RU 'SYSTEM' /RL HIGHEST /F 2>&1
Write-Host ($out -join "`n")

if (-not $SkipFirstRun) {
    & schtasks.exe /Run /TN $TaskName | Out-Null
    Start-Sleep -Seconds 15
    $log = Join-Path $InstallDir 'update.log'
    if (Test-Path $log) { Get-Content $log -Tail 3 }
}

Write-Host ''
Write-Host "Installed to: $InstallDir"
Write-Host "Scheduled task '$TaskName' runs daily at $Time as SYSTEM."
Write-Host 'Run "uninstall.ps1" to remove the task and restore GitHub-related hosts entries.'

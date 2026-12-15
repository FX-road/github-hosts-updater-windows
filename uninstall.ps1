<#
.SYNOPSIS
    Uninstall the GitHub hosts updater.

.DESCRIPTION
    Removes the scheduled task, the installed files, and (by default) the
    GitHub-related entries written to the hosts file by this tool. Other
    hosts entries are left untouched. A backup (hosts.backup) is kept in the
    install directory before the hosts file is rewritten.

.NOTES
    Run as Administrator.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:ProgramData 'github-hosts-updater'),
    [string]$TaskName = 'GitHubHostsUpdater',
    [switch]$KeepHostsEntries
)

$ErrorActionPreference = 'Stop'

$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw 'Please run this script in an elevated PowerShell (Run as Administrator).' }

& schtasks.exe /Delete /TN $TaskName /F 2>$null | Out-Null

if (-not $KeepHostsEntries) {
    $hostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($line in [IO.File]::ReadAllLines($hostsPath)) {
        if (($line -match 'github') -or ($line -match '--- github')) { continue }
        $kept.Add($line)
    }
    attrib -R $hostsPath 2>$null | Out-Null
    [IO.File]::WriteAllLines($hostsPath, $kept.ToArray(), [Text.Encoding]::ASCII)
    ipconfig /flushdns 2>$null | Out-Null
}

if (Test-Path $InstallDir) {
    $backup = Join-Path $InstallDir 'hosts.backup'
    if (Test-Path $backup) {
        $keep = Join-Path $env:TEMP ('github-hosts-backup-' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
        Copy-Item $backup $keep -Force
        Write-Host "Hosts backup saved to: $keep"
    }
    Remove-Item $InstallDir -Recurse -Force
}

Write-Host 'Uninstalled. GitHub-related hosts entries removed; backup path printed above.'

<#
.SYNOPSIS
    GitHub hosts auto updater for Windows.

.DESCRIPTION
    Downloads a community-maintained list of GitHub IP addresses (GitHub520),
    tests each candidate IP with a TCP handshake, picks the fastest reachable
    ones and writes them into the system hosts file. Existing hosts entries
    are preserved; only GitHub-related entries between marker comments are
    replaced.

    This is a workaround for DNS pollution / unstable connections to GitHub.
    The IP list is maintained by the community and can change at any time.

.NOTES
    Run as Administrator (writing the system hosts file requires elevation).
    Tested on Windows 10 / 11 with Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\update_github_hosts.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\update_github_hosts.ps1 -PreferredOnly
#>
[CmdletBinding()]
param(
    [string]$LogDir = (Join-Path $env:ProgramData 'github-hosts-updater'),
    [int]$TcpTimeoutMs = 2500,
    [switch]$NoFlushDns,
    [switch]$PreferredOnly,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

$HostsPath   = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$SourceUrl   = 'https://raw.hellogithub.com/hosts'
$MarkerStart = '# --- github start (auto) ---'
$MarkerEnd   = '# --- github end ---'

# Candidate IP pools. Measured at run time; unreachable IPs are skipped.
$Preferred = [ordered]@{
    'github.com'                    = @('20.26.156.215','4.237.22.38','20.200.245.247','20.27.177.113','140.82.112.4','140.82.113.3','140.82.113.4','140.82.114.3','140.82.114.4','20.205.243.166','20.248.137.48','140.82.121.3','140.82.121.4','20.207.73.82','140.82.112.3')
    'api.github.com'                = @('20.205.243.168','140.82.112.6','140.82.113.6')
    'codeload.github.com'           = @('20.205.243.165','140.82.112.9','140.82.113.9','140.82.121.9')
    'raw.githubusercontent.com'     = @('185.199.109.133','185.199.108.133','185.199.111.133','185.199.110.133')
    'objects.githubusercontent.com' = @('185.199.109.133','185.199.108.133','185.199.111.133')
    'gist.githubusercontent.com'    = @('185.199.109.133','185.199.108.133')
    'avatars.githubusercontent.com' = @('185.199.109.133','185.199.108.133')
}

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force $LogDir | Out-Null }
        Add-Content -Path (Join-Path $LogDir 'update.log') -Value $line -Encoding UTF8
    } catch { }
    if (-not $Quiet) { Write-Host $line }
}

function Test-Https {
    param([string]$Ip, [string]$HostName, [int]$Port = 443, [int]$TimeoutMs = $TcpTimeoutMs)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $ar = $client.BeginConnect($Ip, $Port, $null, $null)
        if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return -1 }
        $client.EndConnect($ar)
        $client.ReceiveTimeout = $TimeoutMs
        $client.SendTimeout = $TimeoutMs
        $callback = [System.Net.Security.RemoteCertificateValidationCallback]{
            param($sender, $certificate, $chain, $sslPolicyErrors)
            return $true
        }
        $ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false, $callback)
        $ssl.AuthenticateAsClient($HostName)
        $req = "HEAD / HTTP/1.1`r`nHost: $HostName`r`nConnection: close`r`n`r`n"
        $bytes = [Text.Encoding]::ASCII.GetBytes($req)
        $ssl.Write($bytes, 0, $bytes.Length)
        $ssl.Flush()
        $buf = New-Object byte[] 128
        $n = $ssl.Read($buf, 0, $buf.Length)
        $ssl.Close()
        if ($n -le 0) { return -1 }
        $line = [Text.Encoding]::ASCII.GetString($buf, 0, $n).Split("`r`n")[0]
        if ($line -match '^HTTP/1\.[01] 2\d\d|^HTTP/1\.[01] 3\d\d') {
            return [int]$sw.ElapsedMilliseconds
        }
        return -1
    } catch {
        return -1
    } finally {
        $client.Close()
    }
}

function Get-RemoteList {
    $tmp = Join-Path $env:TEMP 'gh_hosts_new.txt'
    if (Test-Path $tmp) { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }

    # 1) Python (path can be injected through PYTHON_EXE by install.ps1)
    $pyCandidates = @()
    if ($env:PYTHON_EXE) { $pyCandidates += $env:PYTHON_EXE }
    foreach ($name in @('python', 'py')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { $pyCandidates += $cmd.Source }
    }
    foreach ($py in $pyCandidates) {
        try {
            & $py -c "import urllib.request;open(r'$tmp','wb').write(urllib.request.urlopen('$SourceUrl',timeout=25).read())" 2>$null
            if ((Test-Path $tmp) -and ((Get-Item $tmp).Length -gt 200)) { return $tmp }
        } catch { }
    }

    # 2) Invoke-WebRequest
    try {
        Invoke-WebRequest $SourceUrl -UseBasicParsing -OutFile $tmp -TimeoutSec 25 -ErrorAction Stop
        if ((Test-Path $tmp) -and ((Get-Item $tmp).Length -gt 200)) { return $tmp }
    } catch { }

    # 3) curl.exe
    try {
        curl.exe -s --max-time 25 $SourceUrl -o $tmp 2>$null
        if ((Test-Path $tmp) -and ((Get-Item $tmp).Length -gt 200)) { return $tmp }
    } catch { }

    return $null
}

try {
    $listFile = Get-RemoteList
    if (-not $listFile) { throw 'Failed to download the GitHub hosts list.' }

    # Parse the downloaded list into host -> [ips]
    $map = @{}
    if (-not $PreferredOnly) {
        foreach ($line in [IO.File]::ReadAllLines($listFile)) {
            if ($line -match '^\s*(\d+\.\d+\.\d+\.\d+)\s+(\S+)\s*$') {
                $ip = $Matches[1]; $hostName = $Matches[2].ToLower()
                if (-not $map.ContainsKey($hostName)) {
                    $map[$hostName] = New-Object System.Collections.Generic.List[string]
                }
                if (-not $map[$hostName].Contains($ip)) { $map[$hostName].Add($ip) }
            }
        }
    }

    # Pick up to two reachable IPs per host, preferring the built-in candidate pool.
    $chosen = @{}
    foreach ($hostName in $Preferred.Keys) {
        $cands = New-Object System.Collections.Generic.List[string]
        foreach ($ip in $Preferred[$hostName]) { if (-not $cands.Contains($ip)) { $cands.Add($ip) } }
        if ($map.ContainsKey($hostName)) {
            foreach ($ip in $map[$hostName]) { if (-not $cands.Contains($ip)) { $cands.Add($ip) } }
        }

        $picked = New-Object System.Collections.Generic.List[string]
        $live = @()
        foreach ($ip in $cands) {
            
            $ms = Test-Https -Ip $ip -HostName $hostName
            if ($ms -ge 0) { $live += [pscustomobject]@{ Ip = $ip; Ms = $ms } }
        }
        foreach ($item in ($live | Sort-Object Ms | Select-Object -First 2)) { $picked.Add($item.Ip) }
        if ($picked.Count -eq 0 -and $map.ContainsKey($hostName)) {
            foreach ($ip in $map[$hostName]) { $picked.Add($ip) }
        }
        $chosen[$hostName] = $picked
    }

    if ($chosen['github.com'].Count -eq 0) { throw 'No reachable github.com IP found.' }

    # Build the new hosts content: keep everything except old GitHub entries.
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($line in [IO.File]::ReadAllLines($HostsPath)) {
        if (($line -match 'github') -or ($line -match '--- github')) { continue }
        $lines.Add($line)
    }
    if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
    $lines.Add($MarkerStart)
    foreach ($hostName in $chosen.Keys) {
        foreach ($ip in $chosen[$hostName]) {
            $lines.Add(('{0,-24} {1}' -f $ip, $hostName))
        }
    }
    if (-not $PreferredOnly) {
        foreach ($hostName in $map.Keys) {
            if ($chosen.ContainsKey($hostName)) { continue }
            if ($hostName -match 'github') {
                foreach ($ip in $map[$hostName]) {
                    $lines.Add(('{0,-24} {1}' -f $ip, $hostName))
                }
            }
        }
    }
    $lines.Add($MarkerEnd)

    # Backup current hosts, then write the new one.
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Force $LogDir | Out-Null }
    Copy-Item $HostsPath (Join-Path $LogDir 'hosts.backup') -Force

    attrib -R $HostsPath 2>$null | Out-Null
    [IO.File]::WriteAllLines($HostsPath, $lines.ToArray(), [Text.Encoding]::ASCII)

    if (-not $NoFlushDns) { ipconfig /flushdns 2>$null | Out-Null }

    $summary = ($chosen.Keys | ForEach-Object { "$_=$($chosen[$_] -join '/')" }) -join ' ; '
    Write-Log "updated hosts, total lines=$($lines.Count) $summary"
}
catch {
    Write-Log ("failed: " + $_.Exception.Message) 'ERROR'
    exit 1
}

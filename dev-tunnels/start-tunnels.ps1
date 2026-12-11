param(
  [ValidateNotNullOrEmpty()][string[]]$Tunnels,
  [string]$DevTunnelPath,
  [switch]$Scheduled,
  [switch]$InstallTask,
  [switch]$UninstallTask
)

. "$PSScriptRoot\common.ps1"
$logs = "$env:USERPROFILE\.t3\tunnel-logs"
$summaryLog = Join-Path $logs 'start-tunnels.log'
$stateFile = Join-Path $logs 'enabled-tunnels.txt'
$taskName = "T3 Control Tunnels - $userSid"

function Test-Forwarding([int[]]$Ports) {
  foreach ($port in $Ports) {
    $request = [Net.HttpWebRequest]::Create("http://127.0.0.1:$port/.well-known/t3/environment")
    $request.Proxy = $null
    $request.AllowAutoRedirect = $false
    $request.Timeout = 5000
    $request.ReadWriteTimeout = 5000
    $response = $null
    try {
      $response = $request.GetResponse()
      if ($response.StatusCode -ne 200) { return $false }
      $reader = [IO.StreamReader]::new($response.GetResponseStream())
      try {
        $descriptor = $reader.ReadToEnd() | ConvertFrom-Json
        if (-not $descriptor.environmentId) { return $false }
      } finally {
        $reader.Dispose()
      }
    } catch {
      return $false
    } finally {
      if ($response) { $response.Dispose() }
    }
  }
  return $true
}

function Start-TunnelConnection([string]$TunnelName) {
  $info = Get-TunnelInfo $TunnelName
  $client = Get-DevTunnelProcess connect $TunnelName
  if (@($client).Count -gt 1) { throw "Multiple local clients for $TunnelName." }
  $listening = Test-Listeners $info.Ports $client
  if ($listening) {
    if (Test-Forwarding $info.Ports) { return }
    # The worker may have disconnected during the probe.
    $info = Get-TunnelInfo $TunnelName
    $null = Test-Listeners $info.Ports $client
  }
  if ($info.Hosts -eq 0) { throw "Worker host is offline. Leaving the local client unchanged." }

  if ($client) {
    $reason = if ($listening) { 'T3 probe failed' } else { 'missing listeners' }
    Write-TunnelLog "Recycling $TunnelName client PID $($client.ProcessId) ($reason)."
    Stop-OwnedProcess $client
    $null = Test-Listeners $info.Ports $null
  }
  $launched = Start-DevTunnel connect $TunnelName
  Wait-Listeners $info.Ports $launched { Get-DevTunnelProcess connect $TunnelName }
  if (-not (Test-Forwarding $info.Ports)) {
    throw "T3 probe failed after connecting on port(s) $($info.Ports -join ', '). See $logs."
  }
  Write-TunnelLog "$TunnelName forwarding on port(s) $($info.Ports -join ', ')."
}

Invoke-Locked 'T3TunnelConnections' {
  if (($Scheduled -and ($InstallTask -or $UninstallTask)) -or ($InstallTask -and $UninstallTask)) {
    throw 'Choose only one of -Scheduled, -InstallTask or -UninstallTask.'
  }
  if ($UninstallTask) { Remove-TunnelTask; return }
  $enabled = @(Get-EnabledTunnels)
  $names = @(Get-TunnelNames $Tunnels)
  if ($Scheduled) {
    $names = @($enabled | Where-Object { -not $names -or $_ -in $names })
    if (-not $names) { return }
  } elseif (-not $names) {
    throw 'Pass -Tunnels with one or more tunnel names.'
  }

  $devTunnel = Resolve-DevTunnel
  if ($InstallTask) { Register-TunnelTask $PSCommandPath "-Tunnels $($names -join ',')" }
  if (-not $Scheduled) {
    $added = @($names | Where-Object { $_ -notin $enabled })
    if ($added) {
      Set-Content -LiteralPath $stateFile -Value ($enabled + $added)
      Write-TunnelLog "Enabled $($added -join ', ')."
    }
  }

  $failures = foreach ($name in $names) {
    try {
      Start-TunnelConnection $name
      if (-not $Scheduled) { Write-Host "$name ready." }
    } catch {
      "$name - $_"
    }
  }
  if ($failures) { throw ($failures -join [Environment]::NewLine) }
}

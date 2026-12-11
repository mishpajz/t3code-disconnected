param(
  [ValidateNotNullOrEmpty()][string[]]$Tunnels,
  [string]$DevTunnelPath
)

. "$PSScriptRoot\common.ps1"
$logs = "$env:USERPROFILE\.t3\tunnel-logs"
$summaryLog = Join-Path $logs 'start-tunnels.log'
$stateFile = Join-Path $logs 'enabled-tunnels.txt'

Invoke-Locked 'T3TunnelConnections' {
  $enabled = @(Get-EnabledTunnels)
  $names = @(Get-TunnelNames $Tunnels)
  if (-not $names) { $names = $enabled }
  if (-not $names) { return }
  $remaining = @($enabled | Where-Object { $_ -notin $names })
  Set-Content -LiteralPath $stateFile -Value $remaining
  $devTunnel = Resolve-DevTunnel
  foreach ($name in $names) {
    foreach ($client in Get-DevTunnelProcess connect $name) { Stop-OwnedProcess $client }
    Write-TunnelLog "Stopped $name."
  }
}

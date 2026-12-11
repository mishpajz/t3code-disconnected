param(
  [Parameter(Mandatory)][ValidateRange(1,65535)][int]$Port,
  [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string]$Tunnel,
  [string]$DevTunnelPath
)

. "$PSScriptRoot\common.ps1"
$logs = "$env:USERPROFILE\.t3\worker-logs"
$summaryLog = Join-Path $logs 'start-worker.log'
$stateFile = Join-Path $logs "worker-$Port.txt"

Invoke-Locked "T3Worker-$Port" {
  if (Test-Path -LiteralPath $stateFile) {
    if ((Get-Content -LiteralPath $stateFile) -ne $Tunnel) {
      throw "A different tunnel is enabled on port $Port."
    }
    Remove-Item -LiteralPath $stateFile
    Write-TunnelLog "Disabled $Tunnel on port $Port."
  }
  $devTunnel = Resolve-DevTunnel
  $server = Get-WorkerProcess $Port
  if (@($server).Count -gt 1) { throw "Multiple T3 servers match port $Port." }
  $null = Test-Listeners $Port $server
  foreach ($local in Get-DevTunnelProcess host $Tunnel) { Stop-OwnedProcess $local }
  if ($server) { Stop-OwnedProcess $server }
  Write-TunnelLog "Stopped $Tunnel and T3 on port $Port."
}

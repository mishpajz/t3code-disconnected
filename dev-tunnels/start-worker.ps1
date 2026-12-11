param(
  [Parameter(Mandatory)][ValidateRange(1,65535)][int]$Port,
  [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')][string]$Tunnel,
  [string]$Repos = $PWD.Path,
  [string]$DevTunnelPath,
  [switch]$Scheduled,
  [switch]$InstallTask,
  [switch]$UninstallTask
)

. "$PSScriptRoot\common.ps1"
$logs = "$env:USERPROFILE\.t3\worker-logs"
$summaryLog = Join-Path $logs 'start-worker.log'
$stateFile = Join-Path $logs "worker-$Port.txt"
$taskName = "T3 Worker ($Port - $Tunnel) - $userSid"

function Start-WorkerServer {
  $server = Get-WorkerProcess $Port
  if (@($server).Count -gt 1) { throw "Multiple T3 servers match port $Port." }
  if (Test-Listeners $Port $server) { return }
  if ($server) { throw "T3 PID $($server.ProcessId) is running but not listening on 127.0.0.1:$Port." }

  $shim = "$env:USERPROFILE\.t3\bin\t3.cmd"
  Write-TunnelLog "Starting t3 serve on 127.0.0.1:$Port in $Repos."
  $command = '/d /v:off /s /c ""{0}" serve --host 127.0.0.1 --port {1} "{2}""' -f $shim, $Port, $Repos
  $launcher = Start-Process -FilePath 'cmd.exe' -WindowStyle Hidden -ArgumentList $command -PassThru `
    -RedirectStandardOutput "$logs\t3-$Port.log" -RedirectStandardError "$logs\t3-$Port.err.log"
  Wait-Listeners $Port $launcher { Get-WorkerProcess $Port }
}

function Get-WorkerHostCount([int]$TimeoutMs = 15000) {
  $info = Get-TunnelInfo $Tunnel $TimeoutMs
  if ($Port -notin $info.Ports) { throw "Tunnel $Tunnel is missing port $Port." }
  $info.Hosts
}

function Start-WorkerHost {
  $local = Get-DevTunnelProcess host $Tunnel
  if (@($local).Count -gt 1) { throw "Multiple local hosts for $Tunnel." }
  $connections = Get-WorkerHostCount
  if ($local) {
    if ($connections -gt 0) { return }
    Start-Sleep -Seconds 15
    if ((Get-WorkerHostCount) -gt 0) { return }
    Write-TunnelLog "Recycling $Tunnel host PID $($local.ProcessId) after 15s with zero host connections."
    Stop-OwnedProcess $local
  } elseif ($connections -gt 0) {
    throw "$Tunnel is already hosted elsewhere. Refusing to start a second host."
  }

  $launched = Start-DevTunnel host $Tunnel
  $timer = [Diagnostics.Stopwatch]::StartNew()
  while ($timer.ElapsedMilliseconds -lt 30000) {
    if ($launched.HasExited) { throw "devtunnel host $Tunnel exited. See $logs." }
    $remaining = 30000 - $timer.ElapsedMilliseconds
    if ((Get-WorkerHostCount ([Math]::Max(1, [int]$remaining))) -gt 0) {
      Write-TunnelLog "Host $Tunnel connected."
      return
    }
    Start-Sleep -Seconds 2
  }
  throw "devtunnel host $Tunnel did not connect within 30 seconds. See $logs."
}

Invoke-Locked "T3Worker-$Port" {
  if (($Scheduled -and ($InstallTask -or $UninstallTask)) -or ($InstallTask -and $UninstallTask)) {
    throw 'Choose only one of -Scheduled, -InstallTask or -UninstallTask.'
  }
  if ($UninstallTask) { Remove-TunnelTask; return }
  $enabled = if (Test-Path -LiteralPath $stateFile) { Get-Content -LiteralPath $stateFile }
  if ($Scheduled -and $enabled -ne $Tunnel) { return }
  if ($enabled -and $enabled -ne $Tunnel) {
    throw "Stop $enabled before using port $Port for $Tunnel."
  }

  if (-not (Test-Path -LiteralPath $Repos -PathType Container)) { throw "Repos folder $Repos not found." }
  # A trailing backslash would escape the closing quote in a Windows argument.
  $Repos = (Get-Item -LiteralPath $Repos).FullName -replace '\\$', '\.'
  if ($Repos.Contains('%') -or $env:USERPROFILE.Contains('%')) { throw 'cmd.exe expands % in paths. Use a path without %.' }
  $devTunnel = Resolve-DevTunnel
  if ($InstallTask) {
    $options = '-Port {0} -Tunnel {1} -Repos "{2}"' -f $Port, $Tunnel, $Repos
    Register-TunnelTask $PSCommandPath $options
  }
  if (-not $enabled) {
    Set-Content -LiteralPath $stateFile -Value $Tunnel
    Write-TunnelLog "Enabled $Tunnel on port $Port."
  }
  Start-WorkerServer
  Start-WorkerHost
  if (-not $Scheduled) { Write-Host "Worker $Tunnel ready on port $Port. Logs in $logs." }
}

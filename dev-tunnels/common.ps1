# Shared by the Windows worker and control scripts. Dot-source from the entry point.
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$userSid = $identity.User.Value

function Write-TunnelLog([string]$Message) {
  if ((Get-Item -LiteralPath $summaryLog -ErrorAction SilentlyContinue).Length -ge 1MB) {
    Move-Item -LiteralPath $summaryLog -Destination "$summaryLog.old" -Force -ErrorAction SilentlyContinue
  }
  Add-Content -LiteralPath $summaryLog -Value "$(Get-Date -Format s) $Message" -Encoding UTF8
  Write-Host $Message
}

function Invoke-Locked([string]$Name, [scriptblock]$Action) {
  New-Item -ItemType Directory -Force -Path $logs | Out-Null
  $mutex = [Threading.Mutex]::new($false, "Local\$Name-$userSid")
  $locked = $false
  try {
    try {
      $locked = $mutex.WaitOne([TimeSpan]::FromMinutes(5))
    } catch [Threading.AbandonedMutexException] {
      $locked = $true
    }
    if (-not $locked) { throw "Timed out waiting for $Name." }
    & $Action
  } catch {
    Write-TunnelLog "ERROR $Name - $_"
    throw
  } finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
  }
}

function Resolve-DevTunnel {
  $command = if ($DevTunnelPath) { $DevTunnelPath } else { 'devtunnel.exe' }
  (Get-Command -Name $command -CommandType Application | Select-Object -First 1).Source
}

function Get-TunnelNames([string[]]$Names) {
  if (-not $Names) { return }
  $Names -split ',' | ForEach-Object {
    $value = $_.Trim()
    if ($value -notmatch '^[a-z0-9][a-z0-9_.-]*$') { throw "Invalid tunnel name '$value'." }
    $value
  } | Sort-Object -Unique
}

function Get-EnabledTunnels {
  if (Test-Path -LiteralPath $stateFile) {
    Get-TunnelNames (Get-Content -LiteralPath $stateFile)
  }
}

function Invoke-DevTunnelQuery([string]$Command, [int]$TimeoutMs) {
  $info = [Diagnostics.ProcessStartInfo]::new($devTunnel, "$Command --json")
  $info.UseShellExecute = $false
  $info.CreateNoWindow = $true
  $info.RedirectStandardOutput = $true
  $info.RedirectStandardError = $true
  $query = [Diagnostics.Process]::Start($info)
  try {
    $stdout = $query.StandardOutput.ReadToEndAsync()
    $stderr = $query.StandardError.ReadToEndAsync()
    if (-not $query.WaitForExit($TimeoutMs)) {
      $query.Kill()
      throw "devtunnel $Command timed out."
    }
    if ($query.ExitCode -ne 0) { throw "devtunnel $Command failed. $($stderr.Result)" }
    $stdout.Result | ConvertFrom-Json
  } finally {
    $query.Dispose()
  }
}

function Get-TunnelInfo([string]$TunnelName, [int]$TimeoutMs = 15000) {
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $result = Invoke-DevTunnelQuery "show $TunnelName" $TimeoutMs
  $details = if ($result.tunnel) { $result.tunnel } else { $result }
  if ([string]$details.hostConnections -notmatch '^\d+$') {
    throw "Missing or invalid hostConnections for $TunnelName."
  }
  $entries = $details.ports
  if (-not $entries) { $entries = $result.ports }
  if (-not $entries) {
    $remaining = [Math]::Max(1, [int]($TimeoutMs - $timer.ElapsedMilliseconds))
    $list = Invoke-DevTunnelQuery "port list $TunnelName" $remaining
    $entries = if ($null -ne $list.ports) { $list.ports } else { $list }
  }
  $ports = foreach ($entry in $entries) {
    $number = if ($null -ne $entry.portNumber) { [int]$entry.portNumber } else { [int]$entry }
    if ($number -lt 1 -or $number -gt 65535) { throw "Invalid port for $TunnelName." }
    $number
  }
  if (-not $ports) { throw "No ports configured for $TunnelName." }
  [pscustomobject]@{ Hosts = [int]$details.hostConnections; Ports = @($ports) }
}

function Get-OwnedProcess([string]$ExeName, [string]$Pattern) {
  $filter = "Name = '$($ExeName.Replace("'", "''"))'"
  foreach ($candidate in Get-CimInstance Win32_Process -Filter $filter) {
    if ($candidate.CommandLine -notmatch $Pattern) { continue }
    $owner = Invoke-CimMethod -InputObject $candidate -MethodName GetOwnerSid
    if ($owner.ReturnValue -ne 0) { throw "Cannot verify owner of PID $($candidate.ProcessId)." }
    if ($owner.Sid -eq $userSid) { $candidate }
  }
}

function Get-DevTunnelProcess([string]$Verb, [string]$TunnelName) {
  $exe = [IO.Path]::GetFileName($devTunnel)
  $program = [regex]::Escape($devTunnel)
  $name = [regex]::Escape($TunnelName)
  $pattern = '^\s*(?:"{0}"|{0})\s+{1}\s+(?:"{2}"|{2})\s*$' -f $program, $Verb, $name
  Get-OwnedProcess $exe $pattern
}

function Get-WorkerProcess([int]$ServerPort) {
  # t3.cmd starts Electron as Node. Match its exact executable and server entry point.
  $shim = "$env:USERPROFILE\.t3\bin\t3.cmd"
  if (-not (Test-Path -LiteralPath $shim)) { throw "Install the t3 command from the desktop app first. Missing $shim." }
  $content = Get-Content -LiteralPath $shim -Raw -Encoding UTF8
  if ($content -notmatch '(?m)^"([^"]+)" "([^"]+)" %\*\r?$') { throw "Cannot identify the server in $shim." }
  $exe = $Matches[1].Replace('%%', '%')
  $entry = $Matches[2].Replace('%%', '%')
  $pattern = '^"{0}"\s+"{1}"\s+serve\s+--host\s+127\.0\.0\.1\s+--port\s+{2}\s+"[^"]+"\s*$' -f
    [regex]::Escape($exe), [regex]::Escape($entry), $ServerPort
  Get-OwnedProcess ([IO.Path]::GetFileName($exe)) $pattern
}

function Stop-OwnedProcess($Candidate) {
  $id = $Candidate.ProcessId
  $process = Get-Process -Id $id -ErrorAction SilentlyContinue
  if (-not $process) { return }
  # Hold the handle while checking the original CIM snapshot and stopping the process.
  try {
    $null = $process.Handle
    $current = Get-CimInstance Win32_Process -Filter "ProcessId = $id"
    if (-not $current) { return }
    if (-not $Candidate.CreationDate -or $current.CreationDate -ne $Candidate.CreationDate -or
        $current.CommandLine -cne $Candidate.CommandLine) {
      throw "PID $id changed. Refusing to stop it."
    }
    Stop-Process -InputObject $process -Force
    Wait-Process -InputObject $process -Timeout 10
  } finally {
    $process.Dispose()
  }
}

function Test-Listeners([int[]]$Ports, $Owner) {
  $listeners = Get-NetTCPConnection -State Listen | Where-Object { $_.LocalPort -in $Ports }
  foreach ($socket in $listeners) {
    if (-not $Owner -or $socket.OwningProcess -ne $Owner.ProcessId) {
      throw "Port $($socket.LocalPort) is in use by PID $($socket.OwningProcess). Refusing to take it over."
    }
  }
  $bound = @($listeners | Where-Object LocalAddress -eq '127.0.0.1' | ForEach-Object LocalPort)
  foreach ($number in $Ports) {
    if ($number -notin $bound) { return $false }
  }
  return $true
}

function Wait-Listeners([int[]]$Ports, $Launched, [scriptblock]$FindOwner) {
  $timer = [Diagnostics.Stopwatch]::StartNew()
  do {
    if ($Launched.HasExited) { throw "PID $($Launched.Id) exited. See logs in $logs." }
    $owner = & $FindOwner
    if ($owner -and (Test-Listeners $Ports $owner)) { return }
    Start-Sleep -Seconds 1
  } while ($timer.Elapsed.TotalSeconds -lt 30)
  throw "Timed out waiting for 127.0.0.1 on port(s) $($Ports -join ', '). See $logs."
}

function Start-DevTunnel([string]$Verb, [string]$TunnelName) {
  $prefix = "devtunnel-$TunnelName-"
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $base = Join-Path $logs "$prefix$stamp"
  Write-TunnelLog "Starting devtunnel $Verb $TunnelName ($base.log)"
  $launched = Start-Process -FilePath $devTunnel -WindowStyle Hidden -PassThru -ArgumentList $Verb, $TunnelName `
    -RedirectStandardOutput "$base.log" -RedirectStandardError "$base.err.log"

  $pattern = '^' + [regex]::Escape($prefix) + '(\d{8}-\d{6}-\d{3})(?:\.err)?\.log$'
  Get-ChildItem -LiteralPath $logs -Filter "$prefix*.log" -File |
    Where-Object { $_.Name -match $pattern } |
    Group-Object { $_.Name -replace $pattern, '$1' } |
    Sort-Object Name -Descending | Select-Object -Skip 20 |
    ForEach-Object { $_.Group | Remove-Item -Force -ErrorAction SilentlyContinue }
  return $launched
}

function Register-TunnelTask([string]$ScriptPath, [string]$Options) {
  $shell = Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $shell) { $shell = Get-Command powershell.exe -CommandType Application | Select-Object -First 1 }
  $arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass'
  $arguments += ' -File "{0}" {1} -Scheduled' -f $ScriptPath, $Options
  if ($DevTunnelPath) { $arguments += ' -DevTunnelPath "{0}"' -f $devTunnel }
  # Windows can show the console before PowerShell processes -WindowStyle Hidden.
  $launcher = Join-Path $PSScriptRoot 'run-hidden.js'
  if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { throw "Missing task launcher $launcher." }
  $hostExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
  $hostArgs = '//B //NoLogo //E:JScript "{0}" "{1}" {2}' -f $launcher, $shell.Source, $arguments
  $action = New-ScheduledTaskAction -Execute $hostExe -Argument $hostArgs
  $principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Limited
  $logon = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
  $logon.Delay = 'PT30S'
  # No repetition duration means indefinitely, including the current logon session.
  $repeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 2)
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $logon, $repeat `
    -Principal $principal -Settings $settings -Force | Out-Null
  Write-TunnelLog "Registered $taskName."
}

function Remove-TunnelTask {
  if (Get-ScheduledTask | Where-Object { $_.TaskPath -eq '\' -and $_.TaskName -eq $taskName }) {
    Unregister-ScheduledTask -TaskName $taskName -TaskPath '\' -Confirm:$false
    Write-TunnelLog "Removed $taskName."
  }
}

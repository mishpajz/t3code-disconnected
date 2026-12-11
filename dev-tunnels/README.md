# Dev Tunnel scripts for Windows

These scripts run the [remote access setup](../DISCONNECTED.md#remote-access-over-dev-tunnels)
in the background using Windows PowerShell 5.1 or PowerShell 7. Keep this folder together,
including `common.ps1` and `run-hidden.js`, in a permanent location. Remove any old `shell:startup` shortcuts
so they cannot re-enable a worker or connection you stopped.

## Install or update the desktop app

```powershell
.\install.ps1 [-Tag disconnected-0.1.6-1] [-Force] [-NoLaunch]
```

This installs the newest `disconnected-*` release from GitHub for the current user and
starts the app unless you pass `-NoLaunch`. It skips reinstalling the same version unless
you pass `-Force`. Installing closes the running app and its agent sessions.

WinGet also checks for upgrades to installed copies of `GitHub.Copilot` and
`Microsoft.devtunnel`, even when the app is current or you pass `-NoLaunch`. Missing
packages are skipped. Upgrade failures, including a locked `devtunnel.exe`, are warnings.
You can run the installer without cloning the repo.

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mishpajz/t3code-disconnected/main/dev-tunnels/install.ps1)))
```

## Set up automatic recovery

Install the Dev Tunnels CLI separately and run `devtunnel user login` interactively on
each machine with the same account. Run the scripts as the Windows user who logged in.
If the CLI is outside `PATH`, pass `-DevTunnelPath 'C:\path\to\devtunnel.exe'` to the
start and stop scripts. The task saves an explicit path.

### Each worker

Install the `t3` command in the desktop app under **Settings → General → t3 command**.
Choose a unique tunnel name and port for each worker. Skip the two creation commands
if the tunnel and port already exist.

```powershell
devtunnel create worker-1
devtunnel port create worker-1 -p 4771
.\start-worker.ps1 -Port 4771 -Tunnel worker-1 -Repos C:\src -InstallTask
t3 pair --label control --ttl 30m
```

`-Repos` sets the default working directory for agent sessions. It defaults to the current
directory and the task saves its absolute path. The script runs `t3 serve` on loopback
and `devtunnel host` independently. A healthy server keeps its sessions during host recovery.
Stop the worker first if you need to change its working directory or reuse its port.

### Control machine

```powershell
.\start-tunnels.ps1 -Tunnels worker-1,worker-2 -InstallTask
```

Use the workers you set up. Each tunnel must use distinct local ports and every forwarded
port must serve T3. The script checks `/.well-known/t3/environment` on each loopback port
even if `devtunnel connect` is still listening. If the worker is online and the probe fails,
it restarts the client once and probes again. An offline worker gets another check on the
next run. A failure on one tunnel leaves the other checks running.

In **Settings → Environments → Add environment**, enter `http://127.0.0.1:4771` and the
worker's pairing code. Repeat for each worker with its own port.

### What the tasks do

`-InstallTask` starts the requested services immediately and creates or updates a task
for the current user. There is one task per worker port and tunnel, and one control task.
Re-run the control command with the **full list** when adding workers. Removing a name
from the task leaves an existing connection running until you stop it.

Each task runs the same script with `-Scheduled` about 30 seconds after sign-in and every
two minutes. Windows Script Host (`wscript.exe`) runs `run-hidden.js` to start PowerShell
with its console hidden from the outset. It uses `pwsh.exe` when available, otherwise
`powershell.exe`. Checks run with limited privileges, including on battery power. They
skip overlapping runs and time out after five minutes. Disconnecting Remote Desktop
keeps the session alive. Signing out or rebooting stops the processes until you sign in again.

**Upgrading an existing task that flashes a console window?** Update the whole folder,
then repeat the original `-InstallTask` command on each affected machine. Copying the
files alone leaves the old task action in place. In Task Scheduler, the updated action
should start `wscript.exe`. Use **Run** to check it immediately. This requires Windows
Script Host and JScript to be enabled.

## Pause, resume or remove

Manual stops disable scheduled recovery for the selected entries. A manual start without
`-InstallTask` enables them again and checks them immediately. You can also use these
commands without ever installing a task.

```powershell
# Worker. Stopping the server ends its active sessions.
.\stop-worker.ps1 -Port 4771 -Tunnel worker-1
.\start-worker.ps1 -Port 4771 -Tunnel worker-1 -Repos C:\src

# Control machine. Omit -Tunnels on stop to stop all connections enabled here.
.\stop-tunnels.ps1 -Tunnels worker-1
.\start-tunnels.ps1 -Tunnels worker-1
```

With `powershell.exe -File`, pass the names as a single comma-separated argument,
for example `-Tunnels worker-1,worker-2`. A manual `.\start-tunnels.ps1 -Scheduled`
checks all enabled connections. A task with `-Tunnels` checks only enabled names on its list.

To remove automatic checks, run the matching command below. Running processes and
enabled entries are left alone. Use the stop scripts as well to shut them down.

```powershell
.\start-worker.ps1 -Port 4771 -Tunnel worker-1 -UninstallTask
.\start-tunnels.ps1 -UninstallTask
```

## Logs and troubleshooting

Under `%USERPROFILE%\.t3`, check `worker-logs\start-worker.log` or
`tunnel-logs\start-tunnels.log`. Healthy scheduled checks stay quiet. Each folder keeps
the latest 20 timestamped `devtunnel-*.log` and `.err.log` pairs per tunnel. The same
folders hold the enabled worker names (`worker-<port>.txt`) and `enabled-tunnels.txt`,
so keep those files when clearing logs.

```powershell
Get-Content "$env:USERPROFILE\.t3\worker-logs\t3-4771.log" -Tail 30 -Wait
```

If a port is busy, check the reported PID. The scripts refuse to take a port from another
process. They only stop matching commands owned by your Windows user. An existing host
connection without a matching local host also blocks a duplicate launch.

A drop after one to three days usually means the host failed to refresh its 24-hour
tunnel access token after a relay disconnect. The process can stay alive with zero
host connections. The worker waits 15 seconds for normal reconnection, checks again,
then replaces a stuck host without restarting `t3 serve`. If a **fresh** run also fails
with `Unauthorized`, the cached login may have expired. Run `devtunnel user login`
interactively and retry.

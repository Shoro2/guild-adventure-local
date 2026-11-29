# Starts or stops the local Guild Adventure server (Start.cmd, Stop.cmd).
#
#   .\installer\control.ps1                    # start MySQL, the login and the world server, then the client
#   .\installer\control.ps1 -Action Stop       # save and stop everything
#   .\installer\control.ps1 -Action Status

param(
    [ValidateSet('Start', 'Stop', 'Status')] [string] $Action = 'Start',
    [string] $InstallDir = '',
    [switch] $NoClient,
    [switch] $NoUpdateCheck
)

. "$PSScriptRoot\common.ps1"
if (-not $InstallDir) { $InstallDir = Join-Path $GaRepo 'game' }
$inst = Get-GaInstall (Resolve-Path $InstallDir).Path
if (@($inst.Done) -notcontains 'done') { throw 'The installation is not finished: run Install.cmd again' }
if ($Action -eq 'Start' -and "$($inst.Version)" -ne $GaRelease.version)
{
    throw "These files are version $($GaRelease.version), your installation is $($inst.Version): run Install.cmd once to update it"
}

switch ($Action)
{
    'Start'
    {
        # A newer release on GitHub: offered before the start; the update (Install.cmd) starts the game itself.
        if (-not $NoUpdateCheck -and (Invoke-GaUpdateCheck $inst)) { return }
        Write-Step 'Starting Guild Adventure'
        Start-GaDatabase $inst
        # Clear stale or manual realmlist flags (e.g. flag 1/3 left if worldserver stopped during startup, or a manual
        # flag 8 workaround) before authserver starts; otherwise authserver ORs REALM_FLAG_OFFLINE (bit 2) onto bit 1
        # -> flag 3, which excludes the realm and makes authserver quit with "No valid realms specified".
        $worldWasRunning = [bool](Get-GaProcess $inst 'worldserver')
        $authWasRunning = [bool](Get-GaProcess $inst 'authserver')
        if (-not $worldWasRunning)
        {
            Invoke-GaSql $inst 'UPDATE realmlist SET flag = 0 WHERE flag <> 0 AND flag <> 2;' $inst.Db.Auth | Out-Null
        }
        Start-GaServer $inst 'authserver' $inst.Ports.Auth 60
        if ($worldWasRunning -and -not $authWasRunning)
        {
            # authserver marks every realm OFFLINE on startup; if worldserver is already running (e.g. end of fresh
            # Install.cmd), clear REALM_FLAG_OFFLINE right away instead of waiting up to UpdateUptimeInterval (10 min).
            Invoke-GaSql $inst 'UPDATE realmlist SET flag = flag & ~2 WHERE (flag & 2) <> 0;' $inst.Db.Auth | Out-Null
        }
        Write-Host 'world server: starting (about a minute) ...'
        Start-GaServer $inst 'worldserver' $inst.Ports.World 900
        Write-Host "running: login 127.0.0.1:$($inst.Ports.Auth), world 127.0.0.1:$($inst.Ports.World)"
        if (-not $NoClient) { Start-Process (Join-Path $inst.Client 'Wow.exe') -WorkingDirectory $inst.Client }
    }
    'Stop'
    {
        Write-Step 'Stopping Guild Adventure'
        Stop-GaServers $inst
        Stop-GaDatabase $inst
        Write-Host 'stopped'
    }
    'Status'
    {
        foreach ($p in @(@('database', $inst.Ports.Db), @('login', $inst.Ports.Auth), @('world', $inst.Ports.World)))
        {
            Write-Host ("{0,-9} port {1}: {2}" -f $p[0], $p[1], $(if (Test-PortFree $p[1]) { 'stopped' } else { 'running' }))
        }
    }
}

<powershell>
$ErrorActionPreference = 'Stop'
$ProgressPreference   = 'SilentlyContinue'

$Log = 'C:\ProgramData\userdata.log'
New-Item -Path $Log -ItemType File -Force | Out-Null

Start-Transcript -Path $Log -Append -Force

# Windows Server 2025 + Chrome Remote Desktop bootstrap.
# - Lets OCI Run Command run scripts as an administrator.
# - Creates the local desktop user (crduser), in Administrators and Remote
#   Desktop Users, and writes the PIN where only administrators can read it.
# - Installs the Chrome Remote Desktop host and Google Chrome.
# - Turns off the Ctrl+Alt+Del logon prompt, which needs a reboot.
# - Reboots once; a one-time startup task then writes the ready marker that
#   register-crd.sh waits for, so registration never races the reboot.
#
# The host is NOT registered with Google here: that needs a one-time code
# from https://remotedesktop.google.com/headless, which register-crd.sh
# sends through Run Command once this script has finished.

function Install-Msi([string]$Url, [string]$Name) {
    $msi = Join-Path $env:TEMP $Name
    Write-Output "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $msi -UseBasicParsing
    Write-Output "Installing $Name"
    # 1618 = another installation is running. On first boot Oracle Cloud Agent
    # installs its own monitoring package for several minutes, so wait it out.
    for ($i = 1; $i -le 60; $i++) {
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" `
            -Wait -PassThru -NoNewWindow
        if ($p.ExitCode -ne 1618) { break }
        Write-Output "Another installation is running; retrying in 15 s ($i)"
        Start-Sleep -Seconds 15
    }
    # 3010 = success, reboot required.
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        throw "msiexec $Name failed with exit code $($p.ExitCode)"
    }
    Remove-Item $msi -Force
    Write-Output "$Name installed"
}

try {
    Write-Output "Starting PowerShell user-data at $(Get-Date -Format o)"

    # --------------------------------------------------------------------------
    # OCI Run Command
    # --------------------------------------------------------------------------
    # The agent's plugin runs as this service account, which has no rights
    # until it is an administrator. The reboot below makes it effective.
    Add-LocalGroupMember -Group 'Administrators' -Member 'NT SERVICE\OCARUN'
    Write-Output "Run Command can run as administrator"

    # The agent polls for commands every 4 minutes by default, a long wait
    # for a one-time code that expires. Also effective after the reboot.
    $agentConfig = 'C:\Program Files\Oracle Cloud Agent\plugins\runcommand\config.yml'
    (Get-Content $agentConfig) -replace '^(\s*pollCommandInterval:).*', "`$1 '10s'" |
        Set-Content $agentConfig -Encoding ascii

    # --------------------------------------------------------------------------
    # Local desktop user
    # --------------------------------------------------------------------------
    # The <word>-<6 digits> password is 13 characters and meets complexity
    # (lower case, digit, symbol); make sure the length policy allows it.
    net accounts /minpwlen:8 | Out-Null

    $password = '${user_password}' | ConvertTo-SecureString -AsPlainText -Force
    New-LocalUser -Name '${user_name}' -Password $password `
        -FullName 'Chrome Remote Desktop user' -PasswordNeverExpires | Out-Null
    Add-LocalGroupMember -Group 'Administrators' -Member '${user_name}'
    Add-LocalGroupMember -Group 'Remote Desktop Users' -Member '${user_name}'
    Write-Output "Created local user ${user_name}"

    # The PIN, for registration: SYSTEM and Administrators only.
    New-Item -Path C:\ProgramData\crd -ItemType Directory -Force | Out-Null
    icacls C:\ProgramData\crd /inheritance:r /grant '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'icacls failed' }
    Set-Content -Path C:\ProgramData\crd\pin.txt -Value '${crd_pin}'

    # --------------------------------------------------------------------------
    # No Ctrl+Alt+Del at the lock screen
    # --------------------------------------------------------------------------
    # Chrome Remote Desktop can't pass a real Ctrl+Alt+Del from the client
    # keyboard (only through its side-panel menu), so skip the prompt and go
    # straight to the password box. Lab convenience, not a hardening choice.
    # The logon screen reads this only when it starts, so it takes effect
    # after the reboot at the end of this script.
    #
    # SoftwareSASGeneration = 3 lets services (and apps) simulate
    # Ctrl+Alt+Del, so the CRD side-panel "Press Ctrl+Alt+Del" also works.
    $policy = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    New-ItemProperty -Path $policy -Name 'DisableCAD' -Value 1 `
        -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $policy -Name 'SoftwareSASGeneration' -Value 3 `
        -PropertyType DWord -Force | Out-Null
    Write-Output "Disabled the Ctrl+Alt+Del logon requirement"

    # --------------------------------------------------------------------------
    # Chrome Remote Desktop host and Google Chrome
    # --------------------------------------------------------------------------
    Install-Msi 'https://dl.google.com/edgedl/chrome-remote-desktop/chromeremotedesktophost.msi' `
        'chromeremotedesktophost.msi'
    Install-Msi 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' `
        'googlechromestandaloneenterprise64.msi'

    # --------------------------------------------------------------------------
    # Chrome Remote Desktop curtain mode
    # --------------------------------------------------------------------------
    # A cloud VM has no real display, only a basic virtual adapter, and CRD
    # normally mirrors that console at its fixed resolution. In curtain
    # mode CRD connects through a local RDP session instead, so the desktop
    # resizes to the browser window and the physical console stays blank.
    # CRD's curtain mode requires RDP enabled without Network Level
    # Authentication (Google's documented settings). The NSG has no
    # inbound rules, so 3389 is reachable only inside the instance.
    $crdPolicy = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
    New-Item -Path $crdPolicy -Force | Out-Null
    New-ItemProperty -Path $crdPolicy -Name 'RemoteAccessHostRequireCurtain' -Value 1 `
        -PropertyType DWord -Force | Out-Null

    $ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    Set-ItemProperty -Path $ts -Name 'fDenyTSConnections' -Value 0
    Set-ItemProperty -Path "$ts\WinStations\RDP-Tcp" -Name 'UserAuthentication' -Value 0
    Set-ItemProperty -Path "$ts\WinStations\RDP-Tcp" -Name 'SecurityLayer' -Value 1
    Write-Output "Enabled Chrome Remote Desktop curtain mode"

    # --------------------------------------------------------------------------
    # Signal readiness to register-crd.sh after one reboot
    # --------------------------------------------------------------------------
    # A one-time startup task (SYSTEM) writes the marker on the next boot and
    # deletes itself. Single quotes keep $false literal for the task.
    $taskCmd = '-NoProfile -Command "Set-Content -Path C:\ProgramData\crd\ready.txt -Value (Get-Date -Format o); ' +
               'Unregister-ScheduledTask -TaskName crd-ready -Confirm:$false"'
    Register-ScheduledTask -TaskName 'crd-ready' `
        -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $taskCmd) `
        -Trigger (New-ScheduledTaskTrigger -AtStartup) `
        -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest) `
        -Force | Out-Null
    Write-Output "Registered one-time crd-ready startup task"

    Write-Output "Rebooting so the logon-screen settings take effect"
    shutdown /r /t 15 /c "Apply Chrome Remote Desktop logon settings" /f /d p:4:1
}
finally {
    Write-Output "User-data finishing at $(Get-Date -Format o)"
    Stop-Transcript | Out-Null
}
</powershell>

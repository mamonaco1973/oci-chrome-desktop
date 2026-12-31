# Chrome Remote Desktop on OCI: Windows Server 2025 + Xubuntu

Two cloud desktops you reach from any browser with **Chrome Remote Desktop**
(CRD): a **Windows Server 2025** host and an **Xubuntu** (Xfce) desktop on
**Ubuntu 26.04 LTS**. Neither host has a single inbound port open. Each host
connects out to Google, and your browser meets it there with a PIN.

The goal is as few manual steps as possible. `./apply.sh` builds everything.
The only manual part is pasting one Google code per host, because CRD
deliberately won't let a script do that. No Active Directory is involved;
each host has one local account.

| Piece | Where | Role |
|---|---|---|
| **Xubuntu desktop** | public subnet | Packer-built image (Xfce, CRD host, Chrome); no inbound ports |
| **Windows Server 2025** | public subnet | CRD host (curtain mode) and Chrome installed at boot; no inbound ports |
| **OCI Run Command** | regional | carries each one-time code to its host |
| **Dynamic group + policy** | tenancy | lets each host fetch its own commands, and only those |
| **Terraform state** | your workstation | crduser's password (the same on both hosts) and the CRD PIN |
| **Chrome Remote Desktop** | Google | sign-in, device list, session relay |

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img alt="Packer builds a Chrome desktop image (Xfce, Chrome and the Chrome Remote Desktop host) from Canonical's Ubuntu 26.04 LTS image, and the Xubuntu desktop is launched from it. A Windows Server 2025 host runs beside it. Terraform generates crduser's password and the Chrome Remote Desktop PIN and passes them to both hosts in user data. Both hosts make outbound HTTPS connections to Google's Chrome Remote Desktop service, where your browser gets a one-time code and later connects with the PIN. register-crd.sh on your workstation sends each code to its host through OCI Run Command, which runs start-host on Xubuntu and remoting_start_host on Windows. Neither host accepts inbound connections." src="architecture-light.svg">
</picture>

Regenerate the diagrams with `python3 make_diagram.py`.

- **`01-network/`**: the VCN (`crd-vcn`, 10.0.0.0/24) with one public subnet,
  the network security groups, the Run Command dynamic group and policy, and
  the generated password and PIN.
- **`02-packer/`**: builds a deliberately light Xubuntu image from Canonical's
  Ubuntu 26.04 image: `xubuntu-desktop-minimal`, the CRD host and Google
  Chrome. It's a CRD demo, not a development machine.
- **`03-servers/`**: the two hosts, each `VM.Standard.E4.Flex` with 1 OCPU
  (2 vCPUs) and 8 GB.
- **`register-crd.sh`**: links each host to your Google account.
- **`run-command.sh`**: runs a script on either host, with no port open.

## Why one manual step remains

A CRD host joins your account with a one-time code from
[remotedesktop.google.com/headless](https://remotedesktop.google.com/headless).
The code:

- **works for one host**, so two hosts need two codes,
- **expires within minutes**, so it can't be supplied before the build,
- **needs an interactive Google sign-in**, so a script can't fetch it without
  storing your Google credentials.

Everything around it is scripted. You get the code in **your own** browser,
and `register-crd.sh` runs the host's registration command through OCI Run
Command. You never log into either host to set it up.

## Deploy

```bash
git clone https://github.com/mamonaco1973/oci-chrome-desktop.git
cd oci-chrome-desktop
./apply.sh         # 1: network + IAM  2: image (Packer)  3: hosts  then validate.sh
./register-crd.sh  # link both hosts to your Google account
```

Everything goes in the tenancy's root compartment unless `OCI_COMPARTMENT_ID`
is set. The region is `us-ashburn-1` (`env.sh`). A second `./apply.sh` reuses
the image; set `REBUILD_IMAGE=1` to build a new one.

Run `./register-crd.sh` from an interactive terminal once the build is done.
For each host it:

1. waits for the host to finish its user data. Windows takes the longest,
   since it installs the CRD host and Chrome, then reboots.
2. prompts:

   ```
   In your browser, open: https://remotedesktop.google.com/headless
   Sign in, click Begin > Next > Authorize, and copy the command shown
   (any OS tab) or just the code. It expires in a few minutes.
   Paste for Xubuntu desktop (Enter to skip):
   ```

   Paste the whole command or just the `4/0A...` code. The script extracts
   the code. Get it only when the prompt appears.
3. runs the registration on the host with the PIN. The host polls for
   commands every 10 seconds, so this is quick. If a code has expired, the script
   asks for a fresh one.

Use `./register-crd.sh linux` or `./register-crd.sh windows` for one host.
`validate.sh` (run at the end of `apply.sh`, or any time) prints the PIN and
the login.

## Connect

1. Open [remotedesktop.google.com/access](https://remotedesktop.google.com/access),
   signed in to the same Google account. **OCI - Xubuntu 26.04** and
   **OCI - Windows 2025** are listed as online.
2. **Xubuntu:** enter the PIN. CRD starts an Xfce session as crduser; there is
   no second login.
3. **Windows:** enter the PIN, then sign in as `crduser` at the RDP-style
   sign-in. CRD runs in curtain mode (below), so the desktop resizes to your
   browser window. The first sign-in shows Windows' diagnostic data screen;
   choose **Required only** and accept.

Run Command also covers the odd check on a host:

```bash
./run-command.sh linux   'systemctl status chrome-remote-desktop@crduser'
./run-command.sh windows 'Get-Service chromoting'    # PowerShell
```

It isn't a shell: OCI runs one script at a time, returns only the last 1 KB of
output, and keeps the script's text for seven days, so don't put a password
in one.

## How it works

- **Run Command.** Oracle Cloud Agent is preinstalled on both images and polls
  OCI over HTTPS. Two things make it useful here. The dynamic group and
  policy let the host fetch its commands, and user data gives the agent's
  `ocarun` account admin rights (sudo on Xubuntu, Administrators on Windows).
  User data also cuts the polling interval from 4 minutes to 10 seconds, so a
  one-time code arrives before it expires.
  The IAM layer is built before the hosts because an instance that joins a
  dynamic group later can take up to 30 minutes to start polling.
- **Xubuntu.** `/etc/skel/.chrome-remote-desktop-session` in the image starts
  Xfce through `/etc/X11/Xsession`. At boot, user data creates `crduser`.
  Registration runs `start-host` as crduser. `start-host` then enables
  `chrome-remote-desktop@crduser` with `sudo -k`, which is why crduser has
  passwordless sudo.
- **Windows.** User data creates `crduser` (Administrators, Remote Desktop
  Users), and installs the CRD host MSI and Chrome. Registration runs
  `remoting_start_host.exe`, which configures the `chromoting` service.
- **Windows curtain mode.** CRD normally mirrors the console, which on a
  cloud VM is a basic virtual display at a fixed resolution. User data sets
  `RemoteAccessHostRequireCurtain`, so CRD connects through a local RDP
  session instead: any resolution, and the console stays blank. Google's
  curtain-mode setup needs RDP without Network Level Authentication, so NLA
  is off. User data also turns off the Ctrl+Alt+Del prompt (`DisableCAD`, plus
  `SoftwareSASGeneration` for the CRD menu) and reboots once so the logon
  settings apply.
- **One login for both hosts:** `crduser` with a `<word>-<6 digits>` password.
  The PIN is 6 digits, because CRD PINs are digits only.
- **No OCI Vault.** A deleted vault stays pending for at least seven days and
  counts against the tenancy's limit, which breaks destroy and rebuild. The
  password and PIN are sensitive Terraform outputs instead.

## Network security

Both hosts share the `crd-egress-only` network security group, which has no
inbound rules. The subnet's security list admits one ICMP message
(fragmentation needed, for path-MTU discovery) and no ports. The hosts have
public IPs only so they can reach the internet through the Internet Gateway.

The only port opened at any point is SSH to Packer's temporary build VM
(`crd-packer`), for the length of the image build.

## Prerequisites

* [An OCI account](https://www.oracle.com/cloud/free/), as a tenancy administrator (the lab creates a dynamic group and a policy)
* [Install the OCI CLI](https://docs.oracle.com/en-us/iaas/Content/API/SDKDocs/cliinstall.htm) and run `oci setup config`
* [Install Terraform](https://developer.hashicorp.com/terraform/install)
* [Install Packer](https://developer.hashicorp.com/packer/install)
* [Install jq](https://jqlang.github.io/jq/download/)
* A Google account for Chrome Remote Desktop

## Troubleshooting

| Symptom | Fix |
|---|---|
| `register-crd.sh` waits a long time on Windows | Expected: Windows boots slowly, installs two MSIs and reboots first. |
| It never gets past the wait | Run Command isn't answering. In the console, open the instance's **Oracle Cloud Agent** tab and check that **Compute Instance Run Command** is running, and that the `crd-run-command` dynamic group and policy exist. |
| Registration fails with an OAuth or invalid-grant error | The code expired or was already used. Paste a fresh one; the script asks again. |
| The host shows **offline** after registering | `./run-command.sh linux 'systemctl status chrome-remote-desktop@crduser'` or `./run-command.sh windows 'Get-Service chromoting'`. |
| Windows user data takes several minutes longer than usual | Oracle Cloud Agent installs its own monitoring package on first boot, and Windows Installer runs one install at a time. User data waits and retries. |
| User data failed | `./run-command.sh linux 'tail -n 20 /root/userdata.log'` or `./run-command.sh windows 'Get-Content C:\ProgramData\userdata.log -Tail 20'`. |
| Packer can't SSH to the build VM | Check that outbound SSH (port 22) isn't blocked where you run Packer. |

## Teardown

```bash
./destroy.sh       # hosts, then every chrome-desktop-image, then network and IAM
```

It ends by searching the tenancy for anything still tagged
`lab=oci-chrome-desktop`. The hosts stay in your CRD device list as offline.
Delete **OCI - Xubuntu 26.04** and **OCI - Windows 2025** at
[remotedesktop.google.com/access](https://remotedesktop.google.com/access).
There is no supported way to script this, so it stays manual.

## Notes

- **Lab only.** crduser is an administrator on both hosts. The password and
  PIN sit in Terraform state and in each instance's user data, which anything
  running on the host can read from the metadata service.
- One PIN serves both hosts.
- OCI bills Windows Server by the OCPU-hour on top of the VM.

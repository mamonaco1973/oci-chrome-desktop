#!/bin/bash
set -euo pipefail

LOG="/root/userdata.log"
touch "$LOG"
chmod 600 "$LOG"
exec > >(tee -a "$LOG") 2>&1

echo "user-data start: $(date -Is)"
trap 'rc=$?; echo "ERROR: exit=$rc line=$LINENO time=$(date -Is)"; exit $rc' ERR

# Xubuntu + Chrome Remote Desktop bootstrap.
# - Lets OCI Run Command run scripts as root.
# - Creates the local desktop user with passwordless sudo.
# - Writes the PIN where only root can read it, then a ready marker that
#   register-crd.sh waits for.
#
# The host is NOT registered with Google here: that needs a one-time code
# from https://remotedesktop.google.com/headless, which register-crd.sh
# sends through Run Command.

# Section 1: Run Command. The agent runs scripts as ocarun, which has no
# privileges until sudo grants them.
echo "ocarun ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/101-oracle-cloud-agent-run-command
chmod 440 /etc/sudoers.d/101-oracle-cloud-agent-run-command

# The agent polls for commands every 4 minutes by default, a long wait for a
# one-time code that expires.
sed -i "s/^pollCommandInterval:.*/pollCommandInterval: '10s'/" \
  /etc/oracle-cloud-agent/plugins/runcommand/config.yml
snap restart oracle-cloud-agent

# Section 2: Create the user.
# /etc/skel (from the image) supplies the desktop icons, screensaver default
# and ~/.chrome-remote-desktop-session (Xfce).
useradd -m -s /bin/bash "${user_name}"
echo "${user_name}:${user_password}" | chpasswd
chmod 700 "/home/${user_name}"
usermod -aG sudo "${user_name}"

# start-host enables its systemd unit with "sudo -k -- systemctl ...", run
# non-interactively by register-crd.sh, so sudo must not prompt.
echo "${user_name} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/10-crd-user
chmod 440 /etc/sudoers.d/10-crd-user

# Section 3: The PIN, for registration.
install -d -m 755 /var/lib/crd
install -m 600 /dev/null /var/lib/crd/pin
echo "${crd_pin}" > /var/lib/crd/pin

# Section 4: Signal readiness to register-crd.sh.
date -Is > /var/lib/crd/ready
echo "user-data complete: $(date -Is)"

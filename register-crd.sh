#!/bin/bash
# ==============================================================================
# register-crd.sh - Link the lab hosts to your Google account
# ------------------------------------------------------------------------------
# Chrome Remote Desktop registers a host with a one-time authorization code
# from https://remotedesktop.google.com/headless. The code:
#   - works for ONE host, so each host needs its own,
#   - expires within minutes, so it can't be supplied before the build,
#   - needs an interactive Google sign-in, so it can't be scripted.
#
# For each host this script:
#   1. waits until the host answers Run Command and its user data has finished,
#   2. asks you to paste a code (or the whole command the page shows),
#   3. runs the host's registration command through OCI Run Command, with
#      the PIN that user data left on the host.
#
# Nothing logs into the hosts: you open the page in YOUR browser, and the
# code reaches the host through Run Command. The host polls for
# commands every 10 seconds (set in user data; the default is 4 minutes).
#
# Usage:
#   ./register-crd.sh            # both hosts (Xubuntu, then Windows)
#   ./register-crd.sh linux      # just the Xubuntu host
#   ./register-crd.sh windows    # just the Windows host
#
# Re-running registers the host again; the old entry shows as offline in
# your device list until you delete it.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./run-command.sh

HEADLESS_URL="https://remotedesktop.google.com/headless"
REDIRECT_URL="https://remotedesktop.google.com/_/oauthredirect"
CRD_USER="crduser"

# Names shown in your Chrome Remote Desktop device list.
LINUX_CRD_NAME="OCI - Xubuntu 26.04"
WINDOWS_CRD_NAME="OCI - Windows 2025"


# ------------------------------------------------------------------------------
# Registration commands (run on the host by OCI Run Command)
# ------------------------------------------------------------------------------
# __CODE__ is substituted before sending. The code is validated to
# [A-Za-z0-9/_.-] first, so it can't break out of the quoting. The PIN is
# read on the host: OCI keeps command text for seven days, and a used code is
# worthless by then, but the PIN isn't.
# ------------------------------------------------------------------------------

# Runs as root. start-host refuses to configure a host for root, so it runs
# as the desktop user; it then enables the chrome-remote-desktop@<user> unit
# through passwordless sudo.
read -r -d '' LINUX_REGISTER <<EOF || true
set -e
pin=\$(cat /var/lib/crd/pin)
runuser -l ${CRD_USER} -c "DISPLAY= /opt/google/chrome-remote-desktop/start-host \\
  --code='__CODE__' --redirect-url='${REDIRECT_URL}' --name='${LINUX_CRD_NAME}' --pin='\$pin'" </dev/null
systemctl is-active chrome-remote-desktop@${CRD_USER}
EOF

# Runs as an administrator. The host binary has lived under both Program
# Files folders across releases, so search both.
read -r -d '' WINDOWS_REGISTER <<EOF || true
\$ErrorActionPreference = 'Stop'
\$pin = (Get-Content C:\\ProgramData\\crd\\pin.txt).Trim()
\$roots = @("\$env:ProgramFiles\\Google\\Chrome Remote Desktop",
           "\${env:ProgramFiles(x86)}\\Google\\Chrome Remote Desktop")
\$exe = Get-ChildItem -Path \$roots -Recurse -Filter remoting_start_host.exe \`
  -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not \$exe) { throw 'remoting_start_host.exe not found' }
& \$exe.FullName --code="__CODE__" --redirect-url="${REDIRECT_URL}" \`
  --name="${WINDOWS_CRD_NAME}" --pin="\$pin"
if (\$LASTEXITCODE -ne 0) { throw "remoting_start_host.exe exited \$LASTEXITCODE" }
Get-Service chromoting -ErrorAction SilentlyContinue | Format-Table -AutoSize Name, Status
EOF

LINUX_READY='test -f /var/lib/crd/ready && echo READY || echo WAITING'
WINDOWS_READY="if (Test-Path 'C:\\ProgramData\\crd\\ready.txt') { 'READY' } else { 'WAITING' }"


# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------

# wait_ready <label> <instance-ocid> <os> <ready-check>
# Waits for the agent to answer and for the user data's ready marker. A check
# sent before the agent is up, or lost to the reboot, times out and is resent.
wait_ready() {
  local label="$1" id="$2" os="$3" check="$4" out deadline=$((SECONDS + 2400))

  printf "NOTE: Waiting for %s to finish its user data" "$label"
  while [ "$SECONDS" -lt "$deadline" ]; do
    out="$(oci_run "$id" "$os" "$check" 300 2>/dev/null || true)"
    if [[ "$out" == *READY* ]]; then
      echo
      return 0
    fi
    printf "."
    sleep 10
  done
  echo
  echo "ERROR: $label didn't report ready within 40 minutes."
  return 1
}

# Accepts a bare code or any of the commands the headless page shows
# (Debian, Windows, Mac), and prints just the code.
extract_code() {
  local line="$1"
  if [[ "$line" =~ --code=\"?([^\"[:space:]]+) ]]; then
    line="${BASH_REMATCH[1]}"
  fi
  line="${line//[[:space:]]/}"
  if [[ "$line" =~ ^[A-Za-z0-9/_.-]{10,}$ ]]; then
    printf "%s" "$line"
  fi
}

# register <label> <linux|windows> <ready-check> <script-template> <crd-name>
register() {
  local label="$1" os="$2" check="$3" template="$4" crd_name="$5"
  local id line code

  id="$(host_id "$os")"
  if [ -z "$id" ]; then
    echo "ERROR: No $os host. Run ./apply.sh first."
    return 1
  fi

  echo
  echo "============================================================"
  echo "$label"
  echo "============================================================"

  wait_ready "$label" "$id" "$os" "$check"

  while true; do
    echo
    echo "In your browser, open: $HEADLESS_URL"
    echo "Sign in, click Begin > Next > Authorize, and copy the command shown"
    echo "(any OS tab) or just the code. It expires in a few minutes."
    # printf, not read -p: read only shows its prompt when stdin is a
    # terminal, and the prompt should show when a code is piped in too.
    printf "Paste for %s (Enter to skip): " "$label"
    line=""
    read -r line || true
    [ -t 0 ] || echo
    if [ -z "$line" ]; then
      echo "NOTE: Skipped $label. Run ./register-crd.sh $os later."
      return 0
    fi

    code="$(extract_code "$line")"
    if [ -z "$code" ]; then
      echo "ERROR: That doesn't look like a code or a start-host command. Try again."
      continue
    fi

    echo "NOTE: Registering $label (this can take a minute)..."
    if oci_run "$id" "$os" "${template//__CODE__/$code}" 300; then
      echo "NOTE: $label registered. It appears as '$crd_name' at"
      echo "      https://remotedesktop.google.com/access"
      return 0
    fi
    echo "ERROR: Registration failed (output above). An expired or reused code"
    echo "       is the usual cause: get a fresh one and paste it."
  done
}


# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------

target="${1:-all}"

case "$target" in
  linux|windows|all) ;;
  *) echo "Usage: $0 [linux|windows|all]"; exit 1 ;;
esac

if [ "$target" != windows ]; then
  register "Xubuntu desktop" linux \
    "$LINUX_READY" "$LINUX_REGISTER" "$LINUX_CRD_NAME"
fi

if [ "$target" != linux ]; then
  register "Windows Server 2025" windows \
    "$WINDOWS_READY" "$WINDOWS_REGISTER" "$WINDOWS_CRD_NAME"
fi

echo
echo "NOTE: Connect at https://remotedesktop.google.com/access with the PIN"
echo "      from ./validate.sh."

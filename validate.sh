#!/bin/bash
# ==============================================================================
# validate.sh: print what you need to connect
# ------------------------------------------------------------------------------
# The Chrome Remote Desktop PIN, crduser's password (both the same on each
# host), and each host's state. Run it any time after ./apply.sh.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
source ./run-command.sh

print_kv() { printf "%-22s %s\n" "$1:" "$2"; }

net_out() {
  terraform -chdir=01-network output -raw "$1" 2>/dev/null || echo "NOT FOUND (run ./apply.sh)"
}

host_state() {
  local id
  id="$(host_id "$1")"
  [ -n "$id" ] || { echo "NOT FOUND (run ./apply.sh)"; return; }
  oci compute instance get --instance-id "$id" \
    --query 'data."lifecycle-state"' --raw-output 2>/dev/null || echo "NOT FOUND"
}

echo "============================================================"
echo "BUILD VALIDATION RESULTS"
echo "============================================================"
echo
print_kv "Chrome Remote Desktop" "https://remotedesktop.google.com/access"
print_kv "PIN (both hosts)" "$(net_out crd_pin)"
print_kv "Sign-in (both hosts)" "crduser / $(net_out crduser_password)"
echo
print_kv "Windows (crd-windows)" "$(host_state windows)"
print_kv "Xubuntu (crd-xubuntu)" "$(host_state linux)"
echo
echo "Run a command on a host (no open ports):"
echo "  ./run-command.sh windows 'Get-Service chromoting'"
echo "  ./run-command.sh linux 'uptime'"
echo
echo "Next: link the hosts to Google with ./register-crd.sh"
echo "============================================================"

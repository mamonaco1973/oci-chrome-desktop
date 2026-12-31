#!/bin/bash
# ==============================================================================
# run-command.sh: run a script on a lab host through OCI Run Command
# ------------------------------------------------------------------------------
# Neither host accepts inbound connections, so there is no SSH or RDP to
# them. Oracle Cloud Agent on the host polls OCI for commands (outbound
# HTTPS), runs them as an administrator, and returns the output.
#
# Usage:
#   ./run-command.sh linux   'uptime'
#   ./run-command.sh windows 'Get-Service chromoting'      # PowerShell
#
# register-crd.sh sources this file for oci_run().
#
# Limits set by OCI: 4 KB per script, and only the last 1 KB of output.
# Don't put passwords in a command: OCI keeps its text for seven days.
# ==============================================================================

# host_id <linux|windows>: the host's OCID, from Terraform.
host_id() {
  terraform -chdir=03-servers output -raw "$1_instance_ocid" 2>/dev/null || true
}

# oci_run <instance-ocid> <linux|windows> <script> [timeout-seconds]
# Prints the script's output; returns 0 only if it succeeded. The timeout
# covers delivery as well as the run. A command that misses it is cancelled,
# so it can't reach the host later.
oci_run() {
  local id="$1" os="$2" script="$3" timeout="${4:-300}"
  local cmd state="" exec="{}" deadline=$((SECONDS + timeout))

  if [ "$os" = windows ]; then
    # Without the #ps1 line, the agent runs the script in a batch shell.
    script="#ps1"$'\n'"$script"
  else
    # The agent runs scripts as ocarun; user data gave it sudo.
    script="sudo -n bash -s <<'RUN_AS_ROOT'"$'\n'"$script"$'\n'"RUN_AS_ROOT"
  fi

  cmd="$(oci instance-agent command create \
    --compartment-id "$OCI_COMPARTMENT_ID" \
    --display-name "oci-chrome-desktop" \
    --timeout-in-seconds "$timeout" \
    --target "$(jq -n --arg id "$id" '{instanceId: $id}')" \
    --content "$(jq -n --arg s "$script" \
      '{source: {sourceType: "TEXT", text: $s}, output: {outputType: "TEXT"}}')" \
    --query data.id --raw-output)" || return 1

  while [ "$SECONDS" -lt "$deadline" ]; do
    sleep 3
    exec="$(oci instance-agent command-execution get --command-id "$cmd" \
      --instance-id "$id" 2>/dev/null || echo '{}')"
    state="$(jq -r '.data."lifecycle-state" // empty' <<<"$exec")"
    case "$state" in
      SUCCEEDED | FAILED | TIMED_OUT | CANCELED) break ;;
    esac
  done

  jq -r '.data.content.text // empty' <<<"$exec" 2>/dev/null || true
  case "$state" in
    SUCCEEDED) return 0 ;;
    FAILED | TIMED_OUT | CANCELED)
      # On failure, stderr and the exit code are in the message.
      jq -r '.data.content.message // empty' <<<"$exec" >&2 2>/dev/null || true
      return 1 ;;
  esac
  echo "ERROR: The host didn't finish the command within ${timeout}s." >&2
  oci instance-agent command cancel --command-id "$cmd" --force >/dev/null 2>&1 || true
  return 1
}

# ------------------------------------------------------------------------------
# Main (skipped when sourced)
# ------------------------------------------------------------------------------
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  cd "$(dirname "$0")"
  source ./env.sh

  if [ $# -ne 2 ] || { [ "$1" != linux ] && [ "$1" != windows ]; }; then
    echo "Usage: $0 <linux|windows> '<script>'"
    exit 1
  fi
  id="$(host_id "$1")"
  [ -n "$id" ] || { echo "ERROR: No $1 host. Run ./apply.sh first."; exit 1; }
  oci_run "$id" "$1" "$2"
fi

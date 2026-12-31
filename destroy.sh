#!/bin/bash
# ==============================================================================
# destroy.sh - Chrome Remote Desktop lab on OCI: teardown
# ------------------------------------------------------------------------------
#   1. 03-servers: the two hosts.
#   2. Every chrome-desktop-image (Packer creates them outside Terraform).
#   3. 01-network: VCN, NSGs, dynamic group, policy, credentials.
#   4. A tenancy search for anything still tagged lab=oci-chrome-desktop.
#
# Notes:
#   - Safe to re-run: a phase with nothing left is skipped.
#   - The hosts stay listed (offline) in your Chrome Remote Desktop device
#     list. Delete them at https://remotedesktop.google.com/access.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"

./check_env.sh
source ./env.sh

# Resources a Terraform directory still tracks (0 when none or no state).
# A failed init stops the script: counting it as 0 would skip a phase that
# still has resources.
tracked() {
  (cd "$1" && terraform init -input=false >/dev/null) ||
    { echo "ERROR: terraform init failed in $1; re-run ./destroy.sh." >&2; return 1; }
  (cd "$1" && terraform state list 2>/dev/null | wc -l)
}

# ------------------------------------------------------------------------------
# Phase 1: the hosts. The image variable is only a source_id, so a
# placeholder is fine once the image may already be gone.
# ------------------------------------------------------------------------------
# Assigned first: set -e ignores a failure inside "[ $(...) ]", not here.
count=$(tracked 03-servers)
if [ "${count}" -gt 0 ]; then
  echo "NOTE: Destroying the hosts..."
  terraform -chdir=03-servers destroy -auto-approve \
    -var="desktop_image_ocid=ocid1.image.placeholder"
else
  echo "NOTE: 03-servers has nothing to destroy; skipping."
fi

# ------------------------------------------------------------------------------
# Phase 2: every Packer image of this lab
# ------------------------------------------------------------------------------
for image in $(desktop_images); do
  echo "NOTE: Deleting image ${IMAGE_NAME}: ${image}"
  oci compute image delete --image-id "${image}" --force
done

# ------------------------------------------------------------------------------
# Phase 3: network, IAM and credentials
# ------------------------------------------------------------------------------
count=$(tracked 01-network)
if [ "${count}" -gt 0 ]; then
  echo "NOTE: Destroying the network, IAM and credentials..."
  terraform -chdir=01-network destroy -auto-approve
else
  echo "NOTE: 01-network has nothing to destroy; skipping."
fi

# ------------------------------------------------------------------------------
# Phase 4: leftovers. OCI's search index trails deletions by a minute or
# two, so wait until everything tagged is in a terminal state.
# ------------------------------------------------------------------------------
echo "NOTE: Checking the tenancy for resources still tagged lab=oci-chrome-desktop..."
query="query all resources where (freeformTags.key = 'lab' && freeformTags.value = 'oci-chrome-desktop') && lifeCycleState != 'TERMINATED' && lifeCycleState != 'DELETED'"
left=""
for ((i = 0; i < 20; i++)); do
  left=$(oci search resource structured-search --query-text "${query}" \
    --raw-output 2>/dev/null |
    jq -r '.data.items[]? | "\(."resource-type")  \(."display-name")  \(."lifecycle-state")"')
  [ -z "${left}" ] && break
  sleep 15
done
if [ -n "${left}" ]; then
  echo "WARNING: Still present (check the OCI console):"
  echo "${left}"
  exit 1
fi
echo "NOTE: Nothing tagged lab=oci-chrome-desktop is left."
echo "NOTE: Infrastructure teardown complete."
echo "NOTE: Remove the offline 'OCI - Xubuntu 26.04' and 'OCI - Windows 2025'"
echo "      entries at https://remotedesktop.google.com/access"

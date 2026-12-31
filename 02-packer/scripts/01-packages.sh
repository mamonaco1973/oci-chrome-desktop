#!/bin/bash
set -euo pipefail

# ================================================================================
# Base Package Installation
# ================================================================================
#   - curl / git        : downloads
#   - packagekit        : referenced by the polkit rule in 05-desktop.sh
#   - less / nano / vim : basic utilities
#
# Snap stays installed: Oracle Cloud Agent, which delivers Run Command
# scripts to the host, is a snap on Canonical's OCI images.
# ================================================================================

export DEBIAN_FRONTEND=noninteractive

# A new VCN's DNS resolver can take a few minutes to answer, and apt-get update
# exits 0 even when every download failed. So wait for a name to resolve.
echo "NOTE: Waiting for DNS..."
for _ in $(seq 60); do
  getent hosts archive.ubuntu.com >/dev/null && break
  sleep 5
done
getent hosts archive.ubuntu.com >/dev/null || { echo "ERROR: No DNS after 5 minutes."; exit 1; }

apt-get update -y
apt-get install -y less curl git nano vim packagekit

#!/bin/bash
# ==============================================================================
# apply.sh - Chrome Remote Desktop lab on OCI: build
# ------------------------------------------------------------------------------
#   1. 01-network: VCN, NSGs, Run Command permissions, credentials.
#   2. 02-packer:  the Xubuntu + Chrome Remote Desktop image (skipped when one
#                  exists; set REBUILD_IMAGE=1 to build a fresh one).
#   3. 03-servers: the Xubuntu and Windows Server 2025 hosts.
#   4. ./validate.sh.
#
# Registering the hosts with Chrome Remote Desktop is a separate step: run
# ./register-crd.sh afterwards.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"
START=${SECONDS}

./check_env.sh
source ./env.sh

# ------------------------------------------------------------------------------
# Phase 1: network, IAM and credentials
# ------------------------------------------------------------------------------
echo "NOTE: Building the network, IAM and credentials..."
cd 01-network
terraform init -input=false
terraform apply -auto-approve
cd ..

# ------------------------------------------------------------------------------
# Phase 2: the desktop image
# ------------------------------------------------------------------------------
IMAGE_OCID=$(desktop_images | head -n 1)
if [ -n "${IMAGE_OCID}" ] && [ -z "${REBUILD_IMAGE:-}" ]; then
  echo "NOTE: Reusing image ${IMAGE_NAME}; set REBUILD_IMAGE=1 to rebuild."
else
  SUBNET=$(terraform -chdir=01-network output -raw subnet_ocid)
  PACKER_NSG=$(terraform -chdir=01-network output -raw packer_nsg_ocid)
  AD=$(oci iam availability-domain list --compartment-id "$OCI_COMPARTMENT_ID" \
    --query 'data[0].name' --raw-output)
  BASE_IMAGE=$(oci compute image list --compartment-id "$OCI_COMPARTMENT_ID" \
    --operating-system "Canonical Ubuntu" --operating-system-version "26.04" \
    --shape "VM.Standard.E4.Flex" --lifecycle-state AVAILABLE \
    --sort-by TIMECREATED --sort-order DESC \
    --query 'data[0].id' --raw-output)

  echo "NOTE: Building the Chrome desktop image with Packer..."
  cd 02-packer
  packer init .
  packer build \
    -var "compartment_ocid=${OCI_COMPARTMENT_ID}" \
    -var "availability_domain=${AD}" \
    -var "base_image_ocid=${BASE_IMAGE}" \
    -var "subnet_ocid=${SUBNET}" \
    -var "nsg_ocid=${PACKER_NSG}" \
    -var "image_name=${IMAGE_NAME}" \
    chrome_desktop.pkr.hcl
  cd ..
  IMAGE_OCID=$(desktop_images | head -n 1)
fi
[ -n "${IMAGE_OCID}" ] || { echo "ERROR: No ${IMAGE_NAME} image found."; exit 1; }

# ------------------------------------------------------------------------------
# Phase 3: the hosts
# ------------------------------------------------------------------------------
echo "NOTE: Building the hosts..."
cd 03-servers
terraform init -input=false
terraform apply -var="desktop_image_ocid=${IMAGE_OCID}" -auto-approve
cd ..

./validate.sh

ELAPSED=$((SECONDS - START))
printf 'NOTE: Infrastructure build complete in %dm%02ds.\n' $((ELAPSED / 60)) $((ELAPSED % 60))

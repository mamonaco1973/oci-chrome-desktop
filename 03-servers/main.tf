# ==============================================================================
# Providers, 01-network's outputs, and shared values
# ==============================================================================

terraform {
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 6.0"
    }
  }
}

provider "oci" {
  region = var.region
}

data "terraform_remote_state" "network" {
  backend = "local"
  config = {
    path = "${path.module}/../01-network/terraform.tfstate"
  }
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = local.net.compartment_ocid
}

# Oracle's Windows Server 2025 platform image, newest first.
data "oci_core_images" "windows" {
  compartment_id           = local.net.compartment_ocid
  operating_system         = "Windows"
  operating_system_version = "Server 2025 Standard"
  shape                    = local.shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

locals {
  net   = data.terraform_remote_state.network.outputs
  ad    = data.oci_identity_availability_domains.ads.availability_domains[0].name
  tags  = { lab = "oci-chrome-desktop" }
  shape = "VM.Standard.E4.Flex"

  user_name = "crduser"
}

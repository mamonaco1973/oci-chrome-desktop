# ==============================================================================
# Providers and shared values
# ------------------------------------------------------------------------------
# OCI auth comes from ~/.oci/config (DEFAULT profile); env.sh passes the
# compartment, tenancy and region in as TF_VAR_* values.
# ==============================================================================

terraform {
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "oci" {
  region = var.region
}

# Every resource carries the lab tag, so destroy.sh can search the tenancy
# for anything left behind.
locals {
  tags = { lab = "oci-chrome-desktop" }
}

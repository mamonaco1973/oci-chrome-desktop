# ==============================================================================
# Inputs (set by env.sh)
# ==============================================================================

variable "compartment_ocid" {
  description = "Compartment for every lab resource"
  type        = string
}

variable "tenancy_ocid" {
  description = "Root tenancy; dynamic groups live there"
  type        = string
}

variable "region" {
  description = "OCI region"
  type        = string
  default     = "us-ashburn-1"
}

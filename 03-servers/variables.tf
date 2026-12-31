# ==============================================================================
# Inputs
# ==============================================================================

variable "region" {
  description = "OCI region (set by env.sh)"
  type        = string
  default     = "us-ashburn-1"
}

variable "desktop_image_ocid" {
  description = "Packer-built Xubuntu image (apply.sh looks it up by name)"
  type        = string
}

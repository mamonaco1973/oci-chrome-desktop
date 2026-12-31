# ==============================================================================
# Packer Build: Xubuntu image on Ubuntu 26.04 (Resolute)
# ------------------------------------------------------------------------------
# Installs only what a Chrome Remote Desktop demo needs: Xfce, Chrome and the
# CRD host. Registration happens at runtime (register-crd.sh), never here.
#
# Notes:
#   - apply.sh passes in the compartment, availability domain, base image,
#     subnet and packer NSG.
#   - Packer SSHes to its temporary build VM; crd-packer-nsg admits port 22
#     to that VM only, and Packer deletes the VM when the build ends.
#   - destroy.sh deletes every image with this name.
# ==============================================================================

packer {
  required_plugins {
    oracle = {
      source  = "github.com/hashicorp/oracle"
      version = "~> 1"
    }
  }
}

variable "compartment_ocid" {
  type = string
}

variable "availability_domain" {
  type = string
}

variable "base_image_ocid" {
  type = string
}

variable "subnet_ocid" {
  type = string
}

variable "nsg_ocid" {
  type = string
}

variable "image_name" {
  type = string
}

source "oracle-oci" "chrome_desktop" {
  compartment_ocid    = var.compartment_ocid
  availability_domain = var.availability_domain
  base_image_ocid     = var.base_image_ocid
  image_name          = var.image_name
  shape               = "VM.Standard.E4.Flex"

  shape_config {
    ocpus         = 2 # 1 OCPU = 2 vCPUs
    memory_in_gbs = 8
  }

  create_vnic_details {
    subnet_id        = var.subnet_ocid
    assign_public_ip = true
    nsg_ids          = [var.nsg_ocid]
  }

  ssh_username = "ubuntu"

  tags          = { lab = "oci-chrome-desktop" }
  instance_tags = { lab = "oci-chrome-desktop" }
}

build {
  sources = ["source.oracle-oci.chrome_desktop"]

  provisioner "shell" {
    scripts = [
      "./scripts/01-packages.sh",
      "./scripts/02-xubuntu.sh",
      "./scripts/03-chrome.sh",
      "./scripts/04-crd.sh",
      "./scripts/05-desktop.sh",
    ]
    execute_command = "sudo -E bash '{{.Path}}'"
  }
}

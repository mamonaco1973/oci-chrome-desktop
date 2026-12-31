# ==============================================================================
# Xubuntu desktop: Ubuntu 26.04 + Xfce, from the Packer image
# ------------------------------------------------------------------------------
# User data creates the local crduser account; register-crd.sh links the host
# to a Google account afterwards.
# ==============================================================================

resource "oci_core_instance" "xubuntu" {
  availability_domain = local.ad
  compartment_id      = local.net.compartment_ocid
  display_name        = "crd-xubuntu"
  shape               = local.shape
  freeform_tags       = local.tags

  # 1 OCPU = 2 vCPUs. A desktop session with Chrome is sluggish on 4 GB.
  shape_config {
    ocpus         = 1
    memory_in_gbs = 8
  }

  source_details {
    source_type = "image"
    source_id   = var.desktop_image_ocid
  }

  # The public IP is for outbound traffic; crd-egress-only admits nothing.
  create_vnic_details {
    subnet_id        = local.net.subnet_ocid
    assign_public_ip = true
    hostname_label   = "crd-xubuntu"
    nsg_ids          = [local.net.hosts_nsg_ocid]
  }

  # register-crd.sh sends the one-time code through this plugin.
  agent_config {
    plugins_config {
      name          = "Compute Instance Run Command"
      desired_state = "ENABLED"
    }
  }

  metadata = {
    user_data = base64encode(templatefile("${path.module}/scripts/userdata.sh", {
      user_name     = local.user_name
      user_password = local.net.crduser_password
      crd_pin       = local.net.crd_pin
    }))
  }
}

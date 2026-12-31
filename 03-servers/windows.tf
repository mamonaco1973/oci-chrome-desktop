# ==============================================================================
# Windows Server 2025: standalone (workgroup) host, Oracle's platform image
# ------------------------------------------------------------------------------
# User data creates the local crduser account and installs the Chrome Remote
# Desktop host and Chrome; register-crd.sh links the host to a Google account.
# ==============================================================================

resource "oci_core_instance" "windows" {
  availability_domain = local.ad
  compartment_id      = local.net.compartment_ocid
  display_name        = "crd-windows"
  shape               = local.shape
  freeform_tags       = local.tags

  # 1 OCPU = 2 vCPUs. A desktop session with Chrome is sluggish on 4 GB.
  shape_config {
    ocpus         = 1
    memory_in_gbs = 8
  }

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.windows.images[0].id
  }

  # The public IP is for outbound traffic; crd-egress-only admits nothing.
  create_vnic_details {
    subnet_id        = local.net.subnet_ocid
    assign_public_ip = true
    hostname_label   = "crd-windows"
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
    user_data = base64encode(templatefile("${path.module}/scripts/userdata.ps1", {
      user_name     = local.user_name
      user_password = local.net.crduser_password
      crd_pin       = local.net.crd_pin
    }))
  }
}

# ==============================================================================
# Network: one VCN, one public subnet, and no way in
# ------------------------------------------------------------------------------
# The two desktops and Packer's build VM share the subnet. The hosts have
# public IPs only so they can reach the internet through the Internet
# Gateway: Chrome Remote Desktop, Run Command and the installers are all
# outbound HTTPS.
#
# OCI allows traffic that EITHER a security list or an NSG permits, so the
# subnet's security list admits nothing but an ICMP path-MTU message and
# can't quietly widen the NSGs below.
# ==============================================================================

resource "oci_core_vcn" "crd" {
  compartment_id = var.compartment_ocid
  cidr_block     = "10.0.0.0/24"
  display_name   = "crd-vcn"
  dns_label      = "crdvcn"
  freeform_tags  = local.tags
}

resource "oci_core_internet_gateway" "crd" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.crd.id
  display_name   = "crd-igw"
  freeform_tags  = local.tags
}

resource "oci_core_route_table" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.crd.id
  display_name   = "crd-public-rt"
  freeform_tags  = local.tags

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.crd.id
  }
}

resource "oci_core_security_list" "crd" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.crd.id
  display_name   = "crd-sl"
  freeform_tags  = local.tags

  # ICMP 3/4 ("fragmentation needed"): not a port. Without it, large packets
  # can stall on paths with a smaller MTU.
  ingress_security_rules {
    protocol = "1"
    source   = "0.0.0.0/0"
    icmp_options {
      type = 3
      code = 4
    }
  }

  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
}

resource "oci_core_subnet" "crd" {
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.crd.id
  cidr_block        = "10.0.0.64/26"
  display_name      = "crd-subnet"
  dns_label         = "crd"
  route_table_id    = oci_core_route_table.public.id
  security_list_ids = [oci_core_security_list.crd.id]
  freeform_tags     = local.tags
}

# ------------------------------------------------------------------------------
# NSGs: crd-egress-only for both desktops, crd-packer for the build VM
# ------------------------------------------------------------------------------
locals {
  nsgs = {
    hosts  = "crd-egress-only"
    packer = "crd-packer"
  }
}

resource "oci_core_network_security_group" "nsg" {
  for_each       = local.nsgs
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.crd.id
  display_name   = each.value
  freeform_tags  = local.tags
}

resource "oci_core_network_security_group_security_rule" "egress" {
  for_each                  = local.nsgs
  network_security_group_id = oci_core_network_security_group.nsg[each.key].id
  direction                 = "EGRESS"
  protocol                  = "all"
  destination               = "0.0.0.0/0"
  destination_type          = "CIDR_BLOCK"
}

# The only inbound port in the lab: SSH to Packer's temporary build VM.
resource "oci_core_network_security_group_security_rule" "packer_ssh" {
  network_security_group_id = oci_core_network_security_group.nsg["packer"].id
  direction                 = "INGRESS"
  protocol                  = "6" # TCP
  source                    = "0.0.0.0/0"
  source_type               = "CIDR_BLOCK"

  tcp_options {
    destination_port_range {
      min = 22
      max = 22
    }
  }
}

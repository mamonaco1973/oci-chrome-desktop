# ==============================================================================
# Outputs: read by 03-servers (terraform_remote_state) and the scripts.
# The credentials are sensitive: terraform output -raw <name>.
# ==============================================================================

output "compartment_ocid" {
  value = var.compartment_ocid
}

output "subnet_ocid" {
  value = oci_core_subnet.crd.id
}

output "hosts_nsg_ocid" {
  value = oci_core_network_security_group.nsg["hosts"].id
}

output "packer_nsg_ocid" {
  value = oci_core_network_security_group.nsg["packer"].id
}

output "crduser_password" {
  value     = "${random_shuffle.word.result[0]}-${random_integer.num.result}"
  sensitive = true
}

output "crd_pin" {
  value     = tostring(random_integer.pin.result)
  sensitive = true
}

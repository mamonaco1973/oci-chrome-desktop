# ==============================================================================
# Outputs: read by the scripts. The names match run-command.sh's host names.
# ==============================================================================

output "linux_instance_ocid" {
  value = oci_core_instance.xubuntu.id
}

output "windows_instance_ocid" {
  value = oci_core_instance.windows.id
}

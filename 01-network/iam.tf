# ==============================================================================
# IAM: let the hosts pick up their own Run Command scripts
# ------------------------------------------------------------------------------
# Oracle Cloud Agent on each host polls for commands as the instance itself,
# so the instances need a dynamic group and a policy.
#
#   - The group matches every instance in the compartment, but the policy's
#     where clause lets an instance fetch only commands addressed to it.
#   - This layer is built before the hosts on purpose. An instance created
#     after its dynamic group polls at once; one added to a group later can
#     take up to 30 minutes to start.
# ==============================================================================

resource "oci_identity_dynamic_group" "crd" {
  compartment_id = var.tenancy_ocid
  name           = "crd-run-command"
  description    = "Chrome Remote Desktop lab: instances that receive Run Command scripts"
  matching_rule  = "ALL {instance.compartment.id = '${var.compartment_ocid}'}"
  freeform_tags  = local.tags
}

resource "oci_identity_policy" "crd" {
  compartment_id = var.compartment_ocid
  name           = "crd-run-command"
  description    = "Chrome Remote Desktop lab: each instance runs its own commands"
  freeform_tags  = local.tags

  statements = [
    "Allow dynamic-group ${oci_identity_dynamic_group.crd.name} to use instance-agent-command-execution-family in compartment id ${var.compartment_ocid} where request.instance.id = target.instance.id",
  ]
}

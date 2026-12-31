# ==============================================================================
# Credentials: crduser's password and the Chrome Remote Desktop PIN
# ------------------------------------------------------------------------------
# One password and one PIN, shared by both hosts.
#
#   - The password is memorable: <word>-<6 digits> (e.g. orange-481920).
#   - The PIN is 6 digits: Chrome Remote Desktop accepts digits only, 6 or
#     more of them.
#   - No OCI Vault: a deleted vault stays in PENDING_DELETION for at least 7
#     days and counts against the tenancy's limit, which breaks
#     destroy/rebuild. The values live in Terraform state as sensitive
#     outputs and reach the hosts in their user data. validate.sh prints them.
# ==============================================================================

locals {
  memorable_words = [
    "bright", "simple", "orange", "window", "little",
    "people", "friend", "yellow", "animal", "family",
    "circle", "moment", "summer", "button", "planet",
    "rocket", "silver", "forest", "stream", "butter",
    "castle", "wonder", "gentle", "driver", "coffee",
  ]
}

resource "random_shuffle" "word" {
  input        = local.memorable_words
  result_count = 1
}

resource "random_integer" "num" {
  min = 100000
  max = 999999
}

resource "random_integer" "pin" {
  min = 100000
  max = 999999
}

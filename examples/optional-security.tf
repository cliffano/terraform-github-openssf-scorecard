# Optional hardening that is not scored by OpenSSF Scorecard, and leaving
# some settings to another owner (null = unmanaged).
module "optional_security" {
  source = "../"

  repository = "example-optional"

  require_signed_commits = true
  require_linear_history = true

  # Dependabot is configured at organization level for this repository.
  vulnerability_alerts        = null
  dependabot_security_updates = null

  # Keep the existing Actions allow-list untouched.
  manage_actions_permissions = false
}

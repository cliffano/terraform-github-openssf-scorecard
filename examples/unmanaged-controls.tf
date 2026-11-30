# Leave Dependabot to another owner (for example an organization-wide security
# configuration). null means "do not manage"; manage_ruleset = false does the
# same for the branch ruleset.
#
# If this module already manages a control, switching it to null or false
# destroys its resource, which disables Dependabot alerts or security updates
# on GitHub. Hand it over without changing GitHub by removing it from state
# first, e.g.:
#   terraform state rm 'module.unmanaged_controls.github_repository_vulnerability_alerts.this[0]'
module "unmanaged_controls" {
  source = "../"

  repository = "example-unmanaged"

  vulnerability_alerts        = null
  dependabot_security_updates = null
}

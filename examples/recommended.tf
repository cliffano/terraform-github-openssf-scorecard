# Recommended security baseline for a repository with several maintainers,
# a CODEOWNERS file and CI that reports a "test" check.
module "recommended" {
  source = "../"

  repository = "example-recommended"

  required_approving_review_count = 2
  require_code_owner_review       = true
  required_status_checks = [
    { context = "test" },
  ]

  actions_allowed_actions = "selected"
  actions_allowed_actions_config = {
    github_owned_allowed = true
    verified_allowed     = false
    patterns_allowed     = ["ossf/scorecard-action@*"]
  }
  actions_sha_pinning_required = true
}

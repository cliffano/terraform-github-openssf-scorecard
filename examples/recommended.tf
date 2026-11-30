# Highest Branch-Protection tier this module can reach, for a repository with
# several maintainers, a CODEOWNERS file and CI that reports a "test" check.
module "recommended" {
  source = "../"

  repository = "example-recommended"

  required_approving_review_count = 2
  require_code_owner_review       = true
  required_status_checks = [
    { context = "test" },
  ]
}

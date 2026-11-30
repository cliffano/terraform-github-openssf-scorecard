# Best Scorecard configuration this module can reach, for a repository with
# several maintainers, a CODEOWNERS file, CI that reports a "test" check and
# CodeQL default setup enabled (gh api -X PATCH
# repos/OWNER/REPO/code-scanning/default-setup -f state=configured).
# Branch-Protection reaches its top tier; SAST is credited on every new PR.
module "recommended" {
  source = "../"

  repository = "example-recommended"

  required_approving_review_count = 2
  require_code_owner_review       = true
  required_status_checks = [
    { context = "test" },
  ]

  required_code_scanning_tools = [
    { tool = "CodeQL" },
  ]
}

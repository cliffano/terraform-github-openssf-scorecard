# Custom required CI checks. Context names must match the check names your CI
# reports exactly; integration_id pins a check to one GitHub App
# (15368 is the GitHub Actions app).
module "custom_ci_checks" {
  source = "../"

  repository = "example-ci"

  required_status_checks = [
    { context = "build", integration_id = 15368 },
    { context = "lint", integration_id = 15368 },
    { context = "ci/jenkins/pr-head" },
  ]
  require_branches_up_to_date = true
}

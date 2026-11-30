# Custom review requirements: two approvals, release branches protected as
# well as the default branch, and a bypass for a release automation GitHub
# App. Other review settings keep their defaults. Note: any bypass actor
# lowers the Branch-Protection score because protection no longer applies to
# everyone.
module "custom_reviews" {
  source = "../"

  repository = "example-reviews"

  ruleset_include_refs = ["~DEFAULT_BRANCH", "refs/heads/release/*"]

  required_approving_review_count = 2

  ruleset_bypass_actors = [
    { actor_type = "Integration", actor_id = 123456, bypass_mode = "pull_request" },
  ]
}

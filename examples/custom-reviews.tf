# Custom review requirements, including release branches and a bypass for a
# release automation GitHub App (note: any bypass actor lowers the
# Branch-Protection score because protection no longer applies to everyone).
module "custom_reviews" {
  source = "../"

  repository = "example-reviews"

  ruleset_include_refs = ["~DEFAULT_BRANCH", "refs/heads/release/*"]

  required_approving_review_count  = 2
  require_code_owner_review        = true
  dismiss_stale_reviews_on_push    = true
  require_last_push_approval       = true
  require_review_thread_resolution = true
  allowed_merge_methods            = ["squash"]

  ruleset_bypass_actors = [
    { actor_type = "Integration", actor_id = 123456, bypass_mode = "pull_request" },
  ]
}

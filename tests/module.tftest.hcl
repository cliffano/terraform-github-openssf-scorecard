# Plan-only tests with a mocked GitHub provider: no credentials, no network
# calls to GitHub, and no changes to any live repository.

mock_provider "github" {
  # Default: an existing, unarchived public repository. Individual runs
  # override this to exercise private and archived repositories.
  override_data {
    target = data.github_repository.this
    values = {
      full_name              = "example-owner/example-repo"
      visibility             = "public"
      default_branch         = "main"
      archived               = false
      delete_branch_on_merge = false
      allow_forking          = true
    }
  }
}

variables {
  repository = "example-repo"
}

run "defaults_protect_default_branch" {
  command = plan

  assert {
    condition     = length(github_repository_ruleset.this) == 1
    error_message = "The ruleset should be managed by default."
  }

  assert {
    condition     = github_repository_ruleset.this[0].enforcement == "active" && github_repository_ruleset.this[0].target == "branch"
    error_message = "The ruleset should be an active branch ruleset."
  }

  assert {
    condition     = github_repository_ruleset.this[0].conditions[0].ref_name[0].include == tolist(["~DEFAULT_BRANCH"])
    error_message = "The ruleset should target the default branch."
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].deletion && github_repository_ruleset.this[0].rules[0].non_fast_forward
    error_message = "Branch deletion and force pushes should be blocked."
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].pull_request[0].required_approving_review_count == 1
    error_message = "One approving review should be required by default."
  }

  assert {
    condition = alltrue([
      github_repository_ruleset.this[0].rules[0].pull_request[0].dismiss_stale_reviews_on_push,
      github_repository_ruleset.this[0].rules[0].pull_request[0].require_last_push_approval,
      github_repository_ruleset.this[0].rules[0].pull_request[0].required_review_thread_resolution,
      !github_repository_ruleset.this[0].rules[0].pull_request[0].require_code_owner_review,
    ])
    error_message = "Default pull request settings are not as documented."
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].rules[0].required_status_checks) == 0
    error_message = "No status checks should be required unless configured."
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].bypass_actors) == 0
    error_message = "No bypass actors should be configured by default."
  }

  assert {
    condition     = !github_repository_ruleset.this[0].rules[0].required_signatures && !github_repository_ruleset.this[0].rules[0].required_linear_history
    error_message = "Signed commits and linear history should be opt-in."
  }

  assert {
    condition     = github_workflow_repository_permissions.this[0].default_workflow_permissions == "read" && !github_workflow_repository_permissions.this[0].can_approve_pull_request_reviews
    error_message = "GITHUB_TOKEN should default to read-only without PR approval rights."
  }

  assert {
    condition     = github_actions_repository_permissions.this[0].allowed_actions == "all" && length(github_actions_repository_permissions.this[0].allowed_actions_config) == 0
    error_message = "Actions should default to allowed_actions = all with no allow-list."
  }

  assert {
    condition     = github_repository_vulnerability_alerts.this[0].enabled && github_repository_dependabot_security_updates.this[0].enabled
    error_message = "Dependabot alerts and security updates should be enabled by default."
  }

  assert {
    condition     = length(github_repository.this) == 0
    error_message = "The repository object must not be managed unless explicitly enabled."
  }

  assert {
    condition     = output.default_branch == "main" && output.repository_full_name == "example-owner/example-repo"
    error_message = "Repository outputs should come from the existing repository."
  }
}

run "required_status_checks_are_configurable" {
  command = plan

  variables {
    required_status_checks = [
      { context = "build", integration_id = 15368 },
      { context = "ci/jenkins" },
    ]
    require_branches_up_to_date = false
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].rules[0].required_status_checks[0].required_check) == 2
    error_message = "Both configured status checks should be required."
  }

  assert {
    condition     = contains([for check in github_repository_ruleset.this[0].rules[0].required_status_checks[0].required_check : check.context], "ci/jenkins")
    error_message = "Status check contexts should be passed through unchanged."
  }

  assert {
    condition     = !github_repository_ruleset.this[0].rules[0].required_status_checks[0].strict_required_status_checks_policy
    error_message = "Status check strictness should be configurable."
  }
}

run "reviews_and_branches_are_configurable" {
  command = plan

  variables {
    ruleset_include_refs            = ["~DEFAULT_BRANCH", "refs/heads/release/*"]
    required_approving_review_count = 2
    require_code_owner_review       = true
    allowed_merge_methods           = ["squash"]
    require_signed_commits          = true
    merge_queue                     = {}
    ruleset_bypass_actors = [
      { actor_type = "OrganizationAdmin", bypass_mode = "pull_request" },
    ]
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].pull_request[0].required_approving_review_count == 2 && github_repository_ruleset.this[0].rules[0].pull_request[0].require_code_owner_review
    error_message = "Review requirements should be configurable."
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].pull_request[0].allowed_merge_methods == tolist(["squash"])
    error_message = "Allowed merge methods should be configurable."
  }

  assert {
    condition     = contains(github_repository_ruleset.this[0].conditions[0].ref_name[0].include, "refs/heads/release/*")
    error_message = "Additional branches should be included."
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].required_signatures
    error_message = "Signed commits should be enforceable."
  }

  assert {
    condition     = github_repository_ruleset.this[0].rules[0].merge_queue[0].merge_method == "MERGE"
    error_message = "Merge queue defaults should be applied."
  }

  assert {
    condition     = github_repository_ruleset.this[0].bypass_actors[0].actor_type == "OrganizationAdmin"
    error_message = "Bypass actors should be passed through."
  }
}

run "pull_requests_can_be_disabled" {
  command = plan

  variables {
    require_pull_request = false
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].rules[0].pull_request) == 0
    error_message = "The pull_request rule should be omitted when PRs are not required."
  }
}

run "optional_resources_can_be_disabled" {
  command = plan

  variables {
    manage_ruleset              = false
    manage_workflow_permissions = false
    manage_actions_permissions  = false
    vulnerability_alerts        = null
    dependabot_security_updates = null
  }

  assert {
    condition = (
      length(github_repository_ruleset.this) +
      length(github_workflow_repository_permissions.this) +
      length(github_actions_repository_permissions.this) +
      length(github_repository_vulnerability_alerts.this) +
      length(github_repository_dependabot_security_updates.this) +
      length(github_repository.this)
    ) == 0
    error_message = "No resources should be planned when every control is disabled."
  }

  assert {
    condition     = output.ruleset_id == null
    error_message = "ruleset_id should be null when the ruleset is not managed."
  }
}

run "selected_actions_allow_list" {
  command = plan

  variables {
    actions_allowed_actions = "selected"
    actions_allowed_actions_config = {
      patterns_allowed = ["ossf/scorecard-action@*"]
    }
    actions_sha_pinning_required = true
  }

  assert {
    condition     = github_actions_repository_permissions.this[0].allowed_actions_config[0].github_owned_allowed && !github_actions_repository_permissions.this[0].allowed_actions_config[0].verified_allowed
    error_message = "Allow-list defaults should allow GitHub-owned actions only."
  }

  assert {
    condition     = contains(github_actions_repository_permissions.this[0].allowed_actions_config[0].patterns_allowed, "ossf/scorecard-action@*")
    error_message = "Allow-list patterns should be passed through."
  }

  assert {
    condition     = github_actions_repository_permissions.this[0].sha_pinning_required
    error_message = "SHA pinning should be enforceable."
  }
}

run "existing_public_repository_settings" {
  command = plan

  variables {
    manage_repository_settings = true
  }

  assert {
    condition     = github_repository.this[0].name == "example-repo" && github_repository.this[0].archive_on_destroy
    error_message = "The existing repository should be managed with archive_on_destroy."
  }

  assert {
    condition     = github_repository.this[0].security_and_analysis[0].secret_scanning[0].status == "enabled" && github_repository.this[0].security_and_analysis[0].secret_scanning_push_protection[0].status == "enabled"
    error_message = "Secret scanning and push protection should be enabled by default."
  }

  assert {
    condition     = length(github_repository.this[0].security_and_analysis[0].advanced_security) == 0
    error_message = "advanced_security must not be sent for public repositories."
  }

  assert {
    condition     = github_repository.this[0].delete_branch_on_merge
    error_message = "delete_branch_on_merge should default to true."
  }
}

run "existing_repository_keeps_unmanaged_values" {
  command = plan

  variables {
    manage_repository_settings      = true
    delete_branch_on_merge          = null
    secret_scanning                 = null
    secret_scanning_push_protection = null
  }

  assert {
    condition     = !github_repository.this[0].delete_branch_on_merge
    error_message = "A null delete_branch_on_merge should keep the repository's current value."
  }

  assert {
    condition     = length(github_repository.this[0].security_and_analysis) == 0
    error_message = "No security_and_analysis block should be sent when every setting is null."
  }
}

run "private_repository_secret_scanning_requires_licensing" {
  command = plan

  override_data {
    target = data.github_repository.this
    values = {
      visibility = "private"
      archived   = false
    }
  }

  variables {
    manage_repository_settings = true
  }

  expect_failures = [github_repository.this]
}

run "private_repository_secret_scanning_with_advanced_security" {
  command = plan

  override_data {
    target = data.github_repository.this
    values = {
      visibility = "private"
      archived   = false
    }
  }

  variables {
    manage_repository_settings = true
    advanced_security          = true
    allow_forking              = false
  }

  assert {
    condition     = github_repository.this[0].security_and_analysis[0].advanced_security[0].status == "enabled" && !github_repository.this[0].allow_forking
    error_message = "Advanced security and forking restrictions should apply to private repositories."
  }
}

run "public_repository_rejects_advanced_security" {
  command = plan

  variables {
    manage_repository_settings = true
    advanced_security          = true
  }

  expect_failures = [github_repository.this]
}

run "security_updates_require_alerts" {
  command = plan

  variables {
    vulnerability_alerts = false
  }

  expect_failures = [github_repository_dependabot_security_updates.this]
}

run "archived_repository_is_rejected" {
  command = plan

  override_data {
    target = data.github_repository.this
    values = {
      visibility = "public"
      archived   = true
    }
  }

  expect_failures = [data.github_repository.this]
}

run "rejects_invalid_review_count" {
  command = plan

  variables {
    required_approving_review_count = 11
  }

  expect_failures = [var.required_approving_review_count]
}

run "rejects_unqualified_branch_pattern" {
  command = plan

  variables {
    ruleset_include_refs = ["main"]
  }

  expect_failures = [var.ruleset_include_refs]
}

run "rejects_bypass_actor_without_id" {
  command = plan

  variables {
    ruleset_bypass_actors = [{ actor_type = "Team" }]
  }

  expect_failures = [var.ruleset_bypass_actors]
}

run "rejects_duplicate_status_checks" {
  command = plan

  variables {
    required_status_checks = [{ context = "test" }, { context = "test" }]
  }

  expect_failures = [var.required_status_checks]
}

run "rejects_invalid_repository_name" {
  command = plan

  variables {
    repository = "owner/repo"
  }

  expect_failures = [var.repository]
}

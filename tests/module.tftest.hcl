# Plan-only tests with a mocked GitHub provider: no credentials, no network
# calls to GitHub, and no changes to any live repository.

mock_provider "github" {
  # Default: an existing, unarchived public repository. Individual runs
  # override this to exercise private and archived repositories.
  override_data {
    target = data.github_repository.this
    values = {
      full_name      = "example-owner/example-repo"
      visibility     = "public"
      default_branch = "main"
      archived       = false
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
      github_repository_ruleset.this[0].rules[0].pull_request[0].require_code_owner_review,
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
    condition     = github_repository_vulnerability_alerts.this[0].enabled && github_repository_dependabot_security_updates.this[0].enabled
    error_message = "Dependabot alerts and security updates should be enabled by default."
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].rules[0].required_code_scanning) == 0
    error_message = "Code scanning results should not be required unless configured."
  }

  assert {
    condition     = length(github_repository_ruleset.push) == 0 && length(github_repository_webhook.this) == 0
    error_message = "No push ruleset or webhooks should be created by default."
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
    condition     = contains(github_repository_ruleset.this[0].conditions[0].ref_name[0].include, "refs/heads/release/*")
    error_message = "Additional branches should be included."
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
    vulnerability_alerts        = null
    dependabot_security_updates = null
  }

  assert {
    condition = (
      length(github_repository_ruleset.this) +
      length(github_repository_vulnerability_alerts.this) +
      length(github_repository_dependabot_security_updates.this)
    ) == 0
    error_message = "No resources should be planned when every control is disabled."
  }

  assert {
    condition     = output.ruleset_id == null
    error_message = "ruleset_id should be null when the ruleset is not managed."
  }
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

run "required_code_scanning_is_configurable" {
  command = plan

  variables {
    required_code_scanning_tools = [
      { tool = "CodeQL" },
      { tool = "Semgrep", alerts_threshold = "all", security_alerts_threshold = "medium_or_higher" },
    ]
  }

  assert {
    condition     = length(github_repository_ruleset.this[0].rules[0].required_code_scanning[0].required_code_scanning_tool) == 2
    error_message = "Both code scanning tools should be required."
  }

  assert {
    condition = alltrue([
      for tool in github_repository_ruleset.this[0].rules[0].required_code_scanning[0].required_code_scanning_tool :
      tool.tool == "CodeQL" ? (tool.alerts_threshold == "errors" && tool.security_alerts_threshold == "high_or_higher") : tool.alerts_threshold == "all"
    ])
    error_message = "Code scanning thresholds should default to errors / high_or_higher and be overridable."
  }
}

run "rejects_invalid_code_scanning_threshold" {
  command = plan

  variables {
    required_code_scanning_tools = [{ tool = "CodeQL", security_alerts_threshold = "high" }]
  }

  expect_failures = [var.required_code_scanning_tools]
}

run "push_ruleset_blocks_binaries_on_private_repository" {
  command = plan

  override_data {
    target = data.github_repository.this
    values = {
      visibility = "private"
      archived   = false
    }
  }

  variables {
    restricted_file_extensions = ["*.exe", "*.jar"]
  }

  assert {
    condition     = github_repository_ruleset.push[0].target == "push" && length(github_repository_ruleset.push[0].conditions) == 0
    error_message = "The push ruleset should target pushes without ref conditions."
  }

  assert {
    condition     = github_repository_ruleset.push[0].rules[0].file_extension_restriction[0].restricted_file_extensions == toset(["*.exe", "*.jar"])
    error_message = "Restricted extensions should be passed through."
  }

  assert {
    condition     = length(github_repository_ruleset.push[0].bypass_actors) == 0
    error_message = "The push ruleset should have no bypass actors."
  }
}

run "push_ruleset_rejected_on_public_repository" {
  command = plan

  variables {
    restricted_file_extensions = ["*.exe"]
  }

  expect_failures = [github_repository_ruleset.push]
}

run "rejects_invalid_file_extension" {
  command = plan

  variables {
    restricted_file_extensions = [".exe"]
  }

  expect_failures = [var.restricted_file_extensions]
}

run "webhook_with_secret" {
  command = plan

  variables {
    webhooks = {
      ci = {
        url    = "https://ci.example.com/hook"
        events = ["push"]
      }
    }
    webhook_secrets = {
      ci = "example-secret"
    }
  }

  assert {
    condition     = nonsensitive(github_repository_webhook.this["ci"].configuration[0].secret) == "example-secret"
    error_message = "The webhook secret should be configured."
  }

  assert {
    condition     = github_repository_webhook.this["ci"].configuration[0].content_type == "json"
    error_message = "content_type should default to json."
  }

  assert {
    condition     = output.managed_webhooks == tolist(["ci"])
    error_message = "Managed webhook names should be output."
  }
}

run "webhook_without_secret_is_rejected" {
  command = plan

  variables {
    webhooks = {
      ci = {
        url    = "https://ci.example.com/hook"
        events = ["push"]
      }
    }
  }

  expect_failures = [github_repository_webhook.this]
}

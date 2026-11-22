terraform {
  required_version = ">= 1.14.0"

  required_providers {
    github = {
      source = "integrations/github"
      # Resources and arguments were verified against provider v6.13.0.
      version = "~> 6.13"
    }
  }
}

################################################################
# Existing repository lookup
#
# The module configures an existing repository. Reading it first means a typo
# in var.repository fails at plan time instead of creating anything, and gives
# the module the repository's visibility for plan-time prerequisite checks.

data "github_repository" "this" {
  name = var.repository

  lifecycle {
    postcondition {
      condition     = !self.archived
      error_message = "Repository ${var.repository} is archived. GitHub does not allow changing settings of archived repositories."
    }
  }
}

locals {
  is_public_repository = data.github_repository.this.visibility == "public"

  secret_scanning_requested = (
    coalesce(var.secret_scanning, false) || coalesce(var.secret_scanning_push_protection, false)
  )

  security_and_analysis = {
    advanced_security               = var.advanced_security
    secret_scanning                 = var.secret_scanning
    secret_scanning_push_protection = var.secret_scanning_push_protection
  }

  managed_security_and_analysis = {
    for setting, enabled in local.security_and_analysis : setting => enabled == true ? "enabled" : "disabled"
    if enabled != null
  }
}

################################################################
# Repository ruleset
#
# A ruleset is used instead of legacy branch protection because Scorecard can
# read every ruleset setting without an admin token, whereas several legacy
# branch protection settings (EnforceAdmins, DismissStaleReviews,
# RequireLastPushApproval, RequiresStatusChecks, UpToDateBeforeMerge) are only
# visible to admin tokens. Scorecard only evaluates rulesets whose enforcement
# is "active".

resource "github_repository_ruleset" "this" {
  count = var.manage_ruleset ? 1 : 0

  name        = var.ruleset_name
  repository  = var.repository
  target      = "branch"
  enforcement = var.ruleset_enforcement

  conditions {
    ref_name {
      include = var.ruleset_include_refs
      exclude = var.ruleset_exclude_refs
    }
  }

  # OpenSSF Scorecard: Branch-Protection (probe branchProtectionAppliesToAdmins)
  # Scorecard reports protection as not applying to administrators when a
  # ruleset defines any bypass actor, so the default is no bypass actors.
  # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
  dynamic "bypass_actors" {
    for_each = var.ruleset_bypass_actors
    content {
      actor_type  = bypass_actors.value.actor_type
      actor_id    = bypass_actors.value.actor_id
      bypass_mode = bypass_actors.value.bypass_mode
    }
  }

  rules {
    # OpenSSF Scorecard: Branch-Protection, Tier 1 (probe blocksDeleteOnBranches)
    # Only bypass actors may delete protected branches.
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
    deletion = var.prevent_branch_deletion

    # OpenSSF Scorecard: Branch-Protection, Tier 1 (probe blocksForcePushOnBranches)
    # Prevents history on protected branches from being rewritten.
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
    non_fast_forward = var.prevent_force_push

    # Security hardening: Not directly scored by OpenSSF Scorecard.
    # Rejects commits without a verified signature. Unrelated to the
    # Signed-Releases check, which inspects release assets.
    required_signatures = var.require_signed_commits

    # Security hardening: Not directly scored by OpenSSF Scorecard.
    # Rejects merge commits so history stays linear and easier to audit.
    required_linear_history = var.require_linear_history

    # OpenSSF Scorecard: Branch-Protection, Tiers 2, 4 and 5; supports Code-Review
    # Forces changes through reviewed pull requests. Code-Review itself scores
    # the review history of recent commits, which configuration cannot create.
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review
    dynamic "pull_request" {
      for_each = var.require_pull_request ? [true] : []
      content {
        # Tier 2 (>= 1, probe requiresApproversForPullRequests) and Tier 4 (>= 2).
        required_approving_review_count = var.required_approving_review_count
        # Tier 5 (probe dismissesStaleReviews).
        dismiss_stale_reviews_on_push = var.dismiss_stale_reviews_on_push
        # Tier 4 (probe requiresCodeOwnersReview); credited only if a CODEOWNERS file exists.
        require_code_owner_review = var.require_code_owner_review
        # Tier 2 (probe requiresLastPushApproval).
        require_last_push_approval = var.require_last_push_approval
        # Security hardening: not evaluated by Scorecard.
        required_review_thread_resolution = var.require_review_thread_resolution
        allowed_merge_methods             = var.allowed_merge_methods
      }
    }

    # OpenSSF Scorecard: Branch-Protection, Tier 3 (probe runsStatusChecksBeforeMerging)
    # and Tier 2 "up to date before merging" (probe requiresUpToDateBranches).
    # Omitted when no checks are configured so merging is never blocked by a
    # check that does not exist. CI-Tests scores actual check runs on merged
    # pull requests, not this setting.
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests
    dynamic "required_status_checks" {
      for_each = length(var.required_status_checks) > 0 ? [true] : []
      content {
        strict_required_status_checks_policy = var.require_branches_up_to_date

        dynamic "required_check" {
          for_each = var.required_status_checks
          content {
            context        = required_check.value.context
            integration_id = required_check.value.integration_id
          }
        }
      }
    }

    # OpenSSF Scorecard: Branch-Protection, Tier 2 (probe requiresUpToDateBranches)
    # Scorecard treats a required merge queue as requiring up-to-date branches.
    # https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection
    dynamic "merge_queue" {
      for_each = var.merge_queue == null ? [] : [var.merge_queue]
      content {
        merge_method                      = merge_queue.value.merge_method
        grouping_strategy                 = merge_queue.value.grouping_strategy
        check_response_timeout_minutes    = merge_queue.value.check_response_timeout_minutes
        max_entries_to_build              = merge_queue.value.max_entries_to_build
        max_entries_to_merge              = merge_queue.value.max_entries_to_merge
        min_entries_to_merge              = merge_queue.value.min_entries_to_merge
        min_entries_to_merge_wait_minutes = merge_queue.value.min_entries_to_merge_wait_minutes
      }
    }
  }
}

################################################################
# GitHub Actions

# OpenSSF Scorecard: Token-Permissions (related; not read by Scorecard)
# Makes GITHUB_TOKEN read-only for workflows that do not declare permissions.
# Scorecard scores the permissions declared in workflow YAML and documents that
# it cannot detect this repository setting; explicit workflow permissions still
# take precedence over this default.
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#token-permissions
resource "github_workflow_repository_permissions" "this" {
  count = var.manage_workflow_permissions ? 1 : 0

  repository                   = var.repository
  default_workflow_permissions = var.default_workflow_permissions

  # Security hardening: Not directly scored by OpenSSF Scorecard.
  # Stops workflows from creating or approving pull requests, which would let
  # automation satisfy required reviews on its own changes.
  can_approve_pull_request_reviews = var.actions_can_approve_pull_request_reviews
}

# Security hardening: Not directly scored by OpenSSF Scorecard.
# Restricts which actions may run, and optionally enforces SHA pinning at run
# time (the property Scorecard's Pinned-Dependencies check inspects in files).
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#pinned-dependencies
resource "github_actions_repository_permissions" "this" {
  count = var.manage_actions_permissions ? 1 : 0

  repository           = var.repository
  enabled              = var.actions_enabled
  allowed_actions      = var.actions_enabled ? var.actions_allowed_actions : null
  sha_pinning_required = var.actions_enabled ? var.actions_sha_pinning_required : null

  dynamic "allowed_actions_config" {
    for_each = var.actions_enabled && var.actions_allowed_actions == "selected" ? [var.actions_allowed_actions_config] : []
    content {
      github_owned_allowed = allowed_actions_config.value.github_owned_allowed
      verified_allowed     = allowed_actions_config.value.verified_allowed
      patterns_allowed     = allowed_actions_config.value.patterns_allowed
    }
  }
}

################################################################
# Vulnerability management

# Security hardening: Not directly scored by OpenSSF Scorecard.
# Dependabot alerts report known-vulnerable dependencies. The Vulnerabilities
# check queries OSV for open vulnerabilities in repository content; enabling
# alerts helps find them but does not change that result by itself.
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities
resource "github_repository_vulnerability_alerts" "this" {
  count = var.vulnerability_alerts == null ? 0 : 1

  repository = var.repository
  enabled    = var.vulnerability_alerts
}

# Security hardening: Not directly scored by OpenSSF Scorecard.
# Dependabot security updates open pull requests that fix vulnerable
# dependencies. Dependency-Update-Tool looks for a Dependabot or Renovate
# configuration file, which this setting does not create.
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities
resource "github_repository_dependabot_security_updates" "this" {
  count = var.dependabot_security_updates == null ? 0 : 1

  repository = var.repository
  enabled    = var.dependabot_security_updates

  depends_on = [github_repository_vulnerability_alerts.this]

  lifecycle {
    precondition {
      condition     = !(coalesce(var.dependabot_security_updates, false) && var.vulnerability_alerts == false)
      error_message = "dependabot_security_updates = true requires Dependabot alerts; set vulnerability_alerts to true (or null if alerts are managed elsewhere)."
    }
  }
}

################################################################
# Repository object settings (opt-in)
#
# github_repository manages the whole repository object, so it is opt-in,
# must be imported, and is guarded against deletion. Every attribute the
# module does not own is ignored so an import never rewrites the repository's
# description, features, merge options or visibility.
#
# Trivy suppressions (both are false positives for this design):
# - GIT-0001: visibility is deliberately not managed; Scorecard mostly targets
#   public open source repositories and changing visibility is not hardening.
# - GIT-0003: Dependabot alerts are managed by the dedicated
#   github_repository_vulnerability_alerts resource, because the
#   vulnerability_alerts argument here is deprecated by the provider.
#trivy:ignore:AVD-GIT-0001
#trivy:ignore:AVD-GIT-0003
resource "github_repository" "this" {
  count = var.manage_repository_settings ? 1 : 0

  name = var.repository

  # Defence in depth: if the resource is ever destroyed, archive instead of delete.
  archive_on_destroy = true

  # Security hardening: Not directly scored by OpenSSF Scorecard.
  # Removes merged head branches, which are not covered by protection rules.
  delete_branch_on_merge = var.delete_branch_on_merge != null ? var.delete_branch_on_merge : data.github_repository.this.delete_branch_on_merge

  # Security hardening: Not directly scored by OpenSSF Scorecard.
  # Controls whether private/internal organization code can be forked.
  allow_forking = var.allow_forking

  # Security hardening: Not directly scored by OpenSSF Scorecard.
  # Requires contributors to sign off on commits made in the web UI.
  web_commit_signoff_required = var.web_commit_signoff_required

  # Security hardening: Not directly scored by OpenSSF Scorecard.
  # Secret scanning detects committed credentials; push protection blocks
  # pushes containing them. No current Scorecard check evaluates either.
  dynamic "security_and_analysis" {
    for_each = length(local.managed_security_and_analysis) > 0 ? [local.managed_security_and_analysis] : []
    content {
      dynamic "advanced_security" {
        for_each = contains(keys(security_and_analysis.value), "advanced_security") ? [security_and_analysis.value.advanced_security] : []
        content {
          status = advanced_security.value
        }
      }
      dynamic "secret_scanning" {
        for_each = contains(keys(security_and_analysis.value), "secret_scanning") ? [security_and_analysis.value.secret_scanning] : []
        content {
          status = secret_scanning.value
        }
      }
      dynamic "secret_scanning_push_protection" {
        for_each = contains(keys(security_and_analysis.value), "secret_scanning_push_protection") ? [security_and_analysis.value.secret_scanning_push_protection] : []
        content {
          status = secret_scanning_push_protection.value
        }
      }
    }
  }

  lifecycle {
    prevent_destroy = true

    ignore_changes = [
      allow_auto_merge,
      allow_merge_commit,
      allow_rebase_merge,
      allow_squash_merge,
      allow_update_branch,
      archived,
      auto_init,
      default_branch,
      description,
      fork,
      gitignore_template,
      has_discussions,
      has_downloads,
      has_issues,
      has_projects,
      has_wiki,
      homepage_url,
      ignore_vulnerability_alerts_during_read,
      is_template,
      license_template,
      merge_commit_message,
      merge_commit_title,
      pages,
      private,
      source_owner,
      source_repo,
      squash_merge_commit_message,
      squash_merge_commit_title,
      template,
      topics,
      visibility,
      vulnerability_alerts,
    ]

    precondition {
      condition     = !(local.is_public_repository && var.advanced_security != null)
      error_message = "advanced_security must be null for public repositories; GitHub always enables it for them and the API rejects the setting."
    }

    precondition {
      condition     = !(local.is_public_repository && var.allow_forking == false)
      error_message = "allow_forking cannot be false for public repositories."
    }

    precondition {
      condition     = local.is_public_repository || !local.secret_scanning_requested || var.advanced_security == true || var.security_features_licensed
      error_message = "Secret scanning on a non-public repository requires GitHub Advanced Security or Secret Protection licensing. Set advanced_security = true, set security_features_licensed = true, or set secret_scanning and secret_scanning_push_protection to false/null."
    }
  }
}

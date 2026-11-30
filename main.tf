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
# Vulnerability management

# OpenSSF Scorecard: Vulnerabilities, Dependency-Update-Tool (prerequisite)
# Dependabot alerts are required for Dependabot security updates below. The
# Vulnerabilities check queries OSV for open vulnerabilities in repository
# content, so alerts surface what has to be fixed to raise that score.
# https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities
resource "github_repository_vulnerability_alerts" "this" {
  count = var.vulnerability_alerts == null ? 0 : 1

  repository = var.repository
  enabled    = var.vulnerability_alerts
}

# OpenSSF Scorecard: Vulnerabilities, Dependency-Update-Tool (partial)
# Dependabot security updates open pull requests that fix vulnerable
# dependencies. Merging them lowers the Vulnerabilities finding count, and
# Dependency-Update-Tool credits recent commits authored by Dependabot when no
# Dependabot or Renovate configuration file is present.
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

################################################################
# Module metadata

variable "module_version" {
  type        = string
  default     = "0.1.0-pre.0"
  description = "Module version used by release tooling"
}

################################################################
# Target repository

variable "repository" {
  type        = string
  description = "Name of the existing GitHub repository to configure (without the owner). The owner is taken from the GitHub provider configuration."

  validation {
    condition     = can(regex("^[A-Za-z0-9._-]{1,100}$", var.repository)) && !contains([".", ".."], var.repository)
    error_message = "repository must be a GitHub repository name (1-100 characters of letters, digits, '.', '_' or '-'), without the owner prefix."
  }
}

################################################################
# Repository ruleset (Branch-Protection, Code-Review, CI-Tests)

variable "manage_ruleset" {
  type        = bool
  default     = true
  description = "Whether to manage the repository ruleset that protects the default branch (and any other branches in ruleset_include_refs)."
}

variable "ruleset_name" {
  type        = string
  default     = "openssf-scorecard-branch-protection"
  description = "Name of the repository ruleset. Must be unique within the repository."

  validation {
    condition     = length(trimspace(var.ruleset_name)) > 0
    error_message = "ruleset_name must not be empty."
  }
}

variable "ruleset_enforcement" {
  type        = string
  default     = "active"
  description = "Ruleset enforcement: active, evaluate or disabled. OpenSSF Scorecard only evaluates active rulesets; evaluate is only available to organization-owned repositories on supported plans."

  validation {
    condition     = contains(["active", "evaluate", "disabled"], var.ruleset_enforcement)
    error_message = "ruleset_enforcement must be one of: active, evaluate, disabled."
  }
}

variable "ruleset_include_refs" {
  type        = list(string)
  default     = ["~DEFAULT_BRANCH"]
  description = "Branches the ruleset applies to. Use ~DEFAULT_BRANCH, ~ALL, or fully qualified patterns such as refs/heads/release/*. Scorecard evaluates the default branch and branches targeted by releases."

  validation {
    condition     = length(var.ruleset_include_refs) > 0
    error_message = "ruleset_include_refs must contain at least one entry, otherwise the ruleset applies to no branch."
  }

  validation {
    condition     = alltrue([for ref in var.ruleset_include_refs : contains(["~DEFAULT_BRANCH", "~ALL"], ref) || startswith(ref, "refs/heads/")])
    error_message = "Each ruleset_include_refs entry must be ~DEFAULT_BRANCH, ~ALL, or start with refs/heads/."
  }
}

variable "ruleset_exclude_refs" {
  type        = list(string)
  default     = []
  description = "Branch patterns excluded from the ruleset, e.g. refs/heads/experimental/*."

  validation {
    condition     = alltrue([for ref in var.ruleset_exclude_refs : startswith(ref, "refs/heads/")])
    error_message = "Each ruleset_exclude_refs entry must start with refs/heads/."
  }
}

variable "ruleset_bypass_actors" {
  type = list(object({
    actor_type  = string
    actor_id    = optional(number)
    bypass_mode = optional(string, "always")
  }))
  default     = []
  description = "Actors allowed to bypass the ruleset. Defaults to none. Scorecard treats any bypass actor as 'branch protection does not apply to administrators', which caps the Branch-Protection score."

  validation {
    condition     = alltrue([for actor in var.ruleset_bypass_actors : contains(["RepositoryRole", "Team", "Integration", "OrganizationAdmin", "DeployKey", "EnterpriseOwner", "User"], actor.actor_type)])
    error_message = "actor_type must be one of: RepositoryRole, Team, Integration, OrganizationAdmin, DeployKey, EnterpriseOwner, User."
  }

  validation {
    condition     = alltrue([for actor in var.ruleset_bypass_actors : contains(["always", "pull_request", "exempt"], actor.bypass_mode)])
    error_message = "bypass_mode must be one of: always, pull_request, exempt."
  }

  validation {
    condition = alltrue([
      for actor in var.ruleset_bypass_actors :
      contains(["OrganizationAdmin", "DeployKey", "EnterpriseOwner"], actor.actor_type) ? actor.actor_id == null : actor.actor_id != null
    ])
    error_message = "actor_id is required for RepositoryRole, Team, Integration and User actors, and must be omitted for OrganizationAdmin, DeployKey and EnterpriseOwner actors."
  }
}

variable "prevent_force_push" {
  type        = bool
  default     = true
  description = "Block force pushes to protected branches (ruleset non_fast_forward rule)."
}

variable "prevent_branch_deletion" {
  type        = bool
  default     = true
  description = "Block deletion of protected branches (ruleset deletion rule)."
}

variable "require_pull_request" {
  type        = bool
  default     = true
  description = "Require changes to protected branches to go through a pull request. When false, all review-related settings below are ignored."
}

variable "required_approving_review_count" {
  type        = number
  default     = 1
  description = "Number of approving reviews required before merging. Scorecard awards Tier 2 for at least 1 and Tier 4 for at least 2."

  validation {
    condition     = var.required_approving_review_count >= 0 && var.required_approving_review_count <= 10 && floor(var.required_approving_review_count) == var.required_approving_review_count
    error_message = "required_approving_review_count must be a whole number between 0 and 10."
  }
}

variable "dismiss_stale_reviews_on_push" {
  type        = bool
  default     = true
  description = "Dismiss existing approvals when new reviewable commits are pushed."
}

variable "require_code_owner_review" {
  type        = bool
  default     = false
  description = "Require approval from code owners for files they own. Only meaningful (and only credited by Scorecard) when the repository contains a CODEOWNERS file."
}

variable "require_last_push_approval" {
  type        = bool
  default     = true
  description = "Require the most recent reviewable push to be approved by someone other than its author."
}

variable "require_review_thread_resolution" {
  type        = bool
  default     = true
  description = "Require all review conversations to be resolved before merging. Not evaluated by Scorecard."
}

variable "allowed_merge_methods" {
  type        = list(string)
  default     = null
  nullable    = true
  description = "Merge methods allowed for pull requests into protected branches (merge, squash, rebase). Null leaves GitHub's default (all methods allowed by the repository)."

  validation {
    condition     = var.allowed_merge_methods == null || (length(coalesce(var.allowed_merge_methods, [])) > 0 && alltrue([for method in coalesce(var.allowed_merge_methods, []) : contains(["merge", "squash", "rebase"], method)]))
    error_message = "allowed_merge_methods must be null or a non-empty list containing only: merge, squash, rebase."
  }
}

variable "required_status_checks" {
  type = list(object({
    context        = string
    integration_id = optional(number)
  }))
  default     = []
  description = "Status checks that must pass before merging. Use the exact check names your CI reports. Empty by default so the module never requires a check that does not exist."

  validation {
    condition     = alltrue([for check in var.required_status_checks : length(trimspace(check.context)) > 0])
    error_message = "Each required_status_checks entry must have a non-empty context."
  }

  validation {
    condition     = length(distinct([for check in var.required_status_checks : check.context])) == length(var.required_status_checks)
    error_message = "required_status_checks contexts must be unique."
  }
}

variable "require_branches_up_to_date" {
  type        = bool
  default     = true
  description = "Require branches to be tested against the latest base branch before merging (strict status checks). Only applies when required_status_checks is not empty."
}

variable "merge_queue" {
  type = object({
    merge_method                      = optional(string, "MERGE")
    grouping_strategy                 = optional(string, "ALLGREEN")
    check_response_timeout_minutes    = optional(number, 60)
    max_entries_to_build              = optional(number, 5)
    max_entries_to_merge              = optional(number, 5)
    min_entries_to_merge              = optional(number, 1)
    min_entries_to_merge_wait_minutes = optional(number, 5)
  })
  default     = null
  nullable    = true
  description = "Optional merge queue configuration. Scorecard treats a required merge queue as equivalent to requiring up-to-date branches. Null disables the merge queue rule."

  validation {
    condition     = var.merge_queue == null || contains(["MERGE", "SQUASH", "REBASE"], try(var.merge_queue.merge_method, ""))
    error_message = "merge_queue.merge_method must be one of: MERGE, SQUASH, REBASE."
  }

  validation {
    condition     = var.merge_queue == null || contains(["ALLGREEN", "HEADGREEN"], try(var.merge_queue.grouping_strategy, ""))
    error_message = "merge_queue.grouping_strategy must be one of: ALLGREEN, HEADGREEN."
  }
}

variable "require_signed_commits" {
  type        = bool
  default     = false
  description = "Require verified signatures on commits pushed to protected branches. Security hardening only: Scorecard has no signed-commit check (Signed-Releases is about release assets)."
}

variable "require_linear_history" {
  type        = bool
  default     = false
  description = "Prevent merge commits on protected branches. Security hardening only; not scored by Scorecard."
}

################################################################
# GitHub Actions (Token-Permissions related hardening)

variable "manage_workflow_permissions" {
  type        = bool
  default     = true
  description = "Whether to manage the repository's default GITHUB_TOKEN permissions and the Actions pull request approval setting."
}

variable "default_workflow_permissions" {
  type        = string
  default     = "read"
  description = "Default GITHUB_TOKEN permissions for workflows that do not declare a permissions block: read or write."

  validation {
    condition     = contains(["read", "write"], var.default_workflow_permissions)
    error_message = "default_workflow_permissions must be one of: read, write."
  }
}

variable "actions_can_approve_pull_request_reviews" {
  type        = bool
  default     = false
  description = "Allow GitHub Actions to create and approve pull requests (GitHub exposes both behaviours as one setting)."
}

variable "manage_actions_permissions" {
  type        = bool
  default     = true
  description = "Whether to manage which GitHub Actions may run in the repository."
}

variable "actions_enabled" {
  type        = bool
  default     = true
  description = "Whether GitHub Actions is enabled for the repository."
}

variable "actions_allowed_actions" {
  type        = string
  default     = "all"
  description = "Actions allowed to run: all, local_only or selected. Defaults to all to avoid breaking existing workflows; selected is recommended once workflows are inventoried."

  validation {
    condition     = contains(["all", "local_only", "selected"], var.actions_allowed_actions)
    error_message = "actions_allowed_actions must be one of: all, local_only, selected."
  }
}

variable "actions_allowed_actions_config" {
  type = object({
    github_owned_allowed = optional(bool, true)
    verified_allowed     = optional(bool, false)
    patterns_allowed     = optional(set(string), [])
  })
  default     = {}
  description = "Allow-list used when actions_allowed_actions is selected."
}

variable "actions_sha_pinning_required" {
  type        = bool
  default     = false
  description = "Require actions and reusable workflows to be referenced by full commit SHA. Enforces at run time what Scorecard's Pinned-Dependencies check inspects in workflow files; existing tag-pinned workflows will fail until updated."
}

################################################################
# Vulnerability management

variable "vulnerability_alerts" {
  type        = bool
  default     = true
  nullable    = true
  description = "Dependabot alerts state. true enables, false disables, null leaves the setting unmanaged."
}

variable "dependabot_security_updates" {
  type        = bool
  default     = true
  nullable    = true
  description = "Dependabot security updates state. Requires Dependabot alerts. true enables, false disables, null leaves the setting unmanaged."
}

################################################################
# Repository object settings (opt-in, requires import)

variable "manage_repository_settings" {
  type        = bool
  default     = false
  description = "Manage settings that only the github_repository resource can change (secret scanning, push protection, forking, branch auto-deletion). Requires importing the existing repository into module.<name>.github_repository.this[0]; see README."
}

variable "advanced_security" {
  type        = bool
  default     = null
  nullable    = true
  description = "GitHub Advanced Security state for private/internal repositories. Must be null for public repositories. Null leaves it unmanaged."
}

variable "secret_scanning" {
  type        = bool
  default     = true
  nullable    = true
  description = "Secret scanning state (only applied when manage_repository_settings is true). Null leaves it unmanaged."
}

variable "secret_scanning_push_protection" {
  type        = bool
  default     = true
  nullable    = true
  description = "Secret scanning push protection state (only applied when manage_repository_settings is true). Null leaves it unmanaged."
}

variable "security_features_licensed" {
  type        = bool
  default     = false
  description = "Set to true when the owner has licensing (e.g. GitHub Secret Protection / split licensing) that allows secret scanning on non-public repositories without setting advanced_security."
}

variable "delete_branch_on_merge" {
  type        = bool
  default     = true
  nullable    = true
  description = "Automatically delete head branches after pull requests are merged (only applied when manage_repository_settings is true). Null keeps the current value."
}

variable "allow_forking" {
  type        = bool
  default     = null
  nullable    = true
  description = "Allow forking of private/internal organization repositories (only applied when manage_repository_settings is true). Cannot be false for public repositories. Null keeps the current value."
}

variable "web_commit_signoff_required" {
  type        = bool
  default     = null
  nullable    = true
  description = "Require sign-off on web-based commits (only applied when manage_repository_settings is true). Null keeps the current value."
}

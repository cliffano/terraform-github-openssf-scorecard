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
  description = "Number of approving reviews required before merging. Scorecard awards Tier 2 for at least 1 and Tier 4 for at least 2. Defaults to 1 so repositories with a single maintainer can still merge; set 2 for the highest Branch-Protection score."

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
  default     = true
  description = "Require approval from code owners for files they own (Branch-Protection Tier 4). Has no effect on merging, and is not credited by Scorecard, until the repository contains a CODEOWNERS file."
}

variable "require_last_push_approval" {
  type        = bool
  default     = true
  description = "Require the most recent reviewable push to be approved by someone other than its author."
}

variable "required_status_checks" {
  type = list(object({
    context        = string
    integration_id = optional(number)
  }))
  default     = []
  description = "Status checks that must pass before merging (Branch-Protection Tier 3 needs at least one). Use the exact check names your CI reports. Empty by default so the module never requires a check that does not exist."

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

variable "required_code_scanning_tools" {
  type = list(object({
    tool                      = string
    alerts_threshold          = optional(string, "errors")
    security_alerts_threshold = optional(string, "high_or_higher")
  }))
  default     = []
  description = "Code scanning tools whose results are required before merging (ruleset required_code_scanning rule), e.g. [{ tool = \"CodeQL\" }]. The tool must already be configured on the repository. Empty by default."

  validation {
    condition     = alltrue([for t in var.required_code_scanning_tools : length(trimspace(t.tool)) > 0])
    error_message = "Each required_code_scanning_tools entry must have a non-empty tool name."
  }

  validation {
    condition     = alltrue([for t in var.required_code_scanning_tools : contains(["none", "errors", "errors_and_warnings", "all"], t.alerts_threshold)])
    error_message = "alerts_threshold must be one of: none, errors, errors_and_warnings, all."
  }

  validation {
    condition     = alltrue([for t in var.required_code_scanning_tools : contains(["none", "critical", "high_or_higher", "medium_or_higher", "all"], t.security_alerts_threshold)])
    error_message = "security_alerts_threshold must be one of: none, critical, high_or_higher, medium_or_higher, all."
  }

  validation {
    condition     = length(distinct([for t in var.required_code_scanning_tools : t.tool])) == length(var.required_code_scanning_tools)
    error_message = "required_code_scanning_tools tool names must be unique."
  }
}

################################################################
# Push ruleset (Binary-Artifacts prevention)

variable "restricted_file_extensions" {
  type        = list(string)
  default     = []
  description = "File extensions blocked from being pushed, in GitHub's *.ext form (e.g. [\"*.exe\", \"*.dll\", \"*.so\", \"*.jar\", \"*.class\", \"*.pyc\"]). Creates a push ruleset, which GitHub only offers for private and internal repositories. Empty by default."

  validation {
    condition     = alltrue([for ext in var.restricted_file_extensions : can(regex("^\\*\\.[A-Za-z0-9][A-Za-z0-9._-]*$", ext))])
    error_message = "Each restricted_file_extensions entry must look like *.exe or *.tar.gz."
  }

  validation {
    condition     = length(distinct(var.restricted_file_extensions)) == length(var.restricted_file_extensions)
    error_message = "restricted_file_extensions entries must be unique."
  }
}

variable "push_ruleset_name" {
  type        = string
  default     = "openssf-scorecard-push-restrictions"
  description = "Name of the push ruleset created when restricted_file_extensions is not empty. Must be unique within the repository."

  validation {
    condition     = length(trimspace(var.push_ruleset_name)) > 0
    error_message = "push_ruleset_name must not be empty."
  }
}

################################################################
# Webhooks

variable "webhooks" {
  type = map(object({
    url          = string
    events       = list(string)
    content_type = optional(string, "json")
    active       = optional(bool, true)
  }))
  default     = {}
  description = "Webhooks to manage, keyed by a stable name. Each needs a matching secret in webhook_secrets. Webhooks not listed here are left untouched."

  validation {
    condition     = alltrue([for hook in values(var.webhooks) : length(hook.events) > 0])
    error_message = "Each webhook must subscribe to at least one event."
  }

  validation {
    condition     = alltrue([for hook in values(var.webhooks) : contains(["json", "form"], hook.content_type)])
    error_message = "Webhook content_type must be json or form."
  }
}

variable "webhook_secrets" {
  type        = map(string)
  default     = {}
  sensitive   = true
  description = "Webhook secrets keyed by the same names as webhooks. Pass them from a secret store or TF_VAR_webhook_secrets; they are stored in Terraform state, so use an encrypted backend."
}

################################################################
# Vulnerability management

variable "vulnerability_alerts" {
  type        = bool
  default     = true
  nullable    = true
  description = "Dependabot alerts state, a prerequisite for Dependabot security updates. true enables, false disables, null leaves the setting unmanaged."
}

variable "dependabot_security_updates" {
  type        = bool
  default     = true
  nullable    = true
  description = "Dependabot security updates state (helps Vulnerabilities and Dependency-Update-Tool). Requires Dependabot alerts. true enables, false disables, null leaves the setting unmanaged."
}

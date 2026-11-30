output "repository_full_name" {
  value       = data.github_repository.this.full_name
  description = "Full name (owner/name) of the configured repository"
}

output "repository_visibility" {
  value       = data.github_repository.this.visibility
  description = "Visibility of the configured repository, used to evaluate plan prerequisites"
}

output "default_branch" {
  value       = data.github_repository.this.default_branch
  description = "Current default branch of the repository, which the ruleset targets via ~DEFAULT_BRANCH"
}

output "ruleset_id" {
  value       = try(github_repository_ruleset.this[0].ruleset_id, null)
  description = "GitHub ID of the managed repository ruleset, or null when manage_ruleset is false"
}

output "ruleset_node_id" {
  value       = try(github_repository_ruleset.this[0].node_id, null)
  description = "GraphQL node ID of the managed repository ruleset, or null when manage_ruleset is false"
}

output "push_ruleset_id" {
  value       = try(github_repository_ruleset.push[0].ruleset_id, null)
  description = "GitHub ID of the push ruleset that blocks restricted file extensions, or null when restricted_file_extensions is empty"
}

output "managed_webhooks" {
  value       = sort(keys(var.webhooks))
  description = "Names of the webhooks managed by this module"
}

output "managed_controls" {
  value = {
    ruleset                     = var.manage_ruleset
    required_code_scanning      = var.manage_ruleset && length(var.required_code_scanning_tools) > 0
    push_ruleset                = length(var.restricted_file_extensions) > 0
    webhooks                    = length(var.webhooks) > 0
    vulnerability_alerts        = var.vulnerability_alerts != null
    dependabot_security_updates = var.dependabot_security_updates != null
  }
  description = "Which groups of settings this module instance manages"
}

output "module_version" {
  value       = var.module_version
  description = "Module version"
}

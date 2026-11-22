output "repository_full_name" {
  value       = data.github_repository.this.full_name
  description = "Full name (owner/name) of the configured repository"
}

output "repository_visibility" {
  value       = data.github_repository.this.visibility
  description = "Visibility of the configured repository, used to evaluate plan and licensing prerequisites"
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

output "managed_controls" {
  value = {
    ruleset                     = var.manage_ruleset
    workflow_permissions        = var.manage_workflow_permissions
    actions_permissions         = var.manage_actions_permissions
    vulnerability_alerts        = var.vulnerability_alerts != null
    dependabot_security_updates = var.dependabot_security_updates != null
    repository_settings         = var.manage_repository_settings
  }
  description = "Which groups of settings this module instance manages"
}

output "module_version" {
  value       = var.module_version
  description = "Module version"
}

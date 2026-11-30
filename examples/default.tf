# Minimal configuration: module defaults only.
# Protects the default branch with an active ruleset (no force push, no
# deletion, one approving review, stale review dismissal, last-push approval,
# code owner review once a CODEOWNERS file exists) and enables Dependabot
# alerts and security updates.
module "minimal" {
  source = "../"

  repository = "example-minimal"
}

output "minimal_ruleset_id" {
  value = module.minimal.ruleset_id
}

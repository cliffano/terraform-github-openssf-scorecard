# Minimal configuration: module defaults only.
# Protects the default branch with an active ruleset (no force push, no
# deletion, one approving review), sets a read-only default GITHUB_TOKEN,
# and enables Dependabot alerts and security updates.
module "minimal" {
  source = "../"

  repository = "example-minimal"
}

output "minimal_ruleset_id" {
  value = module.minimal.ruleset_id
}

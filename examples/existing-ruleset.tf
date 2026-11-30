# Repository that already has a ruleset named like the module's ruleset_name
# (for example created in the GitHub UI). Ruleset names are unique per
# repository, so import it instead of creating a second one. Find the ID with
# `gh api repos/OWNER/REPO/rulesets`. Import blocks must be in the root module.
import {
  to = module.existing_ruleset.github_repository_ruleset.this[0]
  id = "example-existing:12345"
}

module "existing_ruleset" {
  source = "../"

  repository   = "example-existing"
  ruleset_name = "main-branch-protection"
}

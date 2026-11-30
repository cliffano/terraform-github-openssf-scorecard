# Additional security hardening beyond OpenSSF Scorecard

This module only manages settings that contribute to an
[OpenSSF Scorecard](https://github.com/ossf/scorecard) check. The settings
below are deliberately left out because Scorecard does not score them, but
they still meaningfully improve a GitHub repository's security posture.

Apply them alongside the module, in your own Terraform configuration or
manually. Resource and argument names were checked against the
`integrations/github` provider v6.13.0.

## Branch and tag protection

These rules go into a `github_repository_ruleset`. To avoid two owners of the
module's ruleset, put them in a separate ruleset; GitHub enforces the union
of all active rulesets.

| Setting | Why it helps | How to configure | Notes |
|---|---|---|---|
| Require signed commits | Proves who authored each commit on protected branches and blocks spoofed authorship | `github_repository_ruleset` → `rules.required_signatures = true` | Every contributor and bot must sign. Not related to Scorecard's Signed-Releases, which checks release assets |
| Require linear history | Keeps history easy to audit and prevents hidden changes in merge commits | `rules.required_linear_history = true` | Disallows merge commits, which also stops Scorecard detecting Dependabot through merge commits (see Dependency-Update-Tool in the README) |
| Require conversation resolution | Stops merging while review concerns are still open | `rules.pull_request.required_review_thread_resolution = true` | Set inside the module's ruleset only if you stop managing it with the module; otherwise use a second ruleset |
| Restrict merge methods | Enforces one predictable merge strategy on protected branches | `rules.pull_request.allowed_merge_methods = ["squash"]` (any of `merge`, `squash`, `rebase`) | Keep `merge` if you rely on Dependabot merge commits for Dependency-Update-Tool |
| Protect release tags | Stops release tags from being moved or deleted after publication, so a tag always points at the code that was released | Ruleset with `target = "tag"`, `conditions.ref_name.include = ["refs/tags/v*"]`, and `rules.deletion`, `rules.non_fast_forward`, `rules.update` set to `true` | Give your release automation a bypass on this tag ruleset only; bypass actors on tag rulesets do not affect Branch-Protection |

## GitHub Actions

| Setting | Why it helps | How to configure | Notes |
|---|---|---|---|
| Read-only default `GITHUB_TOKEN` | Workflows that do not declare `permissions:` get a read-only token, limiting the damage a compromised workflow can do | `github_workflow_repository_permissions` → `default_workflow_permissions = "read"` | Scorecard's Token-Permissions only reads workflow YAML and cannot see this setting. Explicit `permissions:` in a workflow override it |
| Disallow Actions creating and approving pull requests | Stops automation from approving its own changes and satisfying required reviews | `github_workflow_repository_permissions` → `can_approve_pull_request_reviews = false` | GitHub exposes create and approve as one setting |
| Allow-list actions | Only vetted actions can run, reducing supply-chain risk from third-party actions | `github_actions_repository_permissions` → `allowed_actions = "selected"` and `allowed_actions_config { github_owned_allowed, verified_allowed, patterns_allowed }` | Inventory existing workflows first; anything not on the list stops running. Organization policy can be stricter |
| Require actions pinned to a full commit SHA | Enforces at run time what Scorecard's Pinned-Dependencies checks in files | `github_actions_repository_permissions` → `sha_pinning_required = true` | Tag-pinned workflows fail until updated |

Destroying these resources does not leave settings untouched: in provider
v6.13.0, deleting `github_workflow_repository_permissions` resets the token
to `read` with PR approval disallowed, and deleting
`github_actions_repository_permissions` resets Actions to enabled with all
actions allowed.

## Secret protection

| Setting | Why it helps | How to configure | Notes |
|---|---|---|---|
| Secret scanning | Detects credentials committed to the repository | `github_repository` → `security_and_analysis.secret_scanning.status = "enabled"` | Free for public repositories. Private and internal repositories need GitHub Advanced Security or Secret Protection |
| Secret scanning push protection | Blocks pushes that contain credentials before they reach GitHub | `github_repository` → `security_and_analysis.secret_scanning_push_protection.status = "enabled"` | Same licensing as secret scanning |
| GitHub Advanced Security (private/internal) | Licensing switch needed for secret scanning (and code scanning) on non-public repositories | `github_repository` → `security_and_analysis.advanced_security.status = "enabled"` | Must not be set for public repositories; the API rejects it |

In provider v6.13.0 the `github_repository` schema also lists
`code_security`, `secret_scanning_ai_detection` and
`secret_scanning_non_provider_patterns`, but the provider does not send them
to the API, so set those in the GitHub UI or with `gh api`.

## Repository settings

| Setting | Why it helps | How to configure | Notes |
|---|---|---|---|
| Restrict forking | Keeps private or internal organization code from being copied into personal forks | `github_repository` → `allow_forking = false` | Only applies to private/internal organization repositories |
| Automatically delete head branches | Removes merged branches, which are not covered by protection rules | `github_repository` → `delete_branch_on_merge = true` | |
| Require sign-off on web commits | Records contributor agreement (e.g. DCO) for commits made in the web UI | `github_repository` → `web_commit_signoff_required = true` | |
| Private vulnerability reporting | Lets researchers report vulnerabilities privately through GitHub | Not supported by provider v6.13.0: `gh api -X PUT repos/OWNER/REPO/private-vulnerability-reporting` | Complements, but does not replace, the `SECURITY.md` that Scorecard's Security-Policy looks for |
| Dependency graph | Required for dependency insights and Dependabot | Not supported by provider v6.13.0. Always on for public repositories; enabled with Dependabot alerts (which the module manages) for private ones | |
| Repository visibility review | Prevents accidental exposure of private code | Review periodically, e.g. `gh repo list OWNER --visibility public` | Visibility is a product decision, so it is not automated here |

## Webhooks

| Setting | Why it helps | How to configure | Notes |
|---|---|---|---|
| HTTPS-only webhook URLs | Protects payloads and the signature in transit | Use `https://` URLs in the module's `webhooks` input | Scorecard's Webhooks check only verifies that a secret is set |
| Keep TLS verification on | Prevents payloads being delivered to an impersonated endpoint | `github_repository_webhook` → `configuration.insecure_ssl = false` (the provider default) | Never set `insecure_ssl = true` in production |

## Managing `github_repository` safely

Secret protection and the repository settings above can only be changed
through `github_repository`, which manages the *whole* repository object.
For an existing repository:

```hcl
import {
  to = github_repository.this
  id = "my-repo"
}

resource "github_repository" "this" {
  name = "my-repo"

  # Never delete the repository if this resource is destroyed.
  archive_on_destroy = true

  delete_branch_on_merge = true

  security_and_analysis {
    secret_scanning {
      status = "enabled"
    }
    secret_scanning_push_protection {
      status = "enabled"
    }
  }

  lifecycle {
    prevent_destroy = true

    # Leave everything you do not intend to manage untouched after import.
    ignore_changes = [
      description, homepage_url, topics, visibility, has_issues, has_wiki,
      has_projects, has_discussions, allow_merge_commit, allow_squash_merge,
      allow_rebase_merge, allow_auto_merge, pages, template,
    ]
  }
}
```

* Import first; without the import, Terraform tries to create the repository
  and GitHub rejects the duplicate name.
* List every attribute you do not want Terraform to own in `ignore_changes`,
  otherwise an apply can reset them to provider defaults.
* To stop managing the repository without touching GitHub, use a `removed`
  block with `lifecycle { destroy = false }`.

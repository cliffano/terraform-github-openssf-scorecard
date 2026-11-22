<!-- BEGIN:AVATAR -->
![Avatar](avatar.jpg)
<!-- END:AVATAR -->

<!-- BEGIN:BADGES -->
[![Build Status](https://github.com/cliffano/terraform-github-openssf-scorecard/workflows/CI/badge.svg)](https://github.com/cliffano/terraform-github-openssf-scorecard/actions?query=workflow%3ACI)
<!-- END:BADGES -->

# Terraform GitHub OpenSSF Score Card

Terraform GitHub OpenSSF Score Card is a Terraform module for provisioning Github repository settings based on OpenSSF Scorecard.

It configures the security settings of an **existing** GitHub repository: a
branch ruleset, pull request review requirements, required status checks,
GitHub Actions token and action policies, Dependabot, and (opt-in) secret
scanning and push protection. Every control is traceable to an
[OpenSSF Scorecard](https://github.com/ossf/scorecard) check, or is explicitly
labelled as additional hardening that Scorecard does not score.

The scope is GitHub repository *settings*. Many Scorecard checks evaluate
repository content (workflow files, `SECURITY.md`, dependencies), history
(reviews, commits) or releases; no Terraform configuration can satisfy those,
and this module does not try to. The goal is verifiable configuration, not a
particular Scorecard score.

Settings were verified against OpenSSF Scorecard `main` (commit `b62c617`,
2026-11-19) and the `integrations/github` provider v6.13.0.

## Installation

```hcl
module "scorecard" {
  source  = "cliffano/terraform-github-openssf-scorecard"
  version = "0.1.0"

  repository = "my-repo"
}
```

## Usage

The module reads the GitHub owner from the provider configuration and
credentials from the environment:

```hcl
terraform {
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
}

provider "github" {
  owner = "my-org"
}

module "scorecard" {
  source = "cliffano/terraform-github-openssf-scorecard"

  repository = "my-repo"

  required_approving_review_count = 2
  require_code_owner_review       = true
  required_status_checks = [
    { context = "test" },
  ]
}
```

```sh
export GITHUB_TOKEN="$(gh auth token)"   # or a fine-grained token, see below
terraform init
terraform plan
```

More scenarios are in [`examples/`](examples/):

| Example | Scenario |
|---|---|
| [`default.tf`](examples/default.tf) | Minimal configuration using module defaults |
| [`recommended.tf`](examples/recommended.tf) | Recommended security baseline (2 reviewers, CODEOWNERS, required CI, Actions allow-list, SHA pinning) |
| [`custom-ci-checks.tf`](examples/custom-ci-checks.tf) | Custom required CI checks, pinned to a GitHub App |
| [`custom-reviews.tf`](examples/custom-reviews.tf) | Custom review requirements, release branches and a bypass actor |
| [`optional-security.tf`](examples/optional-security.tf) | Optional hardening, and leaving settings unmanaged with `null` / `manage_* = false` |
| [`existing-repository.tf`](examples/existing-repository.tf) | Importing an existing repository to manage secret scanning and push protection |

## Requirements

### Terraform and provider

* Terraform `>= 1.14.0`.
* Provider `integrations/github` `~> 6.13`. All resources and arguments were
  checked against the v6.13.0 schema (`terraform providers schema -json`).
  `github_repository_vulnerability_alerts` and `sha_pinning_required` are
  recent additions to the provider, so older 6.x releases are not supported.

### Authentication and permissions

The module never takes or outputs credentials. Use the provider's supported
mechanisms: the `GITHUB_TOKEN` environment variable, `gh auth token`, or the
provider's `app_auth` block for a GitHub App.

Least privilege for Terraform's own identity:

| Managed setting | API | Fine-grained token / GitHub App permission |
|---|---|---|
| Repository lookup (`data.github_repository`) | `GET /repos/{owner}/{repo}` | Metadata: read |
| Ruleset | `/repos/{owner}/{repo}/rulesets` | Administration: read and write |
| Workflow token defaults | `/repos/{owner}/{repo}/actions/permissions/workflow` | Administration: read and write |
| Actions policy | `/repos/{owner}/{repo}/actions/permissions`, `.../selected-actions` | Administration: read and write |
| Dependabot alerts | `/repos/{owner}/{repo}/vulnerability-alerts` | Administration: read and write |
| Dependabot security updates | `/repos/{owner}/{repo}/automated-security-fixes` | Administration: read and write |
| Repository settings (opt-in) | `PATCH /repos/{owner}/{repo}` | Administration: read and write |

Scope fine-grained tokens and App installations to only the repositories
being managed. With a classic token, `repo` scope plus admin rights on the
repository are required. Permission names are from GitHub's
[fine-grained token permission reference](https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens).

### GitHub plan prerequisites

* **Rulesets** are available for public repositories on all plans; private
  repositories need GitHub Pro, Team or Enterprise.
* **`ruleset_enforcement = "evaluate"`** is only available to
  organization-owned repositories, and Scorecard ignores rulesets that are not
  `active`.
* **Merge queue** is only available for organization-owned repositories.
* **Secret scanning and push protection** are free for public repositories.
  Private and internal repositories need GitHub Advanced Security or Secret
  Protection. The module fails the plan instead of silently skipping them
  (see `advanced_security` and `security_features_licensed`).
* **Forking restrictions** (`allow_forking = false`) only apply to private
  or internal organization repositories.

## Repository ownership

The module configures a repository that already exists. It looks the
repository up with a data source, so a typo or missing repository fails at
plan time instead of creating anything, and an archived repository is
rejected.

Everything except the opt-in repository settings is managed through
setting-level resources (`github_repository_ruleset`,
`github_workflow_repository_permissions`,
`github_actions_repository_permissions`,
`github_repository_vulnerability_alerts`,
`github_repository_dependabot_security_updates`). These do not own the
repository object and need no import; on first apply they overwrite the
current value of that setting.

`github_repository` manages the *whole* repository object, and it is the only
resource that can change secret scanning, push protection, forking and
branch auto-deletion. It is therefore off by default
(`manage_repository_settings = false`). When enabled:

1. **Import it first.** Import blocks must live in the root module:

   ```hcl
   import {
     to = module.scorecard.github_repository.this[0]
     id = "my-repo"
   }
   ```

   If you skip the import, Terraform tries to create the repository and
   GitHub rejects it because the name already exists; nothing is changed.
2. **Only the module's own attributes are managed.** Every other attribute
   (description, topics, features, merge options, visibility, pages, template,
   default branch) is listed in `ignore_changes`, so importing never rewrites
   them.
3. **It cannot be destroyed by accident.** The resource has
   `prevent_destroy = true` and `archive_on_destroy = true`. Setting
   `manage_repository_settings = false` afterwards therefore fails the plan.
   To stop managing it, remove it from state without touching GitHub:

   ```hcl
   removed {
     from = module.scorecard.github_repository.this
     lifecycle {
       destroy = false
     }
   }
   ```

4. **Avoid two owners.** Do not also manage the same repository with another
   `github_repository` resource, and do not combine `vulnerability_alerts` on
   your own `github_repository` with this module's Dependabot settings.

### What removing a setting does

Turning a control off (`manage_* = false`, or `null`) *destroys* its
resource, and each provider resource has its own delete behaviour:

| Resource | Effect of destroy (provider v6.13.0) |
|---|---|
| `github_repository_ruleset` | Deletes the ruleset, removing branch protection |
| `github_workflow_repository_permissions` | Resets to `read` and disallows Actions approving PRs |
| `github_actions_repository_permissions` | Resets to Actions enabled with all actions allowed |
| `github_repository_vulnerability_alerts` | **Disables** Dependabot alerts |
| `github_repository_dependabot_security_updates` | **Disables** Dependabot security updates |
| `github_repository` | Blocked by `prevent_destroy`; would archive, not delete |

To hand a setting over to another owner without changing it on GitHub, add a
`removed` block with `destroy = false` for that resource before disabling it.

### Existing rulesets and legacy branch protection

* Ruleset names are unique per repository. If a ruleset named `ruleset_name`
  already exists, import it instead of creating a second one:
  `terraform import 'module.scorecard.github_repository_ruleset.this[0]' my-repo:<ruleset_id>`
  (find the ID with `gh api repos/OWNER/REPO/rulesets`).
* Rulesets and legacy branch protection rules both apply; GitHub enforces the
  union. Scorecard also merges them, keeping the most restrictive value for
  most settings, but if any rule allows administrators to bypass (legacy
  "Do not allow bypassing" unticked, or any ruleset bypass actor), Scorecard
  reports that protection does not apply to administrators.

## Implemented settings reference

Scorecard check names are the official identifiers; Scorecard has no numeric
check codes. Where a check is scored through
[probes](https://github.com/ossf/scorecard/tree/main/probes), the probe name is
given for traceability. Relationship values:

* **Direct**: Scorecard reads this setting when scoring the check.
* **Partial**: the setting contributes, but the check also needs content or
  history that configuration cannot create.
* **Indirect**: related to the check's goal, but Scorecard does not read it.
* **Not directly scored**: additional hardening only.

Ruleset settings belong to `github_repository_ruleset.this` and only exist
while `manage_ruleset = true`.

| GitHub setting | Terraform resource | Terraform argument | Module input | OpenSSF check | Relationship | Default | Limitations / prerequisites |
|---|---|---|---|---|---|---|---|
| Ruleset enforcement | `github_repository_ruleset` | `enforcement` | `ruleset_enforcement` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | Direct: only `active` rulesets are evaluated | `active` | `evaluate` is organization-only |
| Protected branches | `github_repository_ruleset` | `conditions.ref_name.include` / `exclude` | `ruleset_include_refs`, `ruleset_exclude_refs` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | Direct: Scorecard evaluates the default branch and branches targeted by releases | `["~DEFAULT_BRANCH"]` | Add release branches (e.g. `refs/heads/release/*`) if releases target them |
| Restrict deletions | `github_repository_ruleset` | `rules.deletion` | `prevent_branch_deletion` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 1, `blocksDeleteOnBranches`) | Direct | `true` | |
| Block force pushes | `github_repository_ruleset` | `rules.non_fast_forward` | `prevent_force_push` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 1, `blocksForcePushOnBranches`) | Direct | `true` | |
| Require a pull request before merging | `github_repository_ruleset` | `rules.pull_request` | `require_pull_request` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresPRsToChangeCode`); [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | Direct (Branch-Protection); Partial (Code-Review) | `true` | Code-Review scores whether the last ~30 changes were actually reviewed |
| Required approvals | `github_repository_ruleset` | `rules.pull_request.required_approving_review_count` | `required_approving_review_count` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2 ≥ 1, Tier 4 ≥ 2, `requiresApproversForPullRequests`); [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | Direct; Partial (Code-Review) | `1` | Teams with one maintainer cannot merge with a value above 0 |
| Dismiss stale approvals | `github_repository_ruleset` | `rules.pull_request.dismiss_stale_reviews_on_push` | `dismiss_stale_reviews_on_push` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 5, `dismissesStaleReviews`) | Direct | `true` | |
| Require approval of the most recent push | `github_repository_ruleset` | `rules.pull_request.require_last_push_approval` | `require_last_push_approval` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresLastPushApproval`) | Direct | `true` | |
| Require review from code owners | `github_repository_ruleset` | `rules.pull_request.require_code_owner_review` | `require_code_owner_review` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 4, `requiresCodeOwnersReview`) | Partial: credited only when a `CODEOWNERS` file exists | `false` | Add a `CODEOWNERS` file first |
| Require conversation resolution | `github_repository_ruleset` | `rules.pull_request.required_review_thread_resolution` | `require_review_thread_resolution` | None | Not directly scored | `true` | |
| Allowed merge methods | `github_repository_ruleset` | `rules.pull_request.allowed_merge_methods` | `allowed_merge_methods` | None | Not directly scored | `null` (GitHub default) | Must be allowed at repository level too |
| Required status checks | `github_repository_ruleset` | `rules.required_status_checks.required_check` | `required_status_checks` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 3, `runsStatusChecksBeforeMerging`); [CI-Tests](https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests) | Direct (Branch-Protection); Indirect (CI-Tests) | `[]` (rule omitted) | Names must match checks your CI reports, or merging is blocked. CI-Tests scores successful CI runs on recent merged PRs |
| Require branches to be up to date | `github_repository_ruleset` | `rules.required_status_checks.strict_required_status_checks_policy` | `require_branches_up_to_date` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresUpToDateBranches`) | Direct | `true` | Only takes effect with at least one required check |
| Require merge queue | `github_repository_ruleset` | `rules.merge_queue` | `merge_queue` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresUpToDateBranches`) | Direct: treated as requiring up-to-date branches | `null` (off) | Organization repositories only |
| Bypass list (protection applies to administrators) | `github_repository_ruleset` | `bypass_actors` | `ruleset_bypass_actors` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tiers 2 and 5, `branchProtectionAppliesToAdmins`) | Direct: any bypass actor marks protection as not applying to administrators | `[]` | Rulesets have no separate "include administrators" switch; an empty bypass list is the equivalent |
| Require signed commits | `github_repository_ruleset` | `rules.required_signatures` | `require_signed_commits` | None (not [Signed-Releases](https://github.com/ossf/scorecard/blob/main/docs/checks.md#signed-releases), which checks release assets) | Not directly scored | `false` | Every contributor and bot must sign commits |
| Require linear history | `github_repository_ruleset` | `rules.required_linear_history` | `require_linear_history` | None | Not directly scored (Scorecard reads it but no probe scores it) | `false` | Disallows merge commits |
| Default `GITHUB_TOKEN` permissions | `github_workflow_repository_permissions` | `default_workflow_permissions` | `default_workflow_permissions` | [Token-Permissions](https://github.com/ossf/scorecard/blob/main/docs/checks.md#token-permissions) | Indirect: Scorecard scores `permissions:` in workflow YAML and cannot read this setting | `read` | Applies only to workflows that do not declare `permissions:`; declared permissions take precedence |
| Allow Actions to create and approve pull requests | `github_workflow_repository_permissions` | `can_approve_pull_request_reviews` | `actions_can_approve_pull_request_reviews` | None | Not directly scored | `false` | GitHub exposes create and approve as one setting |
| GitHub Actions enabled | `github_actions_repository_permissions` | `enabled` | `actions_enabled` | None | Not directly scored | `true` | |
| Allowed actions policy | `github_actions_repository_permissions` | `allowed_actions`, `allowed_actions_config` | `actions_allowed_actions`, `actions_allowed_actions_config` | None (related to [Dangerous-Workflow](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dangerous-workflow) goals) | Not directly scored | `all` | `selected` blocks any action not on the allow-list; inventory workflows first. Organization policy can be stricter |
| Require actions to be pinned to a full SHA | `github_actions_repository_permissions` | `sha_pinning_required` | `actions_sha_pinning_required` | [Pinned-Dependencies](https://github.com/ossf/scorecard/blob/main/docs/checks.md#pinned-dependencies) | Indirect: enforces at run time what Scorecard inspects in files | `false` | Tag-pinned workflows fail until updated |
| Dependabot alerts | `github_repository_vulnerability_alerts` | `enabled` | `vulnerability_alerts` | [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | Not directly scored: Vulnerabilities queries OSV for open vulnerabilities, whether or not alerts are on | `true` | Organization policy may override |
| Dependabot security updates | `github_repository_dependabot_security_updates` | `enabled` | `dependabot_security_updates` | [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool), [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | Not directly scored: Dependency-Update-Tool looks for a Dependabot or Renovate configuration file | `true` | Requires Dependabot alerts |
| Secret scanning | `github_repository` | `security_and_analysis.secret_scanning.status` | `secret_scanning` | None | Not directly scored | `true` (only with `manage_repository_settings`) | Non-public repositories need GHAS or Secret Protection |
| Secret scanning push protection | `github_repository` | `security_and_analysis.secret_scanning_push_protection.status` | `secret_scanning_push_protection` | None | Not directly scored | `true` (only with `manage_repository_settings`) | As above |
| GitHub Advanced Security | `github_repository` | `security_and_analysis.advanced_security.status` | `advanced_security` | None | Not directly scored | `null` (unmanaged) | Must be `null` for public repositories |
| Automatically delete head branches | `github_repository` | `delete_branch_on_merge` | `delete_branch_on_merge` | None | Not directly scored | `true` (only with `manage_repository_settings`) | |
| Allow forking | `github_repository` | `allow_forking` | `allow_forking` | None | Not directly scored | `null` (unchanged) | Private/internal organization repositories only |
| Require sign-off on web commits | `github_repository` | `web_commit_signoff_required` | `web_commit_signoff_required` | None | Not directly scored | `null` (unchanged) | |

### Investigated but not implemented

| GitHub setting | Reason |
|---|---|
| Legacy branch protection (`github_branch_protection`) | Rulesets cover every Scorecard-evaluated control, and Scorecard can read all ruleset settings without an admin token, whereas several legacy settings are admin-only. Use one mechanism per branch |
| Private vulnerability reporting | No resource or argument in provider v6.13.0 (category D). Enable with `gh api -X PUT repos/OWNER/REPO/private-vulnerability-reporting`. It supports, but does not replace, the `SECURITY.md` that Security-Policy looks for |
| Dependency graph | No provider resource (category D). Always on for public repositories; enabled automatically with Dependabot alerts for private ones |
| `code_security`, `secret_scanning_ai_detection`, `secret_scanning_non_provider_patterns` | Present in the v6.13.0 `github_repository` schema, but the provider does not send them to the API, so they cannot be managed reliably (category D) |
| Default branch (`github_branch_default`) | Renaming the default branch is not a security control; the ruleset follows the current default branch through `~DEFAULT_BRANCH` |
| Repository visibility | Changing visibility exposes or hides code; it is a product decision, not hardening. The module reads it only for prerequisite checks |
| Repository merge options (`allow_merge_commit` etc.) | Already enforceable per protected branch with `allowed_merge_methods`, without taking ownership of the repository object |
| Webhook secrets | Directly scored by the experimental Webhooks check and manageable with `github_repository_webhook` (`configuration.secret`), but webhooks are integration-specific and carry secrets, so this module does not own them |
| Required code scanning (`rules.required_code_scanning`) | Requires an existing code scanning setup; SAST scores workflow content and PR check runs, not this rule |

## OpenSSF Scorecard coverage matrix

All 20 checks defined in the current
[checks documentation](https://github.com/ossf/scorecard/blob/main/docs/checks.md)
(SBOM and Webhooks only run with `SCORECARD_EXPERIMENTAL` set). Each check
name links to its documentation. Classification:

* **A**: directly configurable via Terraform.
* **B**: partially configurable; content or practice is also needed.
* **C**: not configurable through GitHub settings.
* **D**: relevant GitHub setting exists but the provider cannot manage it.

| OpenSSF check | Classification | Terraform coverage | Notes |
|---|---|---|---|
| [Binary-Artifacts](https://github.com/ossf/scorecard/blob/main/docs/checks.md#binary-artifacts) | C | Not implemented | Scans repository content for checked-in executables |
| [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | A | Supported | Every tiered control (deletion, force push, PRs, approvals, last-push approval, up-to-date / merge queue, status checks, code owners, stale review dismissal, admin enforcement) is a ruleset input. Tier 3 needs at least one required status check and Tier 4 needs 2 approvals plus a `CODEOWNERS` file, which are not defaults |
| [CI-Tests](https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests) | B | Partial | Required status checks make CI mandatory, but the check scores successful CI check runs and statuses on recent merged pull requests |
| [CII-Best-Practices](https://github.com/ossf/scorecard/blob/main/docs/checks.md#cii-best-practices) | C | Not implemented | Requires an OpenSSF Best Practices badge |
| [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | B | Partial | Required reviews enforce review going forward; the check scores whether the last ~30 changes were actually approved. Bot reviews do not count |
| [Contributors](https://github.com/ossf/scorecard/blob/main/docs/checks.md#contributors) | C | Not implemented | Based on contributors' organizations in recent commits |
| [Dangerous-Workflow](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dangerous-workflow) | C | Not implemented | Scans workflow YAML for untrusted checkouts and script injection. Actions policies reduce related risk but do not change the result |
| [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool) | C | Not implemented | Looks for a Dependabot or Renovate configuration file. Dependabot security updates (managed here) are not detected as such |
| [Fuzzing](https://github.com/ossf/scorecard/blob/main/docs/checks.md#fuzzing) | C | Not implemented | OSS-Fuzz, ClusterFuzzLite or fuzz functions in code |
| [License](https://github.com/ossf/scorecard/blob/main/docs/checks.md#license) | C | Not implemented | Requires a license file in the repository |
| [Maintained](https://github.com/ossf/scorecard/blob/main/docs/checks.md#maintained) | C | Not implemented | Commit and issue activity; archived repositories score lowest (the module refuses archived repositories) |
| [Packaging](https://github.com/ossf/scorecard/blob/main/docs/checks.md#packaging) | C | Not implemented | Looks for publishing workflows |
| [Pinned-Dependencies](https://github.com/ossf/scorecard/blob/main/docs/checks.md#pinned-dependencies) | C | Not implemented (related hardening: `actions_sha_pinning_required`) | Scans workflows, Dockerfiles and scripts. GitHub's SHA-pinning requirement enforces the same property for actions at run time but Scorecard does not read it |
| [SAST](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sast) | C | Not implemented | Looks for CodeQL/SonarCloud usage in workflows and PR checks |
| [SBOM](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sbom) (experimental) | C | Not implemented | Looks for SBOM files in source or release assets |
| [Security-Policy](https://github.com/ossf/scorecard/blob/main/docs/checks.md#security-policy) | C | Not implemented | Requires a `SECURITY.md` file. Private vulnerability reporting is a complementary setting (category D) |
| [Signed-Releases](https://github.com/ossf/scorecard/blob/main/docs/checks.md#signed-releases) | C | Not implemented | Looks for signature/provenance files in release assets. Unrelated to `require_signed_commits` |
| [Token-Permissions](https://github.com/ossf/scorecard/blob/main/docs/checks.md#token-permissions) | C | Not implemented (related hardening: `default_workflow_permissions`) | Scores `permissions:` declared in workflow YAML; the check documents that it cannot detect the repository's read-only default |
| [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | C | Not implemented (related hardening: Dependabot alerts and security updates) | Queries OSV for open vulnerabilities in code and dependencies; detection settings do not change that result |
| [Webhooks](https://github.com/ossf/scorecard/blob/main/docs/checks.md#webhooks) (experimental) | A | Not implemented | Scores whether webhooks have a secret. Configurable with `github_repository_webhook`, but out of this module's scope (see above) |

### How Scorecard evaluates rulesets

Verified against Scorecard's GitHub client (`clients/githubrepo/branches.go`):

* Only rulesets with enforcement `ACTIVE` and target `BRANCH` are considered.
* `~DEFAULT_BRANCH`, `~ALL` and `fnmatch` patterns against `refs/heads/<name>`
  are matched, with exclusions applied first.
* Rules read: `DELETION`, `NON_FAST_FORWARD`, `PULL_REQUEST` (approvals, stale
  review dismissal, code owner review, last-push approval),
  `REQUIRED_STATUS_CHECKS` (at least one check, strict policy),
  `MERGE_QUEUE` and `REQUIRED_LINEAR_HISTORY`. Signature, thread-resolution
  and merge-method rules are not read.
* Any bypass actor sets "applies to administrators" to false, and the most
  permissive value wins across all matching rules and rulesets.
* Unlike several legacy branch protection settings, ruleset settings are
  visible to non-admin tokens, so results do not depend on the token
  Scorecard runs with.

## Verification and drift detection

Three different things can be verified, and they answer different questions:

* **Terraform** verifies the desired configuration and whether GitHub still
  matches it.
* **GitHub's API** shows the effective settings, including anything set
  outside Terraform or by organization policy.
* **OpenSSF Scorecard** evaluates its own checks using settings *and*
  repository content and history. A clean Terraform plan does not imply any
  particular score.

### 1-4. Format, validate, plan, apply

```sh
terraform fmt -check -recursive
terraform init
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

Review the plan before applying: the first apply overwrites the current
value of every managed setting. Module development itself uses
`make ci` (format, validate, TFLint, Trivy, docs) and the mocked tests in
`tests/`, which need no credentials (`terraform test`).

### 5. Check effective settings with the GitHub CLI

```sh
REPO=OWNER/REPO
gh api "repos/$REPO/rulesets"                                   # rulesets on the repository
gh api "repos/$REPO/rules/branches/$(gh api "repos/$REPO" --jq .default_branch)"  # rules effective on the default branch
gh api "repos/$REPO/actions/permissions/workflow"               # default_workflow_permissions, can_approve_pull_request_reviews
gh api "repos/$REPO/actions/permissions"                        # enabled, allowed_actions, sha_pinning_required
gh api "repos/$REPO/actions/permissions/selected-actions"       # allow-list (when allowed_actions = selected)
gh api -i "repos/$REPO/vulnerability-alerts"                    # 204 = enabled, 404 = disabled
gh api "repos/$REPO/automated-security-fixes"                   # {"enabled": ..., "paused": ...}
gh api "repos/$REPO" --jq '.security_and_analysis, .delete_branch_on_merge, .allow_forking, .web_commit_signoff_required'
gh api "repos/$REPO/private-vulnerability-reporting"            # not managed by this module
```

### 6. Run OpenSSF Scorecard

```sh
export GITHUB_AUTH_TOKEN="$(gh auth token)"
scorecard --repo=github.com/OWNER/REPO --show-details
# Only the checks this module influences:
scorecard --repo=github.com/OWNER/REPO --checks=Branch-Protection,Code-Review,CI-Tests --show-details
# Or with the container image:
docker run --rm -e GITHUB_AUTH_TOKEN gcr.io/openssf/scorecard:stable --repo=github.com/OWNER/REPO --show-details
```

Run it with a token that cannot administer the repository to see what public
consumers (for example the Scorecard API and badge) see.

### 7. Compare Scorecard findings with managed controls

Use `--format=json` and inspect the Branch-Protection details: each finding
corresponds to a probe listed in the [settings reference](#implemented-settings-reference).

```sh
scorecard --repo=github.com/OWNER/REPO --checks=Branch-Protection --format=json --show-details \
  | jq '.checks[] | {name, score, details}'
```

Typical causes of a lower score than the configuration suggests:

* A bypass actor on any ruleset, or a legacy branch protection rule that lets
  administrators bypass.
* No required status checks (Tier 3) or fewer than 2 approvals / no
  `CODEOWNERS` file (Tier 4).
* Releases that target branches not covered by `ruleset_include_refs`.
* Ruleset enforcement other than `active`.
* For Code-Review and CI-Tests: unreviewed or untested commits merged before
  the controls were applied.

### 8. Detect configuration drift

```sh
terraform plan -detailed-exitcode
# exit code 0 = no drift, 1 = error, 2 = drift or pending changes
```

Run this on a schedule (for example a daily CI job with a read-only planning
token) and alert on exit code 2. Settings left unmanaged (`null`,
`manage_* = false`, or attributes ignored on `github_repository`) are not
covered by drift detection; check them with the GitHub CLI commands above.

## Known limitations

* The module manages one repository per instance; use `for_each` over the
  module for several repositories.
* Organization rulesets and organization Actions policies are not managed
  and can be stricter than the repository settings. Scorecard's ruleset query
  is made at repository level; whether it includes organization rulesets was
  not verified.
* Local verification for this release used OpenTofu 1.13.9 with provider
  v6.13.0 (fmt, validate, `test` with a mocked provider), TFLint 0.63.1 and
  Trivy 0.71.1. No plan or apply was run against a real repository.

## Colophon

<!-- BEGIN:DEVELOPERS_GUIDE -->
[Developer's Guide](https://cliffano.github.io/developers-guide-terraform.html)
<!-- END:DEVELOPERS_GUIDE -->

<!-- BEGIN:BUILD_REPORTS -->
<!-- END:BUILD_REPORTS -->

# Terraform Doc
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.14.0 |
| <a name="requirement_github"></a> [github](#requirement\_github) | ~> 6.13 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_github"></a> [github](#provider\_github) | 6.13.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [github_actions_repository_permissions.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_repository_permissions) | resource |
| [github_repository.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository) | resource |
| [github_repository_dependabot_security_updates.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_dependabot_security_updates) | resource |
| [github_repository_ruleset.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_ruleset) | resource |
| [github_repository_vulnerability_alerts.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_vulnerability_alerts) | resource |
| [github_workflow_repository_permissions.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/workflow_repository_permissions) | resource |
| [github_repository.this](https://registry.terraform.io/providers/integrations/github/latest/docs/data-sources/repository) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_actions_allowed_actions"></a> [actions\_allowed\_actions](#input\_actions\_allowed\_actions) | Actions allowed to run: all, local\_only or selected. Defaults to all to avoid breaking existing workflows; selected is recommended once workflows are inventoried. | `string` | `"all"` | no |
| <a name="input_actions_allowed_actions_config"></a> [actions\_allowed\_actions\_config](#input\_actions\_allowed\_actions\_config) | Allow-list used when actions\_allowed\_actions is selected. | <pre>object({<br/>    github_owned_allowed = optional(bool, true)<br/>    verified_allowed     = optional(bool, false)<br/>    patterns_allowed     = optional(set(string), [])<br/>  })</pre> | `{}` | no |
| <a name="input_actions_can_approve_pull_request_reviews"></a> [actions\_can\_approve\_pull\_request\_reviews](#input\_actions\_can\_approve\_pull\_request\_reviews) | Allow GitHub Actions to create and approve pull requests (GitHub exposes both behaviours as one setting). | `bool` | `false` | no |
| <a name="input_actions_enabled"></a> [actions\_enabled](#input\_actions\_enabled) | Whether GitHub Actions is enabled for the repository. | `bool` | `true` | no |
| <a name="input_actions_sha_pinning_required"></a> [actions\_sha\_pinning\_required](#input\_actions\_sha\_pinning\_required) | Require actions and reusable workflows to be referenced by full commit SHA. Enforces at run time what Scorecard's Pinned-Dependencies check inspects in workflow files; existing tag-pinned workflows will fail until updated. | `bool` | `false` | no |
| <a name="input_advanced_security"></a> [advanced\_security](#input\_advanced\_security) | GitHub Advanced Security state for private/internal repositories. Must be null for public repositories. Null leaves it unmanaged. | `bool` | `null` | no |
| <a name="input_allow_forking"></a> [allow\_forking](#input\_allow\_forking) | Allow forking of private/internal organization repositories (only applied when manage\_repository\_settings is true). Cannot be false for public repositories. Null keeps the current value. | `bool` | `null` | no |
| <a name="input_allowed_merge_methods"></a> [allowed\_merge\_methods](#input\_allowed\_merge\_methods) | Merge methods allowed for pull requests into protected branches (merge, squash, rebase). Null leaves GitHub's default (all methods allowed by the repository). | `list(string)` | `null` | no |
| <a name="input_default_workflow_permissions"></a> [default\_workflow\_permissions](#input\_default\_workflow\_permissions) | Default GITHUB\_TOKEN permissions for workflows that do not declare a permissions block: read or write. | `string` | `"read"` | no |
| <a name="input_delete_branch_on_merge"></a> [delete\_branch\_on\_merge](#input\_delete\_branch\_on\_merge) | Automatically delete head branches after pull requests are merged (only applied when manage\_repository\_settings is true). Null keeps the current value. | `bool` | `true` | no |
| <a name="input_dependabot_security_updates"></a> [dependabot\_security\_updates](#input\_dependabot\_security\_updates) | Dependabot security updates state. Requires Dependabot alerts. true enables, false disables, null leaves the setting unmanaged. | `bool` | `true` | no |
| <a name="input_dismiss_stale_reviews_on_push"></a> [dismiss\_stale\_reviews\_on\_push](#input\_dismiss\_stale\_reviews\_on\_push) | Dismiss existing approvals when new reviewable commits are pushed. | `bool` | `true` | no |
| <a name="input_manage_actions_permissions"></a> [manage\_actions\_permissions](#input\_manage\_actions\_permissions) | Whether to manage which GitHub Actions may run in the repository. | `bool` | `true` | no |
| <a name="input_manage_repository_settings"></a> [manage\_repository\_settings](#input\_manage\_repository\_settings) | Manage settings that only the github\_repository resource can change (secret scanning, push protection, forking, branch auto-deletion). Requires importing the existing repository into module.<name>.github\_repository.this[0]; see README. | `bool` | `false` | no |
| <a name="input_manage_ruleset"></a> [manage\_ruleset](#input\_manage\_ruleset) | Whether to manage the repository ruleset that protects the default branch (and any other branches in ruleset\_include\_refs). | `bool` | `true` | no |
| <a name="input_manage_workflow_permissions"></a> [manage\_workflow\_permissions](#input\_manage\_workflow\_permissions) | Whether to manage the repository's default GITHUB\_TOKEN permissions and the Actions pull request approval setting. | `bool` | `true` | no |
| <a name="input_merge_queue"></a> [merge\_queue](#input\_merge\_queue) | Optional merge queue configuration. Scorecard treats a required merge queue as equivalent to requiring up-to-date branches. Null disables the merge queue rule. | <pre>object({<br/>    merge_method                      = optional(string, "MERGE")<br/>    grouping_strategy                 = optional(string, "ALLGREEN")<br/>    check_response_timeout_minutes    = optional(number, 60)<br/>    max_entries_to_build              = optional(number, 5)<br/>    max_entries_to_merge              = optional(number, 5)<br/>    min_entries_to_merge              = optional(number, 1)<br/>    min_entries_to_merge_wait_minutes = optional(number, 5)<br/>  })</pre> | `null` | no |
| <a name="input_module_version"></a> [module\_version](#input\_module\_version) | Module version used by release tooling | `string` | `"0.1.0-pre.0"` | no |
| <a name="input_prevent_branch_deletion"></a> [prevent\_branch\_deletion](#input\_prevent\_branch\_deletion) | Block deletion of protected branches (ruleset deletion rule). | `bool` | `true` | no |
| <a name="input_prevent_force_push"></a> [prevent\_force\_push](#input\_prevent\_force\_push) | Block force pushes to protected branches (ruleset non\_fast\_forward rule). | `bool` | `true` | no |
| <a name="input_repository"></a> [repository](#input\_repository) | Name of the existing GitHub repository to configure (without the owner). The owner is taken from the GitHub provider configuration. | `string` | n/a | yes |
| <a name="input_require_branches_up_to_date"></a> [require\_branches\_up\_to\_date](#input\_require\_branches\_up\_to\_date) | Require branches to be tested against the latest base branch before merging (strict status checks). Only applies when required\_status\_checks is not empty. | `bool` | `true` | no |
| <a name="input_require_code_owner_review"></a> [require\_code\_owner\_review](#input\_require\_code\_owner\_review) | Require approval from code owners for files they own. Only meaningful (and only credited by Scorecard) when the repository contains a CODEOWNERS file. | `bool` | `false` | no |
| <a name="input_require_last_push_approval"></a> [require\_last\_push\_approval](#input\_require\_last\_push\_approval) | Require the most recent reviewable push to be approved by someone other than its author. | `bool` | `true` | no |
| <a name="input_require_linear_history"></a> [require\_linear\_history](#input\_require\_linear\_history) | Prevent merge commits on protected branches. Security hardening only; not scored by Scorecard. | `bool` | `false` | no |
| <a name="input_require_pull_request"></a> [require\_pull\_request](#input\_require\_pull\_request) | Require changes to protected branches to go through a pull request. When false, all review-related settings below are ignored. | `bool` | `true` | no |
| <a name="input_require_review_thread_resolution"></a> [require\_review\_thread\_resolution](#input\_require\_review\_thread\_resolution) | Require all review conversations to be resolved before merging. Not evaluated by Scorecard. | `bool` | `true` | no |
| <a name="input_require_signed_commits"></a> [require\_signed\_commits](#input\_require\_signed\_commits) | Require verified signatures on commits pushed to protected branches. Security hardening only: Scorecard has no signed-commit check (Signed-Releases is about release assets). | `bool` | `false` | no |
| <a name="input_required_approving_review_count"></a> [required\_approving\_review\_count](#input\_required\_approving\_review\_count) | Number of approving reviews required before merging. Scorecard awards Tier 2 for at least 1 and Tier 4 for at least 2. | `number` | `1` | no |
| <a name="input_required_status_checks"></a> [required\_status\_checks](#input\_required\_status\_checks) | Status checks that must pass before merging. Use the exact check names your CI reports. Empty by default so the module never requires a check that does not exist. | <pre>list(object({<br/>    context        = string<br/>    integration_id = optional(number)<br/>  }))</pre> | `[]` | no |
| <a name="input_ruleset_bypass_actors"></a> [ruleset\_bypass\_actors](#input\_ruleset\_bypass\_actors) | Actors allowed to bypass the ruleset. Defaults to none. Scorecard treats any bypass actor as 'branch protection does not apply to administrators', which caps the Branch-Protection score. | <pre>list(object({<br/>    actor_type  = string<br/>    actor_id    = optional(number)<br/>    bypass_mode = optional(string, "always")<br/>  }))</pre> | `[]` | no |
| <a name="input_ruleset_enforcement"></a> [ruleset\_enforcement](#input\_ruleset\_enforcement) | Ruleset enforcement: active, evaluate or disabled. OpenSSF Scorecard only evaluates active rulesets; evaluate is only available to organization-owned repositories on supported plans. | `string` | `"active"` | no |
| <a name="input_ruleset_exclude_refs"></a> [ruleset\_exclude\_refs](#input\_ruleset\_exclude\_refs) | Branch patterns excluded from the ruleset, e.g. refs/heads/experimental/*. | `list(string)` | `[]` | no |
| <a name="input_ruleset_include_refs"></a> [ruleset\_include\_refs](#input\_ruleset\_include\_refs) | Branches the ruleset applies to. Use ~DEFAULT\_BRANCH, ~ALL, or fully qualified patterns such as refs/heads/release/*. Scorecard evaluates the default branch and branches targeted by releases. | `list(string)` | <pre>[<br/>  "~DEFAULT_BRANCH"<br/>]</pre> | no |
| <a name="input_ruleset_name"></a> [ruleset\_name](#input\_ruleset\_name) | Name of the repository ruleset. Must be unique within the repository. | `string` | `"openssf-scorecard-branch-protection"` | no |
| <a name="input_secret_scanning"></a> [secret\_scanning](#input\_secret\_scanning) | Secret scanning state (only applied when manage\_repository\_settings is true). Null leaves it unmanaged. | `bool` | `true` | no |
| <a name="input_secret_scanning_push_protection"></a> [secret\_scanning\_push\_protection](#input\_secret\_scanning\_push\_protection) | Secret scanning push protection state (only applied when manage\_repository\_settings is true). Null leaves it unmanaged. | `bool` | `true` | no |
| <a name="input_security_features_licensed"></a> [security\_features\_licensed](#input\_security\_features\_licensed) | Set to true when the owner has licensing (e.g. GitHub Secret Protection / split licensing) that allows secret scanning on non-public repositories without setting advanced\_security. | `bool` | `false` | no |
| <a name="input_vulnerability_alerts"></a> [vulnerability\_alerts](#input\_vulnerability\_alerts) | Dependabot alerts state. true enables, false disables, null leaves the setting unmanaged. | `bool` | `true` | no |
| <a name="input_web_commit_signoff_required"></a> [web\_commit\_signoff\_required](#input\_web\_commit\_signoff\_required) | Require sign-off on web-based commits (only applied when manage\_repository\_settings is true). Null keeps the current value. | `bool` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_default_branch"></a> [default\_branch](#output\_default\_branch) | Current default branch of the repository, which the ruleset targets via ~DEFAULT\_BRANCH |
| <a name="output_managed_controls"></a> [managed\_controls](#output\_managed\_controls) | Which groups of settings this module instance manages |
| <a name="output_module_version"></a> [module\_version](#output\_module\_version) | Module version |
| <a name="output_repository_full_name"></a> [repository\_full\_name](#output\_repository\_full\_name) | Full name (owner/name) of the configured repository |
| <a name="output_repository_visibility"></a> [repository\_visibility](#output\_repository\_visibility) | Visibility of the configured repository, used to evaluate plan and licensing prerequisites |
| <a name="output_ruleset_id"></a> [ruleset\_id](#output\_ruleset\_id) | GitHub ID of the managed repository ruleset, or null when manage\_ruleset is false |
| <a name="output_ruleset_node_id"></a> [ruleset\_node\_id](#output\_ruleset\_node\_id) | GraphQL node ID of the managed repository ruleset, or null when manage\_ruleset is false |

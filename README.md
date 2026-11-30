<!-- BEGIN:AVATAR -->
![Avatar](avatar.jpg)
<!-- END:AVATAR -->

<!-- BEGIN:BADGES -->
[![Build Status](https://github.com/cliffano/terraform-github-openssf-scorecard/workflows/CI/badge.svg)](https://github.com/cliffano/terraform-github-openssf-scorecard/actions?query=workflow%3ACI)
<!-- END:BADGES -->

# Terraform GitHub OpenSSF Scorecard

Terraform GitHub OpenSSF Score Card is a Terraform module for provisioning Github repository settings based on [OpenSSF Scorecard](https://github.com/ossf/scorecard).

The goal of this module is to help an **existing** GitHub repository reach the
best OpenSSF Scorecard score that repository settings can achieve. It manages
a branch ruleset (pull request reviews, required status checks, code scanning
results), a push ruleset that blocks binaries, webhooks with secrets, and
Dependabot. Every control maps to an OpenSSF Scorecard check; settings that
Scorecard does not score are deliberately left out; see
[additional security hardening](docs/additional-security-hardening.md) for
those.

Not every check can be satisfied by provisioning settings. Many Scorecard
checks evaluate repository content (workflow files, `SECURITY.md`,
dependencies), history (reviews, commits) or releases, so the module covers
what Terraform can reach. The
[coverage matrix](#openssf-scorecard-coverage-matrix) shows how far each check
is covered, and [manual steps](#manual-steps-for-a-higher-scorecard-score)
lists what you have to do yourself.

## Installation

```hcl
module "openssf_scorecard" {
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

module "openssf_scorecard" {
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
| [`recommended.tf`](examples/recommended.tf) | Best score this module can reach: top Branch-Protection tier (2 reviewers, CODEOWNERS, required CI) and required CodeQL results for SAST |
| [`custom-ci-checks.tf`](examples/custom-ci-checks.tf) | Custom required CI checks, pinned to a GitHub App |
| [`custom-reviews.tf`](examples/custom-reviews.tf) | Custom review requirements: two approvals, release branches and a bypass actor |
| [`private-repository.tf`](examples/private-repository.tf) | Required code scanning, blocking binaries with a push ruleset, and a webhook with a secret |
| [`existing-ruleset.tf`](examples/existing-ruleset.tf) | Importing a ruleset the repository already has |
| [`unmanaged-controls.tf`](examples/unmanaged-controls.tf) | Leaving Dependabot to another owner, and handing a managed control over without changing GitHub |

### Authentication and permissions

The module never takes or outputs credentials. Use the provider's supported
mechanisms: the `GITHUB_TOKEN` environment variable, `gh auth token`, or the
provider's `app_auth` block for a GitHub App.

Least privilege for Terraform's own identity:

| Managed setting | API | Fine-grained token / GitHub App permission |
|---|---|---|
| Repository lookup (`data.github_repository`) | `GET /repos/{owner}/{repo}` | Metadata: read |
| Ruleset | `/repos/{owner}/{repo}/rulesets` | Administration: read and write |
| Dependabot alerts | `/repos/{owner}/{repo}/vulnerability-alerts` | Administration: read and write |
| Dependabot security updates | `/repos/{owner}/{repo}/automated-security-fixes` | Administration: read and write |
| Push ruleset (opt-in) | `/repos/{owner}/{repo}/rulesets` | Administration: read and write |
| Webhooks (opt-in) | `/repos/{owner}/{repo}/hooks` | Webhooks: read and write |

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
* **Push rulesets** (`restricted_file_extensions`) are only offered for
  private and internal repositories on GitHub Team and above, and apply to
  their forks too. The module fails the plan for public repositories rather
  than skipping the rule.
* **Required code scanning** (`required_code_scanning_tools`) only works when
  the tool already runs on pull requests, for example CodeQL default setup.
  Otherwise every pull request waits for results that never arrive.

## Repository settings

The module configures a repository that already exists. It looks the
repository up with a data source, so a typo or missing repository fails at
plan time instead of creating anything, and an archived repository is
rejected.

Everything is managed through setting-level resources
(`github_repository_ruleset`, `github_repository_webhook`,
`github_repository_vulnerability_alerts`,
`github_repository_dependabot_security_updates`). None of them owns the
repository object, so no import is needed; on first apply they overwrite the
current value of that setting. Do not also manage Dependabot alerts through
`vulnerability_alerts` on your own `github_repository` resource.

### What removing a setting does

Turning a control off (`manage_* = false`, or `null`) *destroys* its
resource, and each provider resource has its own delete behaviour:

| Resource | Effect of destroy (provider v6.13.0) |
|---|---|
| `github_repository_ruleset` | Deletes the ruleset, removing branch protection |
| `github_repository_vulnerability_alerts` | **Disables** Dependabot alerts |
| `github_repository_dependabot_security_updates` | **Disables** Dependabot security updates |
| `github_repository_ruleset.push` | Deletes the push ruleset; binaries can be pushed again |
| `github_repository_webhook` | Deletes the webhook |

To hand a setting over to another owner without changing it on GitHub, add a
`removed` block with `destroy = false` for that resource before disabling it.

### Existing rulesets and legacy branch protection

* Ruleset names are unique per repository. If a ruleset named `ruleset_name`
  already exists, import it instead of creating a second one:
  `terraform import 'module.openssf_scorecard.github_repository_ruleset.this[0]' my-repo:<ruleset_id>`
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
* **Preventive**: Scorecard does not read the setting, but it stops changes
  that would lower the check's score.

Ruleset settings belong to `github_repository_ruleset.this` and only exist
while `manage_ruleset = true`.

| GitHub setting | Terraform resource | Terraform argument | Module input | OpenSSF check | Relationship | Default | Limitations / prerequisites |
|---|---|---|---|---|---|---|---|
| Ruleset enforcement | `github_repository_ruleset` | `enforcement` | `ruleset_enforcement` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | Direct: only `active` rulesets are evaluated | `active` | `evaluate` is organization-only |
| Protected branches | `github_repository_ruleset` | `conditions.ref_name.include` / `exclude` | `ruleset_include_refs`, `ruleset_exclude_refs` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | Direct: Scorecard evaluates the default branch and branches targeted by releases | `["~DEFAULT_BRANCH"]` | Add release branches (e.g. `refs/heads/release/*`) if releases target them |
| Restrict deletions | `github_repository_ruleset` | `rules.deletion` | `prevent_branch_deletion` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 1, `blocksDeleteOnBranches`) | Direct | `true` | |
| Block force pushes | `github_repository_ruleset` | `rules.non_fast_forward` | `prevent_force_push` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 1, `blocksForcePushOnBranches`) | Direct | `true` | |
| Require a pull request before merging | `github_repository_ruleset` | `rules.pull_request` | `require_pull_request` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresPRsToChangeCode`); [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | Direct (Branch-Protection); Partial (Code-Review) | `true` | Code-Review scores whether the last ~30 changes were actually reviewed |
| Required approvals | `github_repository_ruleset` | `rules.pull_request.required_approving_review_count` | `required_approving_review_count` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2 ≥ 1, Tier 4 ≥ 2, `requiresApproversForPullRequests`); [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | Direct; Partial (Code-Review) | `1` | Set `2` for Tier 4. Teams with one maintainer cannot merge with a value above 0 |
| Dismiss stale approvals | `github_repository_ruleset` | `rules.pull_request.dismiss_stale_reviews_on_push` | `dismiss_stale_reviews_on_push` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 5, `dismissesStaleReviews`) | Direct | `true` | |
| Require approval of the most recent push | `github_repository_ruleset` | `rules.pull_request.require_last_push_approval` | `require_last_push_approval` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresLastPushApproval`) | Direct | `true` | |
| Require review from code owners | `github_repository_ruleset` | `rules.pull_request.require_code_owner_review` | `require_code_owner_review` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 4, `requiresCodeOwnersReview`) | Partial: credited only when a `CODEOWNERS` file exists | `true` | No effect on merging until a `CODEOWNERS` file is added |
| Required status checks | `github_repository_ruleset` | `rules.required_status_checks.required_check` | `required_status_checks` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 3, `runsStatusChecksBeforeMerging`); [CI-Tests](https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests) | Direct (Branch-Protection); Partial (CI-Tests) | `[]` (rule omitted) | Names must match checks your CI reports, or merging is blocked. CI-Tests scores successful CI runs on recent merged PRs |
| Require branches to be up to date | `github_repository_ruleset` | `rules.required_status_checks.strict_required_status_checks_policy` | `require_branches_up_to_date` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresUpToDateBranches`) | Direct | `true` | Only takes effect with at least one required check |
| Require merge queue | `github_repository_ruleset` | `rules.merge_queue` | `merge_queue` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tier 2, `requiresUpToDateBranches`) | Direct: treated as requiring up-to-date branches | `null` (off) | Organization repositories only |
| Bypass list (protection applies to administrators) | `github_repository_ruleset` | `bypass_actors` | `ruleset_bypass_actors` | [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) (Tiers 2 and 5, `branchProtectionAppliesToAdmins`) | Direct: any bypass actor marks protection as not applying to administrators | `[]` | Rulesets have no separate "include administrators" switch; an empty bypass list is the equivalent |
| Require code scanning results | `github_repository_ruleset` | `rules.required_code_scanning.required_code_scanning_tool` | `required_code_scanning_tools` | [SAST](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sast) | Partial: SAST credits merged PRs with completed `github-code-scanning` (or SonarCloud) check runs; requiring results keeps every future PR covered | `[]` (rule omitted) | The tool must already be set up; CodeQL default setup cannot be enabled by the provider |
| Restrict file extensions (push ruleset) | `github_repository_ruleset` (`target = "push"`) | `rules.file_extension_restriction.restricted_file_extensions` | `restricted_file_extensions`, `push_ruleset_name` | [Binary-Artifacts](https://github.com/ossf/scorecard/blob/main/docs/checks.md#binary-artifacts) | Preventive: blocks new binaries; Binary-Artifacts scans the current tree, so existing binaries must still be removed | `[]` (no push ruleset) | Private/internal repositories on GitHub Team and above only. Some projects need specific binaries (e.g. `gradle-wrapper.jar`); leave those extensions out |
| Webhook with secret | `github_repository_webhook` | `configuration.secret`, `configuration.url`, `events`, `active` | `webhooks`, `webhook_secrets` | [Webhooks](https://github.com/ossf/scorecard/blob/main/docs/checks.md#webhooks) (experimental) | Direct for the webhooks this module manages: each must have a secret | `{}` | Webhooks created outside Terraform are not managed or audited, but Scorecard checks all of them. Secrets end up in Terraform state |
| Dependabot alerts | `github_repository_vulnerability_alerts` | `enabled` | `vulnerability_alerts` | [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities), [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool) | Prerequisite: required for Dependabot security updates, and surfaces the open vulnerabilities that Vulnerabilities counts | `true` | Organization policy may override |
| Dependabot security updates | `github_repository_dependabot_security_updates` | `enabled` | `dependabot_security_updates` | [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool), [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | Partial: merged fix PRs remove open vulnerabilities. Without a Dependabot/Renovate config file, Scorecard looks for commits whose author and committer are `dependabot[bot]`, which a Dependabot PR merged with a merge commit provides. Squash and rebase merges in the UI set GitHub as committer and are not detected | `true` | Requires Dependabot alerts, and a vulnerable dependency for Dependabot to fix. Merge Dependabot PRs with a merge commit |

## OpenSSF Scorecard coverage matrix

All 20 checks defined in the current
[checks documentation](https://github.com/ossf/scorecard/blob/main/docs/checks.md)
(SBOM and Webhooks only run with `SCORECARD_EXPERIMENTAL` set). Each check
name links to its documentation. Classification:

* **A**: directly configurable via Terraform.
* **B**: partially configurable; content or practice is also needed.
* **C**: not configurable through GitHub settings.

Every check, whatever its classification, has a row in
[manual steps](#manual-steps-for-a-higher-scorecard-score) describing what
is left for you to do.

| OpenSSF check | Classification | Terraform coverage | Notes |
|---|---|---|---|
| [Binary-Artifacts](https://github.com/ossf/scorecard/blob/main/docs/checks.md#binary-artifacts) | B | Partial (preventive) | Scans the current tree for checked-in executables. `restricted_file_extensions` blocks new ones via a push ruleset (private/internal repositories only); existing binaries must be removed |
| [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | A | Supported | Every tiered control (deletion, force push, PRs, approvals, last-push approval, up-to-date / merge queue, status checks, code owners, stale review dismissal, admin enforcement) is a ruleset input. Tier 3 needs at least one required status check and Tier 4 needs 2 approvals plus a `CODEOWNERS` file; set `required_status_checks` and `required_approving_review_count = 2` for the highest tier |
| [CI-Tests](https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests) | B | Partial | Required status checks make CI mandatory, but the check scores successful CI check runs and statuses on recent merged pull requests |
| [CII-Best-Practices](https://github.com/ossf/scorecard/blob/main/docs/checks.md#cii-best-practices) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Requires an OpenSSF Best Practices badge |
| [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | B | Partial | Required reviews enforce review going forward; the check scores whether the last ~30 changes were actually approved. Bot reviews do not count |
| [Contributors](https://github.com/ossf/scorecard/blob/main/docs/checks.md#contributors) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Based on contributors' organizations in recent commits |
| [Dangerous-Workflow](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dangerous-workflow) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Scans workflow YAML for untrusted checkouts and script injection |
| [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool) | B | Partial | Looks for a Dependabot or Renovate config file first. Otherwise it searches for commits authored and committed by `dependabot[bot]`, which the Dependabot security updates managed here produce when their PRs are merged with a merge commit |
| [Fuzzing](https://github.com/ossf/scorecard/blob/main/docs/checks.md#fuzzing) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | OSS-Fuzz, ClusterFuzzLite or fuzz functions in code |
| [License](https://github.com/ossf/scorecard/blob/main/docs/checks.md#license) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Requires a license file in the repository |
| [Maintained](https://github.com/ossf/scorecard/blob/main/docs/checks.md#maintained) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Commit and issue activity; archived repositories score lowest (the module refuses archived repositories) |
| [Packaging](https://github.com/ossf/scorecard/blob/main/docs/checks.md#packaging) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Looks for publishing workflows |
| [Pinned-Dependencies](https://github.com/ossf/scorecard/blob/main/docs/checks.md#pinned-dependencies) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Scans workflows, Dockerfiles and scripts for dependencies pinned by hash. Pin them in the files themselves |
| [SAST](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sast) | B | Partial | Credits merged PRs with `github-code-scanning`/SonarCloud check runs, or CodeQL/Sonar workflows. `required_code_scanning_tools` makes results mandatory on every PR; enabling CodeQL default setup itself is not supported by provider v6.13.0 |
| [SBOM](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sbom) (experimental) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Looks for SBOM files in source or release assets |
| [Security-Policy](https://github.com/ossf/scorecard/blob/main/docs/checks.md#security-policy) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Requires a `SECURITY.md` file. Private vulnerability reporting is a complementary setting, not supported by provider v6.13.0 |
| [Signed-Releases](https://github.com/ossf/scorecard/blob/main/docs/checks.md#signed-releases) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Looks for signature/provenance files in release assets |
| [Token-Permissions](https://github.com/ossf/scorecard/blob/main/docs/checks.md#token-permissions) | C | [Manual steps only](#manual-steps-for-a-higher-scorecard-score) | Scores `permissions:` declared in workflow YAML; the repository's default token permission setting is not read |
| [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | B | Partial | Queries OSV for open vulnerabilities in code and dependencies. Dependabot alerts and security updates find them and open fix PRs; the score rises once those PRs are merged |
| [Webhooks](https://github.com/ossf/scorecard/blob/main/docs/checks.md#webhooks) (experimental) | A | Supported (declared webhooks) | Scores whether every repository webhook has a secret. The module refuses to create declared webhooks without one; webhooks created elsewhere still count |

### How Scorecard evaluates rulesets

Verified against Scorecard's GitHub client (`clients/githubrepo/branches.go`):

* Only rulesets with enforcement `ACTIVE` and target `BRANCH` are considered,
  so the push ruleset has no effect on Branch-Protection either way.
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

## Manual steps for a higher Scorecard score

These steps raise a Scorecard score but cannot be done by this module,
either because the check reads repository content or history, or because
provider (v6.13.0 as per the introduction of this Terraform module) does not support the setting. Checks the module fully
covers through configuration are only listed where a manual step still
applies.

| OpenSSF check | What to do | How |
|---|---|---|
| [Branch-Protection](https://github.com/ossf/scorecard/blob/main/docs/checks.md#branch-protection) | Add a `CODEOWNERS` file (Tier 4 credits code owner review only when one exists). Set `required_status_checks` to your real CI check names (Tier 3). Use 2 approvals for Tier 4. Remove or align legacy branch protection rules that let administrators bypass | Commit `.github/CODEOWNERS`; list check names with `gh api repos/OWNER/REPO/commits/main/check-runs --jq '.check_runs[].name'`; review legacy rules with `gh api repos/OWNER/REPO/branches/main/protection` |
| [Code-Review](https://github.com/ossf/scorecard/blob/main/docs/checks.md#code-review) | Get every change reviewed and approved by someone other than the author. Bot approvals do not count | Merge only through approved pull requests; avoid pushing to the default branch even if you can bypass |
| [CI-Tests](https://github.com/ossf/scorecard/blob/main/docs/checks.md#ci-tests) | Run CI on every pull request so recent merged PRs carry successful check runs | A workflow on `pull_request`. Check runs from GitHub Actions, Jenkins, CircleCI, Buildkite, AppVeyor, Travis CI and similar are recognised, as are names containing `test` or `e2e` |
| [SAST](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sast) | Run CodeQL (or SonarCloud) on pull requests, then require its results with `required_code_scanning_tools` | Enable CodeQL default setup (not supported by provider v6.13.0): `gh api -X PATCH repos/OWNER/REPO/code-scanning/default-setup -f state=configured`; or add a workflow using `github/codeql-action` |
| [Security-Policy](https://github.com/ossf/scorecard/blob/main/docs/checks.md#security-policy) | Publish a security policy with a contact (email or URL), disclosure process and response timelines | Add `SECURITY.md` to the repository root, `.github/` or `docs/`, or once in the owner's `.github` repository to cover every repository |
| [License](https://github.com/ossf/scorecard/blob/main/docs/checks.md#license) | Publish an OSI- or FSF-approved license at the top level | Add `LICENSE` (e.g. `LICENSE`, `LICENSE.md`) to the repository root |
| [Dependency-Update-Tool](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dependency-update-tool) | Configure Dependabot or Renovate | Add `.github/dependabot.yml` or a Renovate config. Without one, merge Dependabot PRs with a merge commit so Scorecard can detect them |
| [Vulnerabilities](https://github.com/ossf/scorecard/blob/main/docs/checks.md#vulnerabilities) | Fix known vulnerabilities in code and dependencies | Merge Dependabot security update PRs; upgrade or remove vulnerable dependencies; record accepted risks in `osv-scanner.toml` with a reason |
| [Token-Permissions](https://github.com/ossf/scorecard/blob/main/docs/checks.md#token-permissions) | Declare least-privilege token permissions in every workflow | Top-level `permissions: contents: read` (or `read-all`); grant write permissions only at job level |
| [Pinned-Dependencies](https://github.com/ossf/scorecard/blob/main/docs/checks.md#pinned-dependencies) | Pin build and release dependencies by hash | Pin actions to full commit SHAs, container images by digest, and package installs to hashed lock files |
| [Dangerous-Workflow](https://github.com/ossf/scorecard/blob/main/docs/checks.md#dangerous-workflow) | Remove dangerous workflow patterns | Do not check out PR code in `pull_request_target`/`workflow_run` workflows; pass untrusted `github.event.*` values through `env:` instead of inline `${{ }}` in `run:` |
| [Binary-Artifacts](https://github.com/ossf/scorecard/blob/main/docs/checks.md#binary-artifacts) | Remove committed executables and build them from source | Delete binaries from the tree. Public repositories cannot use the module's push ruleset, so review pull requests for new binaries |
| [Signed-Releases](https://github.com/ossf/scorecard/blob/main/docs/checks.md#signed-releases) | Sign release artifacts, ideally with SLSA provenance | Attach `*.sig`, `*.asc`, `*.sigstore.json` or `*.intoto.jsonl` files to each release (e.g. via the SLSA GitHub generator) |
| [Packaging](https://github.com/ossf/scorecard/blob/main/docs/checks.md#packaging) | Publish the project as a package from CI | A GitHub Actions workflow that publishes to the ecosystem registry or GitHub Packages |
| [Fuzzing](https://github.com/ossf/scorecard/blob/main/docs/checks.md#fuzzing) | Fuzz the code | Join OSS-Fuzz, deploy ClusterFuzzLite, or add language fuzz tests (e.g. Go `func FuzzXxx`) |
| [SBOM](https://github.com/ossf/scorecard/blob/main/docs/checks.md#sbom) (experimental) | Publish an SBOM | Attach an SPDX or CycloneDX SBOM to each release |
| [CII-Best-Practices](https://github.com/ossf/scorecard/blob/main/docs/checks.md#cii-best-practices) | Earn an OpenSSF Best Practices badge | Register the project at <https://www.bestpractices.dev/> and complete the passing criteria or higher |
| [Maintained](https://github.com/ossf/scorecard/blob/main/docs/checks.md#maintained) | Keep the project active | At least one commit per week over 90 days, or maintainer issue activity; do not archive the repository |
| [Webhooks](https://github.com/ossf/scorecard/blob/main/docs/checks.md#webhooks) (experimental) | Give every webhook a secret, including ones not managed by this module | Find them with `gh api repos/OWNER/REPO/hooks --jq '.[] | {id, url: .config.url, secret: .config.secret}'` and add a secret, or manage them with the `webhooks` input |
| [Contributors](https://github.com/ossf/scorecard/blob/main/docs/checks.md#contributors) | No direct action: reflects contributors' organizations in recent commits | Encourage contributors from several organizations and ask them to set the Company field on their GitHub profile |

## Troubleshooting

### Verification and drift detection

Three different things can be verified, and they answer different questions:

* **Terraform** verifies the desired configuration and whether GitHub still
  matches it.
* **GitHub's API** shows the effective settings, including anything set
  outside Terraform or by organization policy.
* **OpenSSF Scorecard** evaluates its own checks using settings *and*
  repository content and history. A clean Terraform plan means every setting
  this module can contribute is in place; the remaining score depends on
  content and history (see the coverage matrix).

### Format, validate, plan, apply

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

### Check effective settings with the GitHub CLI

```sh
REPO=OWNER/REPO
gh api "repos/$REPO/rulesets"                                   # rulesets on the repository
gh api "repos/$REPO/rules/branches/$(gh api "repos/$REPO" --jq .default_branch)"  # rules effective on the default branch
gh api -i "repos/$REPO/vulnerability-alerts"                    # 204 = enabled, 404 = disabled
gh api "repos/$REPO/automated-security-fixes"                   # {"enabled": ..., "paused": ...}
gh api "repos/$REPO/hooks" --jq '.[] | {id, url: .config.url, secret: .config.secret}'  # secret shows "********" when set
gh api "repos/$REPO/code-scanning/default-setup"               # CodeQL default setup state (not managed)
gh api "repos/$REPO/private-vulnerability-reporting"            # not managed by this module
```

### Run OpenSSF Scorecard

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

### Compare Scorecard findings with managed controls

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
| [github_repository_dependabot_security_updates.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_dependabot_security_updates) | resource |
| [github_repository_ruleset.push](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_ruleset) | resource |
| [github_repository_ruleset.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_ruleset) | resource |
| [github_repository_vulnerability_alerts.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_vulnerability_alerts) | resource |
| [github_repository_webhook.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_webhook) | resource |
| [github_repository.this](https://registry.terraform.io/providers/integrations/github/latest/docs/data-sources/repository) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_dependabot_security_updates"></a> [dependabot\_security\_updates](#input\_dependabot\_security\_updates) | Dependabot security updates state (helps Vulnerabilities and Dependency-Update-Tool). Requires Dependabot alerts. true enables, false disables, null leaves the setting unmanaged. | `bool` | `true` | no |
| <a name="input_dismiss_stale_reviews_on_push"></a> [dismiss\_stale\_reviews\_on\_push](#input\_dismiss\_stale\_reviews\_on\_push) | Dismiss existing approvals when new reviewable commits are pushed. | `bool` | `true` | no |
| <a name="input_manage_ruleset"></a> [manage\_ruleset](#input\_manage\_ruleset) | Whether to manage the repository ruleset that protects the default branch (and any other branches in ruleset\_include\_refs). | `bool` | `true` | no |
| <a name="input_merge_queue"></a> [merge\_queue](#input\_merge\_queue) | Optional merge queue configuration. Scorecard treats a required merge queue as equivalent to requiring up-to-date branches. Null disables the merge queue rule. | <pre>object({<br/>    merge_method                      = optional(string, "MERGE")<br/>    grouping_strategy                 = optional(string, "ALLGREEN")<br/>    check_response_timeout_minutes    = optional(number, 60)<br/>    max_entries_to_build              = optional(number, 5)<br/>    max_entries_to_merge              = optional(number, 5)<br/>    min_entries_to_merge              = optional(number, 1)<br/>    min_entries_to_merge_wait_minutes = optional(number, 5)<br/>  })</pre> | `null` | no |
| <a name="input_module_version"></a> [module\_version](#input\_module\_version) | Module version used by release tooling | `string` | `"0.1.0-pre.0"` | no |
| <a name="input_prevent_branch_deletion"></a> [prevent\_branch\_deletion](#input\_prevent\_branch\_deletion) | Block deletion of protected branches (ruleset deletion rule). | `bool` | `true` | no |
| <a name="input_prevent_force_push"></a> [prevent\_force\_push](#input\_prevent\_force\_push) | Block force pushes to protected branches (ruleset non\_fast\_forward rule). | `bool` | `true` | no |
| <a name="input_push_ruleset_name"></a> [push\_ruleset\_name](#input\_push\_ruleset\_name) | Name of the push ruleset created when restricted\_file\_extensions is not empty. Must be unique within the repository. | `string` | `"openssf-scorecard-push-restrictions"` | no |
| <a name="input_repository"></a> [repository](#input\_repository) | Name of the existing GitHub repository to configure (without the owner). The owner is taken from the GitHub provider configuration. | `string` | n/a | yes |
| <a name="input_require_branches_up_to_date"></a> [require\_branches\_up\_to\_date](#input\_require\_branches\_up\_to\_date) | Require branches to be tested against the latest base branch before merging (strict status checks). Only applies when required\_status\_checks is not empty. | `bool` | `true` | no |
| <a name="input_require_code_owner_review"></a> [require\_code\_owner\_review](#input\_require\_code\_owner\_review) | Require approval from code owners for files they own (Branch-Protection Tier 4). Has no effect on merging, and is not credited by Scorecard, until the repository contains a CODEOWNERS file. | `bool` | `true` | no |
| <a name="input_require_last_push_approval"></a> [require\_last\_push\_approval](#input\_require\_last\_push\_approval) | Require the most recent reviewable push to be approved by someone other than its author. | `bool` | `true` | no |
| <a name="input_require_pull_request"></a> [require\_pull\_request](#input\_require\_pull\_request) | Require changes to protected branches to go through a pull request. When false, all review-related settings below are ignored. | `bool` | `true` | no |
| <a name="input_required_approving_review_count"></a> [required\_approving\_review\_count](#input\_required\_approving\_review\_count) | Number of approving reviews required before merging. Scorecard awards Tier 2 for at least 1 and Tier 4 for at least 2. Defaults to 1 so repositories with a single maintainer can still merge; set 2 for the highest Branch-Protection score. | `number` | `1` | no |
| <a name="input_required_code_scanning_tools"></a> [required\_code\_scanning\_tools](#input\_required\_code\_scanning\_tools) | Code scanning tools whose results are required before merging (ruleset required\_code\_scanning rule), e.g. [{ tool = "CodeQL" }]. The tool must already be configured on the repository. Empty by default. | <pre>list(object({<br/>    tool                      = string<br/>    alerts_threshold          = optional(string, "errors")<br/>    security_alerts_threshold = optional(string, "high_or_higher")<br/>  }))</pre> | `[]` | no |
| <a name="input_required_status_checks"></a> [required\_status\_checks](#input\_required\_status\_checks) | Status checks that must pass before merging (Branch-Protection Tier 3 needs at least one). Use the exact check names your CI reports. Empty by default so the module never requires a check that does not exist. | <pre>list(object({<br/>    context        = string<br/>    integration_id = optional(number)<br/>  }))</pre> | `[]` | no |
| <a name="input_restricted_file_extensions"></a> [restricted\_file\_extensions](#input\_restricted\_file\_extensions) | File extensions blocked from being pushed, in GitHub's *.ext form (e.g. ["*.exe", "*.dll", "*.so", "*.jar", "*.class", "*.pyc"]). Creates a push ruleset, which GitHub only offers for private and internal repositories. Empty by default. | `list(string)` | `[]` | no |
| <a name="input_ruleset_bypass_actors"></a> [ruleset\_bypass\_actors](#input\_ruleset\_bypass\_actors) | Actors allowed to bypass the ruleset. Defaults to none. Scorecard treats any bypass actor as 'branch protection does not apply to administrators', which caps the Branch-Protection score. | <pre>list(object({<br/>    actor_type  = string<br/>    actor_id    = optional(number)<br/>    bypass_mode = optional(string, "always")<br/>  }))</pre> | `[]` | no |
| <a name="input_ruleset_enforcement"></a> [ruleset\_enforcement](#input\_ruleset\_enforcement) | Ruleset enforcement: active, evaluate or disabled. OpenSSF Scorecard only evaluates active rulesets; evaluate is only available to organization-owned repositories on supported plans. | `string` | `"active"` | no |
| <a name="input_ruleset_exclude_refs"></a> [ruleset\_exclude\_refs](#input\_ruleset\_exclude\_refs) | Branch patterns excluded from the ruleset, e.g. refs/heads/experimental/*. | `list(string)` | `[]` | no |
| <a name="input_ruleset_include_refs"></a> [ruleset\_include\_refs](#input\_ruleset\_include\_refs) | Branches the ruleset applies to. Use ~DEFAULT\_BRANCH, ~ALL, or fully qualified patterns such as refs/heads/release/*. Scorecard evaluates the default branch and branches targeted by releases. | `list(string)` | <pre>[<br/>  "~DEFAULT_BRANCH"<br/>]</pre> | no |
| <a name="input_ruleset_name"></a> [ruleset\_name](#input\_ruleset\_name) | Name of the repository ruleset. Must be unique within the repository. | `string` | `"openssf-scorecard-branch-protection"` | no |
| <a name="input_vulnerability_alerts"></a> [vulnerability\_alerts](#input\_vulnerability\_alerts) | Dependabot alerts state, a prerequisite for Dependabot security updates. true enables, false disables, null leaves the setting unmanaged. | `bool` | `true` | no |
| <a name="input_webhook_secrets"></a> [webhook\_secrets](#input\_webhook\_secrets) | Webhook secrets keyed by the same names as webhooks. Pass them from a secret store or TF\_VAR\_webhook\_secrets; they are stored in Terraform state, so use an encrypted backend. | `map(string)` | `{}` | no |
| <a name="input_webhooks"></a> [webhooks](#input\_webhooks) | Webhooks to manage, keyed by a stable name. Each needs a matching secret in webhook\_secrets. Webhooks not listed here are left untouched. | <pre>map(object({<br/>    url          = string<br/>    events       = list(string)<br/>    content_type = optional(string, "json")<br/>    active       = optional(bool, true)<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_default_branch"></a> [default\_branch](#output\_default\_branch) | Current default branch of the repository, which the ruleset targets via ~DEFAULT\_BRANCH |
| <a name="output_managed_controls"></a> [managed\_controls](#output\_managed\_controls) | Which groups of settings this module instance manages |
| <a name="output_managed_webhooks"></a> [managed\_webhooks](#output\_managed\_webhooks) | Names of the webhooks managed by this module |
| <a name="output_module_version"></a> [module\_version](#output\_module\_version) | Module version |
| <a name="output_push_ruleset_id"></a> [push\_ruleset\_id](#output\_push\_ruleset\_id) | GitHub ID of the push ruleset that blocks restricted file extensions, or null when restricted\_file\_extensions is empty |
| <a name="output_repository_full_name"></a> [repository\_full\_name](#output\_repository\_full\_name) | Full name (owner/name) of the configured repository |
| <a name="output_repository_visibility"></a> [repository\_visibility](#output\_repository\_visibility) | Visibility of the configured repository, used to evaluate plan prerequisites |
| <a name="output_ruleset_id"></a> [ruleset\_id](#output\_ruleset\_id) | GitHub ID of the managed repository ruleset, or null when manage\_ruleset is false |
| <a name="output_ruleset_node_id"></a> [ruleset\_node\_id](#output\_ruleset\_node\_id) | GraphQL node ID of the managed repository ruleset, or null when manage\_ruleset is false |

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Added
- Add repository ruleset for default branch protection (deletion, force push, pull request reviews, code owner review, status checks, merge queue) mapped to OpenSSF Scorecard Branch-Protection
- Add configurable required status checks with optional integration IDs
- Add required code scanning results rule (SAST)
- Add push ruleset blocking restricted file extensions (Binary-Artifacts)
- Add managed webhooks that require a secret (Webhooks)
- Add Dependabot alerts and Dependabot security updates (Dependency-Update-Tool, Vulnerabilities)
- Add plan-time checks for archived repositories and push ruleset visibility prerequisites
- Add plan-only module tests with a mocked GitHub provider
- Add examples for minimal, recommended, CI checks, reviews, private repository, existing ruleset and unmanaged controls scenarios
- Add settings reference, Scorecard coverage matrix and verification guide to README
- Add manual steps guide for Scorecard checks that Terraform cannot manage
- Add docs/additional-security-hardening.md for settings beyond OpenSSF Scorecard

### Changed
- Replace placeholder message module with GitHub repository security configuration
- Require integrations/github provider ~> 6.13
- Change tf-module.sh to validate examples and run mocked tests instead of applying

### Fixed
- Correct Dependency-Update-Tool classification: Scorecard detects Dependabot commits merged with merge commits

## 1.0.0 - 2024-11-09
### Added
- Add Makefile style target

### Changed
- Switch release workflow to use release-action
- Handle unarchiving of terraform-docs with non-owner
- Bump up min Terraform to 1.9.0

## 0.10.0 - 2024-01-24
### Added
- Initial version

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Added
- Add repository ruleset for default branch protection (deletion, force push, pull request reviews, status checks, merge queue, signed commits, linear history) mapped to OpenSSF Scorecard Branch-Protection
- Add configurable required status checks with optional integration IDs
- Add GitHub Actions workflow token defaults and pull request approval setting
- Add GitHub Actions allowed-actions policy and SHA pinning requirement
- Add Dependabot alerts and Dependabot security updates
- Add opt-in repository settings (secret scanning, push protection, advanced security, forking, branch auto-deletion, web commit sign-off) guarded by import, prevent_destroy and ignore_changes
- Add plan-time checks for archived repositories, visibility and licensing prerequisites
- Add plan-only module tests with a mocked GitHub provider
- Add examples for minimal, recommended, CI checks, reviews, optional security and existing repository scenarios
- Add settings reference, Scorecard coverage matrix and verification guide to README

### Changed
- Replace placeholder message module with GitHub repository security configuration
- Require integrations/github provider ~> 6.13
- Change tf-module.sh to validate examples and run mocked tests instead of applying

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

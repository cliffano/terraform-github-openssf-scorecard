#!/usr/bin/env bash
set -o errexit
set -o nounset

# This script never runs terraform apply: the examples target real GitHub
# repositories, and the module must not change live settings during
# development. Behaviour is verified with plan-only tests that use a mocked
# GitHub provider and need no credentials.

printf "\n\n========================================\n"
printf "Validate the example Terraform configurations\n"
terraform init -input=false -backend=false
terraform validate

printf "\n\n========================================\n"
printf "Run module tests with a mocked GitHub provider\n"
terraform -chdir=.. init -input=false -backend=false
terraform -chdir=.. test

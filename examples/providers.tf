terraform {
  required_version = ">= 1.14.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
}

# Authentication comes from the environment (GITHUB_TOKEN, or `gh auth token`
# via GITHUB_TOKEN=$(gh auth token)). Never put tokens in Terraform files.
provider "github" {
  owner = var.github_owner
}

variable "github_owner" {
  type        = string
  description = "GitHub organization or user that owns the example repositories"
}

# Private repository with CodeQL default setup already enabled: require code
# scanning results on every PR, block binaries at push time (push rulesets
# are private/internal only), and manage a CI webhook that has a secret.
# Code scanning on private repositories needs GitHub Code Security (or
# Advanced Security) licensing; push rulesets need GitHub Team or above.
module "private_repository" {
  source = "../"

  repository = "example-private"

  required_code_scanning_tools = [
    { tool = "CodeQL" },
  ]

  restricted_file_extensions = ["*.exe", "*.dll", "*.so", "*.dylib", "*.class", "*.pyc"]

  webhooks = {
    ci = {
      url    = "https://ci.example.com/github/webhook"
      events = ["push", "pull_request"]
    }
  }
  webhook_secrets = {
    ci = var.ci_webhook_secret
  }
}

variable "ci_webhook_secret" {
  type        = string
  sensitive   = true
  description = "Shared secret for the CI webhook; pass via TF_VAR_ci_webhook_secret"
}

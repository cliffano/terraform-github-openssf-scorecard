# Managing repository-object settings (secret scanning, push protection,
# branch auto-deletion) of an existing repository. The repository must be
# imported first; import blocks have to live in the root module.
import {
  to = module.existing_repository.github_repository.this[0]
  id = "example-existing"
}

module "existing_repository" {
  source = "../"

  repository = "example-existing"

  manage_repository_settings      = true
  secret_scanning                 = true
  secret_scanning_push_protection = true
  delete_branch_on_merge          = true
}

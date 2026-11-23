# lab-core: the always-on, low-cost foundation. Applied automatically when a PR merges.
# Rule of thumb (ADR 0002): only things that cost nothing while idle, or very little, live here.
# Anything with an hourly meter belongs in envs/lab-ephemeral.

module "tags" {
  source = "../../modules/tags"

  project         = "azure-lab"
  env             = "lab"
  owner           = var.owner
  lifecycle_class = "permanent"
}

module "rg_net" {
  source = "../../modules/resource-group"

  name     = "rg-lab-core-net"
  location = var.location
  tags     = module.tags.tags
}

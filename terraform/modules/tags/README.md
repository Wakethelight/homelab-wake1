# tags

Builds the standard tag map for every lab resource: `project`, `env`, `owner`, `lifecycle`.

It creates no resources. Its job is to make the tag standard live in one place, and to reject a bad `lifecycle_class` at plan time (the same rule the Azure Policy enforces at deploy time).

```hcl
module "tags" {
  source          = "../../modules/tags"
  project         = "azure-lab"
  env             = "lab"
  owner           = var.owner
  lifecycle_class = "permanent" # or "ephemeral"
}

# then: tags = module.tags.tags
```

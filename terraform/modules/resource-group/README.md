# resource-group

A resource group that refuses to be created without a valid `lifecycle` tag.

Lifecycle is decided **per resource group** (see ADR 0002), so a group is either all `ephemeral` or all `permanent`. That keeps cleanup simple: the sweeper deletes whole groups.

```hcl
module "rg_net" {
  source   = "../../modules/resource-group"
  name     = "rg-lab-core-net"
  location = var.location
  tags     = module.tags.tags
}

# then: module.rg_net.name, module.rg_net.location, module.rg_net.id
```

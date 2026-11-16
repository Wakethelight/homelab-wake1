# Ephemeral lab resources. Destroy at the end of every session:
#   terraform destroy
# (The budget lives in envs/guardrails and is not affected.)

locals {
  tags = {
    project = "azure-lab"
    env     = "lab"
    owner   = var.owner
  }
}

resource "azurerm_resource_group" "net" {
  name     = "rg-lab-net"
  location = var.location
  tags     = local.tags
}

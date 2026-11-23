# lab-ephemeral: things that bill by the hour or only matter during a session.
# Applied by hand (the terraform-lab-dispatch workflow) and destroyed on a schedule.
# Everything here depends on envs/lab-core already being applied.

module "tags" {
  source = "../../modules/tags"

  project         = "azure-lab"
  env             = "lab"
  owner           = var.owner
  lifecycle_class = "ephemeral"
}

module "rg_compute" {
  source = "../../modules/resource-group"

  name     = "rg-lab-eph-compute"
  location = var.location
  tags     = module.tags.tags
}

# The contract with lab-core: these names must match what lab-core creates (see its outputs.tf).
# A rename there breaks the plan here, loudly. That is the point of looking things up by name.
data "azurerm_subnet" "spoke1_app" {
  name                 = "snet-spoke1-app"
  virtual_network_name = "vnet-spoke1"
  resource_group_name  = "rg-lab-core-net"
}

module "vm_spoke1_test" {
  source = "../../modules/linux-vm"

  name                 = "vm-spoke1-test"
  resource_group_name  = module.rg_compute.name
  location             = module.rg_compute.location
  subnet_id            = data.azurerm_subnet.spoke1_app.id
  admin_ssh_public_key = var.admin_ssh_public_key
  auto_shutdown_time   = "2100"
  tags                 = module.tags.tags
}

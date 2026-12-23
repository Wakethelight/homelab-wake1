data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "net" {
  name = "rg-lab-core-net"
}

data "azurerm_virtual_network" "hub" {
  name                = "vnet-hub"
  resource_group_name = data.azurerm_resource_group.net.name
}

data "azurerm_virtual_network" "spoke1" {
  name                = "vnet-spoke1"
  resource_group_name = data.azurerm_resource_group.net.name
}

data "azurerm_subnet" "spoke1_pe" {
  name                 = "snet-spoke1-pe"
  virtual_network_name = "vnet-spoke1"
  resource_group_name  = "rg-lab-core-net"
}

data "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = "rg-lab-core-net"
}

data "azurerm_subnet" "spoke1_app" {
  name                 = "snet-spoke1-app"
  virtual_network_name = "vnet-spoke1"
  resource_group_name  = "rg-lab-core-net"
}

data "azurerm_subnet" "hub_mgmt" {
  name                 = "snet-hub-mgmt"
  virtual_network_name = "vnet-hub"
  resource_group_name  = "rg-lab-core-net"
}

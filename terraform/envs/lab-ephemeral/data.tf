data "azurerm_resource_group" "core-net" {
  name = "rg-lab-core-net"
}
data "azurerm_virtual_network" "spoke1" {
  name                = "vnet-spoke1"
  resource_group_name = data.azurerm_resource_group.core-net.name
}
data "azurerm_virtual_network" "hub" {
  name                = "vnet-hub"
  resource_group_name = data.azurerm_resource_group.core-net.name
}
data "azurerm_subnet" "spoke1_pe" {
  name                 = "snet-spoke1-pe"
  virtual_network_name = data.azurerm_virtual_network.spoke1.name
  resource_group_name  = data.azurerm_resource_group.core-net.name
}

data "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = data.azurerm_resource_group.core-net.name
}

data "azurerm_subnet" "spoke1_app" {
  name                 = "snet-spoke1-app"
  virtual_network_name = data.azurerm_virtual_network.spoke1.name
  resource_group_name  = data.azurerm_resource_group.core-net.name
}

data "azurerm_subnet" "hub_mgmt" {
  name                 = "snet-hub-mgmt"
  virtual_network_name = data.azurerm_virtual_network.hub.name
  resource_group_name  = data.azurerm_resource_group.core-net.name
}

data "azurerm_subnet" "spoke1_aks" {
  name                 = "snet-spoke1-aks"
  virtual_network_name = data.azurerm_virtual_network.spoke1.name
  resource_group_name  = data.azurerm_resource_group.core-net.name
}

data "azurerm_private_dns_zone" "aks" {
  name                = "privatelink.${var.location}.azmk8s.io"
  resource_group_name = data.azurerm_resource_group.core-net.name
}

data "azurerm_resource_group" "core-platform" {
  name = "rg-lab-core-platform"
}
data "azurerm_key_vault" "platform_kv" {
  name                = "kv-ephwake-lab1"
  resource_group_name = data.azurerm_resource_group.core-platform.name
}

data "azurerm_user_assigned_identity" "vault_reader" {
  name                = "id-aks-vault-reader"
  resource_group_name = data.azurerm_resource_group.core-platform.name
}

data "azurerm_private_dns_zone" "vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = data.azurerm_resource_group.core-net.name
}

data "azurerm_application_security_group" "vault_pe" {
  name                = "asg-vault-pe"
  resource_group_name = data.azurerm_resource_group.core-net.name
}

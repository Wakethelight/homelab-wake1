resource "azurerm_subnet" "spoke1_aks" {
  name                 = "snet-spoke1-aks"
  resource_group_name  = data.azurerm_resource_group.net.name
  virtual_network_name = data.azurerm_virtual_network.spoke1.name
  address_prefixes     = ["10.61.3.0/24"]
}

resource "azurerm_network_security_group" "spoke1_aks" {
  name                = "nsg-spoke1-aks"
  location            = data.azurerm_resource_group.net.location
  resource_group_name = data.azurerm_resource_group.net.name
  tags                = module.tags.tags
}

resource "azurerm_subnet_network_security_group_association" "spoke1_aks" {
  subnet_id                 = azurerm_subnet.spoke1_aks.id
  network_security_group_id = azurerm_network_security_group.spoke1_aks.id
}

resource "azurerm_private_dns_zone" "aks" {
  name                = "privatelink.${var.location}.azmk8s.io"
  resource_group_name = data.azurerm_resource_group.net.name
  tags                = module.tags.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "aks_hub" {
  name                  = "link-aks-hub"
  resource_group_name   = data.azurerm_resource_group.net.name
  private_dns_zone_name = azurerm_private_dns_zone.aks.name
  virtual_network_id    = data.azurerm_virtual_network.hub.id
  tags                  = module.tags.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "aks_spoke1" {
  name                  = "link-aks-spoke1"
  resource_group_name   = data.azurerm_resource_group.net.name
  private_dns_zone_name = azurerm_private_dns_zone.aks.name
  virtual_network_id    = data.azurerm_virtual_network.spoke1.id
  tags                  = module.tags.tags
}

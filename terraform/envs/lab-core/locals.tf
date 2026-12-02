locals {
  hub_cidr    = "10.60.0.0/16"
  spoke1_cidr = "10.61.0.0/16"
}

locals {
  blob_zone_links = {
    hub    = azurerm_virtual_network.hub.id
    spoke1 = azurerm_virtual_network.spoke1.id
  }
}
# Private DNS for Private Link. Permanent: a zone has no hourly meter, only a small monthly fee
# per zone plus queries (ADR 0002). One zone per Private Link sub-resource type; blob first.

resource "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = module.rg_net.name
  tags                = module.tags.tags
}

# A zone only answers VNets that are LINKED to it. No link, no private answer.
locals {
  blob_zone_links = {
    hub    = azurerm_virtual_network.hub.id
    spoke1 = azurerm_virtual_network.spoke1.id
  }
}

resource "azurerm_private_dns_zone_virtual_network_link" "blob" {
  for_each = local.blob_zone_links

  name                  = "link-${each.key}"
  private_dns_zone_name = azurerm_private_dns_zone.blob.name
  resource_group_name   = module.rg_net.name
  virtual_network_id    = each.value
  registration_enabled  = false
  tags                  = module.tags.tags
}
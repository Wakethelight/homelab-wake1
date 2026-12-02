# Private Link exercise (Week 3). Everything here is ephemeral: the private endpoint bills by the
# hour (ADR 0002), and the storage account is only useful behind it.

module "rg_pl" {
  source = "../../modules/resource-group"

  name     = "rg-lab-eph-privatelink"
  location = var.location
  tags     = module.tags.tags
}

module "storage_pl" {
  source   = "../../modules/storage-account"
  name     = "sa${var.project}labpl1"
  rg_name  = module.rg_pl.name
  location = module.rg_pl.location
  tags     = module.tags.tags
}

resource "azurerm_private_endpoint" "pl_blob" {
  name                = "pe-${module.storage_pl.name}-blob"
  resource_group_name = module.rg_pl.name
  location            = module.rg_pl.location
  subnet_id           = data.azurerm_subnet.spoke1_pe.id
  tags                = module.tags.tags
  private_service_connection {
    name                           = "psc-blob"
    private_connection_resource_id = module.storage_pl.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [data.azurerm_private_dns_zone.blob.id]
  }
}
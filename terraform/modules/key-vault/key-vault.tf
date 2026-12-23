resource "azurerm_key_vault" "main" {
  name                = "kv-${var.name}"
  resource_group_name = var.rg_name

  location                      = var.location
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = var.rbac_authorization_enabled
  public_network_access_enabled = var.public_network_access_enabled
  soft_delete_retention_days    = 7
  purge_protection_enabled      = var.purge_protection_enabled # lab only: lets me delete and reuse the name
  tags                          = var.tags
}

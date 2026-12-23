# Permanent platform pieces that cost nothing (or cents) while idle, so they pass ADR 0002.
# They live here, not in lab-ephemeral, for two reasons:
#   1. A deleted Key Vault keeps its name reserved, which fights a nightly destroy.
#   2. The role assignment is written once, by a person. CI never needs the right to grant it.

module "rg_platform" {
  source = "../../modules/resource-group"

  name     = "rg-lab-core-platform"
  location = var.location
  tags     = module.tags.tags
}

# ---- Key Vault: private only, Azure RBAC only --------------------------------------------------
resource "azurerm_key_vault" "platform" {
  name                          = var.key_vault_name
  resource_group_name           = module.rg_platform.name
  location                      = module.rg_platform.location
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  public_network_access_enabled = false
  soft_delete_retention_days    = 7
  purge_protection_enabled      = false # lab only: lets me delete and reuse the name
  tags                          = module.tags.tags
}

# The identity an AKS pod borrows. The trust itself (the federated credential) is in
# lab-ephemeral, because every new cluster has a new OIDC issuer.
resource "azurerm_user_assigned_identity" "vault_reader" {
  name                = "id-aks-vault-reader"
  resource_group_name = module.rg_platform.name
  location            = module.rg_platform.location
  tags                = module.tags.tags
}

resource "azurerm_role_assignment" "vault_reader" {
  scope                = azurerm_key_vault.platform.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.vault_reader.principal_id
}

resource "azurerm_private_dns_zone" "vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = module.rg_net.name
  tags                = module.tags.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "vault" {
  for_each = local.blob_zone_links # same two VNets as the blob zone: hub and spoke1

  name                  = "link-vault-${each.key}"
  private_dns_zone_name = azurerm_private_dns_zone.vault.name
  resource_group_name   = module.rg_net.name
  virtual_network_id    = each.value
  registration_enabled  = false
  tags                  = module.tags.tags
}

# ---- Foundry: the model the triage agent asks --------------------------------------------------
# Pay per token, nothing while idle. Keys are off, so only Entra identities can call it.
# Public access stays on until Week 7, when the VPN and a private endpoint replace it.
resource "azurerm_cognitive_account" "foundry" {
  name                          = var.foundry_name
  resource_group_name           = module.rg_platform.name
  location                      = module.rg_platform.location
  kind                          = "AIServices"
  sku_name                      = "S0"
  custom_subdomain_name         = var.foundry_name
  local_auth_enabled            = false
  public_network_access_enabled = true
  tags                          = module.tags.tags
}

resource "azurerm_cognitive_deployment" "triage" {
  name                   = "triage" # the app uses this name, so the model can change under it
  cognitive_account_id   = azurerm_cognitive_account.foundry.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = var.triage_model.name
    version = var.triage_model.version
  }

  sku {
    name     = "DataZoneStandard" # processing stays inside the US data zone
    capacity = 20                 # thousands of tokens per minute: a rate limit, not a purchase
  }
}

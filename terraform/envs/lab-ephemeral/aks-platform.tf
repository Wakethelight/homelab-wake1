# Joins tonight's cluster to the permanent platform in lab-core: a private endpoint for the vault,
# and the trust that lets one Kubernetes ServiceAccount act as one managed identity.

resource "azurerm_private_endpoint" "vault" {
  name                = "pe-${data.azurerm_key_vault.platform_kv.name}"
  resource_group_name = module.rg_compute.name
  location            = module.rg_compute.location
  subnet_id           = data.azurerm_subnet.spoke1_pe.id
  tags                = module.tags.tags

  private_service_connection {
    name                           = "psc-vault"
    private_connection_resource_id = data.azurerm_key_vault.platform_kv.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [data.azurerm_private_dns_zone.vault.id]
  }
}

resource "azurerm_private_endpoint_application_security_group_association" "vault" {
  private_endpoint_id           = azurerm_private_endpoint.vault.id
  application_security_group_id = data.azurerm_application_security_group.vault_pe.id
}

resource "azurerm_federated_identity_credential" "vault_reader" {
  name                      = "fic-aks-lab-eph"
  user_assigned_identity_id = data.azurerm_user_assigned_identity.vault_reader.id
  issuer                    = azurerm_kubernetes_cluster.lab.oidc_issuer_url
  subject                   = "system:serviceaccount:platform:vault-reader"
  audience                  = ["api://AzureADTokenExchange"]
}

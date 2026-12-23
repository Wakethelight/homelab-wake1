# Who may talk to the private endpoint of the vault. The application security group is the label:
# lab-ephemeral puts the vault's private endpoint in it, and the rules follow the label, not an IP.

resource "azurerm_application_security_group" "vault_pe" {
  name                = "asg-vault-pe"
  resource_group_name = module.rg_net.name
  location            = module.rg_net.location
  tags                = module.tags.tags
}

resource "azurerm_network_security_group" "spoke1_pe" {
  name                = "nsg-spoke1-pe"
  resource_group_name = module.rg_net.name
  location            = module.rg_net.location
  tags                = module.tags.tags
}

resource "azurerm_network_security_rule" "vault_from_aks" {
  name                                       = "allow-aks-to-vault"
  resource_group_name                        = module.rg_net.name
  network_security_group_name                = azurerm_network_security_group.spoke1_pe.name
  priority                                   = 100
  direction                                  = "Inbound"
  access                                     = "Allow"
  protocol                                   = "Tcp"
  source_address_prefixes                    = azurerm_subnet.spoke1_aks.address_prefixes
  source_port_range                          = "*"
  destination_application_security_group_ids = [azurerm_application_security_group.vault_pe.id]
  destination_port_range                     = "443"
}

# Without this, the default AllowVnetInBound rule lets the whole hub and spoke in.
resource "azurerm_network_security_rule" "vault_deny_rest" {
  name                                       = "deny-rest-to-vault"
  resource_group_name                        = module.rg_net.name
  network_security_group_name                = azurerm_network_security_group.spoke1_pe.name
  priority                                   = 200
  direction                                  = "Inbound"
  access                                     = "Deny"
  protocol                                   = "*"
  source_address_prefix                      = "*"
  source_port_range                          = "*"
  destination_application_security_group_ids = [azurerm_application_security_group.vault_pe.id]
  destination_port_range                     = "*"
}

resource "azurerm_subnet_network_security_group_association" "spoke1_pe" {
  subnet_id                 = azurerm_subnet.spoke1_pe.id
  network_security_group_id = azurerm_network_security_group.spoke1_pe.id
}

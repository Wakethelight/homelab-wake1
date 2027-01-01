# The front door's network. The subnet and its rules are free, so they are permanent.
# The gateway itself bills by the hour and lives in lab-ephemeral.

resource "azurerm_subnet" "spoke1_agw" {
  name                 = "snet-spoke1-agw"
  resource_group_name  = module.rg_net.name
  virtual_network_name = azurerm_virtual_network.spoke1.name
  address_prefixes     = ["10.61.4.0/24"]
}

resource "azurerm_network_security_group" "spoke1_agw_nsg" {
  name                = "nsg-spoke1-agw"
  resource_group_name = module.rg_net.name
  location            = module.rg_net.location
  tags                = module.tags.tags
}

# ---- You write these three rules and the association (Session 2.3) ----
resource "azurerm_network_security_rule" "allow_web_from_internet" {
  name                         = "allow-web-from-internet"
  resource_group_name          = module.rg_net.name
  network_security_group_name  = azurerm_network_security_group.spoke1_agw_nsg.name
  direction                    = "Inbound"
  priority                     = 100
  access                       = "Allow"
  protocol                     = "Tcp"
  source_address_prefix        = "Internet"
  source_port_range            = "*"
  destination_address_prefixes = azurerm_subnet.spoke1_agw.address_prefixes
  destination_port_range       = "80"
}

resource "azurerm_network_security_rule" "allow_gateway_manager" {
  name                        = "allow-gateway-manager"
  resource_group_name         = module.rg_net.name
  network_security_group_name = azurerm_network_security_group.spoke1_agw_nsg.name
  direction                   = "Inbound"
  priority                    = 110
  access                      = "Allow"
  protocol                    = "Tcp"
  source_address_prefix       = "GatewayManager"
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_ranges     = ["65200-65535"]
}

resource "azurerm_network_security_rule" "allow_azure_load_balancer" {
  name                        = "allow-azure-load-balancer"
  resource_group_name         = module.rg_net.name
  network_security_group_name = azurerm_network_security_group.spoke1_agw_nsg.name
  direction                   = "Inbound"
  priority                    = 120
  access                      = "Allow"
  protocol                    = "*"
  source_address_prefix       = "AzureLoadBalancer"
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "*"
}

resource "azurerm_subnet_network_security_group_association" "gw_nsg_asc" {
  subnet_id                 = azurerm_subnet.spoke1_agw.id
  network_security_group_id = azurerm_network_security_group.spoke1_agw_nsg.id

  depends_on = [azurerm_network_security_rule.allow_azure_load_balancer, azurerm_network_security_rule.allow_web_from_internet, azurerm_network_security_rule.allow_gateway_manager]
}
# ---- The app behind the gateway: nothing else in the VNets may skip the front door -------------
resource "azurerm_network_security_rule" "aks_web_from_agw" {
  name                        = "allow-agw-to-web"
  resource_group_name         = module.rg_net.name
  network_security_group_name = azurerm_network_security_group.spoke1_aks.name
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_address_prefixes     = azurerm_subnet.spoke1_agw.address_prefixes
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "80"
}

# Without this, the default AllowVnetInBound rule lets the whole hub and spoke in.
resource "azurerm_network_security_rule" "aks_web_deny_rest" {
  name                        = "deny-rest-to-web"
  resource_group_name         = module.rg_net.name
  network_security_group_name = azurerm_network_security_group.spoke1_aks.name
  priority                    = 200
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "Tcp"
  source_address_prefix       = "VirtualNetwork"
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "80"
}

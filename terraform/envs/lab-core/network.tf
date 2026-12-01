locals {
  hub_cidr    = "10.60.0.0/16"
  spoke1_cidr = "10.61.0.0/16"
}

# ---- Hub ----------------------------------------------------------------------------------
resource "azurerm_virtual_network" "hub" {
  name                = "vnet-hub"
  location            = module.rg_net.location
  resource_group_name = module.rg_net.name
  address_space       = [local.hub_cidr]
  tags                = module.tags.tags
}

resource "azurerm_subnet" "hub_mgmt" {
  name                 = "snet-hub-mgmt"
  resource_group_name  = module.rg_net.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = ["10.60.1.0/24"]
}

# ---- Spoke 1 ------------------------------------------------------------------------------
resource "azurerm_virtual_network" "spoke1" {
  name                = "vnet-spoke1"
  location            = module.rg_net.location
  resource_group_name = module.rg_net.name
  address_space       = [local.spoke1_cidr]
  tags                = module.tags.tags
}

resource "azurerm_subnet" "spoke1_app" {
  name                 = "snet-spoke1-app"
  resource_group_name  = module.rg_net.name
  virtual_network_name = azurerm_virtual_network.spoke1.name
  address_prefixes     = ["10.61.1.0/24"]
}

resource "azurerm_subnet" "spoke1_pe" {
  name                              = "snet-spoke1-pe"
  resource_group_name               = module.rg_net.name
  virtual_network_name              = azurerm_virtual_network.spoke1.name
  address_prefixes                  = ["10.61.2.0/24"]
  private_endpoint_network_policies = "Disabled"
}
# ---- Peering: it is two one-way links; both must exist --------------------------------------
resource "azurerm_virtual_network_peering" "hub_to_spoke1" {
  name                         = "hub-to-spoke1"
  resource_group_name          = module.rg_net.name
  virtual_network_name         = azurerm_virtual_network.hub.name
  remote_virtual_network_id    = azurerm_virtual_network.spoke1.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "spoke1_to_hub" {
  name                         = "spoke1-to-hub"
  resource_group_name          = module.rg_net.name
  virtual_network_name         = azurerm_virtual_network.spoke1.name
  remote_virtual_network_id    = azurerm_virtual_network.hub.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

# ---- NSG on the spoke subnet ----------------------------------------------------------------
resource "azurerm_network_security_group" "spoke1_app" {
  name                = "nsg-spoke1-app"
  location            = module.rg_net.location
  resource_group_name = module.rg_net.name
  tags                = module.tags.tags

  security_rule {
    name                       = "allow-ssh-from-hub-mgmt"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "10.60.1.0/24"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "deny-inbound-internet"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "spoke1_app" {
  subnet_id                 = azurerm_subnet.spoke1_app.id
  network_security_group_id = azurerm_network_security_group.spoke1_app.id
}

# ---- UDR: send everything to the hub "appliance" ---------------------------------------------
# Route tables are free. Until an NVA answers at var.nva_ip, this route drops spoke traffic that
# leaves the VNet. That is fine for the Week 1 routing exercise. When the NVA exists (ephemeral),
# consider moving this route next to it so a destroyed NVA doesn't leave a black hole behind.
resource "azurerm_route_table" "spoke1" {
  name                          = "rt-spoke1"
  location                      = module.rg_net.location
  resource_group_name           = module.rg_net.name
  bgp_route_propagation_enabled = false
  tags                          = module.tags.tags

  route {
    name                   = "default-via-hub-nva"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.nva_ip
  }
}

resource "azurerm_subnet_route_table_association" "spoke1_app" {
  subnet_id      = azurerm_subnet.spoke1_app.id
  route_table_id = azurerm_route_table.spoke1.id
}

# These outputs document the "contract" that envs/lab-ephemeral relies on.
# lab-ephemeral looks these things up BY NAME with data sources, so if you rename
# one here, update the data sources there.

output "resource_group_name" {
  description = "Resource group holding the core network."
  value       = module.rg_net.name
}

output "hub_vnet_name" {
  description = "Hub VNet name."
  value       = azurerm_virtual_network.hub.name
}

output "spoke1_vnet_name" {
  description = "Spoke 1 VNet name."
  value       = azurerm_virtual_network.spoke1.name
}

output "spoke1_app_subnet_name" {
  description = "Subnet for spoke 1 workloads."
  value       = azurerm_subnet.spoke1_app.name
}

output "spoke1_app_subnet_id" {
  description = "Subnet ID for spoke 1 workloads."
  value       = azurerm_subnet.spoke1_app.id
}

output "spoke1_pe_subnet_name" {
  description = "Subnet for spoke 1 PE."
  value       = azurerm_subnet.spoke1_pe.name
}

output "private_dns_zone_name" {
  description = "Private DNS zone name."
  value       = azurerm_private_dns_zone.blob.name
}

output "foundry_endpoint" {
  description = "Endpoint for the triage agent's Secret."
  value       = "https://${azurerm_cognitive_account.foundry.custom_subdomain_name}.openai.azure.com"
}

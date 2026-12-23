output "test_vm_name" {
  description = "Name of the spoke 1 test VM."
  value       = module.vm_spoke1_test.name
}

output "test_vm_private_ip" {
  description = "Private IP of the spoke 1 test VM."
  value       = module.vm_spoke1_test.private_ip_address
}

output "private_link_storage_account" {
  value       = module.storage_pl.name
  description = "Name of the storage account that sits behind the private endpoint."
}

output "private_endpoint_ip" {
  value       = azurerm_private_endpoint.pl_blob.private_service_connection[0].private_ip_address
  description = "IP of the private endpoint."
}

output "aks_name" {
  value = azurerm_kubernetes_cluster.lab.name
}

output "aks_private_fqdn" {
  value = azurerm_kubernetes_cluster.lab.private_fqdn
}

output "vault_private_endpoint_ip" {
  description = "What the vault's name should resolve to inside the VNets."
  value       = azurerm_private_endpoint.vault.private_service_connection[0].private_ip_address
}

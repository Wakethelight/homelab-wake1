output "test_vm_name" {
  description = "Name of the spoke 1 test VM."
  value       = module.vm_spoke1_test.name
}

output "test_vm_private_ip" {
  description = "Private IP of the spoke 1 test VM."
  value       = module.vm_spoke1_test.private_ip_address
}

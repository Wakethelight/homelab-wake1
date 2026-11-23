# linux-vm

One private Linux VM: NIC, VM, optional nightly shutdown. No public IP by design (reach it with `az vm run-command` or from the hub).

Reuse it for the test VM now and a small NVA later:

```hcl
# Test VM
module "vm_spoke1_test" {
  source               = "../../modules/linux-vm"
  name                 = "vm-spoke1-test"
  resource_group_name  = module.rg_compute.name
  location             = module.rg_compute.location
  subnet_id            = data.azurerm_subnet.spoke1_app.id
  admin_ssh_public_key = var.admin_ssh_public_key
  auto_shutdown_time   = "2100"
  tags                 = module.tags.tags
}

# Later, an NVA: same module, three extra inputs
#   private_ip_address    = "10.60.1.4"
#   ip_forwarding_enabled = true
#   custom_data           = file("${path.module}/nva-cloud-init.yaml")
```

Inputs worth knowing: `size`, `image`, `private_ip_address`, `ip_forwarding_enabled`, `custom_data`, `auto_shutdown_time`. See `variables.tf` for all of them and their defaults.

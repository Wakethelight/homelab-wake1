# lab-ephemeral: things that bill by the hour or only matter during a session.
# Applied by hand (the terraform-lab-dispatch workflow) and destroyed on a schedule.
# Everything here depends on envs/lab-core already being applied.

module "tags" {
  source = "../../modules/tags"

  project         = "azure-lab"
  env             = "lab"
  owner           = var.owner
  lifecycle_class = "ephemeral"
}

module "rg_compute" {
  source = "../../modules/resource-group"

  name     = "rg-lab-eph-compute"
  location = var.location
  tags     = module.tags.tags
}

# The contract with lab-core: these names must match what lab-core creates (see its outputs.tf).
# A rename there breaks the plan here, loudly. That is the point of looking things up by name.

module "vm_spoke1_test" {
  source = "../../modules/linux-vm"

  name                 = "vm-spoke1-test"
  resource_group_name  = module.rg_compute.name
  location             = module.rg_compute.location
  subnet_id            = data.azurerm_subnet.spoke1_app.id
  admin_ssh_public_key = var.admin_ssh_public_key
  auto_shutdown_time   = "2100"
  tags                 = module.tags.tags
}

module "vm_hub_nva" {
  source = "../../modules/linux-vm"

  name                  = "vm-hub-nva"
  resource_group_name   = module.rg_compute.name
  location              = module.rg_compute.location
  subnet_id             = data.azurerm_subnet.hub_mgmt.id
  admin_ssh_public_key  = var.admin_ssh_public_key
  private_ip_address    = var.vm_hub_nva_private_ip
  auto_shutdown_time    = "2100"
  ip_forwarding_enabled = true
  tags                  = module.tags.tags

  custom_data = <<-EOT
    #cloud-config
    write_files:
      - path: /etc/sysctl.d/99-nva.conf
        content: |
          net.ipv4.ip_forward = 1
    runcmd:
      - sysctl --system
      - iptables -t nat -A POSTROUTING -s 10.61.1.0/24 -o eth0 -j MASQUERADE
  EOT
}


resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-aks-lab-eph"
  resource_group_name = module.rg_compute.name
  location            = module.rg_compute.location
  tags                = module.tags.tags
}

resource "azurerm_role_assignment" "aks_subnet" {
  scope                = data.azurerm_subnet.spoke1_aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_role_assignment" "aks_dns_zone" {
  scope                = data.azurerm_private_dns_zone.aks.id
  role_definition_name = "Private DNS Zone Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "lab" {
  name                       = "aks-lab-eph"
  resource_group_name        = module.rg_compute.name
  location                   = module.rg_compute.location
  dns_prefix_private_cluster = "aks-lab-eph"
  kubernetes_version         = var.aks_kubernetes_version
  sku_tier                   = "Free"
  private_cluster_enabled    = true
  private_dns_zone_id        = data.azurerm_private_dns_zone.aks.id
  local_account_disabled     = true
  oidc_issuer_enabled        = true
  workload_identity_enabled  = true
  tags                       = module.tags.tags

  # Week 5: Gatekeeper rules from Azure Policy, and Key Vault secrets as files in pods.
  azure_policy_enabled = true

  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  default_node_pool {
    name            = "system"
    vm_size         = var.aks_vm_size
    node_count      = 1
    vnet_subnet_id  = data.azurerm_subnet.spoke1_aks.id
    os_disk_size_gb = 32
    tags            = module.tags.tags

    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 0
      node_soak_duration_in_minutes = 0
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = false
    admin_group_object_ids = [var.aks_admin_group_object_id]
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.245.0.0/16"
    dns_service_ip      = "10.245.0.10"
    outbound_type       = var.aks_outbound_type
    load_balancer_sku   = "standard"
  }

  depends_on = [
    azurerm_role_assignment.aks_subnet,
    azurerm_role_assignment.aks_dns_zone,
  ]
}

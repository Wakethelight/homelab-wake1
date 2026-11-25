data "azurerm_storage_account" "tfstate" {
  name                = var.tfstate_storage_account
  resource_group_name = var.tfstate_resource_group
}

resource "azurerm_resource_policy_exemption" "tfstate_public_network" {
  name                            = "tfstate-public-network-waiver"
  resource_id                     = data.azurerm_storage_account.tfstate.id
  policy_assignment_id            = azurerm_subscription_policy_assignment.lab_baseline.id
  policy_definition_reference_ids = ["storageNoPublicNetwork"]
  exemption_category              = "Waiver"
  display_name                    = "State storage must stay reachable from Github-hosted runners"
  description                     = "Revisit when CI can reach state privately (self hosted runner or private endpoint)"
  expires_on                      = "2027-03-01T00:00:00Z "
}
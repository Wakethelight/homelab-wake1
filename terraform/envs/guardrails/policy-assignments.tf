resource "azurerm_subscription_policy_assignment" "allowed_locations" {
  name                 = "lab-allowed-locations"
  display_name         = "lab: allowed locations"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = data.azurerm_policy_definition_built_in.allowed_locatiions.id
  enforce              = var.policy_enforce

  parameters = jsonencode({
    listOfAllowedLocations = {
      value = var.allowed_locations
    }
  })
  non_compliance_message {
    content = "Lab policy: create resources only in ${join(", ", var.allowed_locations)}."
  }
}
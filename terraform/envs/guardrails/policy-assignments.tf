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

resource "azurerm_subscription_policy_assignment" "lab_baseline" {
  name                 = "lab-baseline"
  display_name         = "lab: baseline guardrails"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.lab_baseline.id
  enforce              = var.policy_enforce

  parameters = jsonencode({
    requiredTagName = { value = var.required_tag_name }
  })

  non_compliance_message {
    content = "Lab baseline: resource groups need '${var.required_tag_name}' and lifecycle = ephemeral or permanent; storage accounts must disable public network access and require HTTPS."
  }
}
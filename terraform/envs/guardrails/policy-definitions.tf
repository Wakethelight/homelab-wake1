# data.azurerm_subscription.current is used in main.tf, so not repeated here

# built-in definitions, looked up by display name so no GUID are hard coded

data "azurerm_policy_definition_built_in" "allowed_locatiions" {
  display_name = "Allowed locations"
}
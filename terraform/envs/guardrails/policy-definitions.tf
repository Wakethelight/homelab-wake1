# data.azurerm_subscription.current is used in main.tf, so not repeated here

# built-in definitions, looked up by display name so no GUID are hard coded

data "azurerm_policy_definition_built_in" "allowed_locatiions" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition_built_in" "require_tag_rg" {
  display_name = "Require a tag on resource groups"
}

data "azurerm_policy_definition_built_in" "storage_secure_transfer" {
  display_name = "Secure transfer to storage accounts should be enabled"
}

data "azurerm_policy_set_definition" "nist_800_53_r5" {
  display_name = "NIST SP 800-53 Rev. 5"
}
resource "azurerm_policy_definition" "storage_no_public_network" {
  name         = "lab-storage-no-public-network"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "lab: Storage accounts must disable public network access"
  description  = "Denies (or audits) storage accounts that allow public network access."
  metadata     = jsonencode({ category = "Storage", version = "1.0.0" })

  policy_rule = file("${path.module}/../../policies/definitions/storage-no-public-network.rules.json")
  parameters  = file("${path.module}/../../policies/definitions/storage-no-public-network.parameters.json")
}



resource "azurerm_policy_definition" "rg_lifecycle_tag" {
  name         = "lab-rg-lifecycle-tag"
  policy_type  = "Custom"
  mode         = "All"
  display_name = "lab: Resource groups must have a valid lifecycle tag"
  description  = "Resource groups must carry lifecycle = ephemeral or permanent."
  metadata     = jsonencode({ category = "Tags", version = "1.0.0" })

  policy_rule = file("${path.module}/../../policies/definitions/rg-lifecycle-tag.rules.json")
  parameters  = file("${path.module}/../../policies/definitions/rg-lifecycle-tag.parameters.json")
}

resource "azurerm_policy_set_definition" "lab_baseline" {
  name         = "lab-baseline"
  policy_type  = "Custom"
  display_name = "lab: baseline guardrails"
  description  = "Tag hygiene and storage hardening for the lab subscription."
  metadata     = jsonencode({ category = "Lab", version = "1.0.0" })

  parameters = jsonencode({
    requiredTagName = {
      type     = "String"
      metadata = { displayName = "Required tag name" }
    }
  })

  policy_definition_reference {
    reference_id         = "requireTagOnRg"
    policy_definition_id = data.azurerm_policy_definition_built_in.require_tag_rg.id
    parameter_values = jsonencode({
      tagName = { value = "[parameters('requiredTagName')]" }
    })
  }

  policy_definition_reference {
    reference_id         = "lifecycleTagOnRg"
    policy_definition_id = azurerm_policy_definition.rg_lifecycle_tag.id
  }

  policy_definition_reference {
    reference_id         = "storageNoPublicNetwork"
    policy_definition_id = azurerm_policy_definition.storage_no_public_network.id
  }

  policy_definition_reference {
    reference_id         = "storageSecureTransfer"
    policy_definition_id = data.azurerm_policy_definition_built_in.storage_secure_transfer.id
    parameter_values = jsonencode({
      effect = { value = "Deny" }
    })
  }
}


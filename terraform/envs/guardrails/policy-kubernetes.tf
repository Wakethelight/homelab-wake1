# Guardrails inside AKS clusters. Azure Policy turns these into Gatekeeper rules on every cluster
# that runs the policy add-on. They cost nothing and wait here while no cluster exists.

data "azurerm_policy_definition_built_in" "k8s_no_privileged" {
  display_name = "Kubernetes cluster should not allow privileged containers"
}

data "azurerm_policy_definition_built_in" "k8s_resource_limits" {
  display_name = "Kubernetes cluster containers CPU and memory resource limits should not exceed the specified limits"
}

data "azurerm_policy_definition_built_in" "k8s_allowed_images" {
  display_name = "Kubernetes cluster containers should only use allowed images"
}

locals {
  # The built-in defaults plus aks-command, where "az aks command invoke" starts its helper pod.
  # Leave that one out and the policy locks me out of my own private cluster.
  k8s_excluded_namespaces = [
    "kube-system",
    "gatekeeper-system",
    "azure-arc",
    "azure-extensions-usage-system",
    "aks-command",
  ]
}

resource "azurerm_policy_set_definition" "aks_baseline" {
  name         = "lab-aks-baseline"
  policy_type  = "Custom"
  display_name = "lab: AKS workload baseline"
  description  = "No privileged containers, limits required, images only from trusted registries."
  metadata     = jsonencode({ category = "Kubernetes", version = "1.0.0" })

  policy_definition_reference {
    reference_id         = "noPrivileged"
    policy_definition_id = data.azurerm_policy_definition_built_in.k8s_no_privileged.id
    parameter_values = jsonencode({
      effect             = { value = "Deny" }
      excludedNamespaces = { value = local.k8s_excluded_namespaces }
    })
  }

  policy_definition_reference {
    reference_id         = "resourceLimits"
    policy_definition_id = data.azurerm_policy_definition_built_in.k8s_resource_limits.id
    parameter_values = jsonencode({
      effect             = { value = "Deny" }
      excludedNamespaces = { value = local.k8s_excluded_namespaces }
      cpuLimit           = { value = "1000m" }
      memoryLimit        = { value = "1Gi" }
    })
  }

  policy_definition_reference {
    reference_id         = "allowedImages"
    policy_definition_id = data.azurerm_policy_definition_built_in.k8s_allowed_images.id
    parameter_values = jsonencode({
      effect                      = { value = "Deny" }
      excludedNamespaces          = { value = local.k8s_excluded_namespaces }
      allowedContainerImagesRegex = { value = "^(mcr\\.microsoft\\.com|ghcr\\.io/wakethelight)/.+$" }
    })
  }
}

resource "azurerm_subscription_policy_assignment" "aks_baseline" {
  name                 = "lab-aks-baseline"
  display_name         = "lab: AKS workload baseline"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.aks_baseline.id
  enforce              = var.policy_enforce
}

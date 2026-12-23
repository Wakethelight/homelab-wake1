variable "subscription_id" {
  description = "Azure subscription ID for the lab."
  type        = string
}

variable "location" {
  description = "Azure region. Keep it a variable so the same code can move to another cloud/region later."
  type        = string
  default     = "eastus"
}

variable "owner" {
  description = "Value of the 'owner' tag."
  type        = string
  default     = "lab"
}

variable "admin_ssh_public_key" {
  description = "Full public key line for the test VM's admin user. In CI this comes from the ADMIN_SSH_PUBLIC_KEY repo variable."
  type        = string
}

variable "project" {
  description = "Project name."
  type        = string
  default     = "ephwake"
}

variable "vm_hub_nva_private_ip" {
  description = "Private IP address for the hub NVA VM."
  type        = string
  default     = "10.60.1.4"
}

variable "aks_admin_group_object_id" {
  type        = string
  description = "Object ID of the Entra group that gets cluster-admin on the AKS cluster."
}

variable "aks_kubernetes_version" {
  type        = string
  default     = "1.36.5"
  description = "AKS Kubernetes version, pinned from az aks get-versions on 2026-12-08."
}

variable "aks_vm_size" {
  type        = string
  default     = "Standard_D4as_v6"
  description = "VM size for the single system node."
}

variable "aks_outbound_type" {
  type        = string
  default     = "loadBalancer"
  description = "AKS egress type. loadBalancer is Option A in ADR 0004. userDefinedRouting is Option B and needs a route table on the AKS subnet first."

  validation {
    condition     = contains(["loadBalancer", "userDefinedRouting"], var.aks_outbound_type)
    error_message = "aks_outbound_type must be loadBalancer or userDefinedRouting."
  }
}

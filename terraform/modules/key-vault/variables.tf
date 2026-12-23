variable "name" {
  description = "Key Vault name."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "tags" {
  description = "Tags for the group. Must include lifecycle = ephemeral or permanent (use the tags module)."
  type        = map(string)

  validation {
    condition     = contains(["ephemeral", "permanent"], lookup(var.tags, "lifecycle", ""))
    error_message = "tags must include lifecycle = \"ephemeral\" or \"permanent\". Build them with the tags module."
  }
}

variable "rg_name" {
  description = "Resource group name."
  type        = string
}
variable "public_network_access_enabled" {
  type    = bool
  default = false
}

variable "rbac_authorization_enabled" {
  type    = bool
  default = true
}

variable "purge_protection_enabled" {
  description = "Enable purge protection for the Key Vault."
  type        = bool
  default     = false
}

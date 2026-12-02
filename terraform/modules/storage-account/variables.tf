variable "name" {
  description = "storage account name."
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

variable "allow_nested_items_to_be_public" {
  type    = bool
  default = false
}

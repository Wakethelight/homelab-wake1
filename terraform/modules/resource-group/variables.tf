variable "name" {
  description = "Resource group name."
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

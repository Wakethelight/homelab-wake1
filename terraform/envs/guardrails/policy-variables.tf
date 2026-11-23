variable "allowed_locations" {
  description = "List of allowed regions for resource deployment."
  type        = list(string)
  default     = ["eastus", "eastus2"]
}

variable "required_tag_names" {
  description = "List of required tag names for resources."
  type        = list(string)
  default     = ["Environment", "Owner", "Project"]
}

variable "policy_enforce" {
  type        = bool
  description = "false = report only (DoNotEnforce), true = enforce (Deny)"
  default     = false
}
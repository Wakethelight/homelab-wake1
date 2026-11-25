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
  default     = true
}

variable "tfstate_resource_group" {
  description = "Name of the resource group for storing Terraform state."
  type        = string
}
variable "tfstate_storage_account" {
  description = "Name of the storage account for storing Terraform state."
  type        = string
}
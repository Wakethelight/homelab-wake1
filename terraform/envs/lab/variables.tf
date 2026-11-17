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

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

variable "nva_ip" {
  description = "Address the spoke's default route points at. Nothing answers here until an NVA exists, so spoke traffic to the internet is dropped (on purpose, for now)."
  type        = string
  default     = "10.60.1.4"
}

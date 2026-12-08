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

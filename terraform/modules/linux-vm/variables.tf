variable "name" {
  description = "VM name. The NIC is named nic-<name>."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the VM and its NIC."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "subnet_id" {
  description = "Subnet the NIC attaches to."
  type        = string
}

variable "tags" {
  description = "Tags for the VM, NIC and shutdown schedule."
  type        = map(string)
}

variable "admin_ssh_public_key" {
  description = "Full public key line, for example: ssh-ed25519 AAAA... comment"
  type        = string

  validation {
    condition     = can(regex("^ssh-(ed25519|rsa) AAAA", trimspace(var.admin_ssh_public_key)))
    error_message = "Use the whole .pub line, starting with ssh-ed25519 or ssh-rsa. A bare AAAA... fragment will not work."
  }
}

variable "size" {
  description = "VM size. If you get SkuNotAvailable, list sizes with: az vm list-skus -l <region> --size Standard_B -o table"
  type        = string
  default     = "Standard_B1s"
}

variable "admin_username" {
  description = "Admin user name."
  type        = string
  default     = "labadmin"
}

variable "os_disk_storage_type" {
  description = "OS disk SKU."
  type        = string
  default     = "Standard_LRS"
}

variable "image" {
  description = "Marketplace image."
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

variable "private_ip_address" {
  description = "Static private IP. null means dynamic. An NVA needs a fixed address so routes can point at it."
  type        = string
  default     = null
}

variable "ip_forwarding_enabled" {
  description = "Set true when the VM is a router or NVA that forwards other hosts' traffic."
  type        = bool
  default     = false
}

variable "custom_data" {
  description = "Plain-text cloud-init. The module base64-encodes it."
  type        = string
  default     = null
}

variable "auto_shutdown_time" {
  description = "Daily shutdown time as HHmm, for example \"2100\". null means no schedule. A stopped (deallocated) VM stops billing for compute; disks and IPs still bill."
  type        = string
  default     = null
}

variable "auto_shutdown_timezone" {
  description = "Windows time zone name for the shutdown time."
  type        = string
  default     = "Eastern Standard Time"
}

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

variable "foundry_name" {
  description = "Globally unique. Becomes https://<name>.openai.azure.com."
  type        = string
  default     = "aif-ephwake-lab1"
}

variable "triage_model" {
  description = "Model behind the 'triage' deployment, pinned. Checked for East US on 2026-12-22."
  type = object({
    name    = string
    version = string
  })
  default = {
    name    = "gpt-5.6-luna"
    version = "2026-07-09"
  }
}

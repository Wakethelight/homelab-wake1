variable "project" {
  description = "Value of the 'project' tag."
  type        = string
}

variable "env" {
  description = "Value of the 'env' tag, for example lab."
  type        = string
}

variable "owner" {
  description = "Value of the 'owner' tag."
  type        = string
}

# The input is called lifecycle_class because Terraform reserves the name "lifecycle"
# for module inputs. The tag KEY is still "lifecycle".
variable "lifecycle_class" {
  description = "ephemeral = may be destroyed on a schedule. permanent = stays up."
  type        = string

  validation {
    condition     = contains(["ephemeral", "permanent"], var.lifecycle_class)
    error_message = "lifecycle_class must be \"ephemeral\" or \"permanent\"."
  }
}

variable "extra_tags" {
  description = "Any additional tags to merge in."
  type        = map(string)
  default     = {}
}

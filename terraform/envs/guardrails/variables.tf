variable "subscription_id" {
  description = "Azure subscription ID for the lab."
  type        = string
}

variable "monthly_budget" {
  description = "Monthly budget in USD. Alerts fire at 50% and 80% actual, and 100% forecasted."
  type        = number
  default     = 150
}

variable "budget_alert_emails" {
  description = "Who gets the budget alert emails."
  type        = list(string)

  validation {
    condition     = length(var.budget_alert_emails) > 0
    error_message = "Provide at least one email address."
  }
}

variable "budget_start_date" {
  description = "First day of a month, RFC 3339. Use the current month when you first apply."
  type        = string
  default     = "2026-11-01T00:00:00Z"
}

variable "required_tag_name" {
  description = "Tag name required on resource groups."
  type        = string
  default     = "lifecycle"
}

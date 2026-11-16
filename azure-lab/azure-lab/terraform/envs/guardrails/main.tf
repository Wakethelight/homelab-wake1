# Guardrails live in their own state so `terraform destroy` in envs/lab never removes them.

data "azurerm_subscription" "current" {}

resource "azurerm_consumption_budget_subscription" "lab" {
  name            = "budget-azure-lab"
  subscription_id = data.azurerm_subscription.current.id
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  time_period {
    start_date = var.budget_start_date
  }

  dynamic "notification" {
    for_each = [
      { threshold = 50, type = "Actual" },
      { threshold = 80, type = "Actual" },
      { threshold = 100, type = "Forecasted" },
    ]
    content {
      enabled        = true
      threshold      = notification.value.threshold
      threshold_type = notification.value.type
      operator       = "GreaterThan"
      contact_emails = var.budget_alert_emails
    }
  }

  lifecycle {
    # Azure may adjust the end date; don't fight it.
    ignore_changes = [time_period]
  }
}

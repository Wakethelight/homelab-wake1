output "tags" {
  description = "The standard tag map. Pass it to every resource and resource group."
  value = merge(var.extra_tags, {
    "project"   = var.project
    "env"       = var.env
    "owner"     = var.owner
    "lifecycle" = var.lifecycle_class
  })
}

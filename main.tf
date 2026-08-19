locals {
  # A data export rule is an ARM child of the workspace, so its resource group is the workspace's.
  # Deriving it means the caller passes one id rather than an id and a name that must agree.
  resource_group_name = split("/", var.workspace_id)[4]

  # Rules whose destination is an Event Hubs NAMESPACE rather than a specific event hub. Those are
  # the ones that fan out into one auto-created hub per table, so they are the ones the namespace
  # tier's hub limit applies to.
  namespace_destination_rules = {
    for name, rule in var.data_export_rules : name => rule
    if can(regex("(?i)/providers/Microsoft\\.EventHub/namespaces/[^/]+$", rule.destination_resource_id))
  }
}

# Continuous export of whole tables as the data arrives. Enabling is the module's default; see the
# variable for why that differs from the provider's.
resource "azurerm_log_analytics_data_export_rule" "this" {
  for_each = var.data_export_rules

  resource_group_name = local.resource_group_name

  name                    = each.key
  workspace_resource_id   = var.workspace_id
  destination_resource_id = each.value.destination_resource_id
  table_names             = each.value.table_names
  enabled                 = each.value.enabled
}

# Plan and retention on tables that already exist. This resource never creates or deletes a table,
# and removing an entry reverts the table to the workspace default retention.
resource "azurerm_log_analytics_workspace_table" "this" {
  for_each = var.table_plans

  workspace_id = var.workspace_id

  name                    = each.key
  plan                    = each.value.plan
  retention_in_days       = each.value.retention_in_days
  total_retention_in_days = each.value.total_retention_in_days
}

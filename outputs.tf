output "data_export_rules" {
  description = "The full data export rule objects, keyed by rule name."
  value       = azurerm_log_analytics_data_export_rule.this
}

output "data_export_rule_ids" {
  description = "Map of rule name to its resource id."
  value       = { for name, rule in azurerm_log_analytics_data_export_rule.this : name => rule.id }
}

output "data_export_rule_export_ids" {
  description = "Map of rule name to the export_rule_id Azure allocates, which is the identifier that appears in the destination's own diagnostics rather than the ARM id."
  value       = { for name, rule in azurerm_log_analytics_data_export_rule.this : name => rule.export_rule_id }
}

output "exported_tables" {
  description = "Every table covered by an enabled export rule, deduplicated and sorted. The answer to 'is this table leaving the workspace', which is otherwise a read of every rule."
  value = sort(distinct(flatten([
    for rule in var.data_export_rules : tolist(rule.table_names) if rule.enabled
  ])))
}

output "event_hub_names" {
  description = "The event hub Azure auto-creates for each table exported to an Event Hubs namespace, keyed by rule name. Azure names them am-<TableName>, and a consumer such as a Splunk add-on needs these exact names to subscribe."
  value = {
    for name, rule in local.namespace_destination_rules :
    name => sort([for table in rule.table_names : "am-${table}"])
  }
}

output "table_plans" {
  description = "The full table setting objects, keyed by table name."
  value       = azurerm_log_analytics_workspace_table.this
}

output "table_plan_ids" {
  description = "Map of table name to its resource id."
  value       = { for name, table in azurerm_log_analytics_workspace_table.this : name => table.id }
}

output "basic_plan_tables" {
  description = "Tables this module puts on the Basic plan, sorted. Worth asserting against in a downstream check, because a Basic table cannot be read by a scheduled alert rule."
  value       = local.basic_plan_tables
}

output "resource_group_name" {
  description = "The resource group derived from workspace_id, which is where the export rules are created."
  value       = local.resource_group_name
}

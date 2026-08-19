output "data_export_rule_ids" {
  description = "Map of rule name to its resource id."
  value       = module.data_export.data_export_rule_ids
}

output "exported_tables" {
  description = "Every table covered by an enabled export rule, deduplicated and sorted."
  value       = module.data_export.exported_tables
}

output "event_hub_names" {
  description = "Auto-created event hub names per rule. Empty here, because this example targets a named event hub rather than a namespace."
  value       = module.data_export.event_hub_names
}

output "table_plan_ids" {
  description = "Map of table name to its resource id."
  value       = module.data_export.table_plan_ids
}

output "basic_plan_tables" {
  description = "Tables on the Basic plan, which no scheduled alert rule can read."
  value       = module.data_export.basic_plan_tables
}

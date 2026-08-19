output "table_plan_ids" {
  description = "Map of table name to its resource id."
  value       = module.data_export.table_plan_ids
}

output "exported_tables" {
  description = "Tables leaving the workspace. Empty here, since this example configures no export rule."
  value       = module.data_export.exported_tables
}

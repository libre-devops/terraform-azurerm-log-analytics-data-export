# Exports that run, and tables that analytics rules can read. In an HCP Terraform or Terraform Enterprise policy
# set, these check every azurerm_log_analytics_data_export_rule and azurerm_log_analytics_workspace_table in a
# plan, whichever module or resource block they come from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_log_analytics_data_export_rule" "export_is_running" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.enabled == true
    error_message = "Set enabled to true, so that the tables really leave the workspace. The provider creates the rule switched off when enabled is left out. Ignore this while an export is paused on purpose."
  }
}

resource_policy "azurerm_log_analytics_workspace_table" "table_on_analytics_plan" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.plan == "Analytics"
    error_message = "Set plan to Analytics, so that Microsoft Sentinel analytics rules can read the table. Ignore this once you have checked that no rule reads it (basic_plan_acknowledged in the Libre DevOps module)."
  }
}

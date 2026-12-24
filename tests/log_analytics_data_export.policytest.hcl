policytest {
  targets = ["log_analytics_data_export.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "azurerm_log_analytics_data_export_rule" "module_defaults" {
  attrs = {
    enabled = true
  }
}

resource "azurerm_log_analytics_data_export_rule" "switched_off" {
  expect_failure = true
  attrs = {
    enabled = false
  }
}

# Left out, the provider creates the rule switched off.
resource "azurerm_log_analytics_data_export_rule" "enabled_not_set" {
  expect_failure = true
  attrs = {
    enabled = null
  }
}

# What the module builds when only the required inputs are given.
resource "azurerm_log_analytics_workspace_table" "module_defaults" {
  attrs = {
    plan = "Analytics"
  }
}

resource "azurerm_log_analytics_workspace_table" "basic_plan" {
  expect_failure = true
  attrs = {
    plan = "Basic"
  }
}

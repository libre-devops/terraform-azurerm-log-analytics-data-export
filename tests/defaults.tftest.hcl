# Plan-time tests for the module. The azurerm provider is mocked, so no credentials, no features
# block, and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.OperationalInsights/workspaces/log-ldo-uks-tst-soc"
}


# ---------------------------------------------------------------------------------------------
# Defaults. Both inputs are optional, so a bare call is valid and touches nothing.
# ---------------------------------------------------------------------------------------------
run "bare_call_creates_nothing" {
  command = plan

  assert {
    condition     = length(azurerm_log_analytics_data_export_rule.this) == 0
    error_message = "A bare call should create no export rules."
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace_table.this) == 0
    error_message = "A bare call should change no table settings."
  }

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-soc"
    error_message = "The resource group should be derived from the workspace id rather than asked for separately."
  }
}

run "rejects_a_workspace_id_that_is_not_a_workspace" {
  command = plan

  variables {
    workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc"
  }

  expect_failures = [var.workspace_id]
}

# ---------------------------------------------------------------------------------------------
# Export rules.
# ---------------------------------------------------------------------------------------------
run "export_rule_defaults_to_enabled_and_derives_its_resource_group" {
  command = plan

  variables {
    data_export_rules = {
      "siem-forward" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem"
        table_names             = ["SecurityEvent", "SigninLogs"]
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_data_export_rule.this["siem-forward"].enabled == true
    error_message = "A declared export rule should default to enabled; the provider's own default of false silently exports nothing."
  }

  assert {
    condition     = azurerm_log_analytics_data_export_rule.this["siem-forward"].resource_group_name == "rg-ldo-uks-tst-soc"
    error_message = "The rule's resource group should come from the workspace id, because a data export rule is an ARM child of the workspace."
  }

  assert {
    condition     = azurerm_log_analytics_data_export_rule.this["siem-forward"].workspace_resource_id == var.workspace_id
    error_message = "The rule should hang off the workspace it was given."
  }

  assert {
    condition     = output.exported_tables == tolist(["SecurityEvent", "SigninLogs"])
    error_message = "exported_tables should list every table leaving the workspace, deduplicated and sorted."
  }
}

run "exported_tables_ignores_disabled_rules_and_deduplicates" {
  command = plan

  variables {
    data_export_rules = {
      "archive" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = ["SecurityEvent", "Heartbeat"]
      }
      "siem-forward" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem"
        table_names             = ["SecurityEvent", "SigninLogs"]
      }
      "paused" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive002"
        table_names             = ["AzureActivity"]
        enabled                 = false
      }
    }
  }

  assert {
    condition     = output.exported_tables == tolist(["Heartbeat", "SecurityEvent", "SigninLogs"])
    error_message = "A table in two rules should appear once, and a table only in a disabled rule should not appear at all."
  }
}

run "namespace_destination_predicts_the_auto_created_event_hub_names" {
  command = plan

  variables {
    data_export_rules = {
      "siem-forward" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc"
        table_names             = ["SecurityEvent", "SigninLogs"]
      }
      "archive" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = ["Heartbeat"]
      }
    }
  }

  assert {
    condition     = output.event_hub_names["siem-forward"] == tolist(["am-SecurityEvent", "am-SigninLogs"])
    error_message = "A namespace destination auto-creates one hub per table named am-<TableName>, and a consumer needs those exact names."
  }

  assert {
    condition     = !can(output.event_hub_names["archive"])
    error_message = "A storage account destination creates no event hubs, so it should not appear in the map."
  }
}

run "rejects_more_than_ten_rules" {
  command = plan

  variables {
    data_export_rules = {
      "rule-01" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001", table_names = ["Heartbeat"] }
      "rule-02" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-03" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc", table_names = ["Heartbeat"] }
      "rule-04" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-05" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-06" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-07" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-08" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-09" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-10" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
      "rule-11" = { destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem", table_names = ["Heartbeat"] }
    }
  }

  expect_failures = [var.data_export_rules]
}

run "rejects_two_rules_sharing_a_storage_account" {
  command = plan

  variables {
    data_export_rules = {
      "archive-security" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = ["SecurityEvent"]
      }
      "archive-activity" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = ["AzureActivity"]
      }
    }
  }

  expect_failures = [var.data_export_rules]
}

run "allows_two_rules_sharing_an_event_hub" {
  command = plan

  variables {
    data_export_rules = {
      "forward-security" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem"
        table_names             = ["SecurityEvent"]
      }
      "forward-signin" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.EventHub/namespaces/evhns-ldo-uks-tst-soc/eventhubs/evh-siem"
        table_names             = ["SigninLogs"]
      }
    }
  }

  assert {
    condition     = length(azurerm_log_analytics_data_export_rule.this) == 2
    error_message = "The uniqueness rule applies to storage accounts only, so two rules may share an event hub."
  }
}

run "rejects_an_invalid_destination" {
  command = plan

  variables {
    data_export_rules = {
      "wrong-destination" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.ServiceBus/namespaces/sb-ldo-uks-tst"
        table_names             = ["Heartbeat"]
      }
    }
  }

  expect_failures = [var.data_export_rules]
}

run "rejects_an_empty_table_list" {
  command = plan

  variables {
    data_export_rules = {
      "empty" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = []
      }
    }
  }

  expect_failures = [var.data_export_rules]
}

run "rejects_a_short_rule_name" {
  command = plan

  variables {
    data_export_rules = {
      "ab" = {
        destination_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-soc/providers/Microsoft.Storage/storageAccounts/saldouksarchive001"
        table_names             = ["Heartbeat"]
      }
    }
  }

  expect_failures = [var.data_export_rules]
}

# ---------------------------------------------------------------------------------------------
# Table plans.
# ---------------------------------------------------------------------------------------------
run "table_plan_defaults_to_analytics_and_passes_retention_through" {
  command = plan

  variables {
    table_plans = {
      SecurityEvent = {
        retention_in_days       = 90
        total_retention_in_days = 2556
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table.this["SecurityEvent"].plan == "Analytics"
    error_message = "plan should default to Analytics, because that is the only plan a scheduled alert rule can read."
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table.this["SecurityEvent"].retention_in_days == 90
    error_message = "Analytics retention should pass through."
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table.this["SecurityEvent"].workspace_id == var.workspace_id
    error_message = "The table setting should target the given workspace."
  }

  assert {
    condition     = length(output.basic_plan_tables) == 0
    error_message = "No table should be on Basic here."
  }
}

run "basic_plan_tables_are_reported" {
  command = plan

  variables {
    table_plans = {
      ContainerLogV2 = { plan = "Basic" }
      SecurityEvent  = { retention_in_days = 90 }
    }

    # Signed off, so the Basic-plan check stays quiet. Without this the check fires, which is the
    # behaviour the module wants for an unreviewed move to Basic.
    basic_plan_acknowledged = ["ContainerLogV2"]
  }

  assert {
    condition     = output.basic_plan_tables == tolist(["ContainerLogV2"])
    error_message = "basic_plan_tables should name every table moved to Basic, acknowledged or not, so a downstream check can assert no analytics rule reads them."
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table.this["ContainerLogV2"].retention_in_days == null
    error_message = "A Basic table should send no retention, because the platform fixes it at 30 days and rejects an explicit value."
  }
}

run "rejects_retention_on_a_basic_table" {
  command = plan

  variables {
    table_plans = {
      ContainerLogV2 = {
        plan              = "Basic"
        retention_in_days = 90
      }
    }
  }

  expect_failures = [var.table_plans]
}

run "rejects_an_unsupported_plan" {
  command = plan

  variables {
    table_plans = {
      ContainerLogV2 = { plan = "Auxiliary" }
    }
  }

  expect_failures = [var.table_plans]
}

run "rejects_retention_out_of_range" {
  command = plan

  variables {
    table_plans = {
      SecurityEvent = { retention_in_days = 900 }
    }
  }

  expect_failures = [var.table_plans]
}

run "rejects_a_total_retention_that_is_not_a_permitted_step" {
  command = plan

  variables {
    table_plans = {
      SecurityEvent = { total_retention_in_days = 1200 }
    }
  }

  expect_failures = [var.table_plans]
}

run "accepts_a_yearly_total_retention_step" {
  command = plan

  variables {
    table_plans = {
      SecurityEvent = {
        retention_in_days       = 180
        total_retention_in_days = 4383
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table.this["SecurityEvent"].total_retention_in_days == 4383
    error_message = "Twelve years is a permitted total retention step."
  }
}

run "rejects_total_retention_below_analytics_retention" {
  command = plan

  variables {
    table_plans = {
      SecurityEvent = {
        retention_in_days       = 180
        total_retention_in_days = 90
      }
    }
  }

  expect_failures = [var.table_plans]
}
